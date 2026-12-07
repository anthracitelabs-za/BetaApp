# Epic 01 — Shared-image flow

> **Historical task record:** The commands and checkpoint scopes below describe the original implementation. For current checkout verification, use the root `AGENTS.md`, `docs/ci-cd.md` and `docs/blueprint-compatibility.md`. Do not recreate retired workflows, regenerate completed checkpoints or reset the current application to the historical baseline.

| Field | Value |
|---|---|
| Goal | Extract the shared-image view model while preserving the Android and iOS flows. |
| Tasks | E1-T1, E1-T2, E1-T3 |
| Target | BetaApp root at baseline `bc5e738ff41f24de7fedf9c37e488beac6a65b03` |
| Parallel safety | Characterization, model and wiring are ordered. Steps 1 and 3 share the widget test. |

## Stack

Historical baseline: Flutter 3.50.1, bundled Dart 3.14.0 (current checkout: 3.50.2 / 3.14.2), Material UI, ChangeNotifier, the existing app MethodChannel and sqflite repositories. `pubspec.lock` is authoritative. Restore dependencies with `pwsh -NoProfile -File tool/bootstrap.ps1`. Initialize the ignored `.architect/shared-image-flow` tracker from the bundle as specified in §19.6. Run verifiers from BetaApp root with the pinned SDK on PATH.

## Directory subtree

```text
lib/main.dart
lib/billing/entitlement.dart
lib/scanner/shared_image_flow_view_model.dart
test/shared_image_flow_test.dart
test/shared_image_flow_view_model_test.dart
```

## Data model touched here

`Capture` stays the existing immutable object. Snapshots hold live access, an optional immutable list, current selection, and immutable saved and saving sets. Keep raw strings intact. Persistent data delta is empty. Android explicit shares save with `HistorySource.share`. iOS keeps atomic persistence via `LibraryRepository.recordIosEnvelope` before `IosShareInbox` acknowledges the native event key.

## Contracts

The new `SharedImageFlowViewModel` constructor takes `platform: TargetPlatform`, `decodeImage: GalleryDecode`, `library: LibraryRepository`, `hasAccess: bool Function()`, `onImportFailure: void Function(ShareImportFailure)`, `onSaveFailure: VoidCallback` and optional `channel: MethodChannel = androidShareChannel`. Expose `snapshot`, `drain`, `accessChanged`, `select`, `clearSelection`, `clearResults`, `save`, and disposal. Snapshot lists and sets are unmodifiable copies. A null capture list returns the scanner home and an empty list stays a shared-image view. Keep platform differences in the current inboxes and retain existing event names. A previously committed iOS receipt remains acknowledged on a subsequent allowed drain without appearing twice.

## Conventions that bite in this area

Use `package:qrscanner/...` imports, Material UI, typed inbox errors, and repository calls. Preserve cold-start feedback scheduling and decoder ownership. Handle callbacks after await without notifying disposed listeners. Share content may be sensitive. Test data remains synthetic, and current SQL, native permission and channel boundaries stay in place.

## Tasks

### `E1-T1` — Characterize shared-image delivery

**Task** `E1-T1` · **Depends on** nothing · **Priority** `p0`

**Do**

Write the following file verbatim to `test/shared_image_flow_test.dart`. Platform state only exists for this widget test. The fake decoder avoids reading a real staged file. Run `dart format lib/billing/entitlement.dart` before verification to correct the one existing formatting violation at line 153. The unchanged Core gate checks this file. Preserve billing behavior and the existing tests.

