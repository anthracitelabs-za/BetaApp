import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/paywall_page.dart';
import 'package:qrscanner/billing/store_adapter.dart';
import 'package:qrscanner/library/library_repository.dart';
import 'package:qrscanner/main.dart';
import 'package:qrscanner/platform/share_inbox.dart';
import 'package:qrscanner/scanner/capture_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 12, 5);
  const weekly = BillingPlan(
    period: BillingPeriod.weekly,
    price: 'R29.99',
    hasTrial: true,
  );
  const monthly = BillingPlan(
    period: BillingPeriod.monthly,
    price: 'R74.99',
    hasTrial: false,
  );

  EntitlementController controller(_PlansStore store) => EntitlementController(
    store: store,
    storage: _MemoryLease(),
    clock: () => now,
    observeLifecycle: false,
  );

  testWidgets(
    'shows localized renewal and eligible trial before a single checkout',
    (tester) async {
      final store = _PlansStore([weekly, monthly]);
      final entitlement = controller(store);
      addTearDown(entitlement.dispose);
      await tester.pumpWidget(
        MaterialApp(home: PaywallPage(entitlement: entitlement)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Review purchase'), findsNothing);

      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review purchase'));
      await tester.pumpAndSettle();
      expect(store.purchases, isEmpty);
      expect(
        find.textContaining(
          '7-day free trial with full access, then R29.99 per week.',
        ),
        findsWidgets,
      );
      expect(find.textContaining('renews automatically'), findsWidgets);
      await tester.tap(find.text('Continue to store'));
      await tester.pumpAndSettle();
      expect(store.purchases, [weekly]);
    },
  );

  testWidgets(
    'ineligible checkout omits trial and permits management and restore',
    (tester) async {
      final store = _PlansStore([monthly]);
      final entitlement = controller(store);
      addTearDown(entitlement.dispose);
      await tester.pumpWidget(
        MaterialApp(home: PaywallPage(entitlement: entitlement)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monthly'));
      await tester.pumpAndSettle();
      expect(find.textContaining('free trial'), findsNothing);
      await tester.tap(find.text('Review purchase'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue to store'));
      await tester.pumpAndSettle();
      expect(
        find.text('Checkout canceled. You can try again.'),
        findsOneWidget,
      );
      final scrollable = find.byType(Scrollable).first;
      final restore = find.text('Restore purchases');
      await tester.scrollUntilVisible(restore, 200, scrollable: scrollable);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(store.restores, 1);
      await tester.tap(find.text('Manage subscription'));
      await tester.pumpAndSettle();
      expect(store.manages, 1);
      expect(entitlement.value, isFalse);
    },
  );

  testWidgets(
    'expired users retain Library and Settings with no camera or QR entry',
    (tester) async {
      final entitlement = controller(_PlansStore([]));
      addTearDown(entitlement.dispose);
      await tester.pumpWidget(
        ScannerApp(
          entitlement: entitlement,
          library: _EmptyLibrary(),
          cameraBuilder: (_) => const Text('Active camera'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Active camera'), findsNothing);
      final create = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Create QR code',
      );
      expect(tester.widget<IconButton>(create).onPressed, isNull);
      expect(find.byTooltip('Settings'), findsOneWidget);
      await tester.tap(find.byTooltip('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Library'), findsOneWidget);
      await tester.tap(find.byTooltip('Import and export scans'));
      await tester.pumpAndSettle();
      expect(find.text('Share CSV'), findsOneWidget);
      expect(find.text('Choose CSV to import'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('an explicit entitlement still gates developer device testing', (
    tester,
  ) async {
    final entitlement = controller(_PlansStore([]));
    addTearDown(entitlement.dispose);
    await tester.pumpWidget(
      ScannerApp(
        deviceTestMode: true,
        entitlement: entitlement,
        library: _EmptyLibrary(),
        cameraBuilder: (_) => const Text('Active camera'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Active camera'), findsNothing);
    expect(find.text('View plans'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'denial and access loss during decoding leave inbox work queued',
    () async {
      const channel = MethodChannel('example.test/share-gate');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var allowed = false;
      var decodeAgain = false;
      final started = Completer<void>();
      final result = Completer<List<Capture>>();
      final visible = <Capture>[];
      const capture = Capture(raw: 'example', format: 'qrCode');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'takeSharedImages'
            ? [
                {
                  'eventKey': 'one',
                  'path': path.join(Directory.systemTemp.path, 'fixture.png'),
                },
              ]
            : true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final inbox = ShareInbox(
        channel: channel,
        access: () => allowed,
        decodeImage: (_) {
          if (decodeAgain) return Future.value([capture]);
          started.complete();
          return result.future;
        },
        onCaptures: visible.addAll,
        onFailure: (_) => fail('Fixture should decode'),
      );
      await inbox.drain();
      expect(calls, isEmpty);
      allowed = true;
      final first = inbox.drain();
      await started.future;
      allowed = false;
      result.complete([capture]);
      await first;
      expect(calls, ['takeSharedImages']);
      expect(visible, isEmpty);
      decodeAgain = true;
      allowed = true;
      await inbox.drain();
      expect(calls, [
        'takeSharedImages',
        'takeSharedImages',
        'acknowledgeShare',
      ]);
      expect(visible, [capture]);
    },
  );
}

class _PlansStore implements StoreAdapter {
  _PlansStore(this.plans);

  final List<BillingPlan> plans;
  final purchases = <BillingPlan>[];
  int restores = 0;
  int manages = 0;

  @override
  BillingStore get store => BillingStore.apple;

  @override
  Stream<StoreProof> get updates => const Stream.empty();

  @override
  Future<StoreProof> refreshEntitlement() async => const UnavailableProof();

  @override
  Future<List<BillingPlan>> fetchOfferings() async => plans;

  @override
  Future<PurchaseOutcome> purchase(BillingPlan displayed) async {
    purchases.add(displayed);
    return const PurchaseOutcome(PurchaseStatus.canceled);
  }

  @override
  Future<StoreProof> restore() async {
    restores++;
    return const UnavailableProof();
  }

  @override
  Future<bool> manage() async {
    manages++;
    return true;
  }
}

class _MemoryLease implements LeaseStore {
  @override
  Future<AccessLease?> read() async => null;

  @override
  Future<void> clear() async {}

  @override
  Future<void> write(AccessLease lease) async {}
}

class _EmptyLibrary extends LibraryRepository {
  @override
  Future<LibraryPreferences> readPreferences() async =>
      const LibraryPreferences();

  @override
  Future<List<HistoryRecord>> search({
    String query = '',
    bool favoritesOnly = false,
    HistoryRecord? before,
  }) async => const [];
}
