import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/result_page.dart';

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

    await tester.tap(find.text('00067890'));
    await tester.pumpAndSettle();
    final preview = tester.widget<ResultPreview>(find.byType(ResultPreview));
    expect(preview.payload.raw, '00067890');

    await tester.tap(find.text('Back to codes'));
    await tester.pumpAndSettle();
    expect(find.byType(ResultPreview), findsNothing);
    expect(find.text('00012345'), findsOneWidget);
    expect(find.text('00067890'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to scanner'));
    await tester.pumpAndSettle();
    expect(find.text('Camera fixture'), findsOneWidget);
    expect(find.text('Shared images'), findsNothing);
    expect(find.text('00012345'), findsNothing);
    expect(find.text('00067890'), findsNothing);
  });

  testWidgets('builds shared result rows on demand', (tester) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() {
      messenger.setMockMethodCallHandler(androidShareChannel, null);
      debugDefaultTargetPlatformOverride = previousPlatform;
    });
    var pending = true;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedImages') {
        return [
          if (pending)
            {'eventKey': 'dense', 'path': File('dense.png').absolute.path},
        ];
      }
      expect(call.method, 'acknowledgeShare');
      pending = false;
      return true;
    });
    await tester.pumpWidget(
      ScannerApp(
        library: _MemoryPreferencesRepository(),
        cameraBuilder: (_) => const Text('Camera fixture'),
        decodeImage: (_) async => [
          for (var i = 0; i < 200; i++)
            Capture(raw: 'result-$i', format: 'qrCode'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final list = find.byType(ListView);
    expect(find.text('result-0'), findsOneWidget);
    expect(find.byType(ListTile).evaluate().length, lessThan(200));
    expect(find.text('result-199'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('result-199'),
      500,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
      maxScrolls: 40,
    );
    await tester.tap(find.text('result-199'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ResultPreview>(find.byType(ResultPreview)).payload.raw,
      'result-199',
    );
  });
}

class _MemoryPreferencesRepository extends LibraryRepository {
  @override
  Future<LibraryPreferences> readPreferences() async =>
      const LibraryPreferences();
}
