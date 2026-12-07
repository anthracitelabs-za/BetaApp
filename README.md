# BetaApp

Flutter QR and barcode scanner for Android and iOS. Scan with the camera or a shared image, create QR codes, organize batches and a local library, and import or export records. Store access is managed through RevenueCat.

## Setup and verification

Install Flutter 3.50.2 (stable, revision `7ba05ddf9b7af365a5d690bd7c42718d74a17a75`), Android SDK with Java 21, and Xcode 26.5 on macOS for iOS.

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze --fatal-infos --fatal-warnings
flutter test --coverage
python3 tool/verify_vendor.py
python3 tool/test_verify_android_backup.py
flutter build apk --release --target-platform android-arm64 --split-per-abi
# macOS only:
flutter build ios --release --no-codesign
```

Use the same Maven Central repository as CI: copy `tool/gradle_repositories.init.gradle` into `${GRADLE_USER_HOME:-$HOME/.gradle}/init.d/` before native verification. For native Android tests, first run `flutter build apk --config-only --debug`, then in `android/` run `./gradlew --dependency-verification strict :app:lintDebug :app:testDebugUnitTest :image_picker_android:testDebugUnitTest`. Device integration tests require a connected device or emulator.

## Repository

- `lib/`: application entry point, app shell, scanner, batch, billing, create, data, exchange, library, platform and theme.
- `android/` and `ios/`: platform channels, private storage and native sharing.
- `test/` and `integration_test/`: regression and device tests.
- `third_party/image_picker_android/`: explicitly patched upstream picker, with provenance and license.
- `tool/`: vendor, backup and native share verification, the CI Maven Central repository configuration and the shared test APK signing script.

## CI and releases

CI verifies formatting, Dart tests and native builds. For physical device feature testing, download `BetaApp-arm64-v8a-device-test-debug` from CI and extract the APK. This debuggable development-only app (`dev.scanner.qrscanner.devtest`, BetaApp Dev) enables the real scanner without store access and has separate app data. Its debug certificate may change across runs. Do not distribute it as a store release. For testing release-mode subscription behavior, download `BetaApp-arm64-v8a-test-signed-ephemeral`; this release build still requires a configured store and verified entitlement. The `android-unsigned-release-apk` artifact is for security analysis only and cannot be installed. CI uses a new temporary certificate per run. Testing downloads the unsigned APK from a successful CI push for the exact main commit, signs it without rebuilding, and can reuse a persistent test certificate configured through the two `BETAAPP_TEST_KEY*` secrets. If the exact-commit artifact is missing or expired, Testing fails rather than using an older APK; rerun CI for that commit. Android updates require the same signing certificate; export important local records before uninstalling an older differently signed build. Security reviews the successful exact-commit CI artifact; dependency-baseline generates candidate checksums for review. Release validates exact-commit CI/security evidence; production signing belongs in an approved private environment and is not performed by this public repository. Maintenance remains manual and destructive: review its purge scope and retain release evidence before running it.

### Build caches

Flutter setup restores a pinned SDK by OS, architecture, version and revision. A cold install verifies the official archive checksum; every restore checks the SDK revision before use. Pub and Swift Package Manager caches are keyed by platform, toolchain and lockfiles, with compatible fallback keys. Locked dependency resolution still runs every time.

Gradle uses its managed dependency and task-output cache, with writes restricted to main and reads allowed on pull requests. The baseline workflow uses a separate Gradle home with build and configuration caching disabled. Cache hits and job timings are visible in CI; compare cold and warm runs for the same commit before making further optimizations. Maintenance's PURGE removes all caches, so do not use it for routine cleanup. Signing keys and signed APKs are never stored in dependency caches.

Store builds require the correct platform RevenueCat public SDK key (`QRSCANNER_RC_ANDROID_PUBLIC_KEY` or `QRSCANNER_RC_IOS_PUBLIC_KEY` supplied as a Dart define), approved privacy and terms URLs, store configuration and release signing. A missing key makes subscription plans unavailable; it does not grant access. `QRSCANNER_DEVICE_TEST_MODE` is honored only in debug builds. Never commit private signing credentials. Test artifacts are not store releases.

## Store disclosure checklist

Draft requirements for store listing, terms, privacy and reviewer submissions; confirm live products and disclosures before publishing. No app account is required. BetaApp decodes codes on your device. RevenueCat processes purchase metadata to determine subscription access. A browser lookup occurs only after you confirm it. Camera access is used to scan codes; photo access is used to scan selected images. History capture is opt-in; you can clear your history. You can view, export and delete existing records after access expires.

Target USD subscription baseline for review: $1.99 weekly, $4.99 monthly, $29.99 annually. Actual localized price is supplied by the store. An eligible seven-day free trial is confirmed by the store. A subscription automatically renews; cancel before renewal. Use **Manage subscription** to cancel in the original store. Use **Restore purchases** with the original store account. After expiry, you can view, export and delete existing records.

Review Apple App Privacy and Google Play Data safety declarations against the current app, SDK configuration and actual data handling before submission.
