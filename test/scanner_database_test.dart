import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const storage = MethodChannel('dev.scanner.qrscanner/storage');
  late Directory directory;
  late String databasePath;
  Database? openedDatabase;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-db-');
    databasePath = path.join(directory.path, 'scanner.sqlite');
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(storage, null);
    await openedDatabase?.close();
    openedDatabase = null;
    await directory.delete(recursive: true);
  });

  test('production opener uses the native private directory', () async {
    messenger.setMockMethodCallHandler(storage, (call) async {
      expect(call.method, 'databaseDirectory');
      return directory.path;
    });
    final db = await openProductionScannerDatabase(factory: databaseFactoryFfi);
    openedDatabase = db;
    expect(db.path, databasePath);
    expect(await File(databasePath).exists(), isTrue);
  });

  test('production opener fails closed for an unavailable path', () async {
    for (final response in [null, '', 'relative/path']) {
      messenger.setMockMethodCallHandler(storage, (_) async => response);
      await expectLater(
        openProductionScannerDatabase(factory: databaseFactoryFfi),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'privateStorageUnavailable',
          ),
        ),
      );
    }
    expect(await directory.list().toList(), isEmpty);
  });

  test('reopens exact raw values and favorite flags under schema v1', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    await db.insert('history', {
      'format': 'ean_8',
      'kind': 'product',
      'raw': '00012345',
      'source': 'camera',
      'scanned_at_ms': 1000,
      'favorite': 1,
    });
    await db.close();
    openedDatabase = null;

    final reopened = await openScannerDatabase(
      databaseFactoryFfi,
      databasePath,
    );
    openedDatabase = reopened;
    expect(await reopened.getVersion(), scannerSchemaVersion);
    final row = (await reopened.query('history')).single;
    expect(row['raw'], '00012345');
    expect(row['favorite'], 1);
  });

  test('cascades valid batch deletes and rejects orphan events', () async {
    final db = await openScannerDatabase(databaseFactoryFfi, databasePath);
    openedDatabase = db;
    final session = await db.insert('batch_sessions', {
      'title': 'Fixture count',
      'duplicate_mode': 'count',
      'started_at_ms': 1000,
    });
    final event = <String, Object>{
      'session_id': session,
      'event_key': 'fixture-event-1',
      'format': 'qr',
      'raw': 'test',
      'scanned_at_ms': 1000,
    };
    await db.insert('batch_events', event);
    await db.delete('batch_sessions', where: 'id = ?', whereArgs: [session]);
    expect(await db.query('batch_events'), isEmpty);
    await expectLater(
      db.insert('batch_events', {...event, 'event_key': 'fixture-orphan'}),
      throwsA(
        isA<DatabaseException>().having(
          (error) => error.toString().toLowerCase(),
          'constraint message',
          contains('foreign key'),
        ),
      ),
    );
    expect(await db.query('batch_events'), isEmpty);
  });
}
