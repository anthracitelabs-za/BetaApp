import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:qrscanner/data/scanner_database.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/scanner/capture_port.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const stored = Capture(raw: '000042', format: 'qrCode');
  late Database database;
  late List<HistoryRecord> existing;

  setUpAll(() async {
    sqfliteFfiInit();
    database = await openScannerDatabase(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    final library = LibraryRepository(openDatabase: () async => database);
    await library.saveExplicit(stored, source: HistorySource.gallery);
    existing = await library.search();
  });
  tearDownAll(() async => database.close());

  for (final size in const [Size(320, 720), Size(1024, 768)]) {
    for (final scale in [1.0, 2.0]) {
      for (final appearance in [
        ScannerAppearance.light,
        ScannerAppearance.dark,
      ]) {
        testWidgets(
          'expired access stays navigable at ${size.width}, scale $scale, ${appearance.name}',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = size;
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(tester.view.reset);
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
            final entitlement = EntitlementController(
              store: _OfflineStore(),
              storage: _ExpiredLease(),
              clock: () => DateTime.utc(2026, 12, 5),
              observeLifecycle: false,
            );
            addTearDown(entitlement.dispose);
            final library = _FixtureLibrary(existing, appearance);
            await tester.pumpWidget(
              ScannerApp(
                entitlement: entitlement,
                library: library,
                cameraBuilder: (_) => const Text('Camera fixture'),
              ),
            );
            await tester.pumpAndSettle();
            expect(entitlement.value, isFalse);
            expect(find.text('Camera fixture'), findsNothing);
            final scanner = find.text('Scanner');
            final context = tester.element(scanner);
            expect(MediaQuery.disableAnimationsOf(context), isTrue);
            expect(tester.platformDispatcher.textScaleFactor, scale);
            final scaled = MediaQuery.textScalerOf(context).scale(16);
            // Flutter applies the system's nonlinear scaling curve.
            expect(scaled, scale == 1 ? 16 : greaterThan(16));
            expect(Theme.of(context).brightness.name, appearance.name);
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            final focus = FocusManager.instance.primaryFocus;
            expect(focus?.context, isNotNull);
            expect(focus?.rect.overlaps(Offset.zero & size), isTrue);

            await tester.tap(find.byTooltip('Library'));
            await tester.pumpAndSettle();
            expect(find.text(stored.raw), findsOneWidget);
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await tester.tap(find.text(stored.raw));
            await tester.pumpAndSettle();
            expect(find.text('Saved scan'), findsOneWidget);
            expect(find.text(stored.raw), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }
}

class _FixtureLibrary extends LibraryRepository {
  _FixtureLibrary(this._existing, this.appearance);

  final List<HistoryRecord> _existing;
  final ScannerAppearance appearance;

  @override
  Future<LibraryPreferences> readPreferences() async =>
      LibraryPreferences(appearance: appearance);

  @override
  Future<List<HistoryRecord>> search({
    String query = '',
    bool favoritesOnly = false,
    HistoryRecord? before,
  }) async => _existing;
}

class _ExpiredLease implements LeaseStore {
  @override
  Future<AccessLease?> read() async => AccessLease(
    store: BillingStore.apple,
    verifiedAtMs: DateTime.utc(2026, 12, 1).millisecondsSinceEpoch,
    paidThroughMs: DateTime.utc(2026, 12, 2).millisecondsSinceEpoch,
    lastObservedMs: DateTime.utc(2026, 12, 2).millisecondsSinceEpoch,
  );

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(AccessLease lease) async {}
}

class _OfflineStore implements StoreAdapter {
  @override
  BillingStore get store => BillingStore.apple;

  @override
  Stream<StoreProof> get updates => const Stream.empty();

  @override
  Future<StoreProof> refreshEntitlement() async => const UnavailableProof();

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
