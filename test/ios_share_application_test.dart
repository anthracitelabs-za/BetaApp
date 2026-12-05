import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/platform/share_inbox.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(androidShareChannel, null);
  });

  testWidgets(
    'imports a deliberately saved native iOS envelope before acknowledging it',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final library = _ReceiptRepository();
      final acknowledgements = <String>[];
      messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
        if (call.method == 'takeSharedResults') {
          return [
            _envelope('saved-envelope', '00012345'),
            _envelope('sensitive-envelope', 'WIFI:S:Fixture;T:WPA;P:fixture;;'),
          ];
        }
        expect(call.method, 'acknowledgeShare');
        final key = call.arguments['eventKey'] as String;
        expect(library.committed, contains(key));
        acknowledgements.add(key);
        return true;
      });

      await tester.pumpWidget(
        ScannerApp(
          library: library,
          cameraBuilder: (_) => const Text('Camera fixture'),
        ),
      );
      await tester.pumpAndSettle();

      expect(library.committed, ['saved-envelope']);
      expect(acknowledgements, ['saved-envelope']);
      expect(find.text('00012345'), findsOneWidget);
      await tester.tap(find.text('00012345'));
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Save to history'), findsNothing);
    },
  );
}

Map<String, Object> _envelope(String key, String raw) => {
  'eventKey': key,
  'captures': [
    {
      'raw': raw,
      'format': 'qrCode',
      'left': 0.0,
      'top': 0.0,
      'right': 1.0,
      'bottom': 1.0,
    },
  ],
};

class _ReceiptRepository extends LibraryRepository {
  final committed = <String>[];

  @override
  Future<LibraryPreferences> readPreferences() async =>
      const LibraryPreferences();

  @override
  Future<bool> recordIosEnvelope(IosSharedResult result) async {
    if (committed.contains(result.eventKey)) return false;
    committed.add(result.eventKey);
    return true;
  }
}
