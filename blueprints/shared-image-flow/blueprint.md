# BetaApp Shared-Image Flow — Blueprint

> **Current-checkout note:** This is a historical blueprint/reference snapshot. For BetaApp's active toolchain, verification and release policy, use the repository-root `AGENTS.md`, `README.md` and `docs/ci-cd.md`. The current app pins Flutter 3.50.2 / Dart 3.14.2 and uses consolidated `ci.yml` (no hosted virtual-device runs); older pins, workflow names and checkpoint commands below describe the historical bundle, not current CI. Preserve historical task/tag evidence; do not restore retired root workflows from this snapshot.

Approved scope: behavior-preserving extraction of shared-image orchestration in the existing Flutter app. Target repository: BetaApp. Baseline tracked commit: `bc5e738ff41f24de7fedf9c37e488beac6a65b03`. Deliverable: three-task brownfield bundle.

## 1. Project Overview & Non-Goals

### Current state

BetaApp serves Android and iOS users who scan and manage QR and barcodes. `_SharedScannerHomeState` in `lib/main.dart` owns the UI, native inbox entry events, entitlement checks, iOS receipt coordination, manual Android saves, and result selection. Existing inboxes serialize drains and handle acknowledgement. The library owns durable records and iOS deduplication.

### Target state

A constructor-injected `ChangeNotifier` in the scanner feature owns the shared-image flow and exposes an immutable snapshot. The existing widget hosts the flow and handles app lifecycle, scanner navigation, and snackbars. Characterization tests capture old behavior before switching the widget. Success is observable through the task tests and existing Core and device gates.

| Non-goal | Interface held constant |
|---|---|
| CSV exchange, camera capture, batch flows, entitlement policy and release features | Scanner and entitlement constructor interfaces and existing export limits |
| Native changes or permission changes | Android and iOS MethodChannel names, methods, callback names, staging format, file limits, and App Group |
| Data or dependency migration | SQLite schema, storage paths, transaction semantics, dependency manifest and lockfile |
| Visual redesign or route and copy changes | Existing screen, labels, controls, routes and navigation behavior |
| New external services or telemetry | Existing environment variables, signing and billing integrations, privacy and analytics behavior |

## 2. Tech Stack

| Layer | Existing choice | Authority |
|---|---|---|
| Client (historical baseline) | Flutter 3.50.1 and bundled Dart 3.14.0; current checkout 3.50.2 / 3.14.2 | `AGENTS.md`, SHA-256-checked installer in `tool/install-flutter.ps1` |
| UI and state | Material UI, Navigator, ChangeNotifier | `pubspec.lock`, `lib/main.dart`, `lib/batch/batch_controller.dart` |
| Device share access | Existing Kotlin Android bridge and Swift ScanShare extension | Checked-in `android/`, `ios/`, `lib/platform/share_inbox.dart` |
| Data | Local SQLite through sqflite and host FFI tests | `lib/data/scanner_database.dart`, `pubspec.lock` |
| Verification | PowerShell 7.3+, Flutter test, GitHub Actions on Ubuntu and macOS | `tool/verify.ps1`, `.github/workflows/verify.yml` |

The existing toolchain and graph are retained. The design introduces no package or platform API requirements.

## 3. Directory Structure

### Delta

```text
lib/main.dart                                    edit in Step 3
lib/scanner/shared_image_flow_view_model.dart     add in Step 2
test/shared_image_flow_test.dart                  add in Step 1, extend in Step 3
lib/billing/entitlement.dart                     formatting-only correction in Step 1
test/shared_image_flow_view_model_test.dart       add in Step 2
blueprints/shared-image-flow/                     approved bundle and workspace snapshots
.architect/shared-image-flow/                       ignored builder progress initialized before Step 1
```

Existing references are `lib/platform/share_inbox.dart`, `lib/library/library_repository.dart`, `lib/data/share_receipt_writer.dart`, `lib/scanner/gallery_decoder.dart`, and `lib/scanner/capture_port.dart`. The files stay in their existing locations. Each task lists its complete source write scope. Step 1 formats an existing line in `lib/billing/entitlement.dart` because the unchanged Core gate checks formatting across `lib/`. Billing behavior stays fixed.

## 4. Data Model

### Delta

