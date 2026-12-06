import Dispatch
import Foundation

struct SharedCode: Codable, Hashable {
    let raw: String
    let format: String
    let left: Double
    let top: Double
    let right: Double
    let bottom: Double

    var canSave: Bool {
        // Match Dart's isWifiCredential without changing the original value.
        let prefix = raw.unicodeScalars.drop(while: { scalar in
            switch scalar.value {
            case 0x0000...0x0020, 0x007F...0x009F, 0x00A0, 0x1680, 0x180E,
                 0x2000...0x200F, 0x2028...0x202F, 0x205F...0x206F, 0x3000, 0xFEFF:
                return true
            default:
                return false
            }
        })
        return !String(prefix).uppercased().hasPrefix("WIFI:")
    }
    var clipboardText: String? {
        if canSave { return raw }
        let ignored = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "\u{FEFF}"))
        let value = raw.trimmingCharacters(in: ignored)
        guard value.uppercased().hasPrefix("WIFI:") else { return nil }
        let body = String(value.dropFirst(5))
        guard body.hasSuffix(";;") else { return nil }
        var fields: [String: String] = [:]
        var field = ""
        var escaped = false
        for character in body.dropLast() {
            if escaped {
                guard "\\;,\":".contains(character) else { return nil }
                field.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == ";" {
                guard let separator = field.firstIndex(of: ":"),
                      separator != field.startIndex else { return nil }
                let key = String(field[..<separator]).uppercased()
                guard fields[key] == nil else { return nil }
                fields[key] = String(field[field.index(after: separator)...])
                field = ""
            } else {
                field.append(character)
            }
        }
        guard !escaped, field.isEmpty,
              fields.keys.allSatisfy({ ["S", "T", "P", "H"].contains($0) }),
              let ssid = fields["S"], !ssid.isEmpty,
              ssid.rangeOfCharacter(from: .controlCharacters) == nil else {
            return nil
        }
        let security = (fields["T"] ?? "nopass").uppercased()
        let password = fields["P"] ?? ""
        let hidden = (fields["H"] ?? "false").lowercased()
        guard ["NOPASS", "WEP", "WPA", "WPA2", "WPA3", "SAE"].contains(security),
              ["true", "false"].contains(hidden),
              password.rangeOfCharacter(from: .controlCharacters) == nil else {
            return nil
        }
        guard security == "NOPASS" ? password.isEmpty : !password.isEmpty else {
            return nil
        }
        return ssid
    }
}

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

#if canImport(UIKit)
import UIKit

extension SharedCode {
    @MainActor
    @discardableResult
    func copyToPasteboard(_ pasteboard: UIPasteboard, now: Date = Date()) -> Bool {
        guard let text = clipboardText else { return false }
        pasteboard.setScannerLocalText(text, now: now)
        return true
    }
}

extension UIPasteboard {
    @MainActor
    func setScannerLocalText(_ text: String, now: Date = Date()) {
        setItems(
            [["public.utf8-plain-text": text]],
            options: [
                .localOnly: true,
                .expirationDate: now.addingTimeInterval(120),
            ]
        )
    }
}

struct SharedResultEnvelope: Codable {
    let schemaVersion: Int
    let eventKey: String
    let createdAtMs: Int64
    let captures: [SharedCode]
}

enum SharedResultQueue {
    enum Failure: Error {
        case unavailable
        case full
        case tooLarge
        case invalidEnvelope
    }

    private static let files = FileManager.default
    private static let envelopeByteLimit = 1024 * 1024
    private static let maxStagingAge: TimeInterval = 24 * 60 * 60

    static func container() throws -> URL {
        guard let url = files.containerURL(
            forSecurityApplicationGroupIdentifier: "group.dev.scanner.qrscanner"
        ) else {
            throw Failure.unavailable
        }
        return url
    }

    static func save(_ envelope: SharedResultEnvelope) throws {
        guard envelope.schemaVersion == 1, isEventKey(envelope.eventKey),
              envelope.createdAtMs > 0, !envelope.captures.isEmpty,
              envelope.captures.allSatisfy(\.canSave) else { throw Failure.invalidEnvelope }
        let data = try JSONEncoder().encode(envelope)
        guard data.count <= envelopeByteLimit else { throw Failure.tooLarge }
        var directory = try queueDirectory()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        guard try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
            .isExcludedFromBackup == true else { throw Failure.unavailable }
        let destination = directory.appendingPathComponent(envelope.eventKey + ".json")
        if files.fileExists(atPath: destination.path) { return }
        guard try pendingFiles(in: directory).count < 20 else { throw Failure.full }
        let staged = directory.appendingPathComponent(UUID().uuidString.lowercased() + ".tmp")
        defer { try? files.removeItem(at: staged) }
        try data.write(to: staged, options: .completeFileProtection)
        try files.moveItem(at: staged, to: destination)
    }

