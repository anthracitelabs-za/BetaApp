# BetaApp — Remediation checklist

**Audit baseline** `1f68d602`. **Status** In progress. See [plan.md](plan.md) for constraints and the review methodology for the six work packages that replaced R01–R33.

## 1. Privacy hardening — High

- [ ] Review and address confirmed privacy gaps across the existing payload parser, library, QR creation, batch, exchange, result clipboard and iOS share extension.

**Scope:** SEC-01/02. Verify the existing Wi-Fi protections first. Agree which additional credential formats need protection and how explicit copy/save/share and existing records should behave. Reuse existing classification and platform code where practical. Unify clipboard behavior only where a real privacy gap exists; no blanket restriction on ordinary text.

**Done when:** Approved sensitive cases obey the same rules across entry points and persistence/export; ordinary data and existing deletion rights are preserved; clipboard behavior is appropriate for sensitive content. No silent deletion or raw credential logging.

**Verification:** `flutter test test/payload_test.dart test/library_test.dart test/qr_maker_test.dart test/batch_capture_test.dart test/scan_exchange_test.dart test/code_actions_test.dart test/ios_share_receipt_test.dart`; relevant native/clipboard checks if changed.

## 2. Reliability fixes — High

- [ ] Fix reproducible billing recovery and image processing/resource-management problems.

**Scope:** ARCH-03/05/06, SEC-06. Check the cached failed RevenueCat initialization future, repeated shared-image accumulation, Dart/iOS provider deadlines and Android worker exhaustion. Use existing control flows and typed errors. Set limits based on observed behavior rather than arbitrary new policies. Avoid timeouts that leave overlapping native work or prematurely delete files.

**Done when:** Transient billing failure can recover without duplicate listeners or weakening entitlement checks; confirmed ingestion failures have bounded, recoverable behavior and safe cleanup; retained result growth is controlled where needed.

**Verification:** `flutter test test/entitlement_test.dart test/paywall_test.dart test/gallery_decoder_test.dart test/camera_page_test.dart test/share_inbox_test.dart test/shared_image_flow_test.dart test/shared_image_flow_view_model_test.dart`; run affected native provider/picker tests through existing CI.

## 3. Data integrity — High

- [x] Verify the complete batch-deletion path and correct any mismatch with the privacy contract.

**Scope:** SEC-07, conditional ARCH-04. If deletion is absent, implement the smallest confirmed-delete flow using the existing repository and transaction/foreign-key behavior. Preserve read, export and deletion after entitlement expiry; do not enable unrelated gated writes. Review database constraints and migrations only if the fix requires a schema change.

**Done when:** A selected batch can be safely deleted including its dependent events, unrelated records remain intact and deletion works after expiry. Store privacy claims reflect real behavior; any migration preserves existing data.

**Verification:** `flutter test test/batch_review_test.dart test/scanner_database_test.dart test/entitlement_test.dart test/store_metadata_test.dart`; add focused regression cases where absent.

## 4. Code quality — Medium

- [ ] Review affected application and native code for concrete simplifications; implement only changes that improve overall code health.

**Scope:** ARCH-01/02. Inspect `lib/main.dart`, `MainActivity.kt`, `AppDelegate.swift`, `ShareViewController.swift` and code touched by fixes. Target duplicated behavior, confusing branching, inappropriate coupling and unclear error handling. Existing feature boundaries and channel contracts remain the default. No mandatory file decomposition or new architectural layers.

**Done when:** Necessary fixes are readable and maintainable; any refactor demonstrably reduces complexity and preserves behavior. If no useful simplification is found, record that and close without a refactor.

**Verification:** Relevant existing tests for changed modules plus `pwsh -NoProfile -File tool/verify.ps1 -Check Core`; affected native CI lanes for native changes.

## 5. Security verification — High / release gate

- [ ] Establish current baseline evidence, review remaining risks and verify the final candidate.

**Scope:** SEC-03/04/05/08, existing release evidence. Check HEAD and Graphify freshness; inspect SonarCloud artifact findings, analyzed revision and scan scope; review locked dependencies and vendor provenance against available advisories. Verify incoming-intent handling, private storage/backup exclusions, entitlement validation and expiry, and relevant Android/iOS physical-device checks documented in the existing remediation closeout. Database encryption, SBOM generation and extra scanners are conditional on demonstrated need, not automatic requirements.

**Done when:** Confirmed security defects are corrected or explicitly accepted by the owner where appropriate; exact-candidate CI and security evidence are recorded; required device/store checks pass or remain clearly identified release blockers. No clean-security claim based only on export success or historical PR reviews.

**Verification:** Existing GitHub Actions core, Android, iOS, storage/privacy and release verification; `python3 tool/verify-vendored-picker.py`; strict dependency verification and review of current advisories. Use the repository's release self-tests and designated native lanes as applicable. Record unavailable evidence rather than treating it as passed.

