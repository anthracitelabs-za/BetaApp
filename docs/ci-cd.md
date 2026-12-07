# CI/CD and physical-device release verification

Owner-approved consolidation: one PR workflow with three real jobs. No hosted Android emulator or iPhone simulator runs. Keep the existing maintenance workflow unchanged.

| Workflow | Trigger | Evidence |
| --- | --- | --- |
| ci.yml | PR/main push/manual | Flutter quality, Android strict native tests/lint/ARM64 release/compiled backup policy, Swift fixtures and unsigned iOS device build/static analysis |
| security.yml | manual on main / weekly | exact-main successful CI APK, MobSF release report, SonarCloud export (may lag) |
| testing.yml | TESTING push/manual | test-signed ARM64 APK; persistent signing recommended |
| release.yml | manual, private mirror only | exact-SHA public CI and security success, owner review evidence link, private signing environment; AAB and IPA, no publishing |
| dependency-baseline.yml | manual | reviewed candidate checksum and lock metadata |
| maintenance.yml | manual | existing PURGE behavior unchanged |

## Required checks migration

Before merging the consolidation PR, confirm all three retained checks succeeded on its exact head: Flutter core verification; Android native build and picker tests; iOS native verification. In the Main ruleset remove only the retired contexts Android share regression tests (now covered by :app:testDebugUnitTest), Android device storage privacy, and iOS simulator storage privacy (physical-device release gates). Do not add placeholder jobs that claim device testing passed. Keep strict checks, PR requirement and force-push protection. Verify combined main after merge.

## Release evidence

Use the exact main commit in the private mirror; the evidence job checks the public successful CI and Security runs for that SHA. Owner must inspect the actual security reports, confirm SonarCloud analysis revision and scope, review dependency advisories (Pub, Gradle, Swift and vendored picker), secret scanning findings and approved exceptions. Report generation is not security acceptance. CI does not automatically enforce a severity threshold or claim complete advisory coverage. Record physical device model/OS, exact commit and pass/fail for scanner startup, camera, gallery, native sharing, clipboard (including 120-second iOS expiry), database storage/backup and restoration, billing, offline access and lifecycle. Use synthetic data. See [physical-device checklist](remediation-closeout.md#physical-device-verification-open-synthetic-data-only). Link that evidence in the private release dispatch and require owner environment approval before signing. No production publication is automatic.

The existing Android test-signed APK is installable; Apple device distribution requires owner-provided signing/provisioning and an appropriate distribution method (e.g. TestFlight). The unsigned CI iOS build is not an installable IPA. Do not use public repository secrets for production. Keep local/historical verification scripts and integration test files for device/manual use.

Maintenance still deletes completed runs and caches when explicitly confirmed. Archive exact-candidate evidence before PURGE; a deleted CI/security run will block signing until new evidence is available.
