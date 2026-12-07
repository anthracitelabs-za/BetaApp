---
name: betaapp-privacy-review
description: Review BetaApp changes to scanning, native sharing, storage, export, clipboard, billing or release security for privacy and trust-boundary regressions.
---

Read AGENTS.md, docs/ci-cd.md, docs/remediation-closeout.md and the actual changed source and tests. Inspect Graphify freshness and use impact/callers/tests_for when available; confirm static clues in source. Use synthetic fixtures only. This is a review workflow, not permission to deploy, sign, extract secrets, or run destructive device operations.

- Capture and actions: inspect lib/scanner/payload.dart, lib/platform/code_actions.dart and relevant capture/result paths. Preserve raw values and leading zeros, explicit copy/save/share/open, input validation and typed failures. Never log credentials or silently invoke external actions.
- Sharing and gallery: inspect lib/platform/share_inbox.dart, lib/scanner/shared_image_flow_view_model.dart, Android bridge and ios/ScanShare/. Check bounded URI/image staging, timeouts, cleanup, single-result recovery, App Group alignment, receipt acknowledgment after commit and SSID-only local clipboard expiry. Review the vendored picker boundary in third_party/image_picker_android/BETAAPP_PATCH.md.
- Storage and export: inspect lib/data/scanner_database.dart, lib/library/, lib/batch/, lib/create/ and lib/exchange/. Verify private storage, backup exclusions, bound SQL, foreign keys, transactions, stable IDs, credential filtering and explicit retention/export/delete.
- Billing: inspect lib/billing/entitlement.dart and store_adapter.dart. Verify offline access until verified expiry, revocation semantics and continued access to record reading/export/deletion after expiry. Raw scans must not enter billing.
- Evidence: choose existing focused tests with $betaapp-verify. Review the Android compiled backup policy/native fixture evidence and physical-device checklist where relevant. Static flags and fixture success do not prove OEM transfer, actual OS process death or physical clipboard behavior. For release review require exact candidate CI/security and owner-reviewed findings before private signing.

Return severity, affected paths and source evidence, risk, concrete repair and relevant tests for each confirmed finding. Mark hypotheses and unavailable evidence explicitly. Do not claim exhaustive security coverage or alter source in a review-only request.
