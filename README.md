# BetaApp — Developer onboarding

A privacy-first Flutter QR/barcode scanner for Android and iOS with offline decoding, explicit local records, QR creation, batch capture and store-managed subscriptions. This guide describes the current application, not the historical scaffold.

## Stack and entry points

| Area | Technology / location |
| --- | --- |
| App shell | Flutter 3.50.2 / Dart 3.14.2; lib/main.dart (ScannerApp), Material UI, Navigator, ChangeNotifier |
| Capture | lib/scanner/ — camera, gallery, typed payload parsing and shared-image view model |
| Native bridges | lib/platform/, android/app/src/main/, ios/Runner/, ios/ScanShare/ — Android ML Kit and iOS Vision |
| Storage | lib/data/scanner_database.dart — sqflite; library, batch and QR creation own repository/operation boundaries |
| Access | lib/billing/entitlement.dart and store_adapter.dart — RevenueCat, access leases |
| Presentation | lib/theme/scanner_theme.dart; feature pages under lib/ |
| Tests | test/ (unit/widget and FFI SQLite), integration_test/ (device flows), native Android/iOS fixtures |
| Tooling | tool/ (PowerShell 7.3+, Python); .github/actions/ and .github/workflows/ |

The architecture is a modular mobile application, not a web service. Native channels connect Flutter to platform capabilities; there is no first-party backend API in the application tree.

## Data flow

```mermaid
flowchart TD
    A[ScannerApp] --> B[Camera / gallery capture]
    A --> C[SharedImageFlowViewModel]
    A --> D[EntitlementController]
    B --> E[Typed payload parsing / result preview]
    C --> F[Platform share inbox]
    C --> G[LibraryRepository]
    E --> H[Explicit user action]
    H --> G
    G --> I[Private SQLite]
    A --> J[Batch / QR creation]
    J --> I
    D --> K[RevenueCat store adapter]
    F --> L[Android bridge / iOS ScanShare]
```

The shared-image path receives bounded native inputs, exposes immutable view-model snapshots and saves only on explicit action. Receipt acknowledgment follows committed persistence. Keep raw payloads out of billing, telemetry and unintended durable storage.

Graphify is useful for navigating the app shell, shared-image flow and database consumers. The initial onboarding graph was indexed at main commit 02df588d24578efdf4d81fdd8705202412f7cc80; compare the graph SHA to the current branch before relying on it. The initial AGENT base 439509d84bf1bea2cb5d4998bed138e98b229b27 differed only by deleted root documentation/task files. Direct source and tests remain authoritative.

## Getting started

From the repository root with PowerShell 7.3+:

```powershell
pwsh -NoProfile -File tool/install-flutter.ps1
# Put the installed Flutter SDK bin directory on PATH as directed by the installer.
pwsh -NoProfile -File tool/bootstrap.ps1
flutter test test/app_shell_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
```

Use JDK 21 for the Android hosted lane, appropriate Android SDK/NDK/CMake and Xcode 26.5 for the iOS hosted lane. Consult the tracked native configuration and composite actions for exact platform requirements. Do not use release signing secrets for development. No production data is needed.

## Common tasks

| Task | Entry point / check |
| --- | --- |
| Change scanner parsing | lib/scanner/payload.dart; flutter test test/payload_test.dart |
| Change shared-image handling | lib/scanner/shared_image_flow_view_model.dart; test/shared_image_flow_view_model_test.dart, test/shared_image_flow_test.dart, test/share_inbox_test.dart and iOS share application/receipt tests |
| Change persistence | lib/data/scanner_database.dart, lib/library/, lib/batch/; test/scanner_database_test.dart and affected feature tests |
| Change billing | lib/billing/; test/entitlement_test.dart and test/store_adapter_test.dart |
| Change UI/theme | lib/theme/scanner_theme.dart; test/accessibility_test.dart, test/app_shell_test.dart |
| Change native or release behavior | .github/workflows/ci.yml, .github/actions/github-android-build/action.yml, docs/ci-cd.md |
| Check release contracts | pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild |
| Check vendored Android picker | python3 tool/verify-vendored-picker.py; third_party/image_picker_android/BETAAPP_PATCH.md |

Dart files use snake_case, typed outcomes, injected ports and matching *_test.dart tests. Preserve explicit actions, SQL transactions, private storage, accessibility and verified entitlement behavior. See AGENTS.md for agent instructions.

## Current verification policy

[CI/CD and release evidence](docs/ci-cd.md) is authoritative: three CI jobs, no hosted virtual-device runs, exact-revision evidence and owner-reviewed physical-device release checks. [Remediation closeout](docs/remediation-closeout.md) includes historical evidence and the physical-device checklist. Historical blueprint commands and checkpoint tags are preserved for traceability; do not rebootstrap the application or recreate retired root workflows from those snapshots.

The root checkpoint verifier requires the original completed local Architect progress and reachable tags. Its tracked-file check reflects consolidated CI; it does not certify current release readiness. AndroidBoot/AndroidFlow/Android use the designated local emulator. iOS/IosFlow require macOS and the appropriate simulator; on non-macOS, IosHost/IosShare only accept a successful consolidated main push run matching the exact local tree through QRSCANNER_IOS_RUN_ID. A feature-branch run cannot satisfy that fallback. Physical-device checks remain separate.

## Agent tooling

[AGENTS.md](AGENTS.md) is the active root guidance. The two reference bundles in blueprints/ contain scoped historical instructions and task graphs. skills-lock.json records a pinned external developer-knowledge skill, but its implementation is not tracked in this checkout. Discover installed tools/skills at runtime; use official documentation or pinned SDK source otherwise. No external skill installation is required by onboarding. Repository skills: [`$betaapp-verify`](.agents/skills/betaapp-verify/SKILL.md) and [`$betaapp-privacy-review`](.agents/skills/betaapp-privacy-review/SKILL.md). Start a new Codex session in the checkout to confirm discovery. See [blueprint compatibility](docs/blueprint-compatibility.md) for historical baseline and current-checkout boundaries.

Work on scoped branches and use a PR to protected main when authorized. Do not mark checks passed until executed against the candidate.
