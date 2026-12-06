# QR Scanner

BetaApp is an iOS and Android app for scanning QR codes and barcodes, creating QR codes, and managing local scan history and batches. Images are decoded on-device. RevenueCat verifies store subscriptions.

## Set up the checkout

Run these commands from the repository root with Git and PowerShell 7.3 or newer. The installer checks the Flutter 3.50.2 archive and verifies the bundled Dart 3.14.2 version.

```powershell
$flutterBin = & ./tool/install-flutter.ps1
$env:PATH = "$flutterBin$([IO.Path]::PathSeparator)$env:PATH"
pwsh -NoProfile -File tool/bootstrap.ps1
```

For native builds, use the Android or iOS toolchain described in [AGENTS.md](AGENTS.md). The [project blueprint](blueprints/flutter-qr-scanner/blueprint.md) documents the platform configuration, subscription products, and release inputs. The [release workflow](.github/workflows/release.yml) consumes the store keys and policy URLs.

## Run verification

```powershell
flutter test test/batch_review_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
```

Core verification restores locked dependencies, checks formatting, runs static analysis, and runs the Flutter test suite. The consolidated [CI workflow](.github/workflows/ci.yml) covers host tests, Android release APK checks and unsigned iOS device compilation. Runtime and privacy checks use physical devices; see [CI/CD and release evidence](docs/remediation-closeout.md#physical-device-verification-open-synthetic-data-only).

## Find the code

- `lib/scanner/` handles capture, offline decoding, typed payloads, and result presentation. `lib/platform/` handles deliberate actions and the share inbox.
- `lib/data/` owns the private SQLite database. `lib/library/`, `lib/batch/`, and `lib/exchange/` manage local records and imports or exports.
- `lib/billing/` verifies purchases and manages the offline entitlement lease. Records remain available for viewing, export, and deletion after access expires.
- `android/app/` and `ios/` contain the native platform bridges. The iOS share extension is in `ios/ScanShare/`.
