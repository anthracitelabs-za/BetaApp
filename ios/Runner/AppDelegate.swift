import Contacts
import ContactsUI
import CoreFoundation
import EventKit
import EventKitUI
import Flutter
import MessageUI
import NetworkExtension
import Security
import UIKit

enum ScannerPrivateStorage {
  enum Failure: Error {
    case backupExclusionUnavailable
  }

  static func databaseDirectory() throws -> URL {
    let files = FileManager.default
    let support = try files.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true
    )
    var directory = support.appendingPathComponent("scanner", isDirectory: true)
    try files.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    let verified = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
    guard verified.isExcludedFromBackup == true else {
      throw Failure.backupExclusionUnavailable
    }
    return directory
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let shareWorker = DispatchQueue(label: "dev.scanner.qrscanner.share")
  private let leaseWorker = DispatchQueue(label: "dev.scanner.qrscanner.lease")
  private let codeActions = IosCodeActions()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "dev.scanner.qrscanner/share",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    let worker = shareWorker
    channel.setMethodCallHandler { call, reply in
      switch call.method {
      case "takeSharedResults":
        worker.async {
          Self.replyToShareCall(reply) {
            try SharedResultQueue.take().map { envelope -> [String: Any] in
              [
                "eventKey": envelope.eventKey,
                "captures": envelope.captures.map { code -> [String: Any] in
                  [
                    "raw": code.raw, "format": code.format,
                    "left": code.left, "top": code.top,
                    "right": code.right, "bottom": code.bottom,
                  ]
                },
              ]
            }
          }
        }
      case "acknowledgeShare":
        guard let arguments = call.arguments as? [String: Any],
              let eventKey = arguments["eventKey"] as? String else {
          reply(false)
          return
        }
        worker.async {
          Self.replyToShareCall(reply) { try SharedResultQueue.acknowledge(eventKey) }
        }
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
    let actions = codeActions
    let actionChannel = FlutterMethodChannel(
      name: "dev.scanner.qrscanner/actions",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    actionChannel.setMethodCallHandler { call, reply in
      DispatchQueue.main.async { actions.handle(call, reply: reply) }
    }
    let storageChannel = FlutterMethodChannel(
      name: "dev.scanner.qrscanner/storage",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    storageChannel.setMethodCallHandler { call, reply in
      guard call.method == "databaseDirectory" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      do {
        reply(try ScannerPrivateStorage.databaseDirectory().path)
      } catch {
        reply(FlutterError(code: "privateStorageUnavailable", message: nil, details: nil))
      }
    }
    let leaseChannel = FlutterMethodChannel(
      name: "dev.scanner.qrscanner/lease",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    let workerForLease = leaseWorker
    leaseChannel.setMethodCallHandler { call, reply in
      workerForLease.async { IosLeaseStore.handle(call, reply: reply) }
    }
  }

  nonisolated private static func replyToShareCall(
    _ reply: @escaping FlutterResult, operation: () throws -> Any
  ) {
    let value: Any
    do {
      value = try operation()
    } catch {
      value = FlutterError(code: "shareInboxUnavailable", message: nil, details: nil)
    }
    DispatchQueue.main.async { reply(value) }
  }
}

private enum IosLeaseStore {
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


private enum ActionStatus: String {
  case completed, denied, unsupported, failed

  func send(to reply: FlutterResult) {
    reply(["status": rawValue])
  }
}

@MainActor
private final class IosCodeActions: NSObject, CNContactViewControllerDelegate,
  EKEventEditViewDelegate, MFMessageComposeViewControllerDelegate, MFMailComposeViewControllerDelegate
{
  private var pendingEditor: FlutterResult?

  func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    guard call.method == "performAction" else {
      reply(FlutterMethodNotImplemented)
      return
    }
    guard let request = call.arguments as? [String: Any],
          let kind = request["kind"] as? String,
          let values = request["args"] as? [String: Any] else {
      ActionStatus.failed.send(to: reply)
      return
    }
    let args = ActionFields(values: values)
    do {
      switch kind {
      case "browser":
        let source = try args.required("url", limit: 16384)
        guard let parts = URLComponents(string: source),
              let scheme = parts.scheme, ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, let url = parts.url else {
          throw ActionFields.Invalid.value
        }
        open(url, reply: reply)
      case "maps":
        let latitude = try args.coordinate("latitude", max: 90)
        let longitude = try args.coordinate("longitude", max: 180)
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "maps.apple.com"
        parts.queryItems = [URLQueryItem(name: "ll", value: "\(latitude),\(longitude)")]
        guard let url = parts.url else { throw ActionFields.Invalid.value }
        open(url, reply: reply)
      case "dial":
        var parts = URLComponents()
        parts.scheme = "tel"
        parts.path = try args.phone("number")
        guard let url = parts.url else { throw ActionFields.Invalid.value }
        open(url, reply: reply)
      case "sms":
        let number = try args.phone("number")
        let body = try args.text("body", multiline: true)
        guard MFMessageComposeViewController.canSendText() else {
          ActionStatus.unsupported.send(to: reply)
          return
        }
        let editor = MFMessageComposeViewController()
        editor.messageComposeDelegate = self
        editor.recipients = [number]
        editor.body = body
        present(editor, reply: reply)
      case "email":
        let recipient = try args.mailbox("recipient")
        let subject = try args.text("subject")
        let body = try args.text("body", multiline: true)
        guard MFMailComposeViewController.canSendMail() else {
          ActionStatus.unsupported.send(to: reply)
          return
        }
        let editor = MFMailComposeViewController()
        editor.mailComposeDelegate = self
        editor.setToRecipients([recipient])
        if let subject { editor.setSubject(subject) }
        if let body { editor.setMessageBody(body, isHTML: false) }
        present(editor, reply: reply)
      case "contact":
        try addContact(args, reply: reply)
      case "calendar":
        try addEvent(args, reply: reply)
      case "wifi":
        try joinWifi(args, reply: reply)
      case "copyWifiName":
        let ssid = try args.required("ssid", limit: 4096)
        UIPasteboard.general.setScannerLocalText(ssid)
        ActionStatus.completed.send(to: reply)
      default:
        ActionStatus.unsupported.send(to: reply)
      }
    } catch {
      ActionStatus.failed.send(to: reply)
    }
  }

  private func open(_ url: URL, reply: @escaping FlutterResult) {
    UIApplication.shared.open(url, options: [:]) { opened in
      (opened ? ActionStatus.completed : .unsupported).send(to: reply)
    }
  }

  private func addContact(_ args: ActionFields, reply: @escaping FlutterResult) throws {
    let contact = CNMutableContact()
    contact.givenName = try args.required("name", limit: 512)
    if try args.text("number") != nil {
      contact.phoneNumbers = [
        CNLabeledValue(label: CNLabelPhoneNumberMain, value: CNPhoneNumber(stringValue: try args.phone("number")))
      ]
    }
    if try args.text("email") != nil {
      contact.emailAddresses = [
        CNLabeledValue(label: CNLabelOther, value: try args.mailbox("email") as NSString)
      ]
    }
    // This editor owns the save. The app does not fetch or write the contact store.
    let editor = CNContactViewController(forNewContact: contact)
    editor.delegate = self
    present(UINavigationController(rootViewController: editor), reply: reply)
  }

  private func addEvent(_ args: ActionFields, reply: @escaping FlutterResult) throws {
    guard #available(iOS 17, *) else {
      // Older systems need Calendar access even when saving through the editor.
      ActionStatus.unsupported.send(to: reply)
      return
    }
    let start = try args.timestamp("startMillis")
    let end = try args.timestamp("endMillis")
    guard end > start else { throw ActionFields.Invalid.value }
    let allDay = try args.boolean("allDay")
    let store = EKEventStore()
    let event = EKEvent(eventStore: store)
    event.title = try args.text("title")
    event.location = try args.text("location")
    event.notes = try args.text("description", multiline: true)
    event.startDate = Date(timeIntervalSince1970: start / 1000)
    event.endDate = Date(timeIntervalSince1970: end / 1000)
    event.isAllDay = allDay
    if allDay { event.timeZone = TimeZone(secondsFromGMT: 0) }
    let editor = EKEventEditViewController()
    editor.eventStore = store
    editor.event = event
    editor.editViewDelegate = self
    present(editor, reply: reply)
  }

  private func joinWifi(_ args: ActionFields, reply: @escaping FlutterResult) throws {
    let ssid = try args.required("ssid", limit: 32)
    let security = try args.required("security", limit: 8)
    let password = try args.text("password", limit: 64)
    let hidden = try args.boolean("hidden")
    let configuration: NEHotspotConfiguration
    switch security {
    case "NOPASS":
      guard password == nil else { throw ActionFields.Invalid.value }
      configuration = NEHotspotConfiguration(ssid: ssid)
    case "WEP", "WPA", "WPA2":
      guard let password, !password.isEmpty else { throw ActionFields.Invalid.value }
      configuration = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: security == "WEP")
    default:
      ActionStatus.unsupported.send(to: reply)
      return
    }
    configuration.hidden = hidden
    configuration.joinOnce = true
    NEHotspotConfigurationManager.shared.apply(configuration) { error in
      let status: ActionStatus
      if let error = error as NSError? {
        if error.domain == NEHotspotConfigurationErrorDomain,
           error.code == NEHotspotConfigurationError.userDenied.rawValue {
          status = .denied
        } else if error.domain == NEHotspotConfigurationErrorDomain,
                  error.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
          status = .completed
        } else {
          status = .failed
        }
      } else {
        status = .completed
      }
      DispatchQueue.main.async { status.send(to: reply) }
    }
  }

  private func present(_ editor: UIViewController, reply: @escaping FlutterResult) {
    guard pendingEditor == nil,
          let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          var presenter = scene.windows.first(where: \.isKeyWindow)?.rootViewController else {
      ActionStatus.unsupported.send(to: reply)
      return
    }
    while let presented = presenter.presentedViewController { presenter = presented }
    guard !presenter.isBeingDismissed, presenter.viewIfLoaded?.window != nil else {
      ActionStatus.unsupported.send(to: reply)
      return
    }
    pendingEditor = reply
    editor.isModalInPresentation = true
    presenter.present(editor, animated: true)
  }

  private func finish(_ editor: UIViewController, status: ActionStatus) {
    guard let reply = pendingEditor else { return }
    pendingEditor = nil
    editor.dismiss(animated: true) { status.send(to: reply) }
  }

  func contactViewController(_ controller: CNContactViewController, didCompleteWith contact: CNContact?) {
    finish(controller.navigationController ?? controller, status: contact == nil ? .denied : .completed)
  }

  func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
    finish(controller, status: action == .saved ? .completed : .denied)
  }

