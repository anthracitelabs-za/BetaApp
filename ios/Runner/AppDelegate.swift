import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let shareWorker = DispatchQueue(label: "dev.scanner.qrscanner.share")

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
