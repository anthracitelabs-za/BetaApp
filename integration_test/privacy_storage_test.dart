import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/main.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const storage = MethodChannel('dev.scanner.qrscanner/storage');

  testWidgets('native private directory contains SQLite sidecars', (
    tester,
  ) async {
    await tester.pumpWidget(const ScannerApp(fixtureMode: true));
    final nativePath = await storage.invokeMethod<String>('databaseDirectory');
    expect(nativePath, isNotNull);
    final privateDirectory = Directory(nativePath!);
    final support = await getApplicationSupportDirectory();
    final expected = Platform.isAndroid
        ? path.join(path.dirname(support.path), 'no_backup', 'scanner')
        : path.join(support.path, 'scanner');
    expect(
      await privateDirectory.resolveSymbolicLinks(),
      await Directory(expected).resolveSymbolicLinks(),
    );

    // Never open, overwrite or delete the user's production scanner.sqlite.
    final fixture = await privateDirectory.createTemp('privacy-fixture-');
    Database? opened;
    try {
      final database = await openScannerDatabase(
        databaseFactory,
        path.join(fixture.path, 'fixture.sqlite'),
      );
      opened = database;
      final mode = await database.rawQuery('PRAGMA journal_mode = WAL');
      expect(mode.single.values.single.toString().toLowerCase(), 'wal');
      await database.insert('history', {
        'format': 'qrCode',
        'kind': 'text',
        'raw': 'synthetic-storage-fixture',
        'source': 'camera',
        'scanned_at_ms': 1000,
      });
      expect(await database.query('history'), hasLength(1));
      for (final suffix in ['', '-wal', '-shm']) {
        final file = File(path.join(fixture.path, 'fixture.sqlite$suffix'));
        expect(await file.exists(), isTrue, reason: suffix);
        final real = await file.resolveSymbolicLinks();
        expect(
          path.isWithin(await privateDirectory.resolveSymbolicLinks(), real),
          isTrue,
        );
      }
    } finally {
      await opened?.close();
      await fixture.delete(recursive: true);
    }
  });
}
