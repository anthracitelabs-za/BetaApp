import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late String databasePath;
  Database? openedDatabase;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-db-');
    databasePath = path.join(directory.path, 'scanner.sqlite');
  });

  tearDown(() async {
    await openedDatabase?.close();
    openedDatabase = null;
    await directory.delete(recursive: true);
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
