# Blueprint compatibility

The two bundles are retained as historical architecture/task/checkpoint references. The root AGENTS.md, README.md, active scripts, native configs and docs/ci-cd.md govern the current application. Do not replay historical scaffold or Git commands on an existing checkout.

| Surface | Historical evidence | Current authority |
| --- | --- | --- |
| Flutter / Dart | Shared-image baseline 3.50.1 / 3.14.0 | tool/install-flutter.ps1 delegates to the checksum-verified 3.50.2 / 3.14.2 installer in the scanner bundle; root bootstrap checks those versions and restores the lockfile |
| Hosted verification | ios-native.yml and verify.yml snapshots, virtual-device flows | Root .github/workflows/ci.yml: Flutter core verification, Android native build and picker tests, iOS native verification; no hosted emulators/simulators |
| Android runtime | Local qrscanner-ci emulator and debug fixtures | Optional local emulator checks; required physical-device release evidence separately |
| iOS runtime | Simulator and earlier hosted lanes | On macOS: IosHost for native fixtures and device-target unsigned build; iOS/IosFlow for optional local simulator. On non-macOS: IosHost/IosShare only accept exact matching successful public main push CI, not arbitrary branch evidence. IosFlow is unsupported off macOS. |
| Checkpoint history | tasks.json, task file allowlists, checkpoint tags | Preserve both canonical task graphs and existing tags. Root Checkpoints and the shared-image checkpoint verifier require genuine ignored local completed progress. Do not fabricate progress or recreate retired workflows. |
| Release | Earlier workflow descriptions and historical remediation evidence | docs/ci-cd.md, security.yml, release.yml; exact candidate CI/security and owner physical-device/review evidence; private signing only |

The shared-image workspace installer/bootstrap/verify and both historical workflow templates are snapshots, not commands to copy over the root. The original scanner installer is a live exception because the root wrapper delegates to it. Use root bootstrap only for an existing tracked checkout. Historical epic acceptance criteria remain available for feature behavior; their hosted workflow commands are superseded.

## Verification limitations

A graph indexed on main can be used only where the actual target code is compared and matches. Verify each new commit against its own diff, not an earlier graph build. A static path check is not execution of PowerShell or Flutter. Run local or hosted checks on the exact candidate and report unavailable checks; never infer a passing checkpoint or release gate from a successful documentation edit.

The external developer-knowledge skill pin in skills-lock.json is retained as external dependency metadata; the skill itself is not tracked. Installation is optional and must be separately authorized/reviewed. The repository-owned skills under .agents/skills/ have no third-party installation requirement.
