import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/exchange/exchange_page.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory work;
  late Database database;
  late ScanExchange exchange;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    work = await Directory.systemTemp.createTemp('qrscanner-exchange-');
    database = await openScannerDatabase(
      databaseFactoryFfi,
      path.join(work.path, 'scanner.sqlite'),
    );
    exchange = ScanExchange(
      openDatabase: () async => database,
      temporaryDirectory: () async => work,
      clock: () => DateTime.utc(2026, 12, 5),
    );
  });
  tearDown(() async {
    await database.close();
    await work.delete(recursive: true);
  });

  Future<File> csvFile(String content) =>
      File(path.join(work.path, 'input.csv')).writeAsString(content);

  test('rolls back if access expires during the import transaction', () async {
    final preview = await exchange.preview(await csvFile('raw\n001\n002\n'));
    var checks = 0;
    await expectLater(
      exchange.commit(
        preview,
        const ExchangeScope.history(),
        access: () => ++checks < 4,
      ),
      throwsA(isA<ExchangeIssue>()),
    );
    expect(await database.query('history'), isEmpty);
  });

  testWidgets(
    'keeps both export formats available after import access expires',
    (tester) async {
      final access = ValueNotifier(true);
      addTearDown(access.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ExchangePage(
            scope: const ExchangeScope.history(),
            access: access,
            exchange: exchange,
          ),
        ),
      );
      expect(find.text('Choose CSV to import'), findsOneWidget);
      access.value = false;
      await tester.pump();
      expect(find.text('Choose CSV to import'), findsNothing);
      expect(find.text('Share CSV'), findsOneWidget);
      expect(find.text('Share TXT'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'maps BOM, quoted comma, multiline and exact zeros before an atomic import',
    () async {
      final source = await csvFile(
        '\ufefftype,value,label,scanned_at_utc,quantity\r\n'
        'ean8,00012345,"A, B",2026-12-05T11:30:00+02:00,1\r\n'
        'qrCode,"quoted,\nnext line","Text",,1\r\n',
      );
      final preview = await exchange.preview(source);
      expect(preview.issues, isEmpty);
      expect(preview.records.map((row) => row.raw), [
        '00012345',
        'quoted,\nnext line',
      ]);
      expect(await database.query('history'), isEmpty);
      expect(
        await exchange.commit(
          preview,
          const ExchangeScope.history(),
          access: () => true,
        ),
        2,
      );
      final rows = await database.query('history', orderBy: 'id');
      expect(rows.first['raw'], '00012345');
      expect(rows.first['label'], 'A, B');
      expect(
        rows.first['scanned_at_ms'],
        DateTime.utc(2026, 12, 5, 9, 30).millisecondsSinceEpoch,
      );
      expect(rows.last['raw'], 'quoted,\nnext line');
      final export = await exchange.export(
        ExchangeScope.history(recordId: rows.first['id'] as int),
        ExchangeFormat.csv,
      );
      expect(csv.decode(await export.readAsString()).map((row) => row[1]), [
        'raw',
        '00012345',
      ]);
    },
  );

  test('rejects invalid rows and access loss while allowing safe CSV and TXT export', () async {
    final good = await exchange.preview(
      await csvFile(
        'raw,label\r\n"  =2+2","@label"\r\n"slash\\line\nnext\tcell",plain\r\n',
      ),
    );
    await exchange.commit(
      good,
      const ExchangeScope.history(),
      access: () => true,
    );

    final invalid = await exchange.preview(
      await csvFile(
        'raw,quantity\nretained,1\n"WIFI:T:WPA;S:Example;P:fixture;;",2\nbad,0\n',
      ),
    );
    expect(invalid.issues.map((issue) => issue.row), [3, 4]);
    await expectLater(
      exchange.commit(
        invalid,
        const ExchangeScope.history(),
        access: () => true,
      ),
      throwsA(isA<ExchangeIssue>()),
    );
    await expectLater(
      exchange.commit(good, const ExchangeScope.history(), access: () => false),
      throwsA(isA<ExchangeIssue>()),
    );

    final exported = await exchange.export(
      const ExchangeScope.history(),
      ExchangeFormat.csv,
    );
    final exportedRows = csv.decode(await exported.readAsString());
    expect(exportedRows[2][1], "'  =2+2");
    expect(exportedRows[2][2], "'@label");
    final txt = await exchange.export(
      const ExchangeScope.history(),
      ExchangeFormat.txt,
    );
    expect(await txt.readAsString(), contains(r'slash\\line\nnext\tcell'));
    expect(
      (await database.query('history', orderBy: 'id')).map((row) => row['raw']),
      ['  =2+2', 'slash\\line\nnext\tcell'],
    );
  });

  test(
    'maps semicolon and tab data and requires an explicit aggregate policy',
    () async {
      final document = await exchange.readDocument(
        await csvFile('payload;family;copies\n000042;ean8;3\n'),
      );
      final preview = exchange.mapDocument(
        document,
        const ExchangeMapping(raw: 0, format: 1, quantity: 2),
      );
      expect(preview.needsQuantityChoice, isTrue);
      await expectLater(
        exchange.commit(
          preview,
          const ExchangeScope.history(),
          access: () => true,
        ),
        throwsA(isA<ExchangeIssue>()),
      );
      expect(
        await exchange.commit(
          preview,
          const ExchangeScope.history(),
          access: () => true,
          quantity: HistoryQuantity.expand,
        ),
        3,
      );
      final tab = await exchange.preview(
        await csvFile('format\traw\nqrCode\t000009\n'),
      );
      expect(tab.records.single.raw, '000009');
      await expectLater(
        exchange.preview(await csvFile('raw\n"unclosed\n')),
        throwsA(isA<ExchangeIssue>().having((error) => error.row, 'row', 2)),
      );
    },
  );
}