```dart
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;

  testWidgets('shows cold and resumed Android shares once', (tester) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    final previousLifecycle = binding.lifecycleState;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      messenger.setMockMethodCallHandler(androidShareChannel, null);
      debugDefaultTargetPlatformOverride = previousPlatform;
      if (previousLifecycle != null) {
        binding.handleAppLifecycleStateChanged(previousLifecycle);
      }
    });

    final coldPath = File('cold.png').absolute.path;
    final warmPath = File('warm.png').absolute.path;
    final cold = {'eventKey': 'cold-share', 'path': coldPath};
    final warm = {'eventKey': 'warm-share', 'path': warmPath};
    final tickets = [cold];
    final acknowledgements = <String>[];
    final decoded = <String>[];

    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      switch (call.method) {
        case 'takeSharedImages':
          return tickets;
        case 'acknowledgeShare':
          final arguments = call.arguments as Map<Object?, Object?>;
          acknowledgements.add(arguments['eventKey'] as String);
          return true;
        default:
          throw StateError('Unexpected share call: ${call.method}');
      }
    });

    await tester.pumpWidget(
      ScannerApp(
        library: _MemoryPreferencesRepository(),
        cameraBuilder: (_) => const Text('Camera fixture'),
        decodeImage: (file) async {
          decoded.add(file.path);
          return [
            Capture(
              raw: file.path == coldPath ? '00012345' : '00067890',
              format: 'qrCode',
            ),
          ];
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('00012345'), findsOneWidget);
    expect(decoded, [coldPath]);
    expect(acknowledgements, ['cold-share']);

    tickets.add(warm);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('00012345'), findsOneWidget);
    expect(find.text('00067890'), findsOneWidget);
    expect(decoded, [coldPath, warmPath]);
    expect(acknowledgements, ['cold-share', 'warm-share']);
  });
}

class _MemoryPreferencesRepository extends LibraryRepository {
  @override
  Future<LibraryPreferences> readPreferences() async =>
      const LibraryPreferences();
}
```

**Files**

- `test/shared_image_flow_test.dart`
- `lib/billing/entitlement.dart`

**Acceptance**

1. WHEN ScannerApp starts with one queued Android share ticket THE SYSTEM SHALL show its decoded capture once and acknowledge its event key once
2. WHEN the Android app resumes and the inbox returns the original ticket and one new ticket THE SYSTEM SHALL show both distinct captures once and acknowledge each event key exactly once

**Verify**

```powershell
flutter test test/shared_image_flow_test.dart
flutter test test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart test/scanner_database_test.dart
dart format --output=none --set-exit-if-changed lib/billing/entitlement.dart test/shared_image_flow_test.dart
```

**Checkpoint**

```powershell
git add -- 'test/shared_image_flow_test.dart' 'lib/billing/entitlement.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T1 Characterize shared-image delivery' -- 'test/shared_image_flow_test.dart' 'lib/billing/entitlement.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-01-shared-image-characterization'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

### `E1-T2` — Extract the shared-image flow view model

**Task** `E1-T2` · **Depends on** `E1-T1` · **Priority** `p0`

**Do**

Create `SharedImageFlowViewModel extends ChangeNotifier` and `SharedImageFlowSnapshot` in `lib/scanner/shared_image_flow_view_model.dart`. Inject the platform, `GalleryDecode`, `LibraryRepository`, live access callback, optional share `MethodChannel` defaulting to `androidShareChannel`, and typed import- and save-failure callbacks. Keep `ShareInbox` and `IosShareInbox` as the Android/iOS queue authorities. Snapshot fields are live access, a nullable unmodifiable capture list, selected capture, unmodifiable saved and saving sets. Implement `drain`, `accessChanged`, `select`, `clearSelection`, `clearResults`, `save`, and `dispose`. Keep storage and access interactions out of the widget. Coalesce saves of the same capture while writing; publish only when the capture still belongs to the active results. `clearResults` resets list, selection and saved set while retaining in-flight save bookkeeping. Handle the same `PlatformException` and `MissingPluginException` drain failures. Keep Android's live entitlement predicate for native acknowledgement timing and suppress callbacks to disposed presentation. Keep the iOS alive-and-allowed predicate and receipt write before ACK; an already committed receipt still deduplicates on the retry. Recheck current access after each existing asynchronous boundary and preserve the current iOS rule that a duplicate receipt produces no visible entry. Unit-test actual inbox routing with one mock channel and controlled completers for the write/disposal paths. Avoid backend, framework, or dependency changes. The production widget switches in Step 3.

**Files**

- `lib/scanner/shared_image_flow_view_model.dart`
- `test/shared_image_flow_view_model_test.dart`

**Acceptance**

1. WHEN a share drain is requested with access disabled THE SYSTEM SHALL leave the native queue unread and publish the blocked state
2. WHEN access changes from disabled to enabled THE SYSTEM SHALL drain the queued shares through the existing inbox and expose an immutable snapshot
3. WHEN access is revoked while an iOS receipt write is pending THE SYSTEM SHALL leave the ticket unacknowledged and keep the completing receipt out of the active result snapshot
4. WHEN two save requests target the same capture before the first finishes THE SYSTEM SHALL perform one library save and make its completion visible in the snapshot
5. WHEN a pending callback finishes after the view model is disposed THE SYSTEM SHALL avoid publishing state and emitting presentation errors

**Verify**

```powershell
flutter test test/shared_image_flow_view_model_test.dart
flutter test test/shared_image_flow_test.dart test/share_inbox_test.dart test/ios_share_application_test.dart test/ios_share_receipt_test.dart
```

**Checkpoint**

```powershell
git add -- 'lib/scanner/shared_image_flow_view_model.dart' 'test/shared_image_flow_view_model_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T2 Extract the shared-image flow view model' -- 'lib/scanner/shared_image_flow_view_model.dart' 'test/shared_image_flow_view_model_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-02-shared-image-view-model'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

