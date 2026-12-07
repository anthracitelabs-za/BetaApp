# Flutter QR Scanner — Blueprint

> **Current-checkout note:** This is a historical blueprint/reference snapshot. For BetaApp's active toolchain, verification and release policy, use the repository-root `AGENTS.md`, `README.md` and `docs/ci-cd.md`. The current app pins Flutter 3.50.2 / Dart 3.14.2 and uses consolidated `ci.yml` (no hosted virtual-device runs); older pins, workflow names and checkpoint commands below describe the historical bundle, not current CI. Preserve historical task/tag evidence; do not restore retired root workflows from this snapshot.

**Date** 2026-12-03 · **Runtime shape** Mobile app · **Status** Architecture approved · **Format** Codex-native Architect bundle
Versions last verified: 2026-12-06

This design covers a greenfield iOS and Android scanner. The 18-step graph lives in tasks.json. Use the narrative for system design and the matching epic for implementation details.

## 1. Project Overview & Non-Goals

Flutter QR Scanner is a production mobile utility for iOS and Android. It opens to the camera for an entitled user, decodes codes locally, and presents the complete encoded result before any outbound action. Everyday users scan links, tickets and signs. Frequent users keep searchable records and collect inventory or label scans in batches.

| Documented reference capability | Flutter QR Scanner at launch | Build step |
|---|---|---|
| Fast point-and-scan for QR and common linear / 2D barcodes | Continuous camera preview, automatic detection and explicit result actions | 3, 7 |
| Flashlight and pinch zoom | Torch state and pinch-to-zoom with an accessible zoom control | 3 |
| Photos, gallery and images shared from other apps | Local decoding of every distinct supported code in each image, with selectable results | 4–6 |
| Text, URL, coupon, ISBN and product | Typed result, copy/share, explicit browser lookup for ISBN and product/price comparison, coupon copy/search | 7–8 |
| Contact, calendar, email, SMS, phone, location and Wi-Fi | Native compose/add/map flows, user-approved Wi-Fi join or copy/Settings fallback | 7–8 |
| QR creator and contact sharing via QR | Typed forms, explicit clipboard input, adjustable color, readable PNG, saved non-secret codes | 9 |
| History, favorites, sharing and appearance customization | Search, favorite, delete, system/light/dark appearance and accessible accent selector | 9–10 |
| Continuous batch scan | Count/Ignore modes, recovery, review, intentional repeated count and undo | 11–12 |
| CSV import and CSV/TXT export | Import preview, editable field mapping and all-or-nothing commit. Share exports through the OS | 13 |

The parity contract is the public feature list in Gamma Play's store listing. This app uses its own name, copy, icons and visual system. The differentiators are an ad-free scanner, an inspectable destination, offline operation during verified access, a result list for shared images and durable batch actions. [Gamma Play listing](https://play.google.com/store/apps/details?hl=en&id=com.gamma.scan)

**Subscription.** Eligible customers explicitly select a seven-day full-access trial. The selected subscription renews at the store's localized price unless canceled. US base targets are **$1.99 weekly, $4.99 monthly and $29.99 annually**. All plans grant the same access. Existing records remain readable, exportable and deletable after expiry.

**Initial performance goals.** On a representative mid-tier device per platform, measure twenty cold launches after camera permission and a cached entitlement. Target a p95 camera preview within 2 seconds. Use synthetic labels to track time-to-first-result and detection yield by platform and code family. Aim for a decode within 500 ms for well-lit centered QR labels after the preview starts. With 10,000 seeded rows, target 200 ms p95 for the first search page. Measure on hardware before launch.

### Non-goals

| Deferred capability | Revisit when |
|---|---|
| First-party account sign-in | A separately approved feature needs a cross-device identity. |
| Cloud sync and backup | Cross-device usage supports an opt-in design and privacy review. |
| Live link reputation | An approved provider and privacy review cover outbound link checks. |
| First-party product catalog | Licensing and storage costs justify replacing browser search handoffs. |
| Enterprise inventory connectors | A managed-inventory pilot identifies a concrete integration contract. |

## 2. Tech Stack

The confirmed runtime is Flutter with Dart for the mobile-native shape. The standalone Material UI package supplies shared widgets, and Flutter Navigator and ChangeNotifier cover navigation and local state. Platform channels cover native edges. SQLite is embedded and stored on each user's device. RevenueCat administers verified access across separate platform storefronts.