Persistent entity, key, index, foreign-key, SQL, seed-data and migration delta is empty. Android keeps saving explicitly selected captures with `HistorySource.share` via `LibraryRepository.saveExplicit`. iOS passes the existing `IosSharedResult` to `LibraryRepository.recordIosEnvelope`; the receipt and its history rows retain the existing transaction and deduplication semantics.

The in-memory snapshot exposes `bool allowed`, `List<Capture>? captures`, `Capture? selected`, and `Set<Capture>` values for `saved` and `saving`. Copy each collection into an unmodifiable value on publication so earlier snapshots remain stable. A null list means the normal scanner, and an empty list means the existing shared-image empty state. Preserve Capture identity, ordering and raw values.

## 5. API Design

### Interfaces held constant

| Boundary | Existing contract |
|---|---|
| Native share channel | `dev.scanner.qrscanner/share`; Android uses `takeSharedImages`, native `sharedImagesAvailable`, and `acknowledgeShare`; iOS uses `takeSharedResults` and `acknowledgeShare` |
| Android input | Previously staged absolute paths, event keys and typed errors consumed by `ShareInbox` |
| iOS input | Explicitly saved envelopes, validated captures, and event-key receipt deduplication through `IosShareInbox` |
| Data | `LibraryRepository.recordIosEnvelope`, `saveExplicit`, `Capture`, SQL and storage paths |
| App | `ScannerApp` and entitlement constructors, route behavior, UI copy, verification inputs and existing environment variables |
| Adjacent features | Existing camera capture, CSV export/import including limits, payment, and native interfaces |

### Delta

`SharedImageFlowViewModel` takes named parameters `platform: TargetPlatform`, `decodeImage: GalleryDecode`, `library: LibraryRepository`, `hasAccess: bool Function()`, `onImportFailure: void Function(ShareImportFailure)`, `onSaveFailure: VoidCallback`, and optional `channel: MethodChannel` defaulting to `androidShareChannel`. It exposes `snapshot`, `Future<void> drain()`, `void accessChanged()`, `void select(Capture capture)`, `void clearSelection()`, `void clearResults()`, `Future<void> save(Capture capture)`, and lifecycle disposal. The model publishes through `ChangeNotifier` and reports typed errors through the injected callbacks. `drain` gates access at the existing native and model touchpoints. Callers continue to supply the platform-specific gallery decoder and explicit save action.

## 6. Frontend Architecture

`ScannerApp` builds the existing shared-image host on Android and iOS. The host creates and disposes the view model, forwards cold launch, resume, Android warm-share signal and entitlement events, and renders the snapshot using `ListenableBuilder`. Keep `GalleryDecoder` construction in the host so camera and share continue to use one decoder. A blocked or absent shared result renders the current scanner home, an empty result list renders the existing empty-state label, and a selected capture renders `ResultPreview`. The widget handles post-frame error display, navigation and styling. Platform services and durable writes remain outside render. Races are tested through controlled completion and fake native events.

## 7. Design System

Reuse `lib/theme/scanner_theme.dart`, Material UI, the existing 640 dp shared-list constraint, spacing, typography, reduction-of-motion policy, and colors recorded in the root `AGENTS.md`. Keep the existing shared-image labels, back navigation, button states, and error messages. Visual parity is the design choice.

## 8. Authentication & Authorization

The app has no new user/account layer. Existing entitlement access is read live; blocked shares stay queued, and an access transition to allowed triggers the existing drain. Maintain the access check before and after receipt and decode steps as implemented by the inboxes. Persisted iOS receipts remain the authority for duplicates. Native permissions and App Group configuration are held constant.

## 9. BUILD ORDER

Run the listed verification commands in order from the BetaApp root. Record one scoped commit and tag after every verification command exits zero, then use the local progress file with `$architect-next`. Required files are a strict allowlist. Task descriptions, acceptance and commands are repeated in the epic.

| Step | Task | Checkpoint |
|---|---|---|
| 1 | `E1-T1` | `step-01-shared-image-characterization` |
| 2 | `E1-T2` | `step-02-shared-image-view-model` |
| 3 | `E1-T3` | `step-03-shared-image-view-wiring` |

#### Step 1 — Characterize shared-image delivery

**Task** `E1-T1` · **Depends on** nothing · **Priority** `p0`

**Do**

