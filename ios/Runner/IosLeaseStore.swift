import CoreFoundation
import Flutter
import Foundation
import Security
import UIKit

enum IosLeaseStore {
  private struct Lease: Codable {
    let schemaVersion: Int
    let store: String
    let verifiedAtMs: Int64
    let paidThroughMs: Int64
    let lastObservedMs: Int64

    func validate(checkClock: Bool) throws {
      let now = Int64(Date().timeIntervalSince1970 * 1000)
      let limit: Int64 = 253402300799999
      guard schemaVersion == 1, store == "apple", verifiedAtMs > 0,
            paidThroughMs > verifiedAtMs, paidThroughMs <= limit,
            lastObservedMs >= verifiedAtMs, lastObservedMs <= limit,
            !checkClock || lastObservedMs <= now + 5 * 60 * 1000 else {
        throw Invalid.lease
      }
    }

    var channelValue: [String: Any] {
      [
        "schemaVersion": schemaVersion, "store": store, "verifiedAtMs": verifiedAtMs,
        "paidThroughMs": paidThroughMs, "lastObservedMs": lastObservedMs,
      ]
    }
  }

  private enum Invalid: Error { case lease, keychain, protectedDataUnavailable }
  private static let files = FileManager.default
  private static let limit = 4096
  // This device-bound lease contains only bounded store/time metadata, not
  // account credentials. Automatic foreground entitlement refresh and offline
  // access must not prompt for biometrics. The OS requires the device to be
  // unlocked; the lease is not synchronizable and is validated against the
  // protected local snapshot before use.
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "dev.scanner.qrscanner.lease",
    kSecAttrAccount as String: "full_access",
    kSecAttrSynchronizable as String: false,
  ]

  static func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    let response: Any?
    do {
      switch call.method {
      case "readLease": response = try read()?.channelValue
      case "writeLease":
        guard let map = call.arguments as? [String: Any],
              Set(map.keys) == ["schemaVersion", "store", "verifiedAtMs", "paidThroughMs", "lastObservedMs"],
              JSONSerialization.isValidJSONObject(map) else { throw Invalid.lease }
        let value = try JSONDecoder().decode(Lease.self, from: JSONSerialization.data(withJSONObject: map))
        try value.validate(checkClock: true)
        try write(value)
        response = nil
      case "clearLease":
        try clear()
        response = nil
      default: response = FlutterMethodNotImplemented
      }
    } catch Invalid.protectedDataUnavailable {
      response = FlutterError(code: "leaseProtectedDataUnavailable", message: nil, details: nil)
    } catch {
      response = FlutterError(code: "leaseUnavailable", message: nil, details: nil)
    }
    DispatchQueue.main.async { reply(response) }
  }

  private static func keychainData() throws -> Data? {
    var request = query
    request[kSecReturnData as String] = true
    request[kSecReturnAttributes as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    try checkKeychainStatus(status)
    guard let attributes = result as? [String: Any],
          let data = attributes[kSecValueData as String] as? Data, data.count <= limit else {
      throw Invalid.keychain
    }
    // Upgrade existing installations before trusting the cached lease.
    if attributes[kSecAttrAccessible as String] as? String != kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String {
      let changes = [kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
      try checkKeychainStatus(SecItemUpdate(query as CFDictionary, changes as CFDictionary))
    }
    return data
  }

  private static func checkKeychainStatus(_ status: OSStatus) throws {
    if status == errSecInteractionNotAllowed { throw Invalid.protectedDataUnavailable }
    guard status == errSecSuccess else { throw Invalid.keychain }
  }

  private static func snapshotURL() throws -> URL {
    try SharedResultQueue.container().appendingPathComponent("lease.json")
  }

  private static func read() throws -> Lease? {
    guard let data = try keychainData() else { return nil }
    let url = try snapshotURL()
    guard files.fileExists(atPath: url.path) else { return nil }
    let snapshot = try SharedResultQueue.readBounded(url, limit: limit)
    guard data == snapshot else { return nil }
    let lease = try JSONDecoder().decode(Lease.self, from: data)
    try lease.validate(checkClock: false)
    return lease
  }

  private static func write(_ value: Lease) throws {
    let data = try JSONEncoder().encode(value)
    guard data.count <= limit else { throw Invalid.lease }
    var destination = try snapshotURL()
    if let previous = try read(), previous.paidThroughMs > value.paidThroughMs {
      try files.removeItem(at: destination)
    }
    do {
      let changes: [String: Any] = [
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      ]
      let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
      if updated == errSecItemNotFound {
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        try checkKeychainStatus(SecItemAdd(item as CFDictionary, nil))
      } else {
        try checkKeychainStatus(updated)
      }
      try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      var resources = URLResourceValues()
      resources.isExcludedFromBackup = true
      try destination.setResourceValues(resources)
    } catch Invalid.protectedDataUnavailable {
      // Locking is temporary, not a failed or revoked subscription.
      throw Invalid.protectedDataUnavailable
    } catch {
      try? clear()
      throw error
    }
  }

  private static func clear() throws {
    var snapshotError: Error?
    do {
      let destination = try snapshotURL()
      if files.fileExists(atPath: destination.path) { try files.removeItem(at: destination) }
    } catch {
      snapshotError = error
    }
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw Invalid.keychain }
    if let snapshotError = snapshotError { throw snapshotError }
  }
}
