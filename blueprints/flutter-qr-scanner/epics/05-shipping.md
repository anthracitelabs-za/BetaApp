# Epic 05 — Entitlement and shipping

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

Billing is tested, native lanes are automated and release review is ready.

| Field | Value |
|---|---|
| Epic | `05-shipping` |
| Tasks | `E5-T1`, `E5-T2`, `E5-T3`, `E5-T4`, `E5-T5` |
| Depends on | 02-capture, 03-results, 04-batch |
| Unlocks | Launch verification |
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
.github/workflows/release.yml
.github/workflows/verify.yml
android/app/build.gradle.kts
android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt
docs/store/listing.md
docs/store/privacy.md
docs/store/review.md
docs/store/terms.md
integration_test/scanner_flow_test.dart
ios/Runner.xcodeproj/project.pbxproj
ios/Runner/AppDelegate.swift
lib/billing/entitlement.dart
lib/billing/paywall_page.dart
lib/billing/store_adapter.dart
lib/main.dart
lib/platform/share_inbox.dart
test/accessibility_test.dart
test/entitlement_test.dart
test/paywall_test.dart
test/store_metadata_test.dart
tool/release.ps1
```

## Data model touched here

The main app retains a compact lease in private OS-protected storage. The iOS extension reads an atomically replaced App Group lease snapshot. Format version is 1. Fields use epoch UTC milliseconds. Keep existing SQLite records independent of customer identity or price.

## Contracts

| Interface | Behavior |
|---|---|
| `StoreAdapter` | `fetchOfferings`, `purchase(planId)`, `restore` and `refreshEntitlement` return typed results. Native client is purchases_flutter with Trusted Entitlements. Tests inject a fake |
| `EntitlementController` | Exposes `unknown`, `checking`, `active` and `inactive` states. Valid proof records store, verifiedAtMs, paidThroughMs and lastObservedMs |
| `dev.scanner.qrscanner/lease` | `readLease`, `writeLease`, `clearLease`. Android uses AndroidKeyStore AES-GCM and private no-backup storage. iOS uses Keychain and writes bounded `lease.json` for the App Group. Validate schema/time before publishing |
| Release provision | `dev.scanner.qrscanner` application ID, `dev.scanner.qrscanner.ScanShare` extension, `group.dev.scanner.qrscanner` App Group |

Use `full_access` across stores. In Apple, register a single group containing `qrscanner_full_weekly`, `qrscanner_full_monthly` and `qrscanner_full_yearly`, each with a seven-day introductory free period where eligible. Google Play product `qrscanner_full` has base plans `weekly`/`monthly`/`yearly` with first-time seven-day offers. RevenueCat maps all identifiers to the same entitlement. US baselines are $1.99 weekly, $4.99 monthly and $29.99 yearly. Paywall pulls actual localized prices and trial eligibility from the stores. Unknown eligibility does not qualify for a displayed free trial. Same original store account can Restore. Platforms remain separate. Choose one plan before native purchase.

Only a verified Trusted Entitlements response with an active positive expiry extends the cached lease. Cache continues to the recorded expiry offline even if the SDK cache refresh fails. Disable new camera/gallery/share/creation/import and mutable batch operations after expiry or verified revocation. Preserve record reading, explicit export and deletion. Keep settings accessible. Foreground/reconnect and Restore obtain a fresh status. Five-minute clock-rollback tolerance with stored high-water UTC and in-process monotonic time also applies to the extension snapshot. Lease and snapshot carry no subscriber account, receipt or scan data. The OS user who owns the purchase remains the identity of record.

## Hosted verification and signing contract

Use runner `ubuntu-24.04` for Android/core and `macos-26` for iOS with `DEVELOPER_DIR=/Applications/Xcode_26.5.app/Contents/Developer`. Set workflow shell to `pwsh` and permissions to `contents: read`. Checkout is pinned at `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1`. Verification reads no store secret. Run `pwsh -NoProfile -File tool/install-flutter.ps1` then `pwsh -NoProfile -File tool/bootstrap.ps1`. Provision Android SDK platforms 35 and 36 for verification and signing builds, with API 36 build tools, NDK 28.2.13676358 and Android SDK CMake 3.22.1 from blueprint §10. Prepare the Android API 36 x64 Google APIs emulator with KVM and `tool/start-emulator.ps1`. Boot one iPhone through `xcrun simctl list devices available -j`, `xcrun simctl boot` and `xcrun simctl bootstatus`. The required lane gates are `-Check Core`, `-Check Android` and `-Check iOS` from `tool/verify.ps1`.

Store workflow triggers only `workflow_dispatch` under an approved `store-release` environment. Release signing wrapper takes `-Platform Android|iOS` and the optional `-SelfTest`. Self-test invokes the same preflight and artifact resolver using synthetic inputs, calls no SDK and confirms missing config fails with its variable name. Real builds read exactly the following settings:

| Setting | Use |
|---|---|
| `QRSCANNER_RC_IOS_PUBLIC_KEY` | Signed iOS release. RevenueCat iOS public SDK key |
| `QRSCANNER_RC_ANDROID_PUBLIC_KEY` | Signed Android release. RevenueCat Play public SDK key |
| `QRSCANNER_PRIVACY_URL`, `QRSCANNER_TERMS_URL`, `QRSCANNER_SUPPORT_URL` | Signed release. Owner-published HTTPS policy and support destinations |
| `QRSCANNER_ANDROID_KEYSTORE_BASE64`, `QRSCANNER_ANDROID_STORE_PASSWORD`, `QRSCANNER_ANDROID_KEY_PASSWORD`, `QRSCANNER_ANDROID_KEY_ALIAS`, `QRSCANNER_ANDROID_CERT_SHA256` | Signed Android release. Play upload key, passwords and expected certificate fingerprint |
| `QRSCANNER_IOS_TEAM_ID`, `QRSCANNER_IOS_P12_BASE64`, `QRSCANNER_IOS_P12_PASSWORD`, `QRSCANNER_IOS_RUNNER_PROFILE_BASE64`, `QRSCANNER_IOS_SHARE_PROFILE_BASE64` | Signed iOS release. Apple distribution identity and two profiles |

Push only public SDK keys and HTTPS endpoints to the Dart define file. Build paths and private files are fixed:

- Android release loads an upload keystore written to a temporary job directory from the input's base64. Set the temporary `QRSCANNER_ANDROID_KEYSTORE_PATH` derived inside the wrapper. Configure Gradle to use the release signing config when the wrapper supplies the keystore path, alias and passwords. Debug keeps scaffold signing. Build `flutter build appbundle --release` with the Dart define file. Verify the signed `build/app/outputs/bundle/release/app-release.aab` with `jarsigner -verify` and compare its signing certificate from `keytool -printcert -jarfile` to the expected normalized SHA-256. Refuse a debug fallback.
- iOS signing installs runner and extension distribution profiles and a P12 in a temporary CI keychain. Inspect profile names and verify the team, identifiers and App Group before using them. The Release build settings in the project map Runner `PROVISIONING_PROFILE_SPECIFIER` to `$(QR_APP_PROFILE)` and ScanShare to `$(QR_SHARE_PROFILE)`. Keep simulator and Debug code signing independent. Use `flutter build ios --release --config-only --no-codesign` with the Dart define file to prepare the app, then run a manual `xcodebuild archive` against Runner.xcworkspace, Runner scheme, Release configuration and generic iOS destination, giving the team and two profile-name settings. Archive to `build/ios/archive/Runner.xcarchive`. Verify the app and nested extension with `codesign --verify --deep --strict`. Export using `xcodebuild -exportArchive` with App Store Connect (`app-store-connect`) method and the exact bundle-ID/profile mapping into `build/ios/ipa/`. Verify the single exported `Runner.ipa` before retention. Delete temporary profiles, keychain files and define files in a scoped cleanup on success or failure.
- The owner's private release mirror retains the artifacts using `actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9`. Source verification runs in public BetaApp. The release workflow performs signing and retention only in its guarded private job. TestFlight and Play testing are owner-controlled.

## Metadata contract

Write original listing copy with the platform pricing/eligibility disclaimer and a screenshot plan spanning scan, multi-result share, creation, history and batches. Ensure `docs/store/privacy.md` describes on-device decoding, purchase broker metadata, OS authorizations, external browser handoffs and record deletion/export. `terms.md` describes billing terms and original-store manage/restore. `review.md` gives reviewer paths for testing with eligible sandbox access, permission use, paid-through behavior and physical share flows. Do not put reviewer login secrets or test receipts in Git. The metadata test checks independent named concepts and fails if any required disclosure is missing. Final localized pricing, privacy declaration, support routes and eligibility are confirmed by the release owner.

## Tasks

### `E5-T1` — Verify and cache subscription entitlements

**Task** `E5-T1` · **Depends on** `E2-T4`, `E3-T2` · **Priority** `p0`

**Do**

Wrap purchases_flutter in an anonymous store adapter, configure Trusted Entitlements, and map both storefronts to full_access. Save only trust assertion, source and verified paid-through UTC expiry to OS-protected persistence. Publish the minimum verified expiry snapshot atomically to the iOS App Group. Use injectable clocks, verify before updating the local snapshot, clear it on explicit revocation, and refresh on foreground/reconnect. Test without a vendor key using a fake adapter.

**Files**

- `lib/billing/entitlement.dart`
- `lib/billing/store_adapter.dart`
- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`
- `test/entitlement_test.dart`