## 6. Documentation — Low (required privacy disclosures before release)

- [ ] Replace the placeholder README with concise developer guidance and update relevant existing documentation to match implemented behavior.

**Scope:** ARCH-07/SEC-07. Document setup, architecture overview, test commands and configuration pointers without duplicating the blueprint. Reconcile privacy/store documents with actual deletion, retention, sharing and billing behavior; owner supplies publication details. No additional planning or documentation framework.

**Done when:** Developer instructions are usable and accurate; required privacy disclosures are accurate and publication fields resolved before release.

**Verification:** `flutter test test/store_metadata_test.dart`; compare documented commands and behavior with AGENTS.md, source and existing CI.

## Common completion check

Apply Code Review and Quality only: correctness, readability, architecture, security and performance. Verify focused regressions and relevant existing gates, review scoped diffs, preserve protected-main conventions and obtain required review before merge. Start package 5's baseline check now; close it only after applicable fixes and final documentation. Mark packages complete only on evidence, including justified no-change outcomes. No new tracker or per-subtask ceremony.

## Execution evidence

Work started from `5d51baf60b975006c66c01c793c683a9aa1ffd16` on `fix/remediation-billing-and-batch`. Graphify indexed the same base commit. The local changes were reviewed directly against the diff.

- **Privacy.** The existing Wi-Fi classifier blocks persistence through history, QR creation, batch ingestion, exchange and iOS share receipts. Result copy sends the network name alone for valid Wi-Fi codes. The iOS extension already uses a local-only, expiring pasteboard write. The broader credential policy and review of clipboard behavior across the app remain open.
- **Reliability.** `lib/billing/store_adapter.dart` clears a failed setup future and shares one in-flight attempt across callers. `test/store_adapter_test.dart` covers concurrent callers, a transient setup failure and successful reuse. The Android preview session now stops after 20 decoded images, matching the native inbox capacity. Later tickets stay staged and resume when the user closes the current results. The Dart inbox also drops bookkeeping for tickets absent from the native snapshot. The iOS provider deadline awaits native verification. The iOS review now retains up to 20 saved shares and leaves older results available in Library.
- **Data integrity.** `lib/batch/batch_page.dart` confirms deletion from the saved batch list even after expiry. `lib/batch/batch_repository.dart` deletes the selected session and uses the existing foreign key to remove its captures. `test/batch_review_test.dart` covers cancellation, post-expiry deletion and preservation of unrelated records.
- **Security baseline.** The base commit passed the Flutter core and Android native jobs, including strict Android dependency verification. Android share verification and iOS native verification also passed. The Sonar export ZIP matched its GitHub artifact digest. Its latest main analysis was `1f68d602` and showed an open `swift:S6288` Keychain finding, a failing new-code security rating and incomplete export coverage. The exported main component list had no Dart files. The vendored picker provenance check passed, and OSV returned no matching advisories for the 104 locked public Pub dependencies. Exact-candidate native CI, physical-device checks and current security evidence remain open. [Core run](https://github.com/anthracitelabs-za/BetaApp/actions/runs/47691813828) · [Sonar export](https://github.com/anthracitelabs-za/BetaApp/actions/runs/47691813808)
- **Documentation.** `README.md` documents the pinned toolchain, verification commands and code layout. `docs/store/privacy.md` explains that deleting a batch also removes its captures. Publication fields still require release-owner input.
- **Local verification.** `tool/verify.ps1 -Check Core` passed with Flutter 3.50.2 and Dart 3.14.2, including all 138 Flutter tests. The billing and post-expiry deletion regression tests failed as expected when the buggy behaviors were restored in a temporary copy. The Android and iOS release-script self-tests passed with synthetic inputs.
- **Android preview follow-up.** Continued on the same branch from `e1883b3`. Updated `lib/main.dart`, `lib/platform/share_inbox.dart`, and `lib/scanner/shared_image_flow_view_model.dart`. Closing the view stops new decodes while allowing the active ticket to finish. Core verification passed all 140 Flutter tests, including coverage for deferred acknowledgement and view disposal in `test/shared_image_flow_view_model_test.dart`. Removing the preview guard in a temporary copy reproduced premature acknowledgement. Graphify was indexed at `5d51baf`, so the changed paths were reviewed directly. Native device validation remains open.
- **iOS provider follow-up.** Continued from `f798196` on the same branch. `ios/ScanShare/ShareViewController.swift` applies a 15-second deadline to the provider callback, matching Android. A timeout requests cancellation and stops the current queue. Earlier results remain available, and Vision continues to use the temporary file within the provider callback. `tool/ios-share-fixture.swift` covers successful delivery, duplicate callbacks, cancellation, and ignoring a late callback. The Foundation-only fixture passed in Swift 5 and 6 language modes on Linux, and all 14 focused Flutter tests passed. The native `IosShare` gate and an actual provider test on iOS remain open. Graphify covered `5d51baf`, so the current implementation was reviewed from source.
- **iOS preview follow-up.** Continued from `551ce2a` on the same branch. `lib/scanner/shared_image_flow_view_model.dart` keeps the selected result visible and evicts whole saved shares from the preview after 20, matching native inbox capacity. All shares still commit to Library before acknowledgement. `lib/main.dart` tells the user where to find the older results. Core verification passed 141 Flutter tests. The updated test in `test/shared_image_flow_view_model_test.dart` checks selection, whole-envelope retention, and acknowledgement after persistence. A temporary larger cap reproduced the retention failure. Graphify covered `5d51baf`, so the current implementation was reviewed from source.
- **iOS clipboard follow-up.** Continued from `f826c39`. In `lib/scanner/result_page.dart` and `lib/platform/code_actions.dart`, copying a Wi-Fi result on iOS sends only the network name to the native action. `ios/Runner/AppDelegate.swift` and `ios/ScanShare/ShareViewController.swift` share the local-only, 120-second pasteboard writer. Core verification passed 142 tests. The regression in `test/code_actions_test.dart` verifies the iOS action payload and that a missing native handler produces no generic clipboard write. Graphify covered `5d51baf`, so the changed paths were reviewed directly. Native verification of this revision remains open.
- **PR #27 review follow-up.** Reviewed candidate `b232e6e` using Graphify (indexed at base `5d51baf`), current source, Context7 Flutter lifecycle documentation (exact SDK version not indexed), and Code Review and Quality. Android now preserves staged tickets when the view is disposed before delivery; the regression exercises interrupted decoding and successful delivery in a replacement view. The current 20-image preview limit is retained pending evidence for an additional aggregate bound. The existing serialized gallery analyzer remains unchanged until cancellation/timeout behavior is established. The plan now links to the current root AGENTS.md, which takes precedence over historical workspace tooling instructions. No Keychain change was made without exact issue evidence. Local Flutter/Dart execution was unavailable in this connector session; the new regression and required candidate gates must pass in CI. Physical-device and storefront checks remain open.
- **Android clipboard follow-up.** Network-name copying now uses the same typed native action on Android and iOS. Android marks the SSID clip as sensitive using the official ClipDescription preview-redaction flag (Android 13+); no password is sent, no generic fallback is allowed on native failure, and normal text copying is unchanged. The flag does not encrypt or expire the clipboard. Added Dart and Robolectric regression coverage to the existing CI lane. Graphify was at base `5d51baf`; Context7 provided official Android clipboard guidance, and the candidate source was inspected directly. Verification of this new commit is pending CI; physical clipboard checks remain open.
- **Gallery deadline and CI mirror follow-up.** The Android clipboard regression passed, and the prior candidate `879aa05` passed 143 Flutter tests. Its picker job failed before test execution with HTTP 429 downloading Robolectric's Android runtime from Maven Central. The existing CI-only mirror now configures the test JVM resolver as well as Gradle repositories; dependency locks, verification policy and vendor files are unchanged. Gallery analysis now uses a 30-second caller deadline after input validation, preserves the private staged copy until the real operation settles, and prevents overlapping native analyzer requests even across decoder instances. Android shared tickets remain staged on analysis unavailability and can retry on a later drain. The deadline is a conservative policy choice, not a native cancellation guarantee; a permanently stalled operation remains blocked until completion or app restart. Added focused regressions for late failure/cleanup, retry and retained shares. Context7 confirmed Dart timeout behavior and Robolectric resolver settings; the pinned mobile_scanner 7.5.0 upstream sources show a shared Android response handler and no cancellation API. Graphify covers base `5d51baf`; current source was reviewed directly. Exact-candidate CI and physical-device validation remain outstanding.
- **Dense preview follow-up.** Candidate `f07c6dd` passed Dart analysis and 145 Flutter tests, including gallery deadline and share retry regressions. Android previews now pause at the existing 20-image limit or a conservative 1 MiB estimated payload/geometry budget, reusing the iOS per-envelope limit as the policy reference. This is a soft retention budget (not a measured heap limit): the current image is accepted whole, so a dense image can exceed it; subsequent tickets remain staged until review is cleared. iOS retains its existing bounded saved-envelope policy. Shared result rows now build lazily on both platforms, without changing selection or persistence. Added dense-image retention and lazy-row widget regressions. Graphify remains at the base; Context7 supplied current Flutter ListView.builder documentation, not the exact pinned SDK documentation. Current source and tests were reviewed directly. No device memory measurement or new candidate test result is claimed; exact-candidate CI remains required.
