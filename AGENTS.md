# AGENTS.md

Repository-specific instructions for Codex.

## Starting work

- Work from the BetaApp root. Inspect branch, exact HEAD, recent relevant commits/tags and working changes before editing. In connector-only sessions use GitHub; do not assume a local checkout.
- Consult [README.md](README.md) for onboarding, [docs/ci-cd.md](docs/ci-cd.md) for current verification/release policy and the relevant blueprint epic for feature contracts. Blueprint workspaces are historical snapshots, not instructions for the application root. Preserve their scoped instructions, existing checkpoints and Git-ignored Architect progress. Recover status from code, tags and exact-revision evidence, not deleted task documents.
- Use Graphify for code discovery and impact analysis when available: compare graph_stats commitSha with target HEAD; identify affected callers, dependencies and linked tests; verify stale or partial results against the actual branch. Graph edges are static evidence, not runtime coverage. Review the final diff.
- For version-sensitive APIs, inspect the pinned dependencies and consult Context7 or official version-matched documentation. Do not invent APIs or upgrade dependencies incidentally.
- Prefer scoped changes and existing patterns. Record changed files, verification results and blockers in the task or PR. Do not push, merge, dispatch releases, sign, or publish without authorization. Main is protected; use a scoped branch and PR when authorized.

## Architecture and invariants

- Use package:qrscanner/ imports for internal Dart modules and package:material_ui/material_ui.dart for Material widgets. Retain Navigator, ChangeNotifier, immutable snapshots, injected ports and fake dependencies in tests. Do not introduce a new state-management framework without an explicit architectural decision.
- ScannerApp in lib/main.dart composes scanner, library, batch, billing and shared-image flows. Keep capture/parsing, explicit actions, storage and billing separate. Validate input at native, file, payload and store boundaries and return typed outcomes.
- Preserve raw text and leading zeros. Keep scans private by default; copy, save, share and open only on explicit user action. Never log or persist Wi-Fi credentials or include them in exports or diagnostics.
- Maintain private SQLite storage, foreign keys, bound SQL, transactions and stable retry/receipt IDs. Acknowledge intentionally saved iOS share receipts only after successful commit. Preserve schema and inbox contracts unless the change explicitly calls for migration.
- Keep Android URI staging bounded and private; preserve cleanup, timeout and one-result recovery behavior. Keep iOS App Group alignment and local-only SSID clipboard expiry (120 seconds). Preserve backup exclusions. See docs/remediation-closeout.md for the physical-device checklist.
- Preserve verified offline access until expiry, revocation semantics and record reading, export and deletion after access expires. Keep raw scan data out of billing.
- Use lib/theme/scanner_theme.dart and existing UI patterns; preserve 48 logical-pixel controls, semantic state, 200% text scaling, reduced motion and QR quiet zone/contrast. Read the relevant blueprint design section for specifics.

## Toolchain and verification

- Current pins: Flutter 3.50.2, Dart 3.14.2; authoritative installer: tool/install-flutter.ps1 (delegates to the original scanner blueprint installer). Use PowerShell 7.3+ and the pinned tools on PATH. Keep pubspec.lock and Gradle checksum/lock metadata intact unless a dependency change is approved.
- For an existing checkout, run `pwsh -NoProfile -File tool/install-flutter.ps1` as needed, then `pwsh -NoProfile -File tool/bootstrap.ps1` (locked dependency restore). Never rerun historical scaffold initialization to overwrite a tracked checkout.
- Run targeted `flutter test test/<name>_test.dart` for the change, then `pwsh -NoProfile -File tool/verify.ps1 -Check Core` for Dart changes and `git diff --check`. Core enforces lockfile, formatting, fatal analyzer findings and host tests. Format only intended source/test paths.
- For native and CI/release changes use the relevant jobs in .github/workflows/ci.yml, the Android composite action, and `pwsh -NoProfile -File tool/verify.ps1 -Check HostedBuild` plus release script self-tests when relevant. Preserve all three named required CI checks, strict Gradle verification and vendored picker provenance. Do not refresh checksums merely to silence failures.
- Hosted CI runs host/native fixtures and device-target builds, not virtual-device runtime tests. Android/AndroidFlow/IosFlow/iOS legacy checks require a suitable local device/emulator/simulator; they are not hosted CI requirements. Checkpoints requires existing local progress and tags; it is not a substitute for current CI.
- Follow docs/ci-cd.md: exact-candidate CI and security evidence, owner-reviewed scan scope/results and physical-device checks before signing; private mirror only; no automatic store publication. Never claim a skipped or unavailable check passed.

## Local tools and secrets

- Discover skills and MCP tools exposed by the current environment; skills-lock.json records a third-party skill pin, not proof of installation. Use official documentation or pinned SDK source if the skill/server is unavailable.
- Use normal Flutter CLI hot reload/restart if no local rule or live tool exists. Never claim a runtime check without evidence.
- Keep .architect/, generated files, signing material, .env values and private scan data out of Git. Use synthetic data and fake store, clock and capture ports. QRSCANNER_TEST_MODE is debug-only.