**Acceptance**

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

### `E5-T2` — Present eligible trials and restore subscriptions

**Task** `E5-T2` · **Depends on** `E5-T1`, `E4-T3` · **Priority** `p0`

**Do**

Build one paywall with weekly, monthly and yearly plans. Display store-supplied billing price and eligible seven-day trial, renewal and cancellation terms before confirmation. Provide Restore and Manage, and keep local records and deletion accessible. Initial no-network or a canceled checkout returns a retryable state. Apply the same gate to direct share intents and the main app without consuming queued work on denial.

**Files**

- `lib/billing/paywall_page.dart`
- `lib/main.dart`
- `lib/platform/share_inbox.dart`
- `test/paywall_test.dart`

**Acceptance**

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

### `E5-T3` — Exercise accessible end-to-end scanner flows

**Task** `E5-T3` · **Depends on** `E5-T2` · **Priority** `p1`

**Do**

Drive the exported ScannerApp using fixture capture/gallery/billing ports, and the real local file repository on device. Exercise both a QR image with multiple known results and durable duplicate handling before export, then entitlement loss. Run accessibility guidance tests at narrow and tablet widths, ordinary and enlarged text, both themes, reduced motion and visible focus. Keep runtime camera quality and screen-reader passes on physical devices in the launch checklist.

