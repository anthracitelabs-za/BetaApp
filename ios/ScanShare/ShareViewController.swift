#if canImport(UIKit) && SCAN_SHARE_EXTENSION
import Dispatch
import Foundation
import UniformTypeIdentifiers
import UIKit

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
