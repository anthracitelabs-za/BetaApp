import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/batch/batch_repository.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:qrscanner/create/qr_maker.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/exchange/scan_exchange.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:qrscanner/scanner/gallery_decoder.dart';
import 'package:qrscanner/scanner/payload.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'selects two image results, persists batch duplicates, and keeps expired records exportable',
    (tester) async {
      expect(const bool.fromEnvironment('QRSCANNER_TEST_MODE'), isTrue);
      const storage = MethodChannel('dev.scanner.qrscanner/storage');
      final root = await storage.invokeMethod<String>('databaseDirectory');
      expect(root, isNotNull);
      final fixture = await Directory(root!).createTemp('flow-fixture-');
      final dbPath = path.join(fixture.path, 'flow.sqlite');
      var database = await openScannerDatabase(databaseFactory, dbPath);
      final library = LibraryRepository(openDatabase: () async => database);
      final batches = BatchRepository(openDatabase: () async => database);
      final exchange = ScanExchange(
        openDatabase: () async => database,
        temporaryDirectory: () async => fixture,
      );
      const first = Capture(raw: '000042', format: 'qrCode');
      const second = Capture(
        raw: 'https://example.invalid/fixture',
        format: 'qrCode',
      );
      final store = _FixtureStore();
      final entitlement = EntitlementController(
        store: store,
        storage: _FixtureLease(),
        observeLifecycle: false,
      );
      final ports = <_FixturePort>[];
      try {
        final image = await _twoCodes(fixture, first, second);
        await library.saveExplicit(first, source: HistorySource.gallery);
        await tester.pumpWidget(
          ScannerApp(
            fixtureMode: true,
            library: library,
            batches: batches,
            entitlement: entitlement,
            capturePort: () {
              final port = _FixturePort();
              ports.add(port);
              return port;
            },
            pickImage: () async => GallerySelection(image),
            decodeImage: (selected) async {
              if (selected.path != image.path || await selected.length() <= 8) {
                throw StateError(
                  'The gallery must receive the two-code image fixture.',
                );
              }
              return [first, second];
            },
          ),
        );

        await _waitFor(tester, find.byTooltip('Scan from image'));
        await tester.tap(find.byTooltip('Scan from image'));
        await _waitFor(tester, find.text('Codes in image'));
        await tester.tap(find.text(first.raw));
        await _waitFor(tester, find.text('Back to codes'));
        expect(find.text(first.raw), findsWidgets);
        await tester.tap(find.text('Back to codes'));
        await _waitFor(tester, find.text(second.raw));
        await tester.tap(find.text(second.raw));
        await _waitFor(tester, find.text('example.invalid'));
        expect(find.text(second.raw), findsWidgets);

        await tester.tap(find.byTooltip('Batches'));
        await _waitFor(tester, find.text('New batch'));
        await tester.tap(find.text('New batch'));
        await _waitFor(tester, find.byType(TextFormField));
        await tester.enterText(
          find.byType(TextFormField).first,
          'Fixture inventory',
        );
        await tester.tap(find.text('Create batch'));
        await _waitFor(tester, find.text('Resume capture'));
        await tester.tap(find.text('Resume capture'));
        await _waitFor(tester, find.text('Count again'));
        await _waitFor(tester, find.text('Zoom'));
        ports.last.frames.add([first]);
        await _waitFor(tester, find.text('1 item · 1 unique'));
        ports.last.frames.add([first]);
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('1 item · 1 unique'), findsOneWidget);
        await tester.tap(find.text('Count again'));
        await _waitFor(tester, find.text('2 items · 1 unique'));
        await tester.pageBack();
        await _waitFor(tester, find.text('Review batch'));
        await _waitFor(tester, find.text('2 items · 1 unique'));

        final session = (await batches.sessions()).single;
        await database.close();
        database = await openScannerDatabase(databaseFactory, dbPath);
        final reopened = BatchRepository(openDatabase: () async => database);
        final durable = await reopened.read(session.id);
        expect(durable.total, 2);
        expect(durable.distinct, 1);
        expect(durable.last!.raw, first.raw);
        final exported = await exchange.export(
          ExchangeScope.batch(session.id),
          ExchangeFormat.csv,
        );
        expect(csv.decode(await exported.readAsString()).last, [
          'qrCode',
          first.raw,
          '',
          isA<String>(),
          '2',
        ]);

        await entitlement.apply(
          VerifiedRevocation(
            store.store,
            DateTime.now().millisecondsSinceEpoch,
          ),
        );
        await _waitFor(
          tester,
          find.text('Read-only batch. Undo is unavailable.'),
        );
        await tester.ensureVisible(find.text('Import and export'));
        await tester.tap(find.text('Import and export'));
        await _waitFor(tester, find.text('Share CSV'));
        expect(find.text('Share TXT'), findsOneWidget);
        expect(find.text('Choose CSV to import'), findsNothing);
        await tester.pageBack();
        await _waitFor(tester, find.text('Review batch'));
        await tester.pageBack();
        await _waitFor(tester, find.text('Batches'));
        await tester.pageBack();
        await _waitFor(tester, find.text('View plans'));
        await tester.tap(find.byTooltip('Library'));
        await _waitFor(tester, find.text(first.raw));
        expect(find.byTooltip('Scan actions'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        entitlement.dispose();
        await database.close();
        await fixture.delete(recursive: true);
      }
    },
  );
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  // Device SQLite and platform calls may finish after the route animation.
  for (var frame = 0; frame < 150; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.hitTestable().evaluate().isNotEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  expect(finder.hitTestable(), findsWidgets);
}

Future<File> _twoCodes(Directory fixture, Capture first, Capture second) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (final capture in [first, second]) {
    const QrMaker()
        .build(QrFormData(PayloadKind.text, {'text': capture.raw}))
        .paint(canvas, 256);
    canvas.translate(256, 0);
  }
  final frame = recorder.endRecording();
  try {
    final image = await frame.toImage(512, 256);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return await File(path.join(fixture.path, 'two-codes.png')).writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  } finally {
    frame.dispose();
  }
}

class _FixturePort implements CapturePort {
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

class _FixtureLease implements LeaseStore {
  AccessLease? _lease;

  @override
  Future<AccessLease?> read() async => _lease;

  @override
  Future<void> clear() async => _lease = null;

  @override
  Future<void> write(AccessLease lease) async => _lease = lease;
}

class _FixtureStore implements StoreAdapter {
  @override
  BillingStore get store =>
      Platform.isIOS ? BillingStore.apple : BillingStore.google;

  @override
  Stream<StoreProof> get updates => const Stream.empty();

  @override
  Future<StoreProof> refreshEntitlement() async {
    final now = DateTime.now();
    return VerifiedAccess(
      store,
      now.millisecondsSinceEpoch,
      now.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<BillingPlan>> fetchOfferings() async => const [];

  @override
  Future<PurchaseOutcome> purchase(BillingPlan displayed) async =>
      const PurchaseOutcome(PurchaseStatus.unavailable);

  @override
  Future<StoreProof> restore() async => const UnavailableProof();

  @override
  Future<bool> manage() async => false;
}