On Windows, use the bootstrapped `.github/workflows/ios-native.yml` workflow with lane `ios-flow`. Stage only this task's files and follow the reviewed candidate push procedure in blueprint §10. Set `QRSCANNER_IOS_RUN_ID` after a successful run, then execute the same Verify command locally to match the run to this source before checkpointing.

**Files**

- `integration_test/scanner_flow_test.dart`
- `test/accessibility_test.dart`

**Acceptance**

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

### `E5-T4` — Configure hosted build and signing workflows

**Task** `E5-T4` · **Depends on** `E5-T3` · **Priority** `p1`

**Do**

Create explicit Ubuntu Android and macOS iOS jobs using the pinned Flutter installer, clean-tree verification, an Android emulator and an iOS simulator. Verification receives no store secrets. Add a separate workflow-dispatch release job named `sign` under the private mirror's `store-release` environment. Put `if: ${{ github.event.repository.private == true }}` directly below `  sign:` in `release.yml` so the job can start only in a private repository. The job may use a platform matrix. Keep signing/product accounts and store submission manual release prerequisites. Add a no-credentials release self-test that verifies consistent file paths and missing-setting preflight. The upload safety checks refer to store submission. Private GitHub artifact retention happens only within the guarded job.

**Files**

- `.github/workflows/verify.yml`
- `.github/workflows/release.yml`
- `tool/release.ps1`
- `android/app/build.gradle.kts`
- `ios/Runner.xcodeproj/project.pbxproj`

**Acceptance**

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

### `E5-T5` — Prepare review metadata and launch checklist

**Task** `E5-T5` · **Depends on** `E5-T4` · **Priority** `p1`

**Do**

Prepare original listing copy and screenshot shot list, public privacy/terms text, reproducible review instructions and store declarations. Declare account-free local processing, SDK purchase processing, explicit browser lookups, accessibility and device permissions accurately. Note the ongoing support path and owner steps for actual screenshots, localized pricing, legal review, TestFlight/Play closed testing and signed submission. Local fixtures remain offline.

**Files**

- `docs/store/listing.md`
- `docs/store/privacy.md`
- `docs/store/terms.md`
- `docs/store/review.md`
- `test/store_metadata_test.dart`

**Acceptance**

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


## Epic acceptance

Every task in this epic is marked done only after its stated behavior has passed the exact corresponding verify array and it has a scoped checkpoint tag. The combined commands are:

```powershell
flutter test test/entitlement_test.dart
flutter test test/paywall_test.dart
flutter test test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check AndroidFlow
pwsh -NoProfile -File tool/verify.ps1 -Check IosFlow
pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild
pwsh -NoProfile -File tool/release.ps1 -Platform Android -SelfTest
pwsh -NoProfile -File tool/release.ps1 -Platform iOS -SelfTest
flutter test test/store_metadata_test.dart
```

## Pitfalls

Store-owned eligibility and quoted localized billing amount are decisive. Keep simulator CI, physical testing, signing and store submission separate. Avoid constructing a fake signed artifact to satisfy local self-test.

## Before moving on

- [ ] All tasks passed in order and the checkpoint tags exist.
- [ ] Prior gates remain valid. Any native gate ran on its designated lane.
- [ ] The produced interfaces in this epic are available to the dependent task files.

## Precedence

`tasks.json` governs graph, status and verify commands. This epic governs implementation detail. Acceptance wording matches the task array.
