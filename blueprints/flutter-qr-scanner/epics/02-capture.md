# Epic 02 — Capture

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

Camera and image sources present local results on both platforms.

| Field | Value |
|---|---|
| Epic | `02-capture` |
| Tasks | `E2-T1`, `E2-T2`, `E2-T3`, `E2-T4` |
| Depends on | 01-foundation |
| Unlocks | 03-results, 04-batch, 05-shipping |
| Parallel with | Shared interfaces constrain execution order |

## Stack

Flutter 3.50.2 and bundled Dart 3.14.2 use the committed `pubspec.lock`. Material UI handles shared widgets, Navigator handles navigation and local SQLite persists records. Run from the project root after applying the workspace. Use Android SDK 36 on the designated Android AVD and Xcode 26.5 from the macOS lane for iOS. Local purchase tests use injected fakes.

| Intent | Command |
|---|---|
| Restore locked dependencies | `flutter pub get --enforce-lockfile` |
| Analyze | `flutter analyze --fatal-infos --fatal-warnings` |
| Host test suite | `flutter test test` |
| Android emulator | `pwsh -NoProfile -File tool/start-emulator.ps1` |

## Directory subtree

```text
android/app/src/main/AndroidManifest.xml
android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt
ios/Runner.xcodeproj/project.pbxproj
ios/Runner/AppDelegate.swift
ios/Runner/Info.plist
ios/ScanShare/Info.plist
ios/ScanShare/ShareViewController.swift
lib/main.dart
lib/platform/share_inbox.dart
lib/scanner/camera_page.dart
lib/scanner/capture_port.dart
lib/scanner/gallery_decoder.dart
test/camera_page_test.dart
test/gallery_decoder_test.dart
test/share_inbox_test.dart
```

## Data model touched here

Camera and gallery results are transient. The extension queues sanitized, intentionally saved envelopes in the app group. The Library epic records the receipt and any requested history rows in one SQLite transaction. Preserve original format and payload until classification.

## Contracts

| Port | Input / output |
|---|---|
| `CapturePort` | App-facing `Stream<List<Capture>> captures`, explicit `start()`, `stop()`, `setTorch(bool)` and `setZoom(double)`. Expose typed permission and adapter failure. Keep only one native controller |
| `Capture` | `raw`, `format` and normalized top-left `left/top/right/bottom`. Effective sort key is top, left, format and raw |
| `GalleryDecoder.decode(File)` | Ordered captures, or `unsupportedImage`, `imageTooLarge`, `imageTooManyPixels`, `decodeFailed`; temporary staging cleanup is mandatory |
| `dev.scanner.qrscanner/share` | Android `takeSharedImages` returns `{eventKey,path}`. iOS `takeSharedResults` returns `{eventKey,captures}`. Both use `acknowledgeShare({eventKey})`. Persist receipt before acknowledging |

