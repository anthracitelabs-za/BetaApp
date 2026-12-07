# Epic 03 — Result actions, creation and history

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

Typed results, explicit platform actions and local library tools are available.

| Field | Value |
|---|---|
| Epic | `03-results` |
| Tasks | `E3-T1`, `E3-T2`, `E3-T3`, `E3-T4` |
| Depends on | 01-foundation, 02-capture |
| Unlocks | 04-batch, 05-shipping |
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
android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt
ios/Runner/AppDelegate.swift
lib/create/qr_maker.dart
lib/create/qr_page.dart
lib/library/library_page.dart
lib/library/library_repository.dart
lib/main.dart
lib/platform/code_actions.dart
lib/scanner/camera_page.dart
lib/scanner/payload.dart
lib/scanner/result_page.dart
lib/theme/scanner_theme.dart
test/code_actions_test.dart
test/library_test.dart
test/payload_test.dart
test/qr_maker_test.dart
```

## Data model touched here

History and generated-code rows are device-local. Defaults are history capture off, system appearance and teal accent. A camera scan auto-saves only when capture is enabled. A user who explicitly saves one selected record or chooses Save to app in the share sheet has opted in for that record. Keep credential-bearing Wi-Fi data out of all durable rows, including if parsing reports an invalid Wi-Fi string.

## Contracts

| Interface | Behavior |
|---|---|
| `parseCapture(Capture capture) → ParsedPayload` | Provides `raw,format,kind,display,action,localCues,isSensitive`. Preserve raw and classify with strict validation. Export a plain-text type for an unsupported action |
| `CodeActions.perform(ParsedPayload, ActionChoice)` | Only after deliberate action. Native `dev.scanner.qrscanner/actions` method `performAction({kind,args})` returns `{status}` with completed, denied, unsupported or failed |
| `QrMaker.build(QrFormData) → QrArtifact` | Validated raw payload, read-only module grid and PNG renderer. File share through the OS |
| `LibraryRepository` | Capture opt-in, saveExplicit, search/favorite/delete and generated-code persistence backed by source tables |
| `ScannerApp` | Owns Flutter Navigator, routes, conditions and injected test ports |

Determine types using a strict allowlist. Plain URL requires an HTTP(S) URI with a valid authority and meaningful host. Show encoded host and the entire copyable raw link, then Open, and optionally search or share. Provide distinct local cues for HTTP, userinfo, punycode, an IP host and recognized shortening hosts such as `bit.ly`, `t.co` and `tinyurl.com`. Treat unknown URI schemes and malformed payloads as text. Recognize bare UPC/EAN and ISBN using symbology and checksum rules. Preserve original strings including leading zeros. Report aliases through a separately derived normalized lookup value. Capture coupon text as copy/search unless it meets the valid URL contract.

Recognize vCard and MeCard contact data, iCalendar events, `mailto:`, `sms:`, `tel:`, `geo:` and escaped ZXing-style `WIFI:` fields. Confirm platform actions. Use standard compose/add controllers or OS intents for text/phone/email/contact/calendar and browser/maps. Product, ISBN and price search opens an external browser with a percent-encoded query. Use Apple NEHotspotConfiguration for supported iOS networks and Android ACTION_WIFI_ADD_NETWORKS at API 30+. For denied/unsupported actions offer explicit copy or Settings. Add only the permission required by the native API in use.

The QR creator supports text, web, phone, SMS, email, geo, Wi-Fi, vCard and calendar. Give a Paste action that reads clipboard only on tap. Validate form fields before encoding. Use a QR ECC M and four-module white or light contrast quiet zone. Render a 1024 pixel square PNG with integer module scaling and centers aligned. Label invalid combinations. Save non-secret generated values and settings on explicit request. The library searches by bind parameters and stable 50-row pagination. Theme changes preserve exports. Each delete or clear action is explicit and scoped to the chosen records.

Color pairs are light/dark (#F7F8FA/#101622 background, #FFFFFF/#182231 surface, #182231/#F7F8FA text, #145E50/#60DEC3 primary, #224F8B/#ABCCFF secondary accent). The token source is `lib/theme/scanner_theme.dart`. Read the remaining design values from the canonical project instructions in `AGENTS.md`. Preserve visible focus, semantic labels and large system type.

## Tasks

### `E3-T1` — Classify payloads and show a safe result preview

**Task** `E3-T1` · **Depends on** `E2-T2`, `E2-T4` · **Priority** `p0`

**Do**

Normalize platform symbology aliases and parse raw payloads into explicit types without truncating raw values. Present a dedicated result view for a live selection or each gallery/share result. Put the actual encoded host and copyable URL above a user-initiated Open action. Flag deterministic locally observable cues. Treat unknown schemes as text. Use injectable results for route and widget tests.

**Files**

- `lib/scanner/payload.dart`
- `lib/scanner/result_page.dart`
- `lib/scanner/camera_page.dart`
- `lib/main.dart`
- `test/payload_test.dart`

**Acceptance**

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

### `E3-T2` — Implement confirmed platform code actions

**Task** `E3-T2` · **Depends on** `E3-T1`, `E2-T4` · **Priority** `p0`

**Do**

Use OS URL handling and typed platform contracts for browser, maps, dialer, SMS, email, contact creation, calendar event and Wi-Fi. For product, coupon and ISBN lookup create an explicit browser search action with a correctly encoded query. Use Android ACTION_WIFI_ADD_NETWORKS on API 30 and above, an older device fallback, and iOS NEHotspotConfiguration with user approval. Route denied, unavailable and unsupported cases to an explicit safe copy or Settings fallback, and never persist Wi-Fi secrets.

**Files**

- `lib/platform/code_actions.dart`
- `lib/scanner/result_page.dart`
- `android/app/src/main/kotlin/dev/scanner/qrscanner/MainActivity.kt`
- `ios/Runner/AppDelegate.swift`
- `test/code_actions_test.dart`

**Acceptance**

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

### `E3-T3` — Create and share typed QR codes

**Task** `E3-T3` · **Depends on** `E3-T1`, `E1-T2` · **Priority** `p0`

**Do**

Build form-driven text, URL, Wi-Fi, contact, calendar, location, email, SMS and phone creation and a user-tapped Paste input. Generate QR with barcode at ECC M, a four-module quiet zone, solid light background, and non-decorative modules. Export a real 1024 by 1024 PNG through the share sheet. Apply the QR/contrast color rules and use the local generated-code repository contract for explicitly saved non-secret records.

**Files**

- `lib/create/qr_maker.dart`
- `lib/create/qr_page.dart`
- `lib/main.dart`
- `test/qr_maker_test.dart`

**Acceptance**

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

### `E3-T4` — Add searchable history, favorites and themes

**Task** `E3-T4` · **Depends on** `E1-T2`, `E3-T1`, `E3-T3` · **Priority** `p0`

**Do**

Connect camera and share selections to the local repository, confirm History capture permissions in Settings, and persist themes, favorites, generated QR records and settings. Search parsed display text, raw known non-secret text, or code type with bound parameters. Show existing results after access expiry. Support single delete and confirmed Clear history with no export or network side effect.

**Files**

- `lib/library/library_page.dart`
- `lib/library/library_repository.dart`
- `lib/theme/scanner_theme.dart`
- `lib/main.dart`
- `test/library_test.dart`

**Acceptance**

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


## Epic acceptance

Every task in this epic is marked done only after its stated behavior has passed the exact corresponding verify array and it has a scoped checkpoint tag. The combined commands are:

```powershell
flutter test test/payload_test.dart
flutter test test/code_actions_test.dart
flutter test test/qr_maker_test.dart
flutter test test/library_test.dart
```

## Pitfalls

A local warning should communicate a property of the encoded URL. Format normalization never rewrites the user's source value. Avoid requesting broad contact/photo permissions before a person selects the corresponding action.

## Before moving on

- [ ] All tasks passed in order and the checkpoint tags exist.
- [ ] Prior gates remain valid. Any native gate ran on its designated lane.
- [ ] The produced interfaces in this epic are available to the dependent task files.

## Precedence

`tasks.json` governs graph, status and verify commands. This epic governs implementation detail. Acceptance wording matches the task array.
