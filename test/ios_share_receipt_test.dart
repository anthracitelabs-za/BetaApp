import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/data/share_receipt_writer.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late Directory directory;
  late Database database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-receipt-');
    database = await openScannerDatabase(
      databaseFactoryFfi,
      path.join(directory.path, 'scanner.sqlite'),
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(androidShareChannel, null);
    await database.close();
    await directory.delete(recursive: true);
  });

  test(
    'completes a previously partially saved envelope without duplication',
    () async {
      messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
        expect(call.method, 'takeSharedResults');
        return [
          {
            'eventKey': 'partial',
            'captures': [
              {
                'raw': '00012345',
                'format': 'ean8',
                'left': 0.0,
                'top': 0.0,
                'right': 1.0,
                'bottom': 1.0,
              },
              {
                'raw': 'second',
                'format': 'qrCode',
                'left': 0.0,
                'top': 0.0,
                'right': 1.0,
                'bottom': 1.0,
              },
            ],
          },
        ];
      });
      final library = LibraryRepository(openDatabase: () async => database);
      final existing = await library.saveExplicit(
        const Capture(raw: '00012345', format: 'ean8'),
        source: HistorySource.share,
        originKey: 'ios-share:partial:0',
      );
      await library.setFavorite(existing!, true);
      final envelope = (await IosShareInbox.readPending(
        onInvalid: () {
          fail('Valid envelope rejected');
        },
      )).single;
      expect(await library.recordIosEnvelope(envelope), isTrue);
      expect(await library.recordIosEnvelope(envelope), isFalse);
      expect(await database.query('share_receipts'), hasLength(1));
      final history = await database.query('history', orderBy: 'id ASC');
      expect(history.map((row) => row['raw']), ['00012345', 'second']);
      expect(history.first['favorite'], 1);
      await library.clearHistory();
      expect(await library.recordIosEnvelope(envelope), isFalse);
      expect(await database.query('history'), isEmpty);
    },
  );

  test('receipt and history survive restart before acknowledgement', () async {
    var acknowledgements = 0;
    var failures = 0;
    messenger.setMockMethodCallHandler(androidShareChannel, (call) async {
      if (call.method == 'takeSharedResults') {
        return [
          {
            'eventKey': 'saved-envelope',
            'captures': [
              {
                'raw': '00012345',
                'format': 'ean8',
                'left': 0.0,
                'top': 0.0,
                'right': 1.0,
                'bottom': 1.0,
              },
              {
                'raw': 'https://example.invalid/a%2Fb',
                'format': 'qrCode',
                'left': 0.1,
                'top': 0.1,
                'right': 0.5,
                'bottom': 0.5,
              },
            ],
          },
        ];
      }
      expect(call.method, 'acknowledgeShare');
      expect(await database.query('share_receipts'), hasLength(1));
      expect(await database.query('history'), hasLength(2));
      acknowledgements++;
      if (acknowledgements == 1) {
        throw PlatformException(code: 'cleanupFailed');
      }
      return true;
    });

    IosShareInbox reader() => IosShareInbox(
      recordReceipt: (result) async {
        await recordIosShareReceipt(database, result, recordedAtMs: 1000);
      },
      onFailure: () => failures++,
    );

    await reader().drain();
    expect(failures, 1);
    await database.close();
    database = await openScannerDatabase(
      databaseFactoryFfi,
      path.join(directory.path, 'scanner.sqlite'),
    );
    await reader().drain();

    final rows = await database.query('history', orderBy: 'id ASC');
    expect(rows.map((row) => row['raw']), [
      '00012345',
      'https://example.invalid/a%2Fb',
    ]);
    expect(rows.map((row) => row['source']), everyElement('share'));
    expect(await database.query('share_receipts'), hasLength(1));
    expect(acknowledgements, 2);
    expect(failures, 1);
  });
}