Camera uses the pinned `mobile_scanner` adapter with bundled ML Kit on Android. The product baseline covers QR, Data Matrix, PDF417, Aztec, EAN-8/13, UPC-E, UPC-A or equivalent leading-zero EAN-13, Code 39/93/128, ITF and Codabar to the extent the selected native decoder exposes each. Preserve the exact value and engine-reported format. Maintain a platform fixture matrix for alias cases. Let the UI explain unsupported formats rather than promising unsupported native capabilities. Use explicit Android and iOS permission states. Add `NSCameraUsageDescription` and gallery picker copy in `Runner/Info.plist`. Ensure iOS gallery uses a supported device when exercising plugin decoding. Simulators inject gallery captures and compile the same independently testable extension decoder on macOS. [Platform gallery support](https://raw.githubusercontent.com/juliansteenbakker/mobile_scanner/v7.5.0/lib/src/mobile_scanner_controller.dart)

Support up to 10 images per share intent, 10 MiB per image and 25 megapixels. Prefer PNG, JPEG and HEIC where supported by the OS codec. Check signature, size and pixel dimensions before full decode. Use app-private copies for ContentResolver inputs; release grants and delete owned temporary copies on completion or expiry. Untrusted URI strings are never used as arbitrary file paths. On Android, register activity filters for SEND and SEND_MULTIPLE with supported image MIME types. Deliver initial and updated requests through the same queue.

## Native iOS extension contract

Use Swift Vision and ImageIO. Provide these exact harness-visible names in `ios/ScanShare/ShareViewController.swift` outside the UIKit code:

```swift
struct SharedCode {
    let raw: String
    let format: String
    let left: Double
    let top: Double
    let right: Double
    let bottom: Double
}

enum SharedDecodeError: Error {
    case unsupportedImage
    case imageTooLarge
    case imageTooManyPixels
    case decodeFailed
}

// Implement this signature using the same path from the extension.
// func decodeSharedImage(_ url: URL) throws -> [SharedCode]
```

Read bytes/pixel dimensions before creating the decoded image, pass EXIF orientation to Vision, then transform bottom-left Vision boxes to top-left normalized boxes. Eliminate repeated detections with identical format, payload and geometry. Enumerate values in reading order. UIKit extension code receives only image providers selected in the host sheet. The root view displays results locally, with explicit Copy and Save to app. Restrict extension input via `NSExtensionActivationSupportsImageWithMaxCount = 10`. Set `NSExtensionPointIdentifier = com.apple.share-services`. Embed `ScanShare.appex` in Runner with bundle ID `dev.scanner.qrscanner.ScanShare` and deployment floor iOS 15. Runner and ScanShare use the emitted entitlements with App Group `group.dev.scanner.qrscanner`. Use `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements` and `CODE_SIGN_ENTITLEMENTS = ScanShare/ScanShare.entitlements` on the corresponding targets.

The extension reads the atomic private `lease.json` App Group snapshot from the billing epic. Disable scanning if the snapshot is missing, malformed, expired or from an implausible clock. The standalone decoder fixture bypasses storefront state by calling the decoder function directly. For an explicit Save, filter raw Wi-Fi candidates and write `{schemaVersion:1,eventKey,createdAtMs,captures}` to an app-owned queue atomically. Do not write a shared image into durable storage. Acknowledge by key after successful receipt handling. Clear old temp items after 24 hours. Run the Flutter plugin registration lifecycle on the template's implicit engine. Carry these bridges forward into Results, Billing and the release targets.

## Tasks

### `E2-T1` — Add the live camera and capture controls

**Task** `E2-T1` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Use mobile_scanner with bundled ML Kit, bounded deduplication, explicit torch/zoom controls, and Flutter lifecycle pause/resume. Keep the route accessible if the permission is denied and use a fake capture port for widget tests. Add the localized camera usage string for iOS and confirm the Android plugin supplies CAMERA permission in the merged manifest.

**Files**

- `lib/scanner/capture_port.dart`
- `lib/scanner/camera_page.dart`
- `lib/main.dart`
- `ios/Runner/Info.plist`
- `test/camera_page_test.dart`

**Acceptance**

1. WHEN the injected capture port emits two frames for the same single scan THE SYSTEM SHALL show one selected result and pause single-scan capture while the result is presented
2. WHEN camera permission is denied or the app backgrounds THE SYSTEM SHALL show a retry or alternative input control for denial and stop the camera in the background without duplicate controllers

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/camera_page_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/scanner/capture_port.dart' 'lib/scanner/camera_page.dart' 'lib/main.dart' 'ios/Runner/Info.plist' 'test/camera_page_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E2-T1 Add the live camera and capture controls' -- 'lib/scanner/capture_port.dart' 'lib/scanner/camera_page.dart' 'lib/main.dart' 'ios/Runner/Info.plist' 'test/camera_page_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-03-live-camera
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

### `E2-T2` — Decode every supported code in a selected image

**Task** `E2-T2` · **Depends on** `E2-T1` · **Priority** `p0`

**Do**

Use the platform photo picker and analyzeImage. Validate signature, image length, and dimensions before decoding. `GalleryDecoder` returns every distinct (format, raw, bounds) result in reading order from the same image. The UI presents selectable results and releases app-owned temporary copies. Fake the platform reply on iOS Simulator, where the plugin does not support `analyzeImage`.

**Files**

- `lib/scanner/gallery_decoder.dart`
- `lib/scanner/camera_page.dart`
- `ios/Runner/Info.plist`
- `test/gallery_decoder_test.dart`

**Acceptance**

1. WHEN a supported image yields two distinct codes and a repeated identical detection rectangle THE SYSTEM SHALL return the two unique detections, in top-to-bottom and left-to-right order
2. WHEN the image is corrupt, exceeds 10 MiB or exceeds 25 megapixels THE SYSTEM SHALL return a typed image error, leave prior results intact and delete the app-owned temporary copy

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/gallery_decoder_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/scanner/gallery_decoder.dart' 'lib/scanner/camera_page.dart' 'ios/Runner/Info.plist' 'test/gallery_decoder_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E2-T2 Decode every supported code in a selected image' -- 'lib/scanner/gallery_decoder.dart' 'lib/scanner/camera_page.dart' 'ios/Runner/Info.plist' 'test/gallery_decoder_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-04-gallery-decode
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

### `E2-T3` — Accept shared Android images on launch and resume

**Task** `E2-T3` · **Depends on** `E2-T2` · **Priority** `p0`

**Do**

Accept ACTION_SEND or ACTION_SEND_MULTIPLE for supported images. Open granted content URIs via ContentResolver and stage bounded app-private copies before handing off. Cover initial intents and onNewIntent. Queue explicit event IDs and acknowledge processing exactly once. Keep the activity configuration and existing Flutter behavior, and clear rejected and processed staging files.

**Files**

- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `android/app/src/main/AndroidManifest.xml`
- `lib/platform/share_inbox.dart`
- `lib/main.dart`
- `test/share_inbox_test.dart`

**Acceptance**

1. WHEN the inbox receives cold-start and warm share tickets including a repeated ticket ID THE SYSTEM SHALL deliver each unique authorized image once to the gallery decode port
2. WHEN a ticket has an unsupported scheme, expired access or an oversized source THE SYSTEM SHALL surface a typed import error and leave no temporary image or duplicate record

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/share_inbox_test.dart
```

**Checkpoint**

```powershell
git add -- 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'android/app/src/main/AndroidManifest.xml' 'lib/platform/share_inbox.dart' 'lib/main.dart' 'test/share_inbox_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E2-T3 Accept shared Android images on launch and resume' -- 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'android/app/src/main/AndroidManifest.xml' 'lib/platform/share_inbox.dart' 'lib/main.dart' 'test/share_inbox_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-05-android-sharing
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

### `E2-T4` — Ship the iOS share sheet scanner

**Task** `E2-T4` · **Depends on** `E2-T2`, `E2-T3` · **Priority** `p0`

**Do**

Embed ScanShare as a native Share extension. Use NSItemProvider and Vision to list supported detections inside the sheet, prune bounded input copies, and offer explicit copy or Save to app. Define `SharedCode` and `decodeSharedImage(_:)` outside the UIKit conditional so the emitted Swift harness compiles the same decoder for macOS. Save sanitized results to the App Group as atomic envelopes with a stable ID. Add the parent app drain/ack adapter. Read the mirrored entitlement snapshot for access. Extension use before Step 14 is exercised by the direct native decoder harness and companion-app fakes.

On Windows, use the bootstrapped `.github/workflows/ios-native.yml` workflow with lane `ios-share`. Stage only this task's files and follow the reviewed candidate push procedure in blueprint §10. After success, set `QRSCANNER_IOS_RUN_ID` to the run ID and execute the same Verify command locally. It checks the successful hosted run and confirms that the local source matches its commit before checkpointing.

**Files**

- `ios/ScanShare/ShareViewController.swift`
- `ios/ScanShare/Info.plist`
- `ios/Runner.xcodeproj/project.pbxproj`
- `ios/Runner/AppDelegate.swift`
- `lib/platform/share_inbox.dart`

**Acceptance**

1. WHEN the native Vision harness reads its generated image containing two QR payloads THE SYSTEM SHALL return both expected payloads in reading order
2. WHEN the native Vision harness reads an invalid image or the simulator app is built THE SYSTEM SHALL reject the invalid image with the typed error and embed ScanShare.appex inside Runner.app with the intended native extension point and App Group entitlement binding

**Verify** — execute each in order and require exit 0.

```powershell
pwsh -NoProfile -File tool/verify.ps1 -Check IosShare
```

**Checkpoint**

```powershell
git add -- 'ios/ScanShare/ShareViewController.swift' 'ios/ScanShare/Info.plist' 'ios/Runner.xcodeproj/project.pbxproj' 'ios/Runner/AppDelegate.swift' 'lib/platform/share_inbox.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E2-T4 Ship the iOS share sheet scanner' -- 'ios/ScanShare/ShareViewController.swift' 'ios/ScanShare/Info.plist' 'ios/Runner.xcodeproj/project.pbxproj' 'ios/Runner/AppDelegate.swift' 'lib/platform/share_inbox.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-06-ios-sharing
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


## Epic acceptance

Every task in this epic is marked done only after its stated behavior has passed the exact corresponding verify array and it has a scoped checkpoint tag. The combined commands are:

```powershell
flutter test test/camera_page_test.dart
flutter test test/gallery_decoder_test.dart
flutter test test/share_inbox_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check IosShare
```

## Pitfalls

QR behavior depends on the platform adapter and OS. Preserve the raw value and surface the actual native result type. Ensure extension and Flutter paths use the same ingestion/idempotency contract. Native gallery use through mobile_scanner requires a physical iPhone.

## Before moving on

- [ ] All tasks passed in order and the checkpoint tags exist.
- [ ] Prior gates remain valid. Any native gate ran on its designated lane.
- [ ] The produced interfaces in this epic are available to the dependent task files.

## Precedence

`tasks.json` governs graph, status and verify commands. This epic governs implementation detail. Acceptance wording matches the task array.