### `E1-T3` — Connect the scanner view to the view model

**Task** `E1-T3` · **Depends on** `E1-T2` · **Priority** `p0`

**Do**

In `_SharedScannerHomeState` in `lib/main.dart`, construct one view model for the State's existing owners and inject the same `GalleryDecode` used by scanner home. Move access, queue transitions, result selection, save state, and repository orchestration into the model. Keep the widget's app lifecycle and method-channel registration, post-frame entry drain and snackbar timing, dialog text, `PopScope`, routes, and visuals. Forward lifecycle/access/platform events to commands, render the one immutable snapshot through `ListenableBuilder`, and remove widget listeners and handlers before disposing the model. Keep the existing Save button visibility predicate from `parseCapture`, disabled state, native iOS Saved presentation, error text, and back routing. Add route assertions to the Step 1 widget test using the existing `Back to codes` and `Back to scanner` labels. The scanner camera receives the same decoder instance. Finish with the repository Core gate; device gates in §20.1 verify the same final commit.

**Files**

- `lib/main.dart`
- `test/shared_image_flow_test.dart`

**Acceptance**

1. WHEN an Android shared capture is selected then the user returns to the list THE SYSTEM SHALL show the preview then the same capture list with its leading zeros intact
2. WHEN the user returns from shared results to the scanner THE SYSTEM SHALL clear the displayed queue and selection and render the original scanner route
3. WHEN the native iOS inbox delivers a previously saved envelope THE SYSTEM SHALL persist it before acknowledgement and present its result as Saved

**Verify**

```powershell
flutter test test/shared_image_flow_test.dart test/shared_image_flow_view_model_test.dart test/ios_share_application_test.dart test/app_shell_test.dart test/accessibility_test.dart
pwsh -NoProfile -File tool/verify.ps1 -Check Core
```

**Checkpoint**

```powershell
git add -- 'lib/main.dart' 'test/shared_image_flow_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to stage the task files.' }
git commit --only -m 'E1-T3 Connect the scanner view to the view model' -- 'lib/main.dart' 'test/shared_image_flow_test.dart'
if ($LASTEXITCODE -ne 0) { throw 'Unable to commit the verified task.' }
git tag 'step-03-shared-image-view-wiring'
if ($LASTEXITCODE -ne 0) { throw 'Unable to tag the verified task.' }
```

## Epic acceptance

Each task reaches `done` only after all verification commands exit zero and the checkpoint commit and tag exist. Run `pwsh -NoProfile -File tool/verify.ps1 -Check Core` from the BetaApp root and verify Android and iOS with the established device workflow on the final candidate.

## Pitfalls

A mock with a relative staged path fails validation before it reaches the fake decoder. A repeated iOS receipt is a successful deduplication event. A save finishing after leaving the view must not mark an unrelated capture Saved. Use the current mounted and live-access checks as the parity baseline.

## Before moving on

Confirm the three local statuses and tag ancestry using `pwsh -NoProfile -File blueprints/shared-image-flow/workspace/tool/verify-shared-image-checkpoints.ps1`. Confirm the existing Core and both platform gates on the final candidate.

## Precedence

`tasks.json` governs queue order, scope, criteria and commands. The task blocks supply implementation context. Existing root `AGENTS.md` governs implementation conventions.