  func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
    let status: ActionStatus
    switch result {
    case .sent: status = .completed
    case .cancelled: status = .denied
    case .failed: status = .failed
    @unknown default: status = .failed
    }
    finish(controller, status: status)
  }

  func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
    let status: ActionStatus
    switch result {
    case .sent, .saved: status = .completed
    case .cancelled: status = .denied
    case .failed: status = .failed
    @unknown default: status = .failed
    }
    finish(controller, status: status)
  }
}

private struct ActionFields {
  enum Invalid: Error { case value }

  let values: [String: Any]

  func text(_ key: String, limit: Int = 4096, multiline: Bool = false) throws -> String? {
    guard let raw = values[key] else { return nil }
    guard let value = raw as? String, value.utf8.count <= limit,
          !value.unicodeScalars.contains(where: { scalar in
            CharacterSet.controlCharacters.contains(scalar)
              && !(multiline && [9, 10, 13].contains(scalar.value))
          }) else { throw Invalid.value }
    return value
  }

  func required(_ key: String, limit: Int) throws -> String {
    guard let value = try text(key, limit: limit), !value.isEmpty else { throw Invalid.value }
    return value
  }

  func phone(_ key: String) throws -> String {
    let value = try required(key, limit: 64)
    let digits = value.utf8.filter { (48...57).contains($0) }.count
    guard (3...15).contains(digits),
          value.range(of: #"^\+?[0-9().-]+$"#, options: .regularExpression) != nil
    else { throw Invalid.value }
    return value
  }

  func mailbox(_ key: String) throws -> String {
    let value = try required(key, limit: 254)
    guard value.range(of: #"^[A-Za-z0-9.!#$&'*+/_=?^|{}~\-]+@[A-Za-z0-9.-]+$"#,
                      options: .regularExpression) != nil else { throw Invalid.value }
    return value
  }

  func coordinate(_ key: String, max: Double) throws -> Double {
    guard let value = Double(try required(key, limit: 32)), value.isFinite, abs(value) <= max
    else { throw Invalid.value }
    return value
  }

  func timestamp(_ key: String) throws -> Double {
    guard let number = values[key] as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID(),
          !"fd".contains(String(cString: number.objCType)),
          (-62135596800000...253402300799999).contains(number.int64Value)
    else { throw Invalid.value }
    return number.doubleValue
  }

  func boolean(_ key: String) throws -> Bool {
    guard let number = values[key] as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID()
    else { throw Invalid.value }
    return number.boolValue
  }
}
