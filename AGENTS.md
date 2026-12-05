# Flutter QR Scanner

Build a private, camera-first QR and barcode scanner for iOS and Android with offline decoding, local records and store-managed subscriptions.

## Graphify MCP

Use Graphify as the first tool for repository discovery. Start here when locating an implementation, tracing a call or dependency, assessing the impact of a change, or finding related tests.

1. **Target BetaApp.** Pass `repository_id="anthracitelabs-za/BetaApp"` to repository queries. If Graphify cannot resolve the repository, use `list_repositories` to check access and indexing.
2. **Ask the smallest question that moves the task forward.** Use `graphify_find` to locate a symbol and `graphify_node` for its details. Use `query_graph` to understand a flow, `graphify_callers` for direct callers, and `graphify_trace` for a path between symbols. Use `graphify_imports_exports` for file dependencies, `graphify_impact` for affected code, and `graphify_tests_for` for linked tests.
3. **Check freshness and coverage.** Compare the result’s `commitSha` with `git rev-parse HEAD`. Use complete results directly when the commits match and the relevant files have no local edits. Read the current source when the graph predates changes, coverage is partial, a match is semantic, or the result is empty. If the indexed commit is available locally, use `git diff --name-only <graph-commit> HEAD` to identify files that differ between the two revisions. Check working-tree changes separately with `git status --short`.
4. **Continue locally when needed.** If Graphify is unavailable or BetaApp is unindexed, use `rg`, local source, and Git. Read the current implementation and nearby tests before editing. Use graph impact and linked tests to guide verification, then run the checks required by the blueprint task.

Keep decoded payloads, Wi-Fi credentials, signing material, and secrets out of remote queries and shared memory. Use Graphify’s read tools for normal repository work. Saving shared memory, publishing wiki pages, and changing the active workspace require authorization for that action.

## Other MCP tools

| When | What to use |
|---|---|
| Analyze Dart changes | Use Dart MCP `analyze_files` on the affected files. If the server is unavailable, use the analyzer from the pinned Flutter SDK. |
| Inspect or update a running Flutter app | Use Dart MCP `dtd` to discover and connect to the BetaApp session. Use `widget_inspector` for layout and rendering issues and `get_runtime_errors` for runtime failures. Follow `.agent/rules/flutter-hot-reload.md` to choose `hot_reload` or `hot_restart`. If no matching app is running or the call fails, report the live check as unverified and continue with the applicable Verify commands. |
| Verify Flutter, Dart, Firebase, or Android APIs | Read `.agents/skills/retrieving-developer-knowledge/SKILL.md` and use Google Developer Knowledge MCP. Use `search_documents` to locate API documentation, `get_documents` for exact signatures and examples, and `answer_query` for conceptual guidance. Check the guidance against the pinned SDK and dependencies. |
| Verify a third-party package API | Use Context7 when it covers the version resolved in `pubspec.lock`. Use the installed source or official package documentation when the available docs cover a different version. |
| Verify a PR or hosted build | Use GitHub tools to inspect the PR, workflow run, jobs, and logs. For native verification, confirm the successful run covers the candidate commit required by the blueprint and record the run in the checkpoint evidence. |

Use public API names or sanitized examples in documentation queries. The blueprint’s Verify commands and checkpoint requirements apply when MCP tools are available.

## Skills

Load the skills that match the task before implementing changes.

| Task | Skills |
|---|---|
| Resume a blueprint task | Use `$architect-next .architect/flutter-qr-scanner` to identify the task, its listed files, and its Verify commands. |
| Change Flutter UI or fix a layout | Use `flutter-build-responsive-layout` or `flutter-fix-layout-issues` as applicable. Use `flutter-add-widget-test` when the task requires component rendering or interaction coverage. Apply the design system below. |
| Change Dart logic, parsing, or validation | Use `dart-use-pattern-matching` where it simplifies typed payload parsing, `dart-add-unit-test` for required unit coverage, and `dart-run-static-analysis` when checking or resolving analyzer diagnostics. Review proposed fixes against the task scope. |
| Diagnose a runtime failure or verify a device flow | Use `dart-fix-runtime-errors` for live diagnosis and `flutter-add-integration-test` when the task calls for device flow coverage. |
| Change architecture or a trust boundary | Use `flutter-apply-architecture-best-practices` for changes across layers and `security-and-hardening` for untrusted input, permissions, stored data, or billing. Follow BetaApp’s architecture and privacy rules below. |
| Update workflows or record a checkpoint | Use `ci-cd-and-automation` for workflow changes and `git-workflow-and-versioning` for the checkpoint commit and tag. |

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
| Google and Flutter documentation | Repo skill [retrieving-developer-knowledge](.agents/skills/retrieving-developer-knowledge/SKILL.md) and the `google-developer-knowledge` server. Use official docs or the pinned SDK source when the server is unavailable. |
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

Flutter 3.50.1 and bundled Dart 3.14.0. Use Material UI, Navigator and ChangeNotifier. Android uses bundled ML Kit and Kotlin. iOS uses Vision, Swift Package Manager and a native ScanShare extension. SQLite uses sqflite, with sqflite_common_ffi for host integration tests. RevenueCat verifies subscription access. GitHub Actions runs Android on Ubuntu and iOS on hosted macOS. Pin sources are in the blueprint and dependency resolution is committed in `pubspec.lock`.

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

When editing a Dart file under `lib/`, read and follow `.agent/rules/flutter-hot-reload.md` for hot reload and hot restart.

For native paths inspect platform config and permissions before changing Android or iOS adapters. For `lib/billing/` and native entitlement handling, use the existing store adapter, refresh logic and expiry contract. For `lib/data/`, `lib/library/`, `lib/batch/` and `lib/exchange/`, maintain the SQL transaction, credential filtering, export and import boundaries. For workflows and `tool/`, preserve clean checkout behavior and approval gates.

## Non-negotiable

- Leave the camera decoded payload private unless the user explicitly copies, saves, shares or opens it.
- Keep Wi-Fi credentials out of logs, durable records, exports and diagnostics.
- Maintain unexpired verified access offline and preserve record reading, export and deletion after expiry.
- Keep the extension and main app in the same reconciled App Group. Set entitlements before signed build.
- Track the reference bundle under `blueprints/flutter-qr-scanner/`. Use `$architect-next .architect/flutter-qr-scanner` for local task progress and keep build artifacts and secrets out of source control.
- Finish every Verify command, fix any regression in previous gates and record a scoped checkpoint before updating task status.
- Treat Codex tool approvals as inherited. Scripts and this file grant no extra permissions.
