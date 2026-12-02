import CoreImage
import Foundation
import ImageIO

private enum FixtureError: Error {
    case imageGeneration
    case write
    case wrongPayloads
    case missedImageError
}

private func qr(_ value: String) throws -> CIImage {
    guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
        throw FixtureError.imageGeneration
    }
    filter.setValue(Data(value.utf8), forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let image = filter.outputImage else {
        throw FixtureError.imageGeneration
    }
    return image.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
}

@main
struct ShareDecoderFixture {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("qrscanner-share-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let valid = directory.appendingPathComponent("two.png")
        let invalid = directory.appendingPathComponent("invalid.png")
        let left = try qr("https://example.invalid/a")
            .transformed(by: CGAffineTransform(translationX: 42, y: 42))
        let right = try qr("https://example.invalid/b")
            .transformed(by: CGAffineTransform(translationX: left.extent.maxX + 64, y: 42))
        let bounds = CGRect(x: 0, y: 0, width: right.extent.maxX + 42, height: right.extent.maxY + 42)
        let white = CIImage(color: .white).cropped(to: bounds)
        let composite = left.composited(over: right.composited(over: white))
        guard let bitmap = CIContext().createCGImage(composite, from: bounds),
              let destination = CGImageDestinationCreateWithURL(valid as CFURL, "public.png" as CFString, 1, nil) else {
            throw FixtureError.imageGeneration
        }
        CGImageDestinationAddImage(destination, bitmap, nil)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.write }

        let codes = try decodeSharedImage(valid)
        guard codes.map({ $0.raw }) == ["https://example.invalid/a", "https://example.invalid/b"] else {
            throw FixtureError.wrongPayloads
        }
        try Data("unsupported".utf8).write(to: invalid)
        do {
            _ = try decodeSharedImage(invalid)
            throw FixtureError.missedImageError
        } catch SharedDecodeError.unsupportedImage {
            return
        }
    }
}