Write the exact Dart file in the [E1-T1 epic task](epics/01-shared-image-flow.md#e1-t1--characterize-shared-image-delivery) to `test/shared_image_flow_test.dart`. It characterizes the current Android cold and resumed shared-image UI with platform channel fakes, an injected decoder, and no staged-image I/O. Run `dart format lib/billing/entitlement.dart` before verification. The pinned formatter corrects a single existing line at line 153 so the unchanged Core gate can pass. Preserve billing behavior and the existing tests.

**Files**

- `test/shared_image_flow_test.dart`
- `lib/billing/entitlement.dart`

**Done when**

- [ ] WHEN ScannerApp starts with one queued Android share ticket THE SYSTEM SHALL show its decoded capture once and acknowledge its event key once
- [ ] WHEN the Android app resumes and the inbox returns the original ticket and one new ticket THE SYSTEM SHALL show both distinct captures once and acknowledge each event key exactly once

**Verify**

```powershell
flutter test test/shared_image_flow_test.dart
flutter test test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart test/scanner_database_test.dart
dart format --output=none --set-exit-if-changed lib/billing/entitlement.dart test/shared_image_flow_test.dart
```

**Checkpoint**

```powershell
git add -- 'test/shared_image_flow_test.dart' 'lib/billing/entitlement.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T1 Characterize shared-image delivery' -- 'test/shared_image_flow_test.dart' 'lib/billing/entitlement.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-01-shared-image-characterization'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

#### Step 2 — Extract the shared-image flow view model

**Task** `E1-T2` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Create `SharedImageFlowViewModel extends ChangeNotifier` and `SharedImageFlowSnapshot` in `lib/scanner/shared_image_flow_view_model.dart`. Inject the platform, `GalleryDecode`, `LibraryRepository`, live access callback, optional share `MethodChannel` defaulting to `androidShareChannel`, and typed import- and save-failure callbacks. Keep `ShareInbox` and `IosShareInbox` as the Android/iOS queue authorities. Snapshot fields are live access, a nullable unmodifiable capture list, selected capture, unmodifiable saved and saving sets. Implement `drain`, `accessChanged`, `select`, `clearSelection`, `clearResults`, `save`, and `dispose`. Keep storage and access interactions out of the widget. Coalesce saves of the same capture while writing; publish only when the capture still belongs to the active results. `clearResults` resets list, selection and saved set while retaining in-flight save bookkeeping. Handle the same `PlatformException` and `MissingPluginException` drain failures. Keep Android's live entitlement predicate for native acknowledgement timing and suppress callbacks to disposed presentation. Keep the iOS alive-and-allowed predicate and receipt write before ACK; an already committed receipt still deduplicates on the retry. Recheck current access after each existing asynchronous boundary and preserve the current iOS rule that a duplicate receipt produces no visible entry. Unit-test actual inbox routing with one mock channel and controlled completers for the write/disposal paths. Avoid backend, framework, or dependency changes. The production widget switches in Step 3.

**Files**

- `lib/scanner/shared_image_flow_view_model.dart`
- `test/shared_image_flow_view_model_test.dart`

**Done when**

- [ ] WHEN a share drain is requested with access disabled THE SYSTEM SHALL leave the native queue unread and publish the blocked state
- [ ] WHEN access changes from disabled to enabled THE SYSTEM SHALL drain the queued shares through the existing inbox and expose an immutable snapshot
- [ ] WHEN access is revoked while an iOS receipt write is pending THE SYSTEM SHALL leave the ticket unacknowledged and keep the completing receipt out of the active result snapshot
- [ ] WHEN two save requests target the same capture before the first finishes THE SYSTEM SHALL perform one library save and make its completion visible in the snapshot
- [ ] WHEN a pending callback finishes after the view model is disposed THE SYSTEM SHALL avoid publishing state and emitting presentation errors

**Verify**

```powershell
flutter test test/shared_image_flow_view_model_test.dart
flutter test test/shared_image_flow_test.dart test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/scanner/shared_image_flow_view_model.dart' 'test/shared_image_flow_view_model_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T2 Extract the shared-image flow view model' -- 'lib/scanner/shared_image_flow_view_model.dart' 'test/shared_image_flow_view_model_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-02-shared-image-view-model'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

#### Step 3 — Connect the scanner view to the view model

**Task** `E1-T3` · **Depends on** `E1-T2` · **Priority** `p0`

**Do**

In `_SharedScannerHomeState` in `lib/main.dart`, construct one view model for the State's existing owners and inject the same `GalleryDecode` used by scanner home. Move access, queue transitions, result selection, save state, and repository orchestration into the model. Keep the widget's app lifecycle and method-channel registration, post-frame entry drain and snackbar timing, dialog text, `PopScope`, routes, and visuals. Forward lifecycle/access/platform events to commands, render the one immutable snapshot through `ListenableBuilder`, and remove widget listeners and handlers before disposing the model. Keep the existing Save button visibility predicate from `parseCapture`, disabled state, native iOS Saved presentation, error text, and back routing. Add route assertions to the Step 1 widget test using the existing `Back to codes` and `Back to scanner` labels. The scanner camera receives the same decoder instance. Finish with the repository Core gate; device gates in §20.1 verify the same final commit.

**Files**

- `lib/main.dart`
- `test/shared_image_flow_test.dart`

**Done when**

- [ ] WHEN an Android shared capture is selected then the user returns to the list THE SYSTEM SHALL show the preview then the same capture list with its leading zeros intact
- [ ] WHEN the user returns from shared results to the scanner THE SYSTEM SHALL clear the displayed queue and selection and render the original scanner route
- [ ] WHEN the native iOS inbox delivers a previously saved envelope THE SYSTEM SHALL persist it before acknowledgement and present its result as Saved

**Verify**

```powershell
flutter test test/shared_image_flow_test.dart test/shared_image_flow_view_model_test.dart test/ios_share_application_test.dart test/app_shell_test.dart test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
```

**Checkpoint**

```powershell
git add -- 'lib/main.dart' 'test/shared_image_flow_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T3 Connect the scanner view to the view model' -- 'lib/main.dart' 'test/shared_image_flow_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-03-shared-image-view-wiring'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

This is a behavior-preserving source refactor. Step 3 integrates the view model into the existing widget. Steps 1 and 2 remain separately revertible.

## 10. Environment Setup

Use the existing BetaApp checkout containing the original Flutter bundle and this change bundle. Use PowerShell 7.3+ and the `flutter` and `dart` binaries from the pinned SDK. On the Nowa workstation use the existing SDK in `AppData/Local/Nowa/sdks/flutter/bin`. On CI retain the existing SHA-256-checked `tool/install-flutter.ps1`. No account, signing credential, external service or runtime environment variable is added to the refactor. The original `.architect/flutter-qr-scanner` progression remains separate.

| Existing setting | Required by | Provisioning |
|---|---|---|
| SDK on PATH and Git identity | Bootstrap and the build steps | Existing SDK and Git configuration. Register a Git author in the usual checkout configuration before committing. |
| `ANDROID_HOME` or `ANDROID_SDK_ROOT` | Final Android gate | Use the repository Android SDK prerequisites and `pwsh -NoProfile -File tool/start-emulator.ps1`; CI provisions the dedicated API 36 AVD. |
| `DEVELOPER_DIR` | Final iOS gate | Use the repository macOS lane with Xcode 26.5 and a booted simulator; existing workflow provisions it. |
| `QRSCANNER_TEST_MODE` | Device fixture | The existing verifier passes the compile-time flag for fixture debug builds. |

### Bootstrap

Run from the target root. The checked-in bootstrap delegates to the original bundle, creates its existing local state as needed, and restores the committed dependency graph. The bootstrap is noninteractive on a populated checkout and safe to run twice.

```powershell
pwsh -NoProfile -File tool/bootstrap.ps1
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
```

The optional workspace restore and the new tracker initialization are in §19.6. The existing checkout already owns the complete Flutter manifest and lockfile.

## 11. Dependencies

| Package or tool | Pin | Installed by and provenance |
|---|---|---|
| Flutter / Dart (historical baseline) | 3.50.1 / 3.14.0; current checkout 3.50.2 / 3.14.2 | Existing `tool/install-flutter.ps1` checks the published Flutter archive SHA-256 and installed version, and its archive supplies Dart. |
| material_ui | 1.12.0 | Existing bootstrap locked restore from the checked-in `pubspec.lock` hosted entry and its SHA-256. |
| mobile_scanner | 7.5.0 | Existing bootstrap locked restore from the checked-in `pubspec.lock` hosted entry and its SHA-256. |
| sqflite / sqflite_common_ffi | 2.4.6 / 2.4.7 | Existing bootstrap locked restore from the checked-in `pubspec.lock` hosted entries and their SHA-256. |
| flutter_test / integration_test | SDK-provided | The same pinned Flutter SDK contributes these direct dev dependencies, resolved by bootstrap. |

This change retains the previously validated manifest, lockfile, dependency overrides, and source provenance. No new pin or upgrade is proposed.

## 12. Deployment Strategy

Use the existing pull request and Android/iOS GitHub Actions workflow. Build on a separate task branch from the baseline; protected `main` receives changes only through the established review route. Roll back with a normal revert of the wiring commit, then the controller and tests as needed, newest first, using the checkpoint tags to identify commits. Rollback changes no database or native format and needs no data repair. The named triggers, secrets, release profiles and distribution channels stay in the current workflow.

## 13. Testing Strategy

Step 1 characterizes the actual `ScannerApp` route with synthetic Android cold and resume shares; existing native channel mocks verify typed failures and ACK retry, existing iOS application tests verify receipt-before-ACK, and the receipt/database tests exercise the actual SQLite transaction with FFI. Step 2 tests the standalone model's access, immutable snapshots, duplicate save, and disposal with deterministic fakes and completers. Step 3 checks selection, back navigation, original accessibility tests, and all host tests via Core. Run Android and iOS gates for the final commit. Keep test fixture data local to each case and restore the binding's platform, lifecycle and handlers. Use test names to verify the failure or edge case directly.

## 14. Security & Secrets

Preserve all validation in native staging, typed inbox decoding and QR payload saving. Android URIs remain owned by the native bridge. Existing size/pixel bounds and cleanup remain authoritative, and Wi-Fi credentials stay out of durable history and logs. The view model receives only the same in-memory captures and library access identity as before. Add no token, secret, remote logging or persistence. Test examples use synthetic values.

## 15. Accessibility

Retain the existing text, button semantics, focus/navigation ordering, result preview and layout at large text via the current widget structure. Verify with early selection/back widget coverage and the existing `test/accessibility_test.dart`. Native assistive-device acceptance remains part of the existing owner release process.

## 16. Observability & Cost

Use existing typed in-app import errors and local verification output. Keep the post-frame error notification timing on cold start. No telemetry, external endpoint, process, or recurring cost is added. Retain the same drain serialization, decoder lifetime, and acknowledgement behavior.

## 17. Model Routing

NOT APPLICABLE — the scanner flow uses the current deterministic decoders and calls no model service.

## 18. Skills to Use During Build

Use the installed `$architect-next` skill with the local progress directory and the repository Flutter, architecture and testing guidance in root `AGENTS.md`. The analyzer and existing tests are the fallback when a Flutter MCP capability is unavailable. No plugin installation is a prerequisite.

## 19. Agent Workspace

### 19.1 Canonical AGENTS.md

The complete Codex-native agent instructions are in `workspace/AGENTS.md`. They retain the root project instructions and append this change's task-specific guidance. Review and merge the addition if someone has edited the root instructions locally.

### 19.2 Entry point

The target checkout's `AGENTS.md` remains the single agent entry point. Read it and the task's epic before authoring a checkpoint.

### 19.3 Command and approval inventory

Run every command from BetaApp root. Codex inherits shell, network, and publication permissions from the current session. These examples confer no permission.

```powershell
pwsh -NoProfile -File tool/bootstrap.ps1
pwsh -NoProfile -File tool/install-flutter.ps1
pwsh -NoProfile -File tool/start-emulator.ps1
dart format lib/billing/entitlement.dart
flutter test test/shared_image_flow_test.dart
flutter test test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart test/scanner_database_test.dart
dart format --output=none --set-exit-if-changed lib/billing/entitlement.dart test/shared_image_flow_test.dart
flutter test test/shared_image_flow_view_model_test.dart
flutter test test/shared_image_flow_test.dart test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart
flutter test test/shared_image_flow_test.dart test/shared_image_flow_view_model_test.dart test/ios_share_application_test.dart test/app_shell_test.dart test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
pwsh -NoProfile -File tool/verify.ps1 -Check Android
pwsh -NoProfile -File tool/verify.ps1 -Check iOS
pwsh -NoProfile -File blueprints/shared-image-flow/workspace/tool/verify-shared-image-checkpoints.ps1
git diff --check
```

### 19.4 Project skills

No change-specific skill is emitted. Use the repository's existing scoped skills where applicable.

### 19.5 Scoped rules

Apply the root `AGENTS.md` constraints to the literal scoped files in each task, and follow `.agent/rules/flutter-hot-reload.md` if present when editing Dart files under `lib/`; otherwise use the pinned CLI. Preserve the original toolchain and staging rules.

### 19.6 Verify-critical config and local infrastructure

| Artifact | Origin and resolution | Bundle-path handling |
|---|---|---|
| `pubspec.yaml`, `pubspec.lock` | Tracked checkout owns the single dependency manifest and resolution. `package:qrscanner/...` resolves to `lib/` through Flutter's generated `.dart_tool/package_config.json`. App, tests and analyzer use this same config. | Pub restore selects the manifest and lockfile in the command's BetaApp working directory. |
| `analysis_options.yaml` | Tracked analyzer configuration is authoritative. | `analyzer.exclude` includes `blueprints/**`. |
| `dart_test.yaml` | Tracked Flutter host-test discovery configuration is authoritative. | `paths` selects `test`. Device tests are explicit targets. |
| `.gitignore` | Checkout selects tracked bundles and ignores local tracker state. | The allowlist makes this bundle visible to Git. The tracker stays ignored. |
| `tool/bootstrap.ps1`, `tool/install-flutter.ps1`, `tool/start-emulator.ps1`, `tool/verify.ps1`, `.github/workflows/verify.yml` | Baseline snapshots supplied in `workspace/`. The real commands use the tracked root files and the original bundle, including its canonical bootstrap/Swift fixture. The existing workflow is the source for native SDK and simulator settings. | Core formats explicit root paths `lib/`, `test/` and `integration_test/`. Scripts use named files and tools. GitHub Actions discovers root workflow files. |
| `tool/ci-maven-central.init.gradle`, `tool/ios-share-fixture.swift`, `integration_test/scanner_flow_driver.dart` | Existing checkout prerequisites for hosted Android dependency resolution, iOS native fixture compilation, and Android integration test recovery. The original bundle's Swift fixture and bootstrap also remain required. | The workflow and verifier reference explicit checkout paths for these files. |
| `workspace/tool/verify-shared-image-checkpoints.ps1` | New final-gate script stays within this bundle. It compares the ignored tracker against `tasks.json`, inspects reachable tag commits, and requires the task allowlists. | Reads two exact task paths and local Git metadata. |
| Fixtures | Synthetic captures in the Step 1 and 2 tests. Existing DB and native fixtures stay in their tracked locations. | Test runners and the native compiler use explicit fixture locations. |

#### Resolution convention matrix

| Surface | Resolution | Authority |
|---|---|---|
| App compilation and analysis | `package:qrscanner/...` resolves to `lib/`. Flutter, SDK imports, and package dependencies resolve from the same generated package config. | Root `pubspec.yaml`, pinned SDK, `.dart_tool/package_config.json` |
| Host and native test entry points | Resolve the same Dart package imports as the app. Explicit Flutter test targets are under `test/`. The device target stays under `integration_test/`. | Root `dart_test.yaml` and `tool/verify.ps1` |
| Bootstrap, shell gates, and tracker | Relative paths resolve from BetaApp root except the existing bootstrap's script-relative delegation. The checkpoint gate reads the canonical and ignored progress copies. | §10, §19.3, and §20.1 |

#### Cross-artifact value reconciliation

| Literal value | Authority | Reconciled surfaces | Compared |
|---|---|---|---|
| Historical Flutter `3.50.1`, Dart `3.14.0` | Original baseline; current root installer and `AGENTS.md` now specify 3.50.2 / 3.14.2 | Historical §2, §11 and epic Stack | Historical only; not a current toolchain check |
| `material_ui 1.12.0`, `mobile_scanner 7.5.0`, `sqflite 2.4.6`, `sqflite_common_ffi 2.4.7` | Tracked lockfile | §2, §11 and workspace lockfile snapshot | Yes |
| `E1-T1`, `E1-T2`, `E1-T3` with `step-01-shared-image-characterization`, `step-02-shared-image-view-model`, `step-03-shared-image-view-wiring` | Canonical `tasks.json` | §9 step map and task blocks, epic task blocks, scoped file/verify/acceptance arrays, final checkpoint verifier | Yes |
| `blueprints/shared-image-flow/tasks.json`, `.architect/shared-image-flow/tasks.json` | Canonical task graph and verifier | §19.6 initialization, workspace instructions and final checkpoint verifier | Yes |
| `test/shared_image_flow_test.dart`, `test/shared_image_flow_view_model_test.dart`, `integration_test/scanner_flow_test.dart` | §9 write scope and current device gate | §3, §9, §13, §19.3, epic task blocks and root device verifier | Yes |
| `qrscanner-ci`, `emulator-5554`, Android API `36`, Xcode `26.5` | Root startup script, verifier and workflow | §10 and workspace snapshots | Yes |

No verify command reads a golden file or pre-authored byte fixture. Synthetic capture strings are semantic assertions in the tests.

If a verify config is missing, review the corresponding snapshot before using this non-clobbering restore. The bootstrap does not need it on a complete checkout. Preserve root `AGENTS.md` using the merge instructions above. The checkpoint verifier runs at its bundle path.

```powershell
$workspace = (Resolve-Path -LiteralPath 'blueprints/shared-image-flow/workspace').Path
$root = (Get-Location).Path
foreach ($file in (Get-ChildItem -LiteralPath $workspace -File -Recurse -Force)) {
    $relative = [IO.Path]::GetRelativePath($workspace, $file.FullName).Replace('\', '/')
    if ($relative -in @('AGENTS.md', 'tool/verify-shared-image-checkpoints.ps1')) { continue }
    $destination = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $destination)) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        Copy-Item -LiteralPath $file.FullName -Destination $destination -ErrorAction Stop
    }
}
```

Initialize the local progress bundle before the first task. Running this again leaves the task statuses alone.

```powershell
$root = (Get-Location).Path
$bundle = Join-Path $root 'blueprints/shared-image-flow'
$tracker = Join-Path $root '.architect/shared-image-flow'
foreach ($entry in @('tasks.json', 'blueprint.md', 'epics/01-shared-image-flow.md')) {
    $destination = Join-Path $tracker $entry
    if (-not (Test-Path -LiteralPath $destination)) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        Copy-Item -LiteralPath (Join-Path $bundle $entry) -Destination $destination -ErrorAction Stop
    }
}
```

## 20. Acceptance Gate, Risks & Decision Log

### 20.1 Global acceptance gate

Rerun bootstrap from the populated BetaApp checkout and require exit zero. Run Core and the checkpoint checks in the target checkout. Run Android on the designated AVD and iOS on macOS with the designated simulator; the hosted `Verify BetaApp` Android and iOS jobs run these native commands against the final candidate. Keep the candidate commit identical in both jobs. Passing the host tests alone does not establish device verification.

```powershell
pwsh -NoProfile -File tool/bootstrap.ps1
pwsh -NoProfile -File tool/verify.ps1 -Check Core
pwsh -NoProfile -File tool/verify.ps1 -Check Android
pwsh -NoProfile -File tool/verify.ps1 -Check iOS
pwsh -NoProfile -File blueprints/shared-image-flow/workspace/tool/verify-shared-image-checkpoints.ps1
git diff --check
```

**Post-build launch checklist.** Use the existing owner-controlled release checklist for physical share-sheet testing and store distribution. This change needs no data migration, standalone service rollout or new credentials.

### 20.2 Risk register

| Risk | Signal | Mitigation |
|---|---|---|
| Lifecycle events change delivery or duplicate UI state | Cold or resume fixture displays extra entries or ACKs | Preserve serialized inbox owners; E1-T1 and E1-T3 test real widget wiring. |
| Entitlement changes race with an asynchronous receipt | Native ticket acknowledged after access loss or result published while blocked | Preserve live gate and receipt-first order; E1-T2 uses a controlled asynchronous receipt test. |
| View model sees a late callback after disposal | Notification or snackbar attempt after unmount | Remove widget listeners, gate UI publication on disposed state, and exercise delayed callbacks in E1-T2. |
| Extra work enters a behavior-only refactor | Native, schema, toolchain, UI text or adjacent features change | Task file allowlists, exact stage paths, scoped checkpoints and review. |

### 20.3 Decision log

| Decision | Reason | Revisit if |
|---|---|---|
| Extract only the host view model | Existing inbox and repository code already test the durable and native contracts. | A separately approved change needs a new native or data contract. |
| Separate bundle and ignored tracker | Original build tasks and checkpoints remain evidence of the completed app. | Track multiple approved refactors with an explicit integration plan. |
| Switch after baseline tests and standalone model checks | A small feature-local cutover supports code-only rollback with durable data held constant. | Behavior or interfaces change in a future design. |

### 20.4 What to build next

Finish the three tasks and verify the final candidate. A possible CSV exchange refactor needs separate scope approval.
