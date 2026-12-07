#if canImport(UIKit)
import Foundation
import UIKit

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