| Layer | Pin or requirement | Use | Check date and status | Provenance |
|---|---|---|---|---|
| Flutter SDK | 3.50.2 | Bundled Dart and framework. Ref 7ba05ddf9b7af365a5d690bd7c42718d74a17a75. | 2026-12-06 · VERIFIED | [Primary source](https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json) |
| Dart runtime / Pub | 3.14.2 | SDK-bundled compiler, analyzer, formatter, pub solver, and Dart package loader. | 2026-12-06 · VERIFIED | [Primary source](https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json) |
| material_ui | 1.12.0 | Standalone Material widgets and icons. Dart ^3.13.0 and Flutter ≥3.47.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/material_ui/versions/1.12.0) |
| Mobile SDK target | Android SDK 36 / iOS SDK 26.5 | Deployment floor API 24 and iOS 15. SDK 26.5 comes from hosted Xcode 26.5. | 2026-12-03 · VERIFIED | [Primary source](https://docs.flutter.dev/reference/supported-platforms) |
| Android JVM requirement | JDK 17 or newer | JVM 17 source/target. Use installed JDK 21 locally or the runner's verified compatible JDK; accept current runner patch. | 2026-12-06 · VERIFIED | [Primary source](https://raw.githubusercontent.com/flutter/flutter/3.50.2/packages/flutter_tools/lib/src/android/gradle_utils.dart) |
| Android Gradle wrapper | 9.5.0 | Gradle from pinned scaffold. Android Gradle Plugin 9.3.1, template Kotlin plugin 2.4.20. | 2026-12-06 · VERIFIED | [Primary source](https://raw.githubusercontent.com/flutter/flutter/3.50.2/packages/flutter_tools/lib/src/android/gradle_utils.dart) |
| Android native tools | NDK 28.2.13676358 | Install through Android SDK Manager; exact Flutter scaffold default. | 2026-12-06 · VERIFIED | [Primary source](https://raw.githubusercontent.com/flutter/flutter/3.50.2/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt) |
| Hosted Xcode | 26.5 | macos-26 Apple Silicon runner with DEVELOPER_DIR selecting Xcode_26.5.app. Recheck image inventory before upgrading. | 2026-12-03 · VERIFIED | [Primary source](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) |
| actions/checkout | v7.0.1 | Pinned workflow ref 3d3c42e5aac5ba805825da76410c181273ba90b1. | 2026-12-03 · VERIFIED | [Primary source](https://github.com/actions/checkout/releases/tag/v7.0.1) |
| actions/upload-artifact | v7.0.2 | Pinned workflow ref cf430e030ddbb5b0abf93d22962f4752f3646cd9. Retain signed packages in the owner-approved private release mirror. | 2026-12-03 · VERIFIED | [Primary source](https://github.com/actions/upload-artifact/releases/tag/v7.0.2) |
| mobile_scanner | 7.5.0 | Android ML Kit bundled and iOS Vision. Dart ^3.7.0 / Flutter ≥3.29.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/mobile_scanner) |
| sqflite | 2.4.6 | SQLite plugin with a native database factory. Dart ^3.12.0 / Flutter ≥3.44.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/sqflite) |
| purchases_flutter | 12.1.0 | Anonymous RevenueCat entitlement adapter. Dart ≥3.11.0 and <4.0.0 / Flutter ≥3.41.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/purchases_flutter) |
| image_picker | 1.2.4 | Platform photo picker. Dart ^3.11.0 / Flutter ≥3.41.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/image_picker) |
| share_plus | 13.3.1 | Outbound share including XFile. Dart ≥3.10.0 and <4.0.0 / Flutter ≥3.38.1; runtime Gradle 9 build is a gate. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/share_plus) |
| url_launcher | 6.3.3 | Explicit outbound navigation only. Dart ^3.11.0 / Flutter ≥3.41.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/url_launcher) |
| file_selector | 1.1.0 | Inbound file picker. Dart ^3.9.0 / Flutter ≥3.35.0. Last published more than a year before check. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/file_selector) |
| path_provider | 2.1.6 | Private database/export staging locations. Dart ^3.10.0 / Flutter ≥3.38.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/path_provider) |
| path | 1.9.1 | Cross-platform path joins. Dart ^3.4.0. Last published more than a year before check. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/path) |
| barcode | 2.2.9 | QR encoding and module geometry. Dart ≥2.12.0 and <4.0.0. Last published more than a year before check. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/barcode) |
| csv | 8.0.2 | Use Csv codec, preserve source text. Dart ^3.10.1. | 2026-12-06 · VERIFIED | [Primary source](https://pub.dev/api/packages/csv/versions/8.0.2) |
| sqflite_common_ffi | 2.4.7 | Host test SQLite through bundled native assets. Dart ^3.12.0. Requires sqlite3 ≥3.1.2 and <5.0.0. | 2026-12-03 · VERIFIED | [Primary source](https://pub.dev/api/packages/sqflite_common_ffi) |
| flutter / flutter_test / integration_test | SDK-bundled | Navigator, ChangeNotifier, widget and device harnesses use the pinned Flutter SDK. | 2026-12-03 · VERIFIED | [Primary source](https://docs.flutter.dev/testing/integration-tests) |

**Compatibility check.** Checked against the mobile-native runtime and Architect stack compatibility guide. The Flutter selection meets the researched Dart and Flutter bounds. Keep Swift Package Manager enabled for purchases_flutter 12, which dropped CocoaPods support. Retain the scaffold's Android `android.builtInKotlin=false` and `android.newDsl=false` settings in this release. The verification status covers published artifacts and declared constraints. Native build compatibility still has explicit gates. [Flutter Android constraints](https://docs.flutter.dev/release/breaking-changes/android-build-tool-minimum-versions) · [Flutter SPM setup](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers) · [RevenueCat Flutter releases](https://pub.dev/packages/purchases_flutter/changelog)

The Android compile and target settings are API 36 at launch. App Store uploads require Xcode 26 or later with the matching platform SDK minimum as of the check date. The app minimum is iOS 15. The release owner rechecks both store policies before upload. [Play target API policy](https://developer.android.com/google/play/requirements/target-sdk) · [Apple submission requirements](https://developer.apple.com/support/upcoming-requirements/)

## 3. Directory Structure

The BetaApp checkout is the greenfield target root from which Flutter and Git run. Its tracked `blueprints/flutter-qr-scanner/` directory holds the published reference bundle. Bootstrap creates an ignored `.architect/flutter-qr-scanner/` copy for local task progress.

```text
AGENTS.md                         workspace project instructions
analysis_options.yaml             workspace analyzer rules
dart_test.yaml                    workspace unit/widget test discovery
tool/                             workspace bootstrap, SDK installer, emulator and verification
  release.ps1                     step 17 signing and credential-free self-test
pubspec.yaml                      Flutter scaffold plus exact bootstrap manifest edits
pubspec.lock                      bootstrap resolution, committed in target project
lib/
  main.dart                       routes, dependencies and fixture host
  data/scanner_database.dart      database open and migrations
  scanner/                        capture, images, typed payloads and result view
  platform/                       actions and shared-image intake
  create/                         forms, QR rendering and export
  library/                        history, favorites and generated codes
  theme/                          accessible themes and settings
  batch/                          durable sessions, capture and review
  exchange/                       import mapping and export
  billing/                        anonymous store adapter, lease and purchase UI
android/                          Flutter application and MainActivity bridge
ios/
  Runner/                         Flutter container, permissions and native bridge
  ScanShare/                      native Vision Share extension
test/                             host widget, unit and SQLite FFI tests
integration_test/                emulated-device application flow
.github/workflows/                bootstrap iOS verification, then step 17 verify and release
docs/store/                       policy drafts, listing, and review notes
blueprints/flutter-qr-scanner/    tracked reference bundle
.architect/flutter-qr-scanner/    ignored local progress copy
```

Internal Dart imports use `package:qrscanner/...` for code under `lib/`. Platform targets use SDK module imports. Tests, simulators and native code compile from the target root. The bundle stays outside their discovery paths.

## 4. Data Model

Every row belongs to the current installation. SQLite lives at `scanner.sqlite` under the private app-support directory. Use parameter binding, an injected clock and UTC instants stored as Unix milliseconds. Saved records remain independent of the store account and entitlement state.

| Entity | Semantics | Lifecycle |
|---|---|---|
| `history` | Local integer ID. Original raw text, classified kind, format, user label, source, timestamp and favorite flag. Optional unique `origin_key` for a queued share | Camera history is opt-in. User can favorite, export or delete records. Wi-Fi credentials stay out of durable storage |
| `created_codes` | Saved non-secret QR payload, kind, label, ARGB colors and timestamp | Render PNG on demand. User owns deletion |
| `batch_sessions` | Named session with Count/Ignore mode and start/end time | Open session is resumable. Close retains data. Delete cascades its events |
| `batch_events` | Stable event key with one accepted capture, format, value and timestamp | Write and undo in transactions. Count groups identical format/value. Undo removes the highest event ID in that session |
| `settings` | `theme_mode` system/light/dark, `accent` teal/blue, `history_enabled` true/false | Defaults are system, teal and false |
| `share_receipts` | Idempotency receipts for explicitly saved native envelopes | Record receipt and history rows in one transaction before acknowledging the native queue |
| OS entitlement cache | Store, verified paid-through time, validation time and highest observed clock | Keychain on iOS and Keystore-backed AES-GCM storage on Android. iOS atomic App Group snapshot contains bounded access timing only |

The schema is version 1. The SQL and implementation in Step 2 are the baseline. Enable foreign keys on every connection. Treat raw scan values as text. Search pages contain up to 50 records ordered by `scanned_at_ms DESC, id DESC`. Bind and escape LIKE parameters across raw text, label, kind and format. Page using the previous sort key. Favorites filter by the indexed flag. Count, Ignore and undo use the batch event index by session, format, raw and ID.

Enclose import, receipt consumption, duplicate adjudication and undo in transactions. Dedupe keys represent an intended operation. Opening a newer schema produces a recoverable read-only support state until app update. Each schema change commits the SQL and migration tests together. Temporary images and exports live outside durable tables.

Shipped installs start empty. Tests construct synthetic QR payloads with `example.invalid`, mock credentials and SQLite rows.

## 5. API Design

The app uses no proprietary HTTP endpoint. Native boundaries use Flutter MethodChannel with a bounded `Map<String, Object?>` envelope and explicit results. The app validates tag, size and type before side effects. Bootstrap has fake entitlement and scanner ports for debug tests.

| Channel | Methods and reply shape | Exposure |
|---|---|---|
| `dev.scanner.qrscanner/share` | `takeSharedImages` → list of `{eventKey, path}` on Android. `takeSharedResults` → list of `{eventKey, captures}` on iOS. `acknowledgeShare({eventKey})` → boolean | Local process handoff |
| `dev.scanner.qrscanner/actions` | `performAction({kind, args})` → `{status}`. Status is `completed`, `denied`, `unsupported` or `failed` | Invoked after a confirming action. Validate independently in native code |
| `dev.scanner.qrscanner/lease` | `readLease`, `writeLease({schemaVersion, store, paidThroughMs, verifiedAtMs, lastObservedMs})`, `clearLease` | Secure app-only storage. Atomic iOS App Group snapshot follows a validated write |

A capture DTO has `{raw, format, left, top, right, bottom}`. Coordinates use normalized top-left orientation after EXIF correction. Native extension saves use `{schemaVersion: 1, eventKey, createdAtMs, captures}`. Mint a stable key before atomic queue write. Re-reading a completed ID returns the durable receipt. Use App Group file protection and remove stale staging after 24 hours. The extension and main app both keep password-bearing Wi-Fi payloads in volatile view state.

The OS API handles local camera, picker and shared-image operations. The app initiates service traffic only for Apple, Google and RevenueCat billing verification. Product and ISBN lookup open an external browser on user request and pass the encoded value as query text. The result page exposes the original encoded HTTP(S) URL before navigation. Wi-Fi joins, dialer, SMS, calendar and contact actions use the platform consent flow. [Android Wi-Fi infrastructure](https://developer.android.com/develop/connectivity/wifi/wifi-infrastructure) · [Apple Wi-Fi configuration](https://developer.apple.com/documentation/networkextension/wi-fi_configuration)

## 6. Frontend Architecture

| Route or sheet | Purpose | Entry and access |
|---|---|---|
| Scanner | Start camera, torch, zoom, alternate image input | Root during active access. Permission prompt follows first camera entry |
| Results | One or several scan results with a full value and actions | Camera, photo picker or share inbox |
| Create | QR form, preview, saved non-secret codes, PNG share | Active access |
| Library | Search history, Favorites, created codes, record detail | Always reachable, including after expiry |
| Batch | Named session, capture, stop/review, count, undo | Review/export always. Capture, rename/resume and undo require active access |
| Exchange | CSV source selection, mapping, preview and export | Import requires active access. Export remains reachable |
| Settings | Appearance, capture/delete controls, help, policies and Manage | Always reachable |
| Plans | Eligible trial, selected cadence, renewal, consent and restore | Through the entitlement gate or Settings |

The root Flutter app owns Navigator and the selected tab. Dependencies enter screens as interfaces with per-feature ChangeNotifier as needed. Repositories operate independently of widgets. Start the camera as soon as verified access and permission are known. Stop it for backgrounding, result previews and disabled access. Present a useful denied or expired state with import or existing records where allowed.

The share extension is a native iOS interface. It can copy the encoded value or save sanitized results for later in the app without attempting to launch the container. Photos, Files and scripted fixture cases belong in device coverage. Android handles initial and updated share intents explicitly. App startup processes both handoffs idempotently. [Apple extensions](https://developer.apple.com/documentation/technologyoverviews/app-extensions)

## 7. Design System

The visual identity pairs system typography with a clear result sheet and one large camera region. Light uses neutral surfaces and deep teal. Dark uses navy and high-contrast teal. The optional blue accent preserves readable contrast.

| Role | Light | Dark |
|---|---|---|
| Background | `#F7F8FA` | `#101622` |
| Surface | `#FFFFFF` | `#182231` |
| Body | `#182231` | `#F7F8FA` |
| Secondary text | `#42546B` | `#B7C5D5` |
| Primary | `#145E50` | `#60DEC3` |
| On primary | `#FFFFFF` | `#101622` |
| Blue accent | `#224F8B` | `#ABCCFF` |
| Attention | `#825100` | `#FFD481` |
| Destructive | `#A12235` | `#FFBAC2` |
| Focus or outline | `#386386` | `#A8D4FF` |

Use system type, base sizes 14/20 helper, 16/24 body and 22/28 heading, with OS scaling. Spacing increments are 4, 8, 12, 16, 24, 32 logical pixels. Radius 12 for controls and 20 for cards. Limit text panels to 640 logical pixels at tablet widths. Let zoom and result controls scroll at enlarged sizes.

Use a decelerating transition up to 180 ms. Reduce Motion makes transitions instant and suppresses positional effects. Camera feedback uses a labeled state and optional single haptic. QR output requires a four-module quiet zone, solid fills and 7:1 foreground/background contrast. The theme applies to the interface. QR artwork uses its separate encoding colors.

Centralize Flutter tokens in `lib/theme/scanner_theme.dart`. Use an icon and text for each status. Preserve the first camera frame and keep camera status visible during a transition.

## 8. Authentication & Authorization

Store-owned access is checked through anonymous RevenueCat identity. The app has no sign-in flow. Device-only records remain independent of a purchase or restore. Restore works through the original storefront account, including on another device in the same storefront. iOS and Android subscriptions restore separately.

| Situation | New scans / creates / imports / batch changes | Existing records |
|---|---|---|
| Verified trial or paid-through time in future | Allow | Read, export and delete |
| Offline with intact trusted lease and plausible clock before expiry | Allow local operation | Read, export and delete |
| No verified purchase, pending checkout or expired lease | Show Plans, Restore or reconnect guidance | Read, export and delete |
| Verified revocation or clock rollback beyond tolerance | Disable gated writes. Restore available | Read, export and delete |

First verification, restore and recording a renewal need connectivity. Build the app-owned lease from a RevenueCat Trusted Entitlements response whose integrity and expiry pass. Publish the iOS extension snapshot atomically after validation. Persist a high-water UTC instant and deny new gated operations on a rollback exceeding five minutes. Within tolerance use the larger of current and stored plausible time. While running, elapsed monotonic time guards against backsteps. A verified revocation clears both leases. A transport failure keeps the previously verified time bound.

The entitlement is `full_access`. The iOS subscription group grants it from `qrscanner_full_weekly`, `qrscanner_full_monthly` or `qrscanner_full_yearly`. Google Play product `qrscanner_full` uses base plans `weekly`, `monthly`, `yearly`, each carrying the platform's new-customer seven-day offer where eligible. Read actual localized offers. Treat unknown or absent eligibility as no trial offer on the custom paywall. Keep selected cadence, renewal and cancellation terms visible before the OS purchase dialog. [RevenueCat Trusted Entitlements](https://www.revenuecat.com/docs/customers/trusted-entitlements) · [Apple introductory offers](https://developer.apple.com/help/app-store-connect/manage-subscriptions/set-up-introductory-offers-for-auto-renewable-subscriptions/) · [Google Play subscription offers](https://support.google.com/googleplay/android-developer/answer/140504?hl=en)

## 9. BUILD ORDER

Run each task from the target root with the relevant platform prerequisites. Complete Do, verify every criterion, run each Verify command, and create the named checkpoint. Stage only listed task paths. When reworking a dependency, preserve the working tree and choose an isolated branch or worktree from the last verified tag. Cursor order is the array order in tasks.json. Verify commands are exact. A passing command exits 0.

| Step | Task | Title | Checkpoint |
|---|---|---|---|
| 1 | `E1-T1` | Start the app and launch its Android artifact | `step-01-app-shell` |
| 2 | `E1-T2` | Build the transactional SQLite storage | `step-02-sqlite-storage` |
| 3 | `E2-T1` | Add the live camera and capture controls | `step-03-live-camera` |
| 4 | `E2-T2` | Decode every supported code in a selected image | `step-04-gallery-decode` |
| 5 | `E2-T3` | Accept shared Android images on launch and resume | `step-05-android-sharing` |
| 6 | `E2-T4` | Ship the iOS share sheet scanner | `step-06-ios-sharing` |
| 7 | `E3-T1` | Classify payloads and show a safe result preview | `step-07-payload-preview` |
| 8 | `E3-T2` | Implement confirmed platform code actions | `step-08-code-actions` |
| 9 | `E3-T3` | Create and share typed QR codes | `step-09-qr-maker` |
| 10 | `E3-T4` | Add searchable history, favorites and themes | `step-10-history-themes` |
| 11 | `E4-T1` | Record continuous and deduplicated batch captures | `step-11-batch-capture` |
| 12 | `E4-T2` | Review, recover and undo batch sessions | `step-12-batch-review` |
| 13 | `E4-T3` | Import CSV and export CSV or TXT | `step-13-scan-exchange` |
| 14 | `E5-T1` | Verify and cache subscription entitlements | `step-14-entitlement` |
| 15 | `E5-T2` | Present eligible trials and restore subscriptions | `step-15-paywall` |
| 16 | `E5-T3` | Exercise accessible end-to-end scanner flows | `step-16-flow-verification` |
| 17 | `E5-T4` | Configure hosted build and signing workflows | `step-17-hosted-builds` |
| 18 | `E5-T5` | Prepare review metadata and launch checklist | `step-18-store-readiness` |

#### Step 1 — Start the app and launch its Android artifact

**Task** `E1-T1` · **Depends on** Start here · **Priority** `p0`

**Do**

Replace the template counter with the exact app shell and test printed in this epic. Use the emitted Android boot helper to install the actual debug APK, start MainActivity, and wait for the Scanner label on the designated emulator. Preserve the labeled camera entry when later gates add new features.

**Files**

- `lib/main.dart`
- `test/app_shell_test.dart`

**Done when**

1. WHEN the debug APK launches on the designated emulator THE SYSTEM SHALL render the Scanner route and expose its Scanner label
2. WHEN the shell is rebuilt at a narrow width and enlarged text scale before a scanner adapter exists THE SYSTEM SHALL retain the Scanner label with no Flutter layout exception

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/app_shell_test.dart
flutter build apk --debug --dart-define=QRSCANNER_TEST_MODE=true
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidBoot
```

**Checkpoint**

```powershell
git add -- 'lib/main.dart' 'test/app_shell_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T1 Start the app and launch its Android artifact' -- 'lib/main.dart' 'test/app_shell_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-01-app-shell
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

**Literal implementation**

**`lib/main.dart`**

```dart
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const fixtureMode = kDebugMode && bool.fromEnvironment('QRSCANNER_TEST_MODE');
  runApp(const ScannerApp(fixtureMode: fixtureMode));
}

class ScannerApp extends StatelessWidget {
  const ScannerApp({super.key, this.fixtureMode = false});

  final bool fixtureMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Flutter QR Scanner',
      home: Scaffold(
        appBar: AppBar(title: const Text('Scanner')),
        body: const SafeArea(child: Center(child: Text('Camera preview'))),
      ),
    );
  }
}
```

**`test/app_shell_test.dart`**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/main.dart';

void main() {
  testWidgets('builds the Scanner route at normal size', (tester) async {
    await tester.pumpWidget(const ScannerApp(fixtureMode: true));
    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps Scanner visible at narrow and enlarged size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const ScannerApp(fixtureMode: true));

    expect(find.text('Scanner'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
```


---

#### Step 2 — Build the transactional SQLite storage

**Task** `E1-T2` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Implement the exact open/migrate code and schema printed in this epic. Run the same code through SQLite FFI on a real temporary file and through sqflite on the mobile app. Preserve raw text and leading zeros, guard enumerated values, enforce foreign keys on every connection, and keep schema writes transactional.

**Files**

- `lib/data/scanner_database.dart`
- `test/scanner_database_test.dart`

**Done when**

1. WHEN a fresh file is opened, written, closed and reopened THE SYSTEM SHALL retain the exact scan raw value and its favorite flag with the declared schema version
2. WHEN a batch with events is deleted or an event tries to reference a missing batch THE SYSTEM SHALL cascade the valid delete and reject the orphan insert with a foreign-key constraint error

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/scanner_database_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/data/scanner_database.dart' 'test/scanner_database_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T2 Build the transactional SQLite storage' -- 'lib/data/scanner_database.dart' 'test/scanner_database_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-02-sqlite-storage
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

**Literal implementation**

**`lib/data/scanner_database.dart`**

```dart
import 'package:sqflite/sqflite.dart';

const scannerSchemaVersion = 1;
const scannerSchema = <String>[
  '''CREATE TABLE history (
  id INTEGER PRIMARY KEY,
  origin_key TEXT UNIQUE,
  format TEXT NOT NULL,
  kind TEXT NOT NULL,
  raw TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL CHECK (source IN ('camera','gallery','share','csv')),
  scanned_at_ms INTEGER NOT NULL CHECK (scanned_at_ms >= 0),
  favorite INTEGER NOT NULL DEFAULT 0 CHECK (favorite IN (0,1))
)''',
  '''CREATE TABLE created_codes (
  id INTEGER PRIMARY KEY,
  kind TEXT NOT NULL,
  raw TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  foreground_argb INTEGER NOT NULL,
  background_argb INTEGER NOT NULL,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= 0)
)''',
  '''CREATE TABLE batch_sessions (
  id INTEGER PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(trim(title)) > 0),
  duplicate_mode TEXT NOT NULL CHECK (duplicate_mode IN ('count','ignore')),
  started_at_ms INTEGER NOT NULL CHECK (started_at_ms >= 0),
  closed_at_ms INTEGER CHECK (closed_at_ms >= started_at_ms)
)''',
  '''CREATE TABLE batch_events (
  id INTEGER PRIMARY KEY,
  event_key TEXT NOT NULL UNIQUE,
  session_id INTEGER NOT NULL REFERENCES batch_sessions(id) ON DELETE CASCADE,
  format TEXT NOT NULL,
  raw TEXT NOT NULL,
  scanned_at_ms INTEGER NOT NULL CHECK (scanned_at_ms >= 0)
)''',
  '''CREATE INDEX history_recent ON history(scanned_at_ms DESC,id DESC)''',
  '''CREATE INDEX history_favorite_recent ON history(favorite,scanned_at_ms DESC,id DESC)''',
  '''CREATE INDEX batch_events_lookup ON batch_events(session_id,format,raw,id)''',
  '''CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)''',
  '''CREATE TABLE share_receipts (
  envelope_key TEXT PRIMARY KEY,
  recorded_at_ms INTEGER NOT NULL CHECK (recorded_at_ms >= 0)
)''',
];

Future<Database> openScannerDatabase(DatabaseFactory factory, String path) {
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: scannerSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        for (final statement in scannerSchema) {
          await db.execute(statement);
        }
      },
      onDowngrade: (db, oldVersion, newVersion) async {
        throw StateError('Cannot downgrade the scanner database.');
      },
    ),
  );
}
```

**`test/scanner_database_test.dart`**

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late String databasePath;
  Database? openedDatabase;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-db-');
    databasePath = path.join(directory.path, 'scanner.sqlite');
  });

  tearDown(() async {
    await openedDatabase?.close();
    openedDatabase = null;
    await directory.delete(recursive: true);
  });

  test('reopens exact raw values and favorite flags under schema v1', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    await db.insert('history', {
      'format': 'ean_8',
      'kind': 'product',
      'raw': '00012345',
      'source': 'camera',
      'scanned_at_ms': 1000,
      'favorite': 1,
    });
    await db.close();
    openedDatabase = null;

    final reopened = await openScannerDatabase(
      databaseFactoryFfi,
      databasePath,
    );
    openedDatabase = reopened;
    expect(await reopened.getVersion(), scannerSchemaVersion);
    final row = (await reopened.query('history')).single;
    expect(row['raw'], '00012345');
    expect(row['favorite'], 1);
  });

  test('cascades valid batch deletes and rejects orphan events', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    final session = await db.insert('batch_sessions', {
      'title': 'Fixture count',
      'duplicate_mode': 'count',
      'started_at_ms': 1000,
    });
    final event = <String, Object>{
      'session_id': session,
      'event_key': 'fixture-event-1',
      'format': 'qr',
      'raw': 'test',
      'scanned_at_ms': 1000,
    };
    await db.insert('batch_events', event);
    await db.delete('batch_sessions', where: 'id = ?', whereArgs: [session]);
    expect(await db.query('batch_events'), isEmpty);
    await expectLater(
      db.insert('batch_events', {...event, 'event_key': 'fixture-orphan'}),
      throwsA(
        isA<DatabaseException>().having(
          (error) => error.toString().toLowerCase(),
          'constraint message',
          contains('foreign key'),
        ),
      ),
    );
    expect(await db.query('batch_events'), isEmpty);
  });
}
```


---

#### Step 3 — Add the live camera and capture controls

**Task** `E2-T1` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Use mobile_scanner with bundled ML Kit, bounded deduplication, explicit torch/zoom controls, and Flutter lifecycle pause/resume. Keep the route accessible if the permission is denied and use a fake capture port for widget tests. Add the localized camera usage string for iOS and confirm the Android plugin supplies CAMERA permission in the merged manifest.

**Files**

- `lib/scanner/capture_port.dart`
- `lib/scanner/camera_page.dart`
- `lib/main.dart`
- `ios/Runner/Info.plist`
- `test/camera_page_test.dart`

**Done when**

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

#### Step 4 — Decode every supported code in a selected image

**Task** `E2-T2` · **Depends on** `E2-T1` · **Priority** `p0`

**Do**

Use the platform photo picker and analyzeImage. Validate signature, image length, and dimensions before decoding. `GalleryDecoder` returns every distinct (format, raw, bounds) result in reading order from the same image. The UI presents selectable results and releases app-owned temporary copies. Fake the platform reply on iOS Simulator, where the plugin does not support `analyzeImage`.

**Files**

- `lib/scanner/gallery_decoder.dart`
- `lib/scanner/camera_page.dart`
- `ios/Runner/Info.plist`
- `test/gallery_decoder_test.dart`

**Done when**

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

#### Step 5 — Accept shared Android images on launch and resume

**Task** `E2-T3` · **Depends on** `E2-T2` · **Priority** `p0`

**Do**

Accept ACTION_SEND or ACTION_SEND_MULTIPLE for supported images. Open granted content URIs via ContentResolver and stage bounded app-private copies before handing off. Cover initial intents and onNewIntent. Queue explicit event IDs and acknowledge processing exactly once. Keep the activity configuration and existing Flutter behavior, and clear rejected and processed staging files.

**Files**

- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `android/app/src/main/AndroidManifest.xml`
- `lib/platform/share_inbox.dart`
- `lib/main.dart`
- `test/share_inbox_test.dart`

**Done when**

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

#### Step 6 — Ship the iOS share sheet scanner

**Task** `E2-T4` · **Depends on** `E2-T2`, `E2-T3` · **Priority** `p0`

**Do**

Embed ScanShare as a native Share extension. Use NSItemProvider and Vision to list supported detections inside the sheet, prune bounded input copies, and offer explicit copy or Save to app. Define `SharedCode` and `decodeSharedImage(_:)` outside the UIKit conditional so the emitted Swift harness compiles the same decoder for macOS. Save sanitized results to the App Group as atomic envelopes with a stable ID. Add the parent app drain/ack adapter. Read the mirrored entitlement snapshot for access. Extension use before Step 14 is exercised by the direct native decoder harness and companion-app fakes.

On Windows, use the bootstrapped hosted iOS workflow in §10 with lane `ios-share`. The local Verify command confirms the successful run against this exact candidate before the checkpoint.

**Files**

- `ios/ScanShare/ShareViewController.swift`
- `ios/ScanShare/Info.plist`
- `ios/Runner.xcodeproj/project.pbxproj`
- `ios/Runner/AppDelegate.swift`
- `lib/platform/share_inbox.dart`

**Done when**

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


---

#### Step 7 — Classify payloads and show a safe result preview

**Task** `E3-T1` · **Depends on** `E2-T2`, `E2-T4` · **Priority** `p0`

**Do**

Normalize platform symbology aliases and parse raw payloads into explicit types without truncating raw values. Present a dedicated result view for a live selection or each gallery/share result. Put the actual encoded host and copyable URL above a user-initiated Open action. Flag deterministic locally observable cues. Treat unknown schemes as text. Use injectable results for route and widget tests.

**Files**

- `lib/scanner/payload.dart`
- `lib/scanner/result_page.dart`
- `lib/scanner/camera_page.dart`
- `lib/main.dart`
- `test/payload_test.dart`

**Done when**

1. WHEN a web QR contains an encoded HTTPS URL or hosts that appear visually similar THE SYSTEM SHALL present its parsed host above the copyable original URL, show any matched local cue and await an explicit action without contacting the host
2. WHEN an input has an unknown or unsafe scheme, a malformed structured value or an ISBN with a bad checksum THE SYSTEM SHALL display the exact raw text and omit the corresponding typed external action

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/payload_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/scanner/payload.dart' 'lib/scanner/result_page.dart' 'lib/scanner/camera_page.dart' 'lib/main.dart' 'test/payload_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E3-T1 Classify payloads and show a safe result preview' -- 'lib/scanner/payload.dart' 'lib/scanner/result_page.dart' 'lib/scanner/camera_page.dart' 'lib/main.dart' 'test/payload_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-07-payload-preview
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 8 — Implement confirmed platform code actions

**Task** `E3-T2` · **Depends on** `E3-T1`, `E2-T4` · **Priority** `p0`

**Do**

Use OS URL handling and typed platform contracts for browser, maps, dialer, SMS, email, contact creation, calendar event and Wi-Fi. For product, coupon and ISBN lookup create an explicit browser search action with a correctly encoded query. Use Android ACTION_WIFI_ADD_NETWORKS on API 30 and above, an older device fallback, and iOS NEHotspotConfiguration with user approval. Route denied, unavailable and unsupported cases to an explicit safe copy or Settings fallback, and never persist Wi-Fi secrets.

**Files**

- `lib/platform/code_actions.dart`
- `lib/scanner/result_page.dart`
- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`
- `test/code_actions_test.dart`

**Done when**

1. WHEN a result's action is selected and the native bridge is available THE SYSTEM SHALL send only the typed fields required by that action to the matching platform handler after the user selection
2. WHEN a fake native bridge reports denial, an unavailable handler or an older Android Wi-Fi path THE SYSTEM SHALL preserve the result and show the safe actionable fallback without logging or saving Wi-Fi credentials

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/code_actions_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/platform/code_actions.dart' 'lib/scanner/result_page.dart' 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'ios/Runner/AppDelegate.swift' 'test/code_actions_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E3-T2 Implement confirmed platform code actions' -- 'lib/platform/code_actions.dart' 'lib/scanner/result_page.dart' 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'ios/Runner/AppDelegate.swift' 'test/code_actions_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-08-code-actions
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 9 — Create and share typed QR codes

**Task** `E3-T3` · **Depends on** `E3-T1`, `E1-T2` · **Priority** `p0`

**Do**

Build form-driven text, URL, Wi-Fi, contact, calendar, location, email, SMS and phone creation and a user-tapped Paste input. Generate QR with barcode at ECC M, a four-module quiet zone, solid light background, and non-decorative modules. Export a real 1024 by 1024 PNG through the share sheet. Apply the QR/contrast color rules and use the local generated-code repository contract for explicitly saved non-secret records.

**Files**

- `lib/create/qr_maker.dart`
- `lib/create/qr_page.dart`
- `lib/main.dart`
- `test/qr_maker_test.dart`

**Done when**

1. WHEN valid text, contact or Wi-Fi form data is submitted THE SYSTEM SHALL encode the documented payload, render the module grid and create a PNG with a four-module quiet zone
2. WHEN a user does not press Paste or submits invalid data or insufficient contrast THE SYSTEM SHALL avoid clipboard reads before Paste and show a field-level error without saving or sharing an output

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/qr_maker_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/create/qr_maker.dart' 'lib/create/qr_page.dart' 'lib/main.dart' 'test/qr_maker_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E3-T3 Create and share typed QR codes' -- 'lib/create/qr_maker.dart' 'lib/create/qr_page.dart' 'lib/main.dart' 'test/qr_maker_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-09-qr-maker
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 10 — Add searchable history, favorites and themes

**Task** `E3-T4` · **Depends on** `E1-T2`, `E3-T1`, `E3-T3` · **Priority** `p0`

**Do**

Connect camera and share selections to the local repository, confirm History capture permissions in Settings, and persist themes, favorites, generated QR records and settings. Search parsed display text, raw known non-secret text, or code type with bound parameters. Show existing results after access expiry. Support single delete and confirmed Clear history with no export or network side effect.

**Files**

- `lib/library/library_page.dart`
- `lib/library/library_repository.dart`
- `lib/theme/scanner_theme.dart`
- `lib/main.dart`
- `test/library_test.dart`

**Done when**

1. WHEN history is on and a durable scan is favorited then reopened THE SYSTEM SHALL show the matching row in search and Favorites with its exact raw value while retaining the selected theme
2. WHEN history is off or a Wi-Fi credential is decoded THE SYSTEM SHALL keep the result visible in the current view and persist no raw history record

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/library_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/library/library_page.dart' 'lib/library/library_repository.dart' 'lib/theme/scanner_theme.dart' 'lib/main.dart' 'test/library_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E3-T4 Add searchable history, favorites and themes' -- 'lib/library/library_page.dart' 'lib/library/library_repository.dart' 'lib/theme/scanner_theme.dart' 'lib/main.dart' 'test/library_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-10-history-themes
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 11 — Record continuous and deduplicated batch captures

**Task** `E4-T1` · **Depends on** `E1-T2`, `E2-T1`, `E3-T1` · **Priority** `p0`

**Do**

Use a named durable batch session with explicit Count or Ignore mode. Accept a stable detection once. For an observed replacement code, arm a new scan. For consecutive identical labels expose Count again with haptic feedback and an accessible action. The detection stream is not a signal that a barcode left the frame. Use one unique event ID for queued retries. Serialize writes and exclude secret-bearing rows.

**Files**

- `lib/batch/batch_repository.dart`
- `lib/batch/batch_controller.dart`
- `lib/scanner/camera_page.dart`
- `test/batch_capture_test.dart`

**Done when**

1. WHEN the same code stays in frame and Count again is then explicitly selected in Count mode THE SYSTEM SHALL persist one first capture and exactly one additional event after re-arming
2. WHEN Ignore mode sees a genuine repeat or an earlier write is retried with the same event ID THE SYSTEM SHALL keep one stored event and leave totals stable across reopen

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/batch_capture_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/batch/batch_repository.dart' 'lib/batch/batch_controller.dart' 'lib/scanner/camera_page.dart' 'test/batch_capture_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T1 Record continuous and deduplicated batch captures' -- 'lib/batch/batch_repository.dart' 'lib/batch/batch_controller.dart' 'lib/scanner/camera_page.dart' 'test/batch_capture_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-11-batch-capture
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 12 — Review, recover and undo batch sessions

**Task** `E4-T2` · **Depends on** `E4-T1`, `E3-T4` · **Priority** `p0`

**Do**

Show running item and unique-code totals, the last capture and a review list. Implement undo in one transaction against the exact latest accepted event. Reopen an unfinished session after process death and allow rename, stop and explicit resume where entitlement allows. Preserve previous records for inspection and export when access lapses.

**Files**

- `lib/batch/batch_page.dart`
- `lib/main.dart`
- `test/batch_review_test.dart`

**Done when**

1. WHEN a user reopens a partially complete session after restart and undoes its last capture THE SYSTEM SHALL restore its totals and mode before undo, remove its exact last accepted event and recompute totals
2. WHEN undo is tapped on an empty or read-only expired session THE SYSTEM SHALL leave every row unchanged and communicate that undo is unavailable

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/batch_review_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/batch/batch_page.dart' 'lib/main.dart' 'test/batch_review_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T2 Review, recover and undo batch sessions' -- 'lib/batch/batch_page.dart' 'lib/main.dart' 'test/batch_review_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-12-batch-review
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 13 — Import CSV and export CSV or TXT

**Task** `E4-T3` · **Depends on** `E4-T2`, `E3-T4` · **Priority** `p0`

**Do**

Use csv 8 with a string-preserving decoder. Accept UTF-8 with optional BOM, comma/semicolon/tab, quoted multiline data and import preview with header alias or manual mapping. Validate the full file before any transaction. Export valid rows from history or a batch via a temporary app-private file and native share. Protective CSV serialization escapes formula-like text without changing the stored raw value. TXT uses reversible control escaping.

**Files**

- `lib/exchange/scan_exchange.dart`
- `lib/exchange/exchange_page.dart`
- `lib/library/library_page.dart`
- `lib/batch/batch_page.dart`
- `test/scan_exchange_test.dart`

**Done when**

1. WHEN a CSV containing a BOM, quoted commas, embedded newlines and leading zeros is mapped and confirmed THE SYSTEM SHALL import all mapped valid values exactly in one transaction and export selected records as CSV or TXT
2. WHEN an import row is malformed or an exported text value could be interpreted as a spreadsheet formula THE SYSTEM SHALL identify the bad row and commit no import on error, and neutralize the formula on export while preserving the source value

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/scan_exchange_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/exchange/scan_exchange.dart' 'lib/exchange/exchange_page.dart' 'lib/library/library_page.dart' 'lib/batch/batch_page.dart' 'test/scan_exchange_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E4-T3 Import CSV and export CSV or TXT' -- 'lib/exchange/scan_exchange.dart' 'lib/exchange/exchange_page.dart' 'lib/library/library_page.dart' 'lib/batch/batch_page.dart' 'test/scan_exchange_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-13-scan-exchange
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 14 — Verify and cache subscription entitlements

**Task** `E5-T1` · **Depends on** `E2-T4`, `E3-T2` · **Priority** `p0`

**Do**

Wrap purchases_flutter in an anonymous store adapter, configure Trusted Entitlements, and map both storefronts to full_access. Save only trust assertion, source and verified paid-through UTC expiry to OS-protected persistence. Publish the minimum verified expiry snapshot atomically to the iOS App Group. Use injectable clocks, verify before updating the local snapshot, clear it on explicit revocation, and refresh on foreground/reconnect. Test without a vendor key using a fake adapter.

**Files**

- `lib/billing/entitlement.dart`
- `lib/billing/store_adapter.dart`
- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`
- `test/entitlement_test.dart`

**Done when**

1. WHEN a valid trusted store response records a future expiry and the app is opened offline before that expiry THE SYSTEM SHALL enable cached full access, including a valid extension snapshot, through the recorded expiry
2. WHEN the recorded expiry passes, the clock is materially rolled back or a new trusted response reports revocation THE SYSTEM SHALL block new gated operations immediately and preserve existing readable records

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/entitlement_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/billing/entitlement.dart' 'lib/billing/store_adapter.dart' 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'ios/Runner/AppDelegate.swift' 'test/entitlement_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E5-T1 Verify and cache subscription entitlements' -- 'lib/billing/entitlement.dart' 'lib/billing/store_adapter.dart' 'android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt' 'ios/Runner/AppDelegate.swift' 'test/entitlement_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-14-entitlement
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 15 — Present eligible trials and restore subscriptions

**Task** `E5-T2` · **Depends on** `E5-T1`, `E4-T3` · **Priority** `p0`

**Do**

Build one paywall with weekly, monthly and yearly plans. Display store-supplied billing price and eligible seven-day trial, renewal and cancellation terms before confirmation. Provide Restore and Manage, and keep local records and deletion accessible. Initial no-network or a canceled checkout returns a retryable state. Apply the same gate to direct share intents and the main app without consuming queued work on denial.

**Files**

- `lib/billing/paywall_page.dart`
- `lib/main.dart`
- `lib/platform/share_inbox.dart`
- `test/paywall_test.dart`

**Done when**

1. WHEN an eligible user chooses a plan whose store offer advertises a seven-day trial THE SYSTEM SHALL display full-access trial terms and the localized auto-renewal amount before invoking exactly one purchase call
2. WHEN a store offer is ineligible, expires or checkout is canceled THE SYSTEM SHALL omit the trial promise when ineligible and keep restore, management, record reading, safe export and deletion reachable without allowing new gated writes

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/paywall_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/billing/paywall_page.dart' 'lib/main.dart' 'lib/platform/share_inbox.dart' 'test/paywall_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E5-T2 Present eligible trials and restore subscriptions' -- 'lib/billing/paywall_page.dart' 'lib/main.dart' 'lib/platform/share_inbox.dart' 'test/paywall_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-15-paywall
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 16 — Exercise accessible end-to-end scanner flows

**Task** `E5-T3` · **Depends on** `E5-T2` · **Priority** `p1`

**Do**

Drive the exported ScannerApp using fixture capture/gallery/billing ports, and the real local file repository on device. Exercise both a QR image with multiple known results and durable duplicate handling before export, then entitlement loss. Run accessibility guidance tests at narrow and tablet widths, ordinary and enlarged text, both themes, reduced motion and visible focus. Keep runtime camera quality and screen-reader passes on physical devices in the launch checklist.

On Windows, use the bootstrapped hosted iOS workflow in §10 with lane `ios-flow`. Run the Android and widget checks locally before checkpointing.

**Files**

- `integration_test/scanner_flow_test.dart`
- `test/accessibility_test.dart`

**Done when**

1. WHEN the device harness opens a two-result capture then completes a count-mode batch THE SYSTEM SHALL make both results individually selectable and persist the batch through a fresh repository open
2. WHEN the widget harness uses 200 percent text, reduced motion and expired access THE SYSTEM SHALL expose labeled controls and usable post-expiry history without overflowing or presenting a purchase-only navigation trap

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidFlow
pwsh -NoProfile -File tool/verify.ps1 -Check IosFlow
```

**Checkpoint**

```powershell
git add -- 'integration_test/scanner_flow_test.dart' 'test/accessibility_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E5-T3 Exercise accessible end-to-end scanner flows' -- 'integration_test/scanner_flow_test.dart' 'test/accessibility_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-16-flow-verification
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 17 — Configure hosted build and signing workflows

**Task** `E5-T4` · **Depends on** `E5-T3` · **Priority** `p1`

**Do**

Create explicit Ubuntu Android and macOS iOS jobs using the pinned Flutter installer, clean-tree verification, an Android emulator and an iOS simulator. Verification receives no store secrets. Add a separate workflow-dispatch release job named `sign` under the private mirror's `store-release` environment. Put `if: ${{ github.event.repository.private == true }}` directly below `  sign:` in `release.yml` so the job can start only in a private repository. The job may use a platform matrix. Keep signing/product accounts and store submission manual release prerequisites. Add a no-credentials release self-test that verifies consistent file paths and missing-setting preflight. The upload safety checks refer to store submission. Private GitHub artifact retention happens only within the guarded job.

**Files**

- `.github/workflows/verify.yml`
- `.github/workflows/release.yml`
- `tool/release.ps1`
- `android/app/build.gradle.kts`
- `ios/Runner.xcodeproj/project.pbxproj`

**Done when**

1. WHEN the release script's offline self-test runs with no signing material THE SYSTEM SHALL validate the configured artifact targets and keep upload actions disabled in both workflows
2. WHEN a release job is invoked without a mandatory signing or distribution setting THE SYSTEM SHALL fail preflight by reporting only the missing setting name before issuing a signed build or external action

**Verify** — execute each in order and require exit 0.

```powershell
pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild
pwsh -NoProfile -File tool/release.ps1 -Platform Android -SelfTest
pwsh -NoProfile -File tool/release.ps1 -Platform iOS -SelfTest
```

**Checkpoint**

```powershell
git add -- '.github/workflows/verify.yml' '.github/workflows/release.yml' 'tool/release.ps1' 'android/app/build.gradle.kts' 'ios/Runner.xcodeproj/project.pbxproj'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E5-T4 Configure hosted build and signing workflows' -- '.github/workflows/verify.yml' '.github/workflows/release.yml' 'tool/release.ps1' 'android/app/build.gradle.kts' 'ios/Runner.xcodeproj/project.pbxproj'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-17-hosted-builds
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


---

#### Step 18 — Prepare review metadata and launch checklist

**Task** `E5-T5` · **Depends on** `E5-T4` · **Priority** `p1`

**Do**

Prepare original listing copy and screenshot shot list, public privacy/terms text, reproducible review instructions and store declarations. Declare account-free local processing, SDK purchase processing, explicit browser lookups, accessibility and device permissions accurately. Note the ongoing support path and owner steps for actual screenshots, localized pricing, legal review, TestFlight/Play closed testing and signed submission. Local fixtures remain offline.

**Files**

- `docs/store/listing.md`
- `docs/store/privacy.md`
- `docs/store/terms.md`
- `docs/store/review.md`
- `test/store_metadata_test.dart`

**Done when**

1. WHEN the store metadata consistency test reads the prepared review documents THE SYSTEM SHALL find the three USD baseline plans, eligible seven-day trial terms, matching restoration and cancellation instructions, and required data/permission disclosures
2. WHEN a reviewed launch document loses its trial eligibility, renewal, privacy or data control disclosure THE SYSTEM SHALL fail the metadata test with the specific missing disclosure

**Verify** — execute each in order and require exit 0.

```powershell
flutter test test/store_metadata_test.dart
```

**Checkpoint**

```powershell
git add -- 'docs/store/listing.md' 'docs/store/privacy.md' 'docs/store/terms.md' 'docs/store/review.md' 'test/store_metadata_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E5-T5 Prepare review metadata and launch checklist' -- 'docs/store/listing.md' 'docs/store/privacy.md' 'docs/store/terms.md' 'docs/store/review.md' 'test/store_metadata_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag step-18-store-readiness
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```


### 9.1 Parity and cutover

Public reference parity is itemized in §1. A fresh installation launches with empty local data. CSV import in Step 13 covers user-selected prior exports with known or manual mappings. No automatic cross-app transfer or replacement cutover is planned.

## 10. Environment Setup

### Prerequisites

Use PowerShell 7.3+, Git with a configured author identity, the pinned Flutter/Dart SDK on PATH and writable SDK/package caches. The first dependency solve fetches Flutter and Pub dependencies. Host SQLite through sqlite3 3.x also needs network on a clean native-asset cache for checksum-verified binaries. [sqlite3 native assets](https://pub.dev/documentation/sqlite3/latest/topics/hook-topic.html)

For Android, install JDK 17+, SDK platform-tools, command-line tools, emulator, SDK platforms `platforms;android-35` and `platforms;android-36`, API 36 build tools, NDK 28.2.13676358, Android SDK CMake 3.22.1 and the API 36 Google APIs x86_64 emulator image. The app compiles and targets API 36. Pinned Gradle dependencies including purchases_flutter compile against platform 35, and Gradle selects CMake 3.22.1 for the JNI dependency build. Complete the SDK license flow first. Set `ANDROID_HOME` and put SDK platform-tools and emulator tools on PATH. Flutter gives its saved `android-sdk` setting priority over `ANDROID_HOME`, so align a saved setting with the SDK root used by the device scripts. Windows hosts need working Android Emulator acceleration. [Flutter Android setup](https://docs.flutter.dev/platform-integration/android/setup) · [Pinned Flutter SDK discovery](https://raw.githubusercontent.com/flutter/flutter/3.50.2/packages/flutter_tools/lib/src/android/android_sdk.dart)

For iOS, use the Apple Silicon macOS runner and Xcode in §2. The emitted hosted workflow sets `DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer` and uses an installed iPhone simulator runtime. Keep Swift Package Manager enabled. [Flutter iOS setup](https://docs.flutter.dev/platform-integration/ios/setup) · [Flutter SPM setup](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers)

If the exact SDK is absent, use the checksum-verifying SDK installer from the project root:

```powershell
$flutterBin = @(pwsh -NoProfile -File blueprints/flutter-qr-scanner/workspace/tool/install-flutter.ps1)
if ($LASTEXITCODE -ne 0) { throw 'Unable to install the pinned Flutter SDK.' }
$env:PATH = $flutterBin[-1] + [IO.Path]::PathSeparator + $env:PATH
```

The hosted helper appends the installed path to `GITHUB_PATH`. Review and merge existing AGENTS instructions before applying workspace content. Git commits and tags are project-local. Keep build caches outside version control.

### Bootstrap

Run this exact block from the target project root. The script checks the SDK, copies missing workspace files and initializes Git when needed. It commits the bundled root ignore rules before the first scaffold commit, including in a checkout with an existing README. If a different root ignore file exists, merge the workspace rules and commit the reviewed file before bootstrapping. Flutter's `create --no-pub` authors the manifest in isolated staging. Bootstrap applies the exact dependency edits once before the initial resolve and commits `pubspec.lock` before Step 1. Subsequent runs preserve amended files and enforce the lockfile.

```powershell
pwsh -NoProfile -File blueprints/flutter-qr-scanner/workspace/tool/bootstrap.ps1
```

The app repository clean checkout already contains the workspace config and tracked manifest. CI uses `pwsh -NoProfile -File tool/bootstrap.ps1` after restoring the SDK. Before Step 1 run `pwsh -NoProfile -File tool/start-emulator.ps1`. It confines the AVD to `.dart_tool/avd`, rejects unrelated emulators on port 5554 and waits up to 300 seconds for a cold boot.

Use `$architect-next .architect/flutter-qr-scanner` for task commands. Keep edits to `status` in that local copy. The tracked reference graph retains its published task state. Bootstrap fills missing files in the local copy while preserving its existing files.

### Hosted iOS gates before Step 17

Bootstrap commits `.github/workflows/ios-native.yml` with the scaffold. On macOS, run the task's Verify command directly. From Windows, stage only the current task's listed files and review the staged content for credentials or unrelated edits. With owner authorization, push an isolated candidate tree to trigger the credential-free workflow. Use `ios-share` for Step 6 and change `$lane` to `ios-flow` for Step 16.

```powershell
$lane = 'ios-share'
git diff --cached --check
if ($LASTEXITCODE -ne 0) { throw 'The candidate has invalid whitespace.' }
$tree = git write-tree
if ($LASTEXITCODE -ne 0) { throw 'Unable to write the reviewed candidate tree.' }
$candidate = git commit-tree $tree -p HEAD -m "Verify $lane candidate"
if ($LASTEXITCODE -ne 0) { throw 'Unable to create the isolated candidate commit.' }
$branch = "scanner-verify/$lane/$($candidate.Substring(0,12))"
git push origin ('{0}:refs/heads/{1}' -f $candidate, $branch)
if ($LASTEXITCODE -ne 0) { throw 'Unable to push the iOS verification candidate.' }
```

Open the matching iOS native verification run under the public repository's Actions tab. After success, set `QRSCANNER_IOS_RUN_ID` to its numeric run ID in the shell for the task. Run the original Verify command. On Windows it checks the matching successful GitHub run and compares the local source to the verified commit. The candidate lives on its own branch, so the task checkpoint still follows verification. Clear the run ID when moving to the next gate.

### Accounts and environment

Release owner enrolls in Apple Developer and Play Console and creates the RevenueCat project. Register both application identifiers and the Apple App Group after verifying ownership. If the provisioned namespace differs, update all copies in §19.6 together before signing. Local tests use fake adapters and run without billing keys. Production handles an absent build key as a setup error without contacting live billing.

| Variable or define | Required when | Source and handling |
|---|---|---|
| `ANDROID_HOME` or `ANDROID_SDK_ROOT` | Step 1 and Android device gates | Device scripts use this root. Align Flutter's saved `android-sdk` setting if present |
| `DEVELOPER_DIR` | Hosted iOS from Step 6 | Workflow sets exact Xcode path |
| `QRSCANNER_IOS_RUN_ID` | Local Windows verification of Step 6 or 16 | Successful public GitHub Actions run ID for the exact candidate and gate |
| `QRSCANNER_TEST_MODE` | Debug device only | Explicit `--dart-define=QRSCANNER_TEST_MODE=true` and `kDebugMode` guard |
| `QRSCANNER_RC_IOS_PUBLIC_KEY` | Step 17 signed ios release | RevenueCat iOS public SDK key |
| `QRSCANNER_RC_ANDROID_PUBLIC_KEY` | Step 17 signed android release | RevenueCat Play public SDK key |
| `QRSCANNER_PRIVACY_URL`, `QRSCANNER_TERMS_URL`, `QRSCANNER_SUPPORT_URL` | Step 17 signed release | Owner-published HTTPS policy and support destinations |
| `QRSCANNER_ANDROID_KEYSTORE_BASE64`, `QRSCANNER_ANDROID_STORE_PASSWORD`, `QRSCANNER_ANDROID_KEY_PASSWORD`, `QRSCANNER_ANDROID_KEY_ALIAS`, `QRSCANNER_ANDROID_CERT_SHA256` | Step 17 signed android release | Play upload key, passwords and expected certificate fingerprint |
| `QRSCANNER_IOS_TEAM_ID`, `QRSCANNER_IOS_P12_BASE64`, `QRSCANNER_IOS_P12_PASSWORD`, `QRSCANNER_IOS_RUNNER_PROFILE_BASE64`, `QRSCANNER_IOS_SHARE_PROFILE_BASE64` | Step 17 signed ios release | Apple distribution identity and two profiles |

The release wrapper supplies only RevenueCat public app keys and public HTTPS endpoints to Dart via `--dart-define-from-file`. Read them with platform-scoped `String.fromEnvironment`. Signing credentials remain in the authorized CI environment and private temporary keychain/paths.

**Commit critical paths.** Commit `.gitignore`, `AGENTS.md`, `analysis_options.yaml`, `dart_test.yaml`, `tool/`, `pubspec.yaml`, `pubspec.lock` and the Flutter platform wrapper. Keep `android/gradle/wrapper/gradle-wrapper.properties`, `ios/Runner/Runner.entitlements` and `ios/ScanShare/ScanShare.entitlements` tracked. Bootstrap tracks `.github/workflows/ios-native.yml`. Commit `lib/`, `test/`, `integration_test/`, the later workflows and `docs/store/` as their tasks author them. Track the reference bundle in `blueprints/flutter-qr-scanner/`. Keep `.architect/` task progress, generated outputs and signing material local.

## 11. Dependencies

| Package | Pin | Installed by | Role |
|---|---|---|---|
| `material_ui` | 1.12.0 | Bootstrap | Standalone Material widgets and icons. Dart ^3.13.0 and Flutter ≥3.47.0. |
| `mobile_scanner` | 7.5.0 | Bootstrap | Android ML Kit bundled and iOS Vision. Dart ^3.7.0 / Flutter ≥3.29.0. |
| `sqflite` | 2.4.6 | Bootstrap | SQLite plugin with a native database factory. Dart ^3.12.0 / Flutter ≥3.44.0. |
| `purchases_flutter` | 12.1.0 | Bootstrap | Anonymous RevenueCat entitlement adapter. Dart ≥3.11.0 and <4.0.0 / Flutter ≥3.41.0. |
| `image_picker` | 1.2.4 | Bootstrap | Platform photo picker. Dart ^3.11.0 / Flutter ≥3.41.0. |
| `share_plus` | 13.3.1 | Bootstrap | Outbound share including XFile. Dart ≥3.10.0 and <4.0.0 / Flutter ≥3.38.1; runtime Gradle 9 build is a gate. |
| `url_launcher` | 6.3.3 | Bootstrap | Explicit outbound navigation only. Dart ^3.11.0 / Flutter ≥3.41.0. |
| `file_selector` | 1.1.0 | Bootstrap | Inbound file picker. Dart ^3.9.0 / Flutter ≥3.35.0. Last published more than a year before check. |
| `path_provider` | 2.1.6 | Bootstrap | Private database/export staging locations. Dart ^3.10.0 / Flutter ≥3.38.0. |
| `path` | 1.9.1 | Bootstrap | Cross-platform path joins. Dart ^3.4.0. Last published more than a year before check. |
| `barcode` | 2.2.9 | Bootstrap | QR encoding and module geometry. Dart ≥2.12.0 and <4.0.0. Last published more than a year before check. |
| `csv` | 8.0.2 | Bootstrap | Use Csv codec, preserve source text. Dart ^3.10.1. Registry checked 2026-12-06. [Pub release](https://pub.dev/api/packages/csv/versions/8.0.2) |
| `sqflite_common_ffi` | 2.4.7 | Bootstrap | Host test SQLite through bundled native assets. Dart ^3.12.0. Requires sqlite3 ≥3.1.2 and <5.0.0. |
| `flutter / flutter_test / integration_test` | SDK-bundled | Flutter SDK plus bootstrap manifest wiring | Navigator, ChangeNotifier, widget and device harnesses use the pinned Flutter SDK. |

The private release mirror uses the full actions/upload-artifact commit in §2 to retain signed artifacts. The SDK installer verifies the official archive hash before extraction. Platform SDK and Gradle provenance are in §2. Bootstrap pins direct packages in the scaffold-generated manifest and commits the initial resolved transitive lock. CI uses `flutter pub get --enforce-lockfile`. Update dependencies only after both native lanes pass. Bootstrap replaces the template Material UI constraint with the exact pin and drops the unused Cupertino icon and lint packages. Import `package:material_ui/material_ui.dart` for every Material widget in app and test code. [Flutter Material UI migration](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)

## 12. Deployment Strategy

BetaApp is the public source and verification repository. The release owner authorizes a separate private GitHub mirror for signing and signed artifact retention. Promote only a verified commit into the mirror and confirm its SHA before authorizing signing. Publish owner-reviewed legal/support text under public HTTPS via a static site such as GitHub Pages. The mobile apps ship through the App Store and Google Play.

| Lane | Trigger | Operations |
|---|---|---|
| `ios-native.yml` | Scoped iOS candidate branches from §10 | Credential-free native verification on the pinned macOS runner starting at Step 6 |
| `verify.yml` | Pull requests and branch pushes | Ubuntu 24.04 x64 core and Android. Hosted `macos-26` arm64 iOS. No signing credentials |
| `release.yml` | Explicit `workflow_dispatch` and `store-release` approval in the private mirror | The single `sign` job checks private visibility before signing and retains artifacts for owner upload |
| Owner preview | Release candidate | TestFlight and Play internal or closed testing. Sandbox purchases and physical checks |
| Owner production | Approved release | Submit after disclosures, legal links and offers are verified |

Use actions/checkout at the full SHA in §2. Use the full actions/upload-artifact SHA from §2 for signed-package retention. Set `contents: read` by default. Install the approved SDK through the emitted installer. Provision SDK platforms 35 and 36 for Android CI, plus the API 36 build tools, NDK 28.2.13676358 and Android SDK CMake 3.22.1 from §10. Verify KVM and install the API 36 emulator image for Android verification. Boot one compatible iPhone with `xcrun simctl boot` and wait via `xcrun simctl bootstatus`. Use the exact CI invocations in §20.1.

Android signing uses the Play upload certificate. Build `build/app/outputs/bundle/release/app-release.aab` only after binding release signing to that key. Verify the AAB signature and fingerprint. iOS signed builds use Runner and ScanShare distribution profiles with the same team and App Group. Verify nested codesigning and export `Runner.ipa` with App Store Connect distribution options. Store uploads remain user-owned.

**Rollback.** Halt a bad staged Android rollout or pause iOS phased release and roll forward from the last verified source with an incremented build number. Do not downgrade the local database. Keep credentials and artifacts separate from verification jobs.

## 13. Testing Strategy

Host tests inject time, capture, gallery, action and store adapters into production domain classes. SQLite tests use sqflite FFI against a fresh temporary on-disk database. The iOS Share gate compiles the native Vision decoder with a macOS image fixture and builds the embedded iOS extension in a simulator app. Android emulator and iOS simulator use the same debug-only fixture flow. Store testing, physical camera quality and host-app share tests are launch checks.

| Coverage | Representative cases |
|---|---|
| Camera lifecycle | Boot, denied permission/retry, background, explicit selection and stopped capture |
| Inbound files | PNG/JPEG/HEIC where supported, EXIF orientation, repeated IDs, multi-code image, malformed input |
| Typed results | Web preview, raw value, user-controlled dispatch, local URL cues, Wi-Fi fallback, contact and event |
| Maker and data | ECC M, quiet zone, explicit paste, exact persistence, favorite/search/delete, Count again and undo |
| Exchange | BOM, quoted commas and lines, leading zeros, mapping preview, rollback, formula-safe CSV and escaped TXT |
| Billing | Eligible and ineligible offers, cancellation, fake restore, expiry, clock rollback, offline access and revocation |

Generate data inside the tests. Compare properties such as QR pixels, row identity, state and decoded values. Cover sandbox purchases with owner tester accounts. Sandbox timing may differ from production.

After Steps 1 and 2 the scratch smoke uses the early commands below from the project root. The integration directory arrives in Step 16, so this early gate covers exactly the existing app and test roots while analysis scans the full project with the bundle excluded.

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos --fatal-warnings
```

## 14. Security & Secrets

Ask for permissions in context. Use the OS photo picker and temporary share URI grants. Store SQLite and leases in app-private locations. Exclude scan data and staging from platform cloud backup. Use per-file Data Protection on iOS and Android Keystore-backed lease encryption. Scope the App Group to Runner and ScanShare. Purge temporary import and export files after use, with a bounded 24-hour recovery limit. Enforce byte, pixel, image and row limits before processing.

| Boundary | Enforcement |
|---|---|
| Link result | Display the encoded host and copyable original. Show local cues for known shortener hosts, plain HTTP, userinfo, IP addresses and punycode. Treat cues as properties of the encoded URL. No address is fetched before a deliberate Open action |
| Structured payload | Dispatch only parsed allowlisted schemes and typed platform actions. Unknown and malformed payloads remain copyable text |
| Persistence/export | Filter Wi-Fi credential-bearing values at repository and native handoff edges. Limit export to the selected scope and remove app-owned share files after completion or on stale-file cleanup |
| Diagnostics | Omit scan content, camera frames, search history and Wi-Fi credentials from billing and production diagnostics |
| Purchase | Accept verified access within its expiry. Reconcile restore, revocation and clock drift |
| Pipeline | Keep signing files and passwords in an approved environment. Guard test fixture mode with `kDebugMode` |

On export, spreadsheet cells starting with `=`, `+`, `-` or `@` after optional whitespace, or starting with tab or carriage return, get a literal-safe prefix. Keep the source raw value untouched. Classification recognizes credential-bearing prefixes before parsing, including malformed Wi-Fi strings.

## 15. Accessibility

Give camera controls names, hints, states and non-gesture actions. Announce the selected result once. Move focus to results and restore it to the control on close. Pair status colors and haptics with text. Maintain focus after a retry or restore. QR links remain selectable in full.

Use 48 by 48 logical pixel targets, system type at 200%, 4.5:1 regular text and 3:1 focus and icon contrast. Check Flutter accessibility guidelines, wrapping and focus in both themes at narrow and tablet widths. Test paywall cadence, renewal disclosure and controls at the largest supported text scale. Verify VoiceOver and TalkBack with the actual camera and native share flows on hardware.

## 16. Observability & Cost

Use store-provided metrics and crash views plus aggregate RevenueCat purchase summaries. Use ephemeral test markers for permission state, route, timing and code family. Production diagnostics omit raw scans and avoid a separate tracking SDK. Release owner reviews Android Vitals, App Store diagnostics and the trial funnel weekly during launch.

| Measure | Action |
|---|---|
| Cold-start preview and decode latency | Compare hardware samples before and after scanner changes on the same device and fixture set |
| Crash patterns | Investigate platform/version spikes and attach only privacy-safe diagnostics |
| Trial activation and first renewal | Review aggregate counts and sandbox purchase lifecycle before changing the offer |
| Restore and refunds | Recheck platform restore on tester accounts and support entry points |

The app has no hosted processing cost per scan. Estimate monthly net proceeds using store settlement after fees and refunds, less billing provider, hosted CI and operational support. Recheck account-specific provider fees before planning paid acquisition.

## 17. Model Routing

NOT APPLICABLE — the app uses platform barcode decoding and deterministic local decisions. No generative model routing applies.

## 18. Skills to Use During Build

Use `architect-next` for task selection and status when installed. Optional Architect visual and adversarial companion skills were unavailable. The bundle supplies the design tokens, device verification and risk checks directly. No external companion skill is mandatory.

## 19. Agent Workspace

Place the bundle under `blueprints/flutter-qr-scanner/` in the project root. Before copying check for existing instructions and merge deliberately. Bootstrap copies each missing workspace path and leaves existing files untouched. The manifest and lockfile are generated or resolved once by bootstrap and preserved on repeat runs. All subsequent commands run from the project root. Use the bundle's `tasks.json` as the ordered graph and each self-contained epic as the implementation brief.

### 19.1 Canonical AGENTS.md

The matching file is emitted under `workspace/AGENTS.md`. It is the full Codex builder instruction set.

````markdown
# Flutter QR Scanner

Build a private, camera-first QR and barcode scanner for iOS and Android with offline decoding, local records and store-managed subscriptions.

## Commands

Run commands from the Flutter project root in PowerShell 7.3+ with the pinned SDK on PATH.

| Purpose | Command |
|---|---|
| Bootstrap from bundle | `pwsh -NoProfile -File blueprints/flutter-qr-scanner/workspace/tool/bootstrap.ps1` |
| Restore tracked checkout | `pwsh -NoProfile -File tool/bootstrap.ps1` |
| Pinned SDK installer | `pwsh -NoProfile -File tool/install-flutter.ps1` |
| Start dedicated AVD | `pwsh -NoProfile -File tool/start-emulator.ps1` |

Verification and final gates:

```powershell
flutter test test/app_shell_test.dart
flutter build apk --debug --dart-define=QRSCANNER_TEST_MODE=true
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidBoot
flutter test test/scanner_database_test.dart
flutter test test/camera_page_test.dart
flutter test test/gallery_decoder_test.dart
flutter test test/share_inbox_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check IosShare
flutter test test/payload_test.dart
flutter test test/code_actions_test.dart
flutter test test/qr_maker_test.dart
flutter test test/library_test.dart
flutter test test/batch_capture_test.dart
flutter test test/batch_review_test.dart
flutter test test/scan_exchange_test.dart
flutter test test/entitlement_test.dart
flutter test test/paywall_test.dart
flutter test test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidFlow
pwsh -NoProfile -File tool/verify.ps1 -Check IosFlow
pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild
pwsh -NoProfile -File tool/release.ps1 -Platform Android -SelfTest
pwsh -NoProfile -File tool/release.ps1 -Platform iOS -SelfTest
flutter test test/store_metadata_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
pwsh -NoProfile -File tool/verify.ps1 -Check Android
pwsh -NoProfile -File tool/verify.ps1 -Check iOS
pwsh -NoProfile -File tool/verify.ps1 -Check Checkpoints
git diff --check
```

## Stack

Flutter 3.50.2 and bundled Dart 3.14.2. Use Material UI, Navigator and ChangeNotifier. Android uses bundled ML Kit and Kotlin. iOS uses Vision, Swift Package Manager and a native ScanShare extension. SQLite uses sqflite, with sqflite_common_ffi for host integration tests. RevenueCat verifies subscription access. GitHub Actions runs Android on Ubuntu and iOS on hosted macOS. Pin sources are in the blueprint and dependency resolution is committed in `pubspec.lock`.

## Architecture

A capture flows from `lib/scanner/capture_port.dart` to `lib/scanner/camera_page.dart`, then typed parsing in `lib/scanner/payload.dart` and the result page. A deliberate action goes through `lib/platform/code_actions.dart`. Saves pass through a repository into `lib/data/scanner_database.dart`. The iOS extension uses Vision and passes only sanitized, deliberately saved results through the App Group. Android receives granted URIs via the native bridge and stages private copies.

| Layer | May import from | Boundary |
|---|---|---|
| Widgets and routes | controllers, immutable DTOs, platform/repository interfaces | Use injected dependencies and avoid storage/network work in render |
| Controllers and repositories | domain and port interfaces | Keep all user actions explicit and classify/validate before writes |
| SQLite adapter | sqflite APIs and data types | Enable per-connection foreign keys and bind every raw value |
| Native bridge | Flutter platform channel and system frameworks | Confirm input types and size before use. No silent external action |
| Billing | store adapter, clock and secure lease port | Keep raw scan data out of billing. Honor verified expiry and revocation |

Data lives in `scanner.sqlite` under private app support. Schema and migrations originate in `lib/data/scanner_database.dart`. UI tokens originate in `lib/theme/scanner_theme.dart`. Entitlement state originates in `lib/billing/entitlement.dart`. Dependency pins and platform requirements are reconciled in §19.6.

## Code rules

1. Use `package:qrscanner/...` for internal Dart modules and `package:material_ui/material_ui.dart` for Material widgets in app and test code. Keep platform bridges small and test through ports.
2. Validate input at each platform, file, encoded value and store boundary. Return a typed outcome.
3. Keep scanner, action and billing components independent. Prefer the existing Dart and Flutter APIs.
4. Preserve raw text and leading zeros. Let labels, warnings and formatted results coexist with original values.
5. Use bound SQL, transactions for multi-row work and stable IDs for retries. Review the whole failure path before checkpointing.
6. Run formatter on app source and tests. Native builds run from the designated CI lane.
7. Use one verified checkpoint commit and tag for each task. Stage only that task's listed files.

## Design system

System fonts, 14/20 helper, 16/24 body, 22/28 headings. Scale with the platform.

| Role | Light | Dark |
|---|---|---|
| Background | #F7F8FA | #101622 |
| Surface | #FFFFFF | #182231 |
| Body | #182231 | #F7F8FA |
| Secondary | #42546B | #B7C5D5 |
| Primary | #145E50 | #60DEC3 |
| On primary | #FFFFFF | #101622 |
| Optional blue | #224F8B | #ABCCFF |
| Attention | #825100 | #FFD481 |
| Destructive | #A12235 | #FFBAC2 |
| Focus | #386386 | #A8D4FF |

Use 4, 8, 12, 16, 24, 32 logical pixel spacing, 12 control radius and 20 card radius. Constrain text panels to 640 logical pixels. Motion takes up to 180 ms and stops for Reduce Motion. Use 48 by 48 logical pixel controls with semantic state, welcome 200% text scaling, and keep full encoded results accessible. QR previews require a four-module quiet zone and 7:1 contrast.

## Environment

| Setting | Source |
|---|---|
| `ANDROID_HOME` or `ANDROID_SDK_ROOT` | Installed SDK with platforms 35 and 36, NDK 28.2.13676358 and CMake 3.22.1. Align Flutter's saved `android-sdk` setting when present. Designated API 36 emulator is `qrscanner-ci` |
| `DEVELOPER_DIR` | Hosted macOS job configuration selects Xcode 26.5 |
| `QRSCANNER_IOS_RUN_ID` | Successful public iOS native verification run for the exact local candidate when verifying Step 6 or 16 from Windows |
| `QRSCANNER_TEST_MODE` | Explicit debug-only Dart define; never valid in a release |
| Store public keys and HTTPS policy endpoints | Named CI configuration in blueprint §10. Consumed as Dart defines only for real release |
| Signing material | Private release mirror's approved `store-release` environment, consumed by the release script |

Local tests use fake store, clock and capture ports. The actual package install uses network on an uncached host.

## Rules

For native paths inspect platform config and permissions before changing Android or iOS adapters. For `lib/billing/` and native entitlement handling, use the existing store adapter, refresh logic and expiry contract. For `lib/data/`, `lib/library/`, `lib/batch/` and `lib/exchange/`, maintain the SQL transaction, credential filtering, export and import boundaries. For workflows and `tool/`, preserve clean checkout behavior and approval gates.

## Non-negotiable

- Leave the camera decoded payload private unless the user explicitly copies, saves, shares or opens it.
- Keep Wi-Fi credentials out of logs, durable records, exports and diagnostics.
- Maintain unexpired verified access offline and preserve record reading, export and deletion after expiry.
- Keep the extension and main app in the same reconciled App Group. Set entitlements before signed build.
- Track the reference bundle under `blueprints/flutter-qr-scanner/`. Use `$architect-next .architect/flutter-qr-scanner` for local task progress and keep build artifacts and secrets out of source control.
- Finish every Verify command, fix any regression in previous gates and record a scoped checkpoint before updating task status.
- Treat Codex tool approvals as inherited. Scripts and this file grant no extra permissions.
````

### 19.2 Codex entry point

The canonical `AGENTS.md` from §19.1 is the project entry point. After bootstrapping, run `$architect-next .architect/flutter-qr-scanner` from the project root for the first unblocked task preview.

### 19.3 Command and approval inventory

Codex shell, network and filesystem permissions follow the current host sandbox and approval profile. These scripts and instructions grant no permissions. Review any platform toolchain installation and release signing before execution. Keep real purchase, store and CI release actions behind their separately authorized owner lanes.

```powershell
flutter test test/app_shell_test.dart
flutter build apk --debug --dart-define=QRSCANNER_TEST_MODE=true
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidBoot
flutter test test/scanner_database_test.dart
flutter test test/camera_page_test.dart
flutter test test/gallery_decoder_test.dart
flutter test test/share_inbox_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check IosShare
flutter test test/payload_test.dart
flutter test test/code_actions_test.dart
flutter test test/qr_maker_test.dart
flutter test test/library_test.dart
flutter test test/batch_capture_test.dart
flutter test test/batch_review_test.dart
flutter test test/scan_exchange_test.dart
flutter test test/entitlement_test.dart
flutter test test/paywall_test.dart
flutter test test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidFlow
pwsh -NoProfile -File tool/verify.ps1 -Check IosFlow
pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild
pwsh -NoProfile -File tool/release.ps1 -Platform Android -SelfTest
pwsh -NoProfile -File tool/release.ps1 -Platform iOS -SelfTest
flutter test test/store_metadata_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
pwsh -NoProfile -File tool/verify.ps1 -Check Android
pwsh -NoProfile -File tool/verify.ps1 -Check iOS
pwsh -NoProfile -File tool/verify.ps1 -Check Checkpoints
git diff --check
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos --fatal-warnings
```

### 19.4 Project skills

The single-task workflow is part of the Architect skill. The local workspace contains project-specific commands and conventions directly.

### 19.5 Scoped project rules

The canonical AGENTS file scopes native bridge conventions to Android/iOS, access state to billing, and persistence constraints to local data, library, batches and interchange. The project uses those file-path rules in the root document.

### 19.6 Verify-critical config and local infrastructure

These emitted paths are relative to the target project root. Copy them from `workspace/`. The bootstrap consumes the first three configs before app work begins. Pin edits are applied to the scaffold-owned manifest. The test runner executes generated Dart tests under `test/` or exact integration paths. No service container is required because SQLite is embedded.

| Actual file | Why it exists before verification | Bundle-path exclusion |
|---|---|---|
| `.gitignore` | Tracks reference files and excludes generated build caches, local task progress and secrets before app files are staged | `/blueprints/*` with the explicit `!/blueprints/flutter-qr-scanner/` public reference exception. `/.architect/` ignores the working copy |
| `analysis_options.yaml` | Declares app lints without a template lint package | Literal `blueprints/**` and `.architect/**` analyzer exclusions |
| `dart_test.yaml` | Applies a one-minute host test timeout | `paths: [test]` scopes discovery. Integration gates use explicit paths |
| `.github/workflows/ios-native.yml` | Pinned credential-free Mac verification before Step 6 | GitHub loads root `.github/workflows/ios-native.yml`. It does not discover workflow copies under the bundle or progress directory |
| `tool/install-flutter.ps1` | Pins SDK archives and verifies their SHA-256 | No discovery. It uses its configured install destination |
| `tool/bootstrap.ps1` | Non-clobbering workspace and working bundle copies, isolated Flutter scaffolding, pinned direct packages, Git and lockfile | Copies the declared bundle deliberately. Scaffold staging uses `.dart_tool/` and commit paths are explicit |
| `tool/start-emulator.ps1` | Dedicated bounded AVD startup and readiness | No discovery. AVD lives under `.dart_tool/avd` |
| `tool/verify.ps1` | Artifact, runtime, hosted CI and local task checkpoint assertions | Formatter scopes paths to `lib`, `test` and `integration_test`. Checkpoints read two explicit task manifest paths |
| `tool/ios-share-fixture.swift` | Generates local images and invokes the native Vision decoder | Explicit Swift compiler inputs. No recursive source discovery |
| `ios/Runner/Runner.entitlements` | Runner group, Hotspot Configuration | Exact Runner target path in Xcode |
| `ios/ScanShare/ScanShare.entitlements` | Extension group | Exact ScanShare target path in Xcode |
| `AGENTS.md` | Builder conventions and command inventory | Canonical root instructions. The bundle and working copies are reference inputs outside native test discovery |

**Resolution convention matrix**

| Context | Binding | Command that exercises it |
|---|---|---|
| Dart source and host tests | Package `qrscanner` resolves through scaffold metadata and Pub lock | `flutter test test/scanner_database_test.dart` |
| Analyzer and formatter | Root analyzer config excludes the bundle. Formatter scopes explicitly to `lib`, `test` and later `integration_test` | `pwsh -NoProfile -File tool/verify.ps1 -Check Core` |
| Android device | Build binds the generated MainActivity under `dev.scanner.qrscanner`. Android bridge uses template SDK/Gradle | `pwsh -NoProfile -File tool/verify.ps1 -Check Android` |
| iOS native | Xcode resolves platform modules and embeds ScanShare. SPM links plugin sources | `pwsh -NoProfile -File tool/verify.ps1 -Check IosShare` |
| Standalone shell helpers | Exact target-relative paths. SDK path prerequisites are explicit. No user environment file is read | `pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild` |

**Cross-artifact value reconciliation**

| Decision | Canonical value | Other consumers | Compared |
|---|---|---|---|
| Reference and progress paths | `blueprints/flutter-qr-scanner/` and `.architect/flutter-qr-scanner/` | Git ignore and analyzer, bootstrap, handoff and checkpoint scanner | yes |
| SDK | Flutter 3.50.2, Dart 3.14.2 | Installer, bootstrap version check, AGENTS, pinned stack | yes |
| Manifest and dependencies | `pubspec.yaml`, `pubspec.lock`, exact §11 direct pins | Flutter scaffold plus bootstrap edits, package loader and CI | yes |
| Material UI | `material_ui` 1.12.0 and `package:material_ui/material_ui.dart` | Stack provenance, bootstrap, starter fixtures, app and test import convention | yes |
| Mobile identity | `dev.scanner.qrscanner` | Scaffold organization/package, Android launch command, iOS launch and receipt setup | yes |
| iOS sharing | `group.dev.scanner.qrscanner`, `dev.scanner.qrscanner.ScanShare` | Both entitlements, §5 channel design, native embedding and signing | yes |
| Android artifact | `build/app/outputs/flutter-apk/app-debug.apk` | Emitted Android verifier and early §9 build | yes |
| iOS artifact | `build/ios/iphonesimulator/Runner.app/PlugIns/ScanShare.appex/Info.plist` | Emitted native fixture verifier and App Group setup | yes |
| Device | `qrscanner-ci` at port 5554 | AVD startup, Android boot and Android flow | yes |
| SQLite | Database `scanner.sqlite`, schema version 1 | AGENTS, Step 2 DSL/test and epics | yes |
| Test-only mode | `QRSCANNER_TEST_MODE=true` guarded by `kDebugMode` | §9 APK command, device harness, Android/iOS verifier | yes |
| Workflow refs | Checkout `3d3c42e5aac5ba805825da76410c181273ba90b1` and upload artifact `cf430e030ddbb5b0abf93d22962f4752f3646cd9` | Provenance, early iOS verification, shipping epic and private release workflow | yes |
| Hosted iOS gates | `.github/workflows/ios-native.yml`, `scanner-verify/ios-share/**`, `scanner-verify/ios-flow/**` | Bootstrap tracks the workflow. Task verifier checks the successful candidate run and source | yes |

**Byte-exact artifact reconciliation.** Product checks use semantic rows, decoded payloads, image geometry and launcher observations. No golden-output text file is planted before its generator. The SDK download checks are byte-exact hashes from the official pinned registry. The fixture Swift file generates its own data before exercising Vision.

## 20. Acceptance Gate, Risks & Decision Log

### 20.1 Global acceptance gate

Run from the target root. Core installs with the lockfile, checks format, analyzer and host tests. Android installs and opens the built APK, then runs device flows. iOS compiles and executes the native fixture, embeds ScanShare, installs and launches the simulator app and runs device flows. CI covers the platform lanes separately. Run the local checkpoint checks after updating every task in the ignored progress copy to done.

```powershell
pwsh -NoProfile -File tool/verify.ps1 -Check Core
pwsh -NoProfile -File tool/verify.ps1 -Check Android
pwsh -NoProfile -File tool/verify.ps1 -Check iOS
pwsh -NoProfile -File tool/verify.ps1 -Check Checkpoints
git diff --check
```

**Post-build launch checklist** — release owner unless marked QA.

- [ ] Run bootstrap again with the bundle in the target root. Confirm it exits 0 and retains the locked dependency set and local progress. Confirm all named source, manifest, config and workflow paths are tracked, the ignore rules precede the first Flutter manifest commit, and every task has its expected tag.
- [ ] Check current Apple/Google policies and enroll. Register both app records, product IDs and App Group. Verify the release mirror is private and issue signing credentials scoped to its approved release environment. Confirm real support email, policy URLs and team ownership.
- [ ] Configure one RevenueCat entitlement and both platform catalogs. Verify seven-day trial eligibility and actual localized pricing, renewal, canceled checkout, restore, refunds and revocation in both sandbox stores. Confirm external test eligibility with the platform consoles.
- [ ] QA measures first camera preview and decode latency, low-light performance and supported code families on representative physical iOS and Android devices. Include mobile_scanner gallery use on a physical iPhone, multi-code host-app share, permission denial, zoom/torch, Wi-Fi settings, offline expiry and reactivation.
- [ ] QA verifies VoiceOver/TalkBack, large text and non-gesture primary paths. Review camera/share prompts and full accessible link preview.
- [ ] Confirm local backup exclusion and private export/image deletion on both OSes. Capture store screenshots after user data and fake IDs have been cleared. Review Data safety and App Privacy declarations by installed dependency.
- [ ] Sign an approved build. Verify embedded extension and uploader certificate, test in TestFlight or Play test lanes, review rollout settings and send only with release owner authorization.
- [ ] Exercise a preview corrective rollout. Review store diagnostics and subscription aggregate monitoring during staged public release.

### 20.2 Risk register

| Risk | Signal | Mitigation | Owner and step |
|---|---|---|---|
| Login-free subscription converts poorly | Users scan once then cancel | Measure activation and renewal. Prioritize substantive scanner, format and share improvements | Release owner, 15–18 |
| Native decoding differs by OS | QR and linear fixtures diverge between engines | Test platform format matrix, preserve raw values, disclose native capability boundaries | QA, 3–7 |
| iOS extension exceeds resource constraints | Host-sheet decode aborts or loses staging | Bound pixels/bytes/attachments, decode sequentially, purge temp, use Vision-only extension | Builder, 6 |
| Offline access and renewal collide | Trial reports expired during connectivity loss | Honor verified paid-through time, test rollback and real-store restore, keep existing records available | Builder, 14–15 |
| Batch or CSV silently changes data | Duplicate count drifts or leading zeros disappear | Stable IDs, user-visible Count again, explicit import mapping and single atomic commit | Builder, 11–13 |
| Store review or enrollment delays launch | Signing profile mismatch or pricing rejection | Begin enrollment early and verify two profiles and verified price quotes. Keep lane code credential-free | Release owner, 17–18 |
| Gradle/SPM adapter drift | Vendor update passes host tests then native builds fail | Keep exact lock and native gates. Record selected runner toolchain | Builder, 17 |

### 20.3 Decision log

| Decision | Rationale | Revisit when |
|---|---|---|
| Flutter shared UI with native edges | User selected Flutter. Scan and share require platform SDK behavior | A supported OS exposes a blocking scanner or extension regression with no safe adapter fix |
| Local SQLite and no account | User data remains on-device and offline sessions can resume | User demand supports an opt-in sync design and identity boundary |
| Two platform purchase lanes, one access entitlement | User requested weekly/monthly/yearly billing with full-access trial | Store policy or eligibility changes, or evidence supports another access model |
| Cache verified access through paid-through time | Users can finish local work offline | Measured clock or restore abuse requires a revised lease protocol |
| Explicit browser search and local link cues | Preserve user choice and avoid sending raw scan history | Opt-in reputation/catalog scope is separately approved |
| Native iOS share sheet | Supports local multi-code results inside the host feature | Platform permits an equivalent smaller native integration |
| Count again for consecutively identical labels | Public camera events do not guarantee empty frames | A maintained decoder supplies reliable per-frame presence without added latency |
| Theme tokens and Flutter Navigator | Shared accessible UI with a small platform surface | Accessibility verification requires native screen replacement |
| Hosted macOS with public verification and a private release mirror | The Windows builder can verify iOS code while signing and signed artifacts remain scoped to the owner's private mirror | Runner availability, repository visibility or reproducibility changes |
| Upgrade Flutter 3.50.1 to 3.50.2 and bundled Dart 3.14.0 to 3.14.2 | The hotfix retains the Android scaffold defaults and ships a new engine revision. The Android artifact checksums and embedding lock follow that revision. Verified 2026-12-06. [Flutter changelog](https://github.com/flutter/flutter/blob/3.50.2/CHANGELOG.md#3502) · [Engine revision](https://raw.githubusercontent.com/flutter/flutter/3.50.2/bin/internal/engine.version) | A Core or native verification regression requires rolling back the SDK and corresponding Gradle pins together |
| Upgrade csv 8.0.0 to 8.0.2 | The patch fixes quoting and delimiter handling and retains the Dart SDK requirement. Verified 2026-12-06. [Pub changelog](https://pub.dev/packages/csv/versions/8.0.2/changelog) | CSV import or export fails its existing round-trip and malformed-input tests |

### 20.4 What to build next

1. Broader device regression matrix after production signals show which labels or devices need coverage.
2. Optional cross-device data sync only after evidence of multi-device workflows and explicit privacy approval.
3. Optional reputation or catalog enrichment after licensing, network and product-retention research.
4. Team-oriented export connectors after a managed-inventory pilot.

Build handoff uses the scoped workspace and `$architect-next .architect/flutter-qr-scanner`. The project is complete when the applicable automated and launch checks have passed.
