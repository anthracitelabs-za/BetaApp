# Remediation closeout (pre-Step 9)

> **Historical evidence:** This closeout records earlier remediation and CI topology. For current required checks and release gates see [CI/CD](ci-cd.md). The physical-device verification checklist below remains applicable; retired workflow/check names are retained as historical evidence, not active requirements.

## Scope and evidence

This branch is based on the remediation merges through PR #16
(main 09d9d7cdd02e45a2432b487f7b4306cc76bbd35b). Do not mark the
remediation complete until all checks for the exact candidate and combined
main pass. Earlier PR success is not evidence for the combined tree.

- Native gallery: bounded initial copy and provider deadline (PRs #14, #18);
  recreated single-image delegate returns one success or typed failure, then
  consumes the result. The new Robolectric fixture emulates missing in-memory
  state and an already-dispatched result. It is not a real OS process-kill test.
- Android share: bounded queue, worker isolation and timeout, tested in PR #16.
- iOS: the share extension calls the same SSID-only, local-only, 120-second
  pasteboard writer exercised by the Runner native test. The test exercises the
  production 120-second OS expiration; it never uses a
  real network password or personal clipboard data.
- Storage: SQLite and its sidecars are in the native private directory.
  Android also excludes all eligible cloud and device-transfer domains in
  the compiled APK. The iOS database and share-queue directories verify the
  backup-exclusion resource value. The earlier emulator/simulator test in
  PR #17 passed; this branch extends that check to the compiled policy and
  native clipboard. It does not prove a cloud backup or OEM transfer.
- CI: core, Android APK/picker, Android share, iOS extension, Android storage
  and iOS storage run on every PR to main and on pushes to main. Keep these
  exact job names stable if they are configured as required checks.

## Security gate

The combined main commit 09d9d7c had an E security rating on new code in
SonarCloud, even though earlier PR gates passed. The issue details endpoint
returned HTTP 403 during the initial review. The restored SonarCloud export
(run 47497672345, artifact 15923505652, analysed main 09d9d7c)
then exposed eight open findings:

- json:S6418: AUTHORS Git object ID is public upstream metadata, not a secret.
  Store path and algorithm-tagged object ID as records.
- python:S4790: Git uses its native object-ID command for tag identity;
  archive integrity remains pinned with SHA-256.
- xml:S5332 (two manifests) and xml:S6358 (picker): explicitly disable
  cleartext traffic and backups in the app and vendored manifest.
- kotlin:S7204: explicitly enable R8 for release; build and verify the mapping
  in CI. This does not change signing or publish an APK.
- text:S8569 (root and picker): generate real root SHA-256 verification
  metadata and picker version lock on hosted Gradle. Review before committing,
  then run strict builds. No empty, invented, or automatically refreshed
  verification metadata is acceptable. Bootstrap checksums alone are not
  independent publisher authentication.

The export may lag a commit; confirm the analysis revision. Do not waive
findings merely to pass a gate. GitHub default CodeQL in the
observed runs analyzes Actions; it is not evidence of Dart, Kotlin or Swift
coverage. Record the final scan scope and results before closing the audit.

## Physical-device verification (open; synthetic data only)

Run on disposable test devices/accounts. Do not reset a personal device or
use production data.

1. Android: place a synthetic QR image in the system picker, open Gallery,
   background the app with the picker visible, kill only the scanner process
   with the development tooling (not force-stop), return a selection, and
   verify one result or a typed failure, never a duplicate. Repeat with an
   oversized image and a provider that times out. Confirm temporary copies
   are removed after the result is handled.
2. iOS: share a synthetic Wi-Fi QR via the actual ScanShare extension, press
   Copy network name, verify only the SSID appears in Paste, verify it
   disappears after 120 seconds, and verify no Handoff to a paired device.
   Repeat with malformed Wi-Fi data; the Copy button must be absent.
3. Android and iOS: create a synthetic durable fixture and temporary images
   on the test device. Back up/restore using supported platform tooling and
   exercise Android OEM device-to-device transfer. Verify no scanner DB,
   sidecars, share envelopes, or image staging is restored. Check the
   relevant app data and cache locations without logging raw payloads.
   A simulator, directory flag or compiled policy check is not a substitute
   for these checks. Record device/OS, candidate commit and pass/fail.
4. Run the consolidated security review after the final merge, including
   native bridges and the pinned picker fork. Do not claim clean results
   for an unavailable scanner or incomplete run.

## Deliberate deferral: Step 10 (E3-T4)

Do not implement Library or automatic history in this remediation. When
implementing E3-T4, wire the existing `recordIosShareReceipt` transaction
to the intentionally saved envelope consumer and acknowledge only after
commit. Preserve stable receipt IDs and retry idempotence, history off by
default, no durable Wi-Fi data, and explicit save/delete/export. The current
preview remains read-only. Step 9 QR Maker is a separate approved task.

## Reviewed candidate dependency baseline

The candidate was generated by GitHub Actions run 47555184071, attempt 1, on
commit 98153e316666786ae3801ea7679680f7b1f80e4d, artifact 15948136856.
The ZIP SHA-256 is 5b98cfa8696cc3a8c53a47a8b3eb7214ebba3d96b3ac4c7fb43cef6ff1dca39c.
The two original files were structurally reviewed before import; their exact
Git blob IDs were checked against the downloaded artifact. Metadata covers
926 unique component coordinates and 1,692 SHA-256 entries; every recorded
artifact has exactly one valid SHA-256, metadata verification is enabled,
and there are no trusted-artifact exceptions. The picker lock records 281
dependency coordinates. This is a bootstrap checksum baseline, not independent
publisher authentication. CI must now pass strict builds without writing or
refreshing the baseline. The baseline generation workflow is manual only.

### Cold-cache baseline supplement

Run 47564422849 (artifact 15951344502) generated six additional metadata
checksums on an isolated Gradle home, preserving all existing entries and the
picker lockfile. The ZIP SHA-256 is
c4c9befbf5e9072194790dac9bd4d3f8fb948c47a6a4b3bb3a0206199d2b6f6b.
The imported verification metadata has Git blob ID
c53b1075aff5d02f88002373be141e1814c1574e and 1,698 checksum entries. Strict
fresh-runner builds must pass before merge. Candidate generation is again
manual-only; the temporary collection branch is not intended for main.
