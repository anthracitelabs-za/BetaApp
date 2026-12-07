import Dispatch
import Foundation

enum SharedDecodeError: Error {
    case unsupportedImage
    case imageTooLarge
    case imageTooManyPixels
    case decodeFailed
    case providerTimeout
}

// The file callback and its deadline race to own the continuation.
private final class SharedProviderCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}

@MainActor
func loadSharedImage(
    timeout: DispatchTimeInterval = .seconds(15),
    load: (@escaping @Sendable (URL?) -> Void) -> Progress,
    decode: @escaping @Sendable (URL) throws -> [SharedCode]
) async throws -> [SharedCode] {
    let deadline = DispatchTime.now() + timeout
    return try await withCheckedThrowingContinuation { continuation in
        let completion = SharedProviderCompletion()
        let progress = load { url in
            guard DispatchTime.now() < deadline, completion.claim() else { return }
            guard let url else {
                continuation.resume(throwing: SharedDecodeError.unsupportedImage)
                return
            }
            // The provider removes its temporary copy when this callback returns.
            continuation.resume(with: Result { try decode(url) })
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline) {
            guard completion.claim() else { return }
            continuation.resume(throwing: SharedDecodeError.providerTimeout)
            progress.cancel()
        }
    }
}

#if !canImport(UIKit) || SCAN_SHARE_EXTENSION
import ImageIO
import UniformTypeIdentifiers
import Vision

func decodeSharedImage(_ url: URL) throws -> [SharedCode] {
    guard url.isFileURL,
          let file = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          file.isRegularFile == true, file.isSymbolicLink == false,
          let bytes = file.fileSize, bytes > 0 else {
        throw SharedDecodeError.unsupportedImage
    }
    guard bytes <= 10 * 1024 * 1024 else { throw SharedDecodeError.imageTooLarge }

    let options = [kCGImageSourceShouldCache as String: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
          let identifier = CGImageSourceGetType(source),
          let type = UTType(identifier as String),
          [UTType.png, .jpeg, .heic, .heif].contains(type),
          let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [String: Any],
          let width = metadata[kCGImagePropertyPixelWidth as String] as? Int, width > 0,
          let height = metadata[kCGImagePropertyPixelHeight as String] as? Int, height > 0 else {
        throw SharedDecodeError.unsupportedImage
    }
    guard width <= 25_000_000 / height else { throw SharedDecodeError.imageTooManyPixels }
    let exif = metadata[kCGImagePropertyOrientation as String] as? UInt32
    let orientation = exif.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
    let request = VNDetectBarcodesRequest()
    do {
        try VNImageRequestHandler(url: url, orientation: orientation).perform([request])
    } catch {
        throw SharedDecodeError.decodeFailed
    }

    func normalized(_ value: CGFloat) -> Double {
        Double(min(1, max(0, value)))
    }

    var seen = Set<SharedCode>()
    let codes = (request.results ?? []).compactMap { observation -> SharedCode? in
        guard let raw = observation.payloadStringValue, !raw.isEmpty else { return nil }
        let bounds = observation.boundingBox
        let code = SharedCode(
            raw: raw,
            format: captureFormat(observation.symbology),
            left: normalized(bounds.minX),
            top: normalized(1 - bounds.maxY),
            right: normalized(bounds.maxX),
            bottom: normalized(1 - bounds.minY)
        )
        return seen.insert(code).inserted ? code : nil
    }
    switch orientation {
    case .left, .leftMirrored, .right, .rightMirrored:
        return readingOrder(codes, imageHeight: width)
    default:
        return readingOrder(codes, imageHeight: height)
    }
}

private func readingOrder(_ codes: [SharedCode], imageHeight: Int) -> [SharedCode] {
    codes.sorted { first, second in
        // Vision can place aligned edges at slightly different subpixel positions.
        let firstRow = (first.top * Double(imageHeight)).rounded()
        let secondRow = (second.top * Double(imageHeight)).rounded()
        return (firstRow, first.left, first.format, first.raw)
            < (secondRow, second.left, second.format, second.raw)
    }
}

private func captureFormat(_ symbology: VNBarcodeSymbology) -> String {
    switch symbology {
    case .qr: return "qrCode"
    case .dataMatrix: return "dataMatrix"
    case .pdf417: return "pdf417"
    case .aztec: return "aztec"
    case .ean8: return "ean8"
    case .ean13: return "ean13"
    case .upce: return "upcE"
    case .code39: return "code39"
    case .code93: return "code93"
    case .code128: return "code128"
    case .i2of5: return "itf"
    case .itf14: return "itf14"
    case .codabar: return "codabar"
    default: return symbology.rawValue
    }
}
#endif