    static func take() throws -> [SharedResultEnvelope] {
        let directory = try queueDirectory()
        guard files.fileExists(atPath: directory.path) else { return [] }
        return try pendingFiles(in: directory).compactMap { url -> SharedResultEnvelope? in
            let data = try readBounded(url, limit: envelopeByteLimit)
            guard let data,
                  let envelope = try? JSONDecoder().decode(SharedResultEnvelope.self, from: data),
                  envelope.schemaVersion == 1,
                  envelope.eventKey == url.deletingPathExtension().lastPathComponent,
                  envelope.createdAtMs > 0,
                  !envelope.captures.isEmpty,
                  envelope.captures.allSatisfy(\.canSave) else { return nil }
            return envelope
        }.sorted { ($0.createdAtMs, $0.eventKey) < ($1.createdAtMs, $1.eventKey) }
    }

    static func acknowledge(_ eventKey: String) throws -> Bool {
        guard isEventKey(eventKey) else { return false }
        let url = try queueDirectory().appendingPathComponent(eventKey + ".json")
        do {
            try files.removeItem(at: url)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return false
        }
    }

    static func readBounded(_ url: URL, limit: Int) throws -> Data? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
            return nil
        }
        return data
    }

    private static func queueDirectory() throws -> URL {
        try container().appendingPathComponent("share-inbox", isDirectory: true)
    }

    private static func isEventKey(_ value: String) -> Bool {
        UUID(uuidString: value)?.uuidString.lowercased() == value
    }

    private static func pendingFiles(in directory: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let entries = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        let staleBefore = Date().addingTimeInterval(-maxStagingAge)
        return entries.filter { url in
            guard isEventKey(url.deletingPathExtension().lastPathComponent),
                  let attributes = try? url.resourceValues(forKeys: keys),
                  attributes.isRegularFile == true, attributes.isSymbolicLink == false else { return false }
            if url.pathExtension == "tmp", let changed = attributes.contentModificationDate,
               changed < staleBefore {
                try? files.removeItem(at: url)
            }
            return url.pathExtension == "json"
        }
    }
}
#endif

#if canImport(UIKit) && SCAN_SHARE_EXTENSION

private struct ShareLease: Decodable {
    let schemaVersion: Int
    let store: String
    let paidThroughMs: Int64
    let verifiedAtMs: Int64
    let lastObservedMs: Int64

    static func permitsScanning() -> Bool {
        guard let container = try? SharedResultQueue.container(),
              let data = try? SharedResultQueue.readBounded(
                container.appendingPathComponent("lease.json"), limit: 4 * 1024
              ),
              let lease = try? JSONDecoder().decode(Self.self, from: data) else { return false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let clockToleranceMs: Int64 = 5 * 60 * 1000
        return lease.schemaVersion == 1 && !lease.store.isEmpty
            && lease.verifiedAtMs > 0 && lease.verifiedAtMs <= lease.lastObservedMs
            && lease.lastObservedMs <= now + clockToleranceMs
            && lease.paidThroughMs > max(now, lease.lastObservedMs)
    }
}

final class ShareViewController: UIViewController {
    private let status = UILabel()
    private let results = UIStackView()
    private let saveButton = UIButton(type: .system)
    private var scanTask: Task<Void, Never>?
    private var envelope: SharedResultEnvelope?

    override func viewDidLoad() {
        super.viewDidLoad()
        configureView()
        guard ShareLease.permitsScanning() else {
            status.text = "Open QR Scanner to check your access before scanning shared images."
            return
        }
        let providers = (extensionContext?.inputItems ?? [])
            .compactMap { $0 as? NSExtensionItem }
            .flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
        guard !providers.isEmpty, providers.count <= 10 else {
            status.text = "Select between 1 and 10 images to scan."
            return
        }
        status.text = "Scanning images…"
        scanTask = Task { [weak self] in
            var codes: [SharedCode] = []
            var failure: SharedDecodeError?
            var skipped = 0
            for provider in providers {
                guard !Task.isCancelled else { return }
                do {
                    codes.append(contentsOf: try await Self.scan(provider))
                } catch SharedDecodeError.providerTimeout {
                    failure = .providerTimeout
                    skipped += 1
                    // A provider can ignore cancellation. Do not start another load.
                    break
                } catch {
                    failure = error as? SharedDecodeError ?? .decodeFailed
                    skipped += 1
                }
            }
            guard !Task.isCancelled else { return }
            self?.show(codes, skipped: skipped, failure: failure)
        }
    }

