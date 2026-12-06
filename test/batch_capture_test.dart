import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/batch/batch_controller.dart';
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/scanner/camera_page.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory directory;
  late Database database;
  late BatchRepository repository;
  const a = Capture(raw: '00012345', format: 'ean8');
  const b = Capture(raw: 'Replacement', format: 'qrCode');
  const wifi = Capture(
    raw: 'WIFI:S:Example;T:WPA;P:fixture;;',
    format: 'qrCode',
  );

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qrscanner-batch-');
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

  test(
    'latches a visible code, counts again once, and arms on replacement',
    () async {
      var key = 0;
      var feedback = 0;
      final batch = BatchController(
        repository: repository,
        initial: await repository.start('  Inventory  ', BatchMode.count),
        eventKey: () => 'capture-${++key}',
        feedback: () async {
          feedback++;
        },
      );
      addTearDown(batch.dispose);
      await batch.observe([a]);
      await batch.observe([a]);
      await batch.observe([]);
      await batch.observe([a]);
      expect(batch.snapshot.total, 1);
      expect(batch.canCountAgain, isTrue);
      await Future.wait([batch.countAgain(), batch.countAgain()]);
      expect(batch.snapshot.total, 2);
      expect(batch.snapshot.distinct, 1);
      await batch.observe([a]);
      expect(batch.snapshot.total, 2);
      await batch.observe([b]);
      await batch.observe([a]);
      await batch.observe([wifi]);
      expect(batch.snapshot.total, 4);
      expect(batch.snapshot.distinct, 2);
      expect(feedback, 4);
      expect(batch.snapshot.session.title, 'Inventory');
    },
  );

  test(
    'deduplicates transactionally and preserves exact events across reopen',
    () async {
      final session = (await repository.start(
        'Ignore repeats',
        BatchMode.ignore,
      )).session.id;
      Future<BatchWrite> accept(String key, Capture capture) =>
          repository.accept(
            sessionId: session,
            eventKey: key,
            capture: capture,
            capturedAtMs: 100,
          );
      expect((await accept('one', a)).disposition, BatchDisposition.accepted);
      expect((await accept('one', a)).disposition, BatchDisposition.replayed);
      expect((await accept('two', a)).disposition, BatchDisposition.duplicate);
      expect(
        (await accept('three', wifi)).disposition,
        BatchDisposition.sensitive,
      );
      final file = database.path;
      await database.close();
      database = await openScannerDatabase(databaseFactoryFfi, file);
      final reopened = await repository.read(session);
      expect(reopened.total, 1);
      expect(reopened.distinct, 1);
      expect(reopened.last!.raw, a.raw);
      expect(reopened.session.mode, BatchMode.ignore);
    },
  );

  test(
    'retries with the same event ID when the result of a write is lost',
    () async {
      final session = await repository.start('Retry', BatchMode.count);
      final retryingRepository = _LosesFirstReply(database);
      final batch = BatchController(
        repository: retryingRepository,
        initial: session,
        eventKey: () => 'stable-key',
        feedback: () async {},
      );
      addTearDown(batch.dispose);
      await batch.observe([a]);
      expect(batch.canRetry, isTrue);
      await batch.retry();
      expect(batch.canRetry, isFalse);
      expect(batch.snapshot.total, 1);
      expect(retryingRepository.keys, ['stable-key', 'stable-key']);
    },
  );

  testWidgets('Count again is available and records a second live item', (
    tester,
  ) async {
    final initial = (await tester.runAsync(
      () => repository.start('Widget batch', BatchMode.count),
    ))!;
    final capturePort = _FakeCapturePort();
    var key = 0;
    final batch = BatchController(
      repository: _MemoryWriteRepository(initial),
      initial: initial,
      eventKey: () => 'capture-${++key}',
      feedback: () async {},
    );
    addTearDown(batch.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CameraPage(capturePort: capturePort, batch: batch),
      ),
    );
    await tester.pumpAndSettle();
    capturePort.frames.add([a]);
    await tester.pumpAndSettle();
    expect(find.text('1 item · 1 unique'), findsOneWidget);
    await tester.tap(find.text('Count again'));
    await tester.pumpAndSettle();
    expect(find.text('2 items · 1 unique'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

class _FakeCapturePort implements CapturePort {
  final frames = StreamController<List<Capture>>();

  @override
  Stream<List<Capture>> get captures => frames.stream;

  @override
  bool get hasTorch => false;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> setTorch(bool enabled) async {}

  @override
  Future<void> setZoom(double value) async {}

  @override
  Future<void> dispose() => frames.close();
}

class _MemoryWriteRepository extends BatchRepository {
  _MemoryWriteRepository(this._snapshot);

  BatchSnapshot _snapshot;

  @override
  Future<BatchWrite> accept({
    required int sessionId,
    required String eventKey,
    required Capture capture,
    required int capturedAtMs,
    bool Function()? access,
  }) async {
    _snapshot = BatchSnapshot(
      session: _snapshot.session,
      total: _snapshot.total + 1,
      distinct: 1,
    );
    return BatchWrite(BatchDisposition.accepted, _snapshot);
  }
}

class _LosesFirstReply extends BatchRepository {
  _LosesFirstReply(Database database)
    : super(openDatabase: () async => database);

  final keys = <String>[];

  @override
  Future<BatchWrite> accept({
    required int sessionId,
    required String eventKey,
    required Capture capture,
    required int capturedAtMs,
    bool Function()? access,
  }) async {
    final result = await super.accept(
      sessionId: sessionId,
      eventKey: eventKey,
      capture: capture,
      capturedAtMs: capturedAtMs,
      access: access,
    );
    keys.add(eventKey);
    if (keys.length == 1)
      throw StateError('Synthetic interruption after commit');
    return result;
  }
}
