# BetaApp dependency and architecture audit

Source baseline: [720fb52f15452a3cdfc7286a1b14df280553b005](https://github.com/anthracitelabs-za/BetaApp/commit/720fb52f15452a3cdfc7286a1b14df280553b005) (main, 2026-12-07). Graphify snapshot matches this commit: 2,140 nodes, 4,288 edges, 137 communities. This report is a static baseline; the temporary workflow exports resolved build graphs and raw evidence. No app code, signing configuration or verification metadata is changed.

## Architecture

Local-first Flutter/Dart mobile monolith (Android and iOS), feature-oriented layered organization, manual constructor injection, StatefulWidget/ChangeNotifier/ValueListenable, repository-based SQLite persistence and native adapters. Camera and gallery scanning use mobile_scanner (CameraX/ML Kit on Android; native Apple frameworks on iOS). QR generation uses barcode. Billing uses RevenueCat and Google Play/Apple stores, with native lease persistence. No custom backend or account service identified.

```mermaid
graph TD
 main --> ScannerApp
 ScannerApp --> ScannerHome
 ScannerApp --> SharedImagePage
 ScannerApp --> EntitlementController
 ScannerHome --> CameraPage
 ScannerHome --> BatchPage
 ScannerHome --> QrPage
 ScannerHome --> LibraryPage
 CameraPage --> CapturePort
 CameraPage --> GalleryDecoder
 CameraPage --> ResultPreview
 CapturePort --> mobile_scanner
 GalleryDecoder --> mobile_scanner
 GalleryDecoder --> image_picker
 BatchPage --> BatchController
 BatchController --> BatchRepository
 LibraryPage --> LibraryRepository
 BatchRepository --> ScannerDatabase
 LibraryRepository --> ScannerDatabase
 QrPage --> QrMaker
 QrMaker --> barcode
 BatchPage --> ScanExchange
 LibraryPage --> ScanExchange
 ScanExchange --> ScannerDatabase
 ScannerDatabase --> SQLite
 SharedImagePage --> ShareInbox
 SharedImagePage --> SharedImageFlowViewModel
 SharedImageFlowViewModel --> LibraryRepository
 EntitlementController --> StoreAdapter
 StoreAdapter --> RevenueCat
 EntitlementController --> PlatformLeaseStore
 ResultPreview --> CodeActions
```

## Platform/toolchain

Flutter 3.50.2 stable (pinned revision 7ba05ddf9b7af365a5d690bd7c42718d74a17a75); Dart ^3.14.0; Material UI 1.12.0; Kotlin 2.4.20; JDK 21 (JVM target 17); Gradle 9.5.0; AGP 9.3.1; Xcode 26.5; Swift 5 language mode; iOS 15 deployment target; SQLite/sqflite; RevenueCat purchases_flutter 12.1.0. Package qrscanner, Android ID dev.scanner.qrscanner, app version 1.0.0+1. Swift Package Manager integrates Flutter plugins.

## Complete Dart lock inventory (113 entries)

| Package | Version | Classification | Source |
|---|---|---|---|
| args | 2.7.0 | transitive | hosted |
| async | 2.13.1 | transitive | hosted |
| barcode | 2.2.9 | direct main | hosted |
| boolean_selector | 2.1.2 | transitive | hosted |
| characters | 1.4.1 | transitive | hosted |
| clock | 1.1.3 | transitive | hosted |
| code_assets | 2.2.0 | transitive | hosted |
| collection | 1.19.1 | transitive | hosted |
| cross_file | 0.3.5+5 | transitive | hosted |
| crypto | 3.0.8 | transitive | hosted |
| csv | 8.0.2 | direct main | hosted |
| cupertino_ui | 1.1.7 | transitive | hosted |
| equatable | 3.0.0 | transitive | hosted |
| fake_async | 1.3.3 | transitive | hosted |
| ffi | 2.2.0 | transitive | hosted |
| ffi_leak_tracker | 0.1.2 | transitive | hosted |
| file | 7.0.1 | transitive | hosted |
| file_selector | 1.1.0 | direct main | hosted |
| file_selector_android | 0.5.2+11 | transitive | hosted |
| file_selector_ios | 0.5.3+7 | transitive | hosted |
| file_selector_linux | 0.9.4+1 | transitive | hosted |
| file_selector_macos | 0.9.5+2 | transitive | hosted |
| file_selector_platform_interface | 2.7.0 | transitive | hosted |
| file_selector_web | 0.9.5 | transitive | hosted |
| file_selector_windows | 0.9.3+6 | transitive | hosted |
| fixnum | 1.1.1 | transitive | hosted |
| flutter | 0.0.0 | direct main | sdk |
| flutter_driver | 0.0.0 | transitive | sdk |
| flutter_localizations | 0.0.0 | transitive | sdk |
| flutter_plugin_android_lifecycle | 2.0.35 | transitive | hosted |
| flutter_test | 0.0.0 | direct dev | sdk |
| flutter_web_plugins | 0.0.0 | transitive | sdk |
| fuchsia_remote_debug_protocol | 0.0.0 | transitive | sdk |
| glob | 2.2.0 | transitive | hosted |
| hooks | 2.2.0 | transitive | hosted |
| http | 1.6.0 | transitive | hosted |
| http_parser | 4.1.2 | transitive | hosted |
| image_picker | 1.2.4 | direct main | hosted |
| image_picker_android | 0.8.13+25 | direct overridden | path |
| image_picker_for_web | 3.1.1 | transitive | hosted |
| image_picker_ios | 0.8.13+16 | transitive | hosted |
| image_picker_linux | 0.2.2 | transitive | hosted |
| image_picker_macos | 0.2.2+1 | transitive | hosted |
| image_picker_platform_interface | 2.11.2 | transitive | hosted |
| image_picker_windows | 0.2.2 | transitive | hosted |
| integration_test | 0.0.0 | direct dev | sdk |
| intl | 0.20.3 | transitive | hosted |
| jni | 1.2.1 | transitive | hosted |
| jni_flutter | 1.1.0 | transitive | hosted |
| jni_util | 1.0.0 | transitive | hosted |
| leak_tracker | 11.0.2 | transitive | hosted |
| leak_tracker_flutter_testing | 3.0.10 | transitive | hosted |
| leak_tracker_testing | 3.0.2 | transitive | hosted |
| listen | 1.0.1 | transitive | hosted |
| logging | 1.3.0 | transitive | hosted |
| matcher | 0.12.20 | transitive | hosted |
| material_color_utilities | 0.13.0 | transitive | hosted |
| material_ui | 1.12.0 | direct main | hosted |
| meta | 1.19.0 | transitive | hosted |
| mime | 2.1.0 | transitive | hosted |
| mobile_scanner | 7.5.0 | direct main | hosted |
| native_toolchain_c | 0.19.6 | transitive | hosted |
| objective_c | 9.6.4 | transitive | hosted |
| package_config | 3.0.0 | transitive | hosted |
| path | 1.9.1 | direct main | hosted |
| path_provider | 2.1.6 | direct main | hosted |
| path_provider_android | 2.3.1 | transitive | hosted |
| path_provider_foundation | 2.6.0 | transitive | hosted |
| path_provider_linux | 2.2.2 | transitive | hosted |
| path_provider_platform_interface | 2.1.3 | transitive | hosted |
| path_provider_windows | 2.3.0 | transitive | hosted |
| platform | 3.2.0 | transitive | hosted |
| plugin_platform_interface | 2.1.8 | transitive | hosted |
| process | 5.0.6 | transitive | hosted |
| pub_semver | 2.2.1 | transitive | hosted |
| purchases_flutter | 12.1.0 | direct main | hosted |
| qr | 3.0.3 | transitive | hosted |
| record_use | 1.1.1 | transitive | hosted |
| share_plus | 13.3.1 | direct main | hosted |
| share_plus_platform_interface | 7.2.0 | transitive | hosted |
| sky_engine | 0.0.0 | transitive | sdk |
| source_span | 1.10.2 | transitive | hosted |
| sqflite | 2.4.6 | direct main | hosted |
| sqflite_android | 2.4.6 | transitive | hosted |
| sqflite_common | 2.5.17 | transitive | hosted |
| sqflite_common_ffi | 2.4.7 | direct dev | hosted |
| sqflite_darwin | 2.4.6 | transitive | hosted |
| sqflite_platform_interface | 2.4.4 | transitive | hosted |
| sqlite3 | 3.9.2 | transitive | hosted |
| stack_trace | 1.12.2 | transitive | hosted |
| stream_channel | 2.1.4 | transitive | hosted |
| string_scanner | 1.4.1 | transitive | hosted |
| sync_http | 0.3.2 | transitive | hosted |
| synchronized | 3.6.1+1 | transitive | hosted |
| term_glyph | 1.2.2 | transitive | hosted |
| test_api | 0.7.14 | transitive | hosted |
| typed_data | 1.4.0 | transitive | hosted |
| url_launcher | 6.3.3 | direct main | hosted |
| url_launcher_android | 6.3.35 | transitive | hosted |
| url_launcher_ios | 6.4.2 | transitive | hosted |
| url_launcher_linux | 3.2.3 | transitive | hosted |
| url_launcher_macos | 3.2.6 | transitive | hosted |
| url_launcher_platform_interface | 2.3.2 | transitive | hosted |
| url_launcher_web | 2.4.3 | transitive | hosted |
| url_launcher_windows | 3.1.7 | transitive | hosted |
| uuid | 4.6.0 | transitive | hosted |
| vector_math | 2.4.3 | transitive | hosted |
| vm_service | 15.4.0 | transitive | hosted |
| web | 1.1.2 | transitive | hosted |
| webdriver | 3.2.0 | transitive | hosted |
| win32 | 6.4.0 | transitive | hosted |
| xdg_directories | 1.1.0 | transitive | hosted |
| yaml | 3.1.4 | transitive | hosted |

## Native Android dependency evidence

940 verification component/version entries; 281 vendored picker lock coordinates (overlap; not additive). Verification entries cover multiple configurations, build tools and tests, not solely shipped runtime artifacts. Main native families include Kotlin, Android Gradle tools, AndroidX, CameraX 1.6.1, ML Kit barcode-scanning 17.3.0, Google Play Billing 9.1.0, RevenueCat purchases 11.5.0/hybrid-common 21.3.0, Guava, gRPC, protobuf, Robolectric, JUnit and Mockito. The workflow exports every component, artifact checksum, Gradle lock/configuration mapping, debug/profile/release dependencies and build environments.

Vendored image_picker_android 0.8.13+25 overrides hosted package via local path. Provenance and patch documents are in third_party/image_picker_android. Its fork bounds image copying, timeout handling, lost-data recovery and URI logging; noncooperative providers may occupy workers until restart. Direct native picker libraries: androidx.core:core 1.18.0, androidx.annotation:annotation 1.10.0, androidx.exifinterface:exifinterface 1.4.2, androidx.activity:activity 1.13.0; tests JUnit 4.13.2, Mockito 5.23.0, AndroidX test core 1.7.0, Robolectric 4.17. Standalone Dart dev dependencies include mockito and pigeon.

## iOS native dependencies

Targets Runner, ScanShare, RunnerTests; Apple frameworks Foundation, UIKit, Flutter, CoreFoundation, Security, Contacts, ContactsUI, EventKit, EventKitUI, MessageUI, NetworkExtension, Vision, ImageIO, UniformTypeIdentifiers, Dispatch. App Group group.dev.scanner.qrscanner connects share extension and main app. ShareViewController -> SharedImageDecoder -> Vision -> SharedCode -> SharedResultQueue -> App Group -> AppDelegate -> Flutter share channel. Runner native files AppDelegate.swift, SceneDelegate.swift, CodeActions.swift, IosLeaseStore.swift, ScannerPrivateStorage.swift. Exact generated Swift package resolution is not checked in; macOS audit job attempts resolution and collects Package.swift/Package.resolved.

## Internal production source imports

| File under lib/ | Direct internal dependencies (short names) |
|---|---|
| main.dart | scanner_app |
| app/scanner_app.dart | scanner_home, batch_repository, entitlement, paywall_page, store_adapter, scan_exchange, library_repository, capture_port, gallery_decoder, shared_image_page, scanner_theme |
| app/scanner_home.dart | batch_page, batch_repository, qr_page, library_page, library_repository, camera_page, capture_port, gallery_decoder |
| batch/batch_controller.dart | batch_repository, capture_port, payload |
| batch/batch_page.dart | batch_controller, batch_repository, exchange_page, scan_exchange, camera_page, capture_port |
| batch/batch_repository.dart | scanner_database, capture_port, payload |
| billing/entitlement.dart | store_adapter |
| billing/paywall_page.dart | entitlement, store_adapter |
| billing/store_adapter.dart | none |
| create/qr_maker.dart | scanner_database, capture_port, payload |
| create/qr_page.dart | qr_maker, payload |
| data/scanner_database.dart | none |
| data/share_receipt_writer.dart | share_inbox, payload |
| exchange/exchange_page.dart | scan_exchange |
| exchange/scan_exchange.dart | scanner_database, capture_port, payload |
| library/library_page.dart | qr_maker, exchange_page, scan_exchange, library_repository, payload, result_page |
| library/library_repository.dart | scanner_database, share_receipt_writer, share_inbox, capture_port, payload |
| platform/code_actions.dart | payload |
| platform/share_inbox.dart | capture_port, gallery_decoder, payload |
| scanner/camera_page.dart | batch_controller, batch_repository, capture_port, gallery_decoder, payload, result_page |
| scanner/capture_port.dart | none |
| scanner/gallery_decoder.dart | capture_port |
| scanner/payload.dart | capture_port |
| scanner/result_page.dart | code_actions, capture_port, payload |
| scanner/shared_image_flow_view_model.dart | library_repository, share_inbox, capture_port, gallery_decoder |
| scanner/shared_image_page.dart | library_repository, share_inbox, gallery_decoder, payload, result_page, shared_image_flow_view_model |
| theme/scanner_theme.dart | library_repository |

External import entry points: mobile_scanner (capture_port, gallery_decoder); sqflite (batch_repository, scanner_database, share_receipt_writer, library_repository, scan_exchange); purchases_flutter (store_adapter); image_picker (gallery_decoder); share_plus (qr_page, exchange_page); url_launcher (store_adapter, paywall_page); file_selector (exchange_page); path_provider (gallery_decoder, scan_exchange); path (scanner_database, gallery_decoder, scan_exchange, share_inbox); barcode (qr_maker); csv (scan_exchange); Flutter and Material UI across presentation and controllers. Dart libraries async, io, convert, typed_data, math, collection, ui.

## Functional and data architecture

- ScannerApp is composition root; injectable repositories, capture/decoder and entitlement components. CapturePort normalizes mobile_scanner to Capture. Payload parser produces ParsedPayload and typed actions. Gallery input limit 10 MiB. BatchController coordinates BatchRepository and duplicate handling. ScanExchange exports/imports CSV and TXT (10 MiB limit).
- SQLite scanner.sqlite, schema v1, foreign keys enabled; six tables history, created_codes, batch_sessions, batch_events (session_id FK), settings, share_receipts. Indexes history_recent, history_favorite_recent, batch_events_lookup. Downgrades rejected.
- Billing EntitlementController -> StoreAdapter -> RevenueCatStore -> purchases_flutter -> native SDK/store. AccessLease/LeaseStore/PlatformLeaseStore; typed VerifiedAccess/VerifiedRevocation/UnavailableProof; entitlement full_access. Existing records remain available for viewing, deletion and export after expiry.
- Method channels dev.scanner.qrscanner/{actions,share,storage,lease}. Android MainActivity, AndroidShareInbox, AndroidLeaseStore, CodeActions; native Activity/Intent/ContentResolver, Keystore/AES-GCM/AtomicFile, Clipboard, Wi-Fi, Calendar, Contacts, concurrency, JSON and filesystem APIs. Manifest disables backup and cleartext; final merged permissions require build evidence.

## External systems and CI/CD

RevenueCat, Google Play Billing, Apple Store, browser (user-initiated), GitHub and GitHub Actions, pub.dev, Google Maven, Maven Central, Gradle Plugin Portal, Flutter release infrastructure, SwiftPM, SonarCloud and Docker Hub/MobSF. CI workflows ci.yml, testing.yml, security.yml, release.yml, dependency-baseline.yml, maintenance.yml. Pinned Flutter setup, Temurin JDK 21, Android SDK/Build Tools 36.0.0, Gradle, Xcode, Python, Bash, Git, gh, curl, jq, Docker, MobSF, SonarCloud, keytool and apksigner. Production signing outside public repo. Tests: Dart unit/widget (21 named files), integration, Android native JUnit/Mockito/Robolectric, iOS native tests, Python verifier tests.

Configuration names: QRSCANNER_RC_ANDROID_PUBLIC_KEY, QRSCANNER_RC_IOS_PUBLIC_KEY, QRSCANNER_PRIVACY_URL, QRSCANNER_TERMS_URL, QRSCANNER_TEST_MODE, QRSCANNER_DEVICE_TEST_MODE, BETAAPP_DEVICE_TEST_BUILD, QRSCANNER_ANDROID_KEYSTORE_PATH, QRSCANNER_ANDROID_STORE_PASSWORD, QRSCANNER_ANDROID_KEY_PASSWORD, QRSCANNER_ANDROID_KEY_ALIAS, BETAAPP_TEST_KEY*, SONAR_TOKEN, SONAR_PROJECT_KEY, MOBSF_IMAGE. Values not collected.

## Scope and limitations

Static inventory and source import map are not a compiled-binary SBOM. Gradle text reports distinguish configuration-specific resolution, and may contain unresolved nodes even with exit code zero; workflow detects common FAILED markers. Dart resolved JSON supplies actual parent-child edges. Swift resolution can fail independently; check job logs and output. No production signing, dependency upgrades, baseline rewriting, credentials or release publication. Generated reports should be interpreted only with their commit and job status. Primary sources: pubspec.yaml, pubspec.lock, lib/, android/gradle/verification-metadata.xml, third_party/image_picker_android/android/gradle.lockfile, ios/Runner.xcodeproj/project.pbxproj, .github/workflows/, Graphify graph at baseline.