    private static func scan(_ provider: NSItemProvider) async throws -> [SharedCode] {
        let supported: [UTType] = [.png, .jpeg, .heic, .heif]
        let identifier = provider.registeredTypeIdentifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            return supported.contains { type.conforms(to: $0) }
        } ?? UTType.image.identifier

        return try await loadSharedImage(load: { complete in
            provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, _ in
                complete(url)
            }
        }, decode: { url in
            try autoreleasepool { try decodeSharedImage(url) }
        })
    }

    private func configureView() {
        view.backgroundColor = .systemBackground
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = 16
        column.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(column)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            column.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -16),
            column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -16),
            column.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
        ])

        let title = UILabel()
        title.text = "Scan shared images"
        title.font = .preferredFont(forTextStyle: .title2)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits.insert(.header)
        status.font = .preferredFont(forTextStyle: .body)
        status.adjustsFontForContentSizeCategory = true
        status.numberOfLines = 0
        results.axis = .vertical
        results.spacing = 12

        configure(saveButton, title: "Save to app")
        saveButton.isHidden = true
        saveButton.addTarget(self, action: #selector(save), for: .touchUpInside)
        let done = UIButton(type: .system)
        configure(done, title: "Done")
        done.addTarget(self, action: #selector(finish), for: .touchUpInside)
        for element in [title, status, results, saveButton, done] {
            column.addArrangedSubview(element)
        }
    }

    private func configure(_ button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .body)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    }

    private func show(_ codes: [SharedCode], skipped: Int, failure: SharedDecodeError?) {
        guard ShareLease.permitsScanning() else {
            status.text = "Open QR Scanner to check your access before scanning shared images."
            return
        }
        guard !codes.isEmpty else {
            switch failure {
            case .unsupportedImage: status.text = "Share a PNG, JPEG, or supported HEIC image."
            case .imageTooLarge: status.text = "Share images no larger than 10 MiB."
            case .imageTooManyPixels: status.text = "Share images no larger than 25 megapixels."
            case .decodeFailed: status.text = "Could not scan the shared images."
            case .providerTimeout: status.text = "The image provider did not respond. Share the image again."
            case nil: status.text = "No codes found."
            }
            return
        }
        let savable = codes.filter(\.canSave)
        let importMessage = failure == .providerTimeout
            ? "The image provider did not respond. Share any remaining images again."
            : skipped > 0 ? "Some images could not be scanned." : nil
        status.text = [
            importMessage,
            savable.count < codes.count ? "Wi-Fi network names can be copied. Wi-Fi codes are excluded from saved results." : nil,
        ].compactMap { $0 }.joined(separator: "\n")
        status.isHidden = status.text?.isEmpty == true
        for (index, code) in codes.enumerated() {
            let label = UILabel()
            label.text = code.raw
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            results.addArrangedSubview(label)
            if code.clipboardText != nil {
                let copy = UIButton(type: .system)
                configure(copy, title: code.canSave ? "Copy" : "Copy network name")
                copy.accessibilityLabel = code.canSave
                    ? "Copy result \(index + 1)"
                    : "Copy network name \(index + 1)"
                copy.addAction(UIAction { _ in
                    code.copyToPasteboard(.general)
                }, for: .touchUpInside)
                results.addArrangedSubview(copy)
            }
        }
        guard !savable.isEmpty else { return }
        envelope = SharedResultEnvelope(
            schemaVersion: 1,
            eventKey: UUID().uuidString.lowercased(),
            createdAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            captures: savable
        )
        saveButton.isHidden = false
    }

    @objc private func save() {
        guard let envelope else { return }
        status.isHidden = false
        guard ShareLease.permitsScanning() else {
            status.text = "Open QR Scanner to check your access before saving."
            return
        }
        do {
            try SharedResultQueue.save(envelope)
            self.envelope = nil
            saveButton.isHidden = true
            status.text = "Saved to the QR Scanner inbox."
        } catch SharedResultQueue.Failure.full {
            status.text = "Open QR Scanner to import previous results before saving again."
        } catch {
            status.text = "Could not save these results."
        }
    }

    @objc private func finish() {
        scanTask?.cancel()
        extensionContext?.completeRequest(returningItems: nil)
    }
}
#endif
