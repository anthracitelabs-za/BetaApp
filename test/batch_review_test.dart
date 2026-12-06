import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/batch/batch_page.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late Database database;
  late BatchRepository repository;
  const a = Capture(raw: '00012345', format: 'ean8');
  const b = Capture(raw: 'Label B', format: 'qrCode');

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'qrscanner-batch-review-',
    );
    database = await openScannerDatabase(
      databaseFactoryFfi,
      path.join(directory.path, 'scanner.sqlite'),
    );
    repository = BatchRepository(openDatabase: () async => database);
  });
  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<BatchWrite> accept(int id, String key, Capture capture, int time) =>
      repository.accept(
        sessionId: id,
        eventKey: key,
        capture: capture,
        capturedAtMs: time,
      );

  test(
    'restores mode and totals and undoes the last accepted ID after reopening',
    () async {
      final first = await repository.start('Shift count', BatchMode.count);
      final id = first.session.id;
      await accept(id, 'a-first', a, 2000);
      await accept(id, 'b-second', b, 1000);
      await accept(id, 'a-third', a, 500);
      final other = await repository.start('Other batch', BatchMode.ignore);
      await accept(other.session.id, 'other', b, 3000);

      final file = database.path;
      await database.close();
      database = await openScannerDatabase(databaseFactoryFfi, file);
      final reopened = await repository.read(id);
      expect(reopened.session.mode, BatchMode.count);
      expect(reopened.session.closedAtMs, isNull);
      expect(reopened.total, 3);
      expect(reopened.distinct, 2);
      expect(reopened.last!.eventKey, 'a-third');
      final result = await repository.undoLast(id);
      expect(result.total, 2);
      expect(result.distinct, 2);
      expect(result.last!.eventKey, 'b-second');
      expect((await repository.events(id)).map((event) => event.eventKey), [
        'b-second',
        'a-first',
      ]);
      expect((await repository.read(other.session.id)).total, 1);
    },
  );

  test(
    'preserves empty and read-only sessions and resumes a named stopped batch',
    () async {
      final session = await repository.start('Morning', BatchMode.ignore);
      final id = session.session.id;
      expect((await repository.undoLast(id)).total, 0);
      await accept(id, 'first', a, 10);
      expect((await repository.undoLast(id, access: () => false)).total, 1);
      final stopped = await repository.stop(id);
      expect(stopped.session.closedAtMs, isNotNull);
      expect(
        (await accept(id, 'second', b, 20)).disposition,
        BatchDisposition.unavailable,
      );
      await repository.rename(id, 'Afternoon');
      final resumed = await repository.resume(id);
      expect(resumed.session.title, 'Afternoon');
      expect(resumed.session.closedAtMs, isNull);
      expect(resumed.session.mode, BatchMode.ignore);
      expect(resumed.total, 1);
    },
  );

  testWidgets(
    'keeps batch review visible and disables undo when access expires',
    (tester) async {
      final snapshot = (await tester.runAsync(() async {
        final batch = await repository.start(
          'Recovered batch',
          BatchMode.count,
        );
        return (await accept(batch.session.id, 'one', a, 1000)).snapshot;
      }))!;
      final access = ValueNotifier(false);
      addTearDown(access.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: BatchPage(
            repository: _ReviewRepository(snapshot),
            access: access,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recovered batch'));
      await tester.pumpAndSettle();
      expect(find.text('Count repeats'), findsOneWidget);
      expect(
        find.text('Read-only batch. Undo is unavailable.'),
        findsOneWidget,
      );
      expect(find.text(a.raw), findsOneWidget);
      final undo = find.widgetWithText(OutlinedButton, 'Undo last capture');
      expect(tester.widget<OutlinedButton>(undo).onPressed, isNull);
      access.value = true;
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(undo).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

class _ReviewRepository extends BatchRepository {
  _ReviewRepository(this.snapshot);

  final BatchSnapshot snapshot;

  @override
  Future<List<BatchSession>> sessions() async => [snapshot.session];

  @override
  Future<BatchSnapshot> read(int sessionId) async => snapshot;

  @override
  Future<List<BatchEvent>> events(int sessionId, {int? beforeId}) async => [
    snapshot.last!,
  ];
}
