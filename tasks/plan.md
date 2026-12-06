# BetaApp — Remediation plan

**Status:** Proposed; no implementation or repository changes made. Supersedes the previous 33-task proposal.

**Audit baseline:** [`1f68d602`](https://github.com/anthracitelabs-za/BetaApp/commit/1f68d6029cae520c81ae4be513c46043254e79f0). Recheck HEAD and relevant CI evidence before implementation.

## Objective

Fix confirmed defects, preserve working functionality and simplify code where doing so has a clear benefit. Retain the current architecture, Flutter 3.50.2/Dart 3.14.2, Material UI, Navigator, ChangeNotifier, SQLite, RevenueCat and existing native bridges. Do not introduce new frameworks or dependencies without a demonstrated need.

## Work packages

The six packages below are the entire remediation backlog. Related fixes belong together; a package may use more than one focused commit or PR if the diff becomes difficult to review. The companion [todo.md](todo.md) contains the actionable scope and verification for each package.

| ID | Work package | Priority | Audit coverage |
|---|---|---|---|
| 1 | Privacy hardening | High | SEC-01, SEC-02 |
| 2 | Reliability fixes | High | ARCH-03, ARCH-05, ARCH-06, SEC-06 |
| 3 | Data integrity | High | SEC-07; ARCH-04 only if required |
| 4 | Code quality | Medium | ARCH-01, ARCH-02 |
| 5 | Security verification | High | SEC-03, SEC-04, SEC-05, SEC-08; release evidence |
| 6 | Documentation | Low | ARCH-07, SEC-07 |

## Execution

Start by checking current code, existing tests and exact-commit CI/SonarCloud evidence (package 5). This is a baseline check, not a separate planning phase. Address packages 1–3 first; make package 4 changes only when review shows a tangible improvement. Update relevant documentation with fixes, finish package 6, then close package 5 on the final candidate. Independent fixes need not wait for unrelated packages. Avoid concurrent edits to shared files.

Use **Code Review and Quality** as the only Agent Skills workflow. Review correctness, readability, architecture, security and performance. Use GitHub for source and CI evidence, Graphify for relevant dependencies and callers, and Context7 or official documentation (prefer the pinned version) when library behavior needs clarification. Reproduce or otherwise substantiate findings before changing code. Add a regression test where a defect warrants one. Review the diff, run focused tests and relevant existing gates, then follow the repository's protected-main PR and checkpoint conventions.

## Constraints

- Preserve local-first processing, exact raw values for permitted content, opt-in history and explicit external actions. Keep Wi-Fi credentials out of durable records, exports and logs. Broader sensitivity rules must be agreed before changing what users may save or share; avoid silent deletion or blanket blocking of legitimate content.
- Preserve verified offline access through paid-through expiry, revocation behavior and access to existing records for reading, export and deletion after expiry.
- Keep existing private storage, backup exclusions, secure leases, transaction boundaries and input limits. Ensure any timeout change respects native cancellation, exactly-once completion and temporary-file ownership.
- Follow [AGENTS.md](https://github.com/anthracitelabs-za/BetaApp/blob/1f68d602/AGENTS.md), including its SDK, native verification and checkpoint conventions. Check the local Flutter hot-reload rule before editing Dart. Do not overwrite existing Architect tasks or checkpoint tags.

## What is not required

No architectural rewrite, mandatory file splitting, new state management, custom backend, additional tracker, ADR series or speculative abstractions. Database encryption requires a justified threat model; database migrations are necessary when a schema actually changes, not as a standalone exercise. An SBOM or additional tooling is optional unless required for an identified security/release need. Existing controls should not be replaced simply to match a generic checklist. File length and graph metrics alone are not defects.

## Verification and completion

For each package, record the confirmed findings, fixes or justified deferrals, focused test results and relevant CI results. Review the actual changes against the five quality dimensions. Fix regressions and required review findings before merge. Keep unrelated refactoring out of bug-fix diffs. Use the existing project commands and CI lanes; no duplicate checkpoint bureaucracy.

Release approval requires current exact-candidate verification, review of available security findings and dependency advisories, relevant native and physical-device checks, and accurate store disclosures. A successful SonarCloud export is not proof of a clean or current analysis. Do not mark unavailable evidence as passed. Owner-controlled signing, storefront verification and publication remain outside this planning update.

## References and limitations

- [Existing scanner blueprint](https://github.com/anthracitelabs-za/BetaApp/blob/1f68d602/blueprints/flutter-qr-scanner/tasks.json) and [shared-image blueprint](https://github.com/anthracitelabs-za/BetaApp/blob/1f68d602/blueprints/shared-image-flow/tasks.json).
- [Remediation closeout](https://github.com/anthracitelabs-za/BetaApp/blob/1f68d602/docs/remediation-closeout.md) and [core CI](https://github.com/anthracitelabs-za/BetaApp/blob/1f68d602/.github/workflows/core.yml).
- [Flutter architecture](https://docs.flutter.dev/app-architecture/guide), [RevenueCat trusted entitlements](https://www.revenuecat.com/docs/customers/trusted-entitlements), [mobile_scanner 7.5.0](https://pub.dev/packages/mobile_scanner/versions/7.5.0), [sqflite](https://pub.dev/packages/sqflite), [Apple UIPasteboard](https://developer.apple.com/documentation/uikit/uipasteboard), [Android security](https://developer.android.com/privacy-and-security/security-tips), [OWASP MASVS](https://mas.owasp.org/MASVS/).

The preceding audit was targeted and static, not exhaustive. At that audit, two workflows were still running, the SonarCloud artifact had not been inspected internally, and Context7 returned current rather than exact-version purchases_flutter documentation. Revalidate these when relevant. The local Git-ignored Architect tracker was inaccessible; these two Markdown files are supplemental local planning documents, not a replacement tracker. No repository writes are part of this revision.
