# Flutter QR Scanner

> **Current-checkout note:** This is a historical blueprint/reference snapshot. For BetaApp's active toolchain, verification and release policy, use the repository-root `AGENTS.md`, `README.md` and `docs/ci-cd.md`. The current app pins Flutter 3.50.2 / Dart 3.14.2 and uses consolidated `ci.yml` (no hosted virtual-device runs); older pins, workflow names and checkpoint commands below describe the historical bundle, not current CI. Preserve historical task/tag evidence; do not restore retired root workflows from this snapshot.

Build a private, camera-first QR and barcode scanner for iOS and Android with offline decoding, local records and store-managed subscriptions.

## Resuming in a new chat

- Work from the BetaApp repository root. Check `git status --short --branch` and recent commits and `step-*` tags to see what this checkout contains.
- Read the approved blueprint under `blueprints/flutter-qr-scanner/` and the current task's epic. Use `$architect-next .architect/flutter-qr-scanner` to resume. The local task tracker is ignored by Git, so a fresh checkout may have the implementation and checkpoints without the same task statuses. Check the files and verification evidence before recovering a task status.
- GitHub protects `main`. When asked to publish changes, push a task branch and open a pull request to `main`. Use the GitHub connector for pull requests and Git for pushing local commits and tags.

## Skills and tools

Use the skills and MCP tools exposed in the current chat. `codex mcp list` shows locally configured servers. Check the chat's tool inventory to see which tools are callable there.

| Work | Skill or tool |
|---|---|
| Blueprint design, review, and continuation | `architect`, `architect-brownfield`, `architect-audit`, `architect-next`, `architect-quick`, and `architect-refresh` |
| Flutter UI and verification | Dart and Flutter skills for widget tests, integration tests, static analysis, responsive layouts, and runtime debugging. Follow the repository's hot reload rule below. |
| Running Flutter apps | `dart-mcp-server` for app discovery, hot reload, and debugging when exposed. Use the pinned `dart` and `flutter` commands for repository verification. On the Nowa workstation, the SDKs are in `AppData/Local/Nowa/sdks` under the Windows user profile. |
| Google and Flutter documentation | The external `retrieving-developer-knowledge` skill and `google-developer-knowledge` server only if installed/exposed. The lockfile does not establish installation. Otherwise use official docs or the pinned SDK source. |
| Implementation and review | Agent skills for incremental implementation, test-driven development, debugging, code review, Git workflow, and CI/CD |
| Research and other connected work | Exa or web search for research, Context7 for library docs, and GitHub for repository work. ChatGPT Space, Google Drive, Gmail, Composio, Canva, Sites, desktop and browser controls, and document tools may also be available depending on the chat. |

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

Historical baseline: Flutter 3.50.1 and bundled Dart 3.14.0. For the current checkout use Flutter 3.50.2 and Dart 3.14.2 from the root installer. Use Material UI, Navigator and ChangeNotifier. Android uses bundled ML Kit and Kotlin. iOS uses Vision, Swift Package Manager and a native ScanShare extension. SQLite uses sqflite, with sqflite_common_ffi for host integration tests. RevenueCat verifies subscription access. GitHub Actions runs Android on Ubuntu and iOS on hosted macOS. Pin sources are in the blueprint and dependency resolution is committed in `pubspec.lock`.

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

When editing a Dart file under `lib/`, follow `.agent/rules/flutter-hot-reload.md` if present; otherwise use the pinned Flutter CLI.

For native paths inspect platform config and permissions before changing Android or iOS adapters. For `lib/billing/` and native entitlement handling, use the existing store adapter, refresh logic and expiry contract. For `lib/data/`, `lib/library/`, `lib/batch/` and `lib/exchange/`, maintain the SQL transaction, credential filtering, export and import boundaries. For workflows and `tool/`, preserve clean checkout behavior and approval gates.

## Non-negotiable

- Leave the camera decoded payload private unless the user explicitly copies, saves, shares or opens it.
- Keep Wi-Fi credentials out of logs, durable records, exports and diagnostics.
- Maintain unexpired verified access offline and preserve record reading, export and deletion after expiry.
- Keep the extension and main app in the same reconciled App Group. Set entitlements before signed build.
- Track the reference bundle under `blueprints/flutter-qr-scanner/`. Use `$architect-next .architect/flutter-qr-scanner` for local task progress and keep build artifacts and secrets out of source control.
- Finish every Verify command, fix any regression in previous gates and record a scoped checkpoint before updating task status.
- Treat Codex tool approvals as inherited. Scripts and this file grant no extra permissions.

## Shared-image refactor bundle

Build from BetaApp root on a scoped branch from baseline `bc5e738ff41f24de7fedf9c37e488beac6a65b03`. Read `blueprints/shared-image-flow/blueprint.md` and the task's epic. Use the non-clobbering initialization in §19.6 and resume with `$architect-next .architect/shared-image-flow`. Keep `.architect/flutter-qr-scanner` and the original bundle unchanged. The current root instructions above remain in force.

The change covers shared-image view-model extraction, wiring and parity tests, plus a baseline formatting-only correction in `lib/billing/entitlement.dart` for the existing Core gate. Maintain the same Android/iOS inbox protocol, SQLite schema, native layers, entitlement behavior, UI and lockfile. Keep all task evidence at its scope. Final checkpoint audit for this bundle uses the command below. The original checkpoint verifier continues to serve the original bundle.

```powershell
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
