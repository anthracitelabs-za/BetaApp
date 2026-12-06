import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qrscanner/billing/entitlement.dart';
import 'package:qrscanner/billing/store_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Store store;
  late _MemoryLease cache;
  late DateTime now;
  late Duration elapsed;

  setUp(() {
    store = _Store();
    cache = _MemoryLease();
    now = DateTime.utc(2026, 12, 5, 12);
    elapsed = Duration.zero;
  });

  EntitlementController controller() => EntitlementController(
    store: store,
    storage: cache,
    clock: () => now,
    elapsed: () => elapsed,
    observeLifecycle: false,
  );

  int millis(DateTime date) => date.millisecondsSinceEpoch;

  test('loads verified access offline and denies instantly at the paid-through time', () async {
    final expiry = now.add(const Duration(hours: 1));
    store.next = VerifiedAccess(
      BillingStore.apple,
      millis(now),
      millis(expiry),
    );
    final first = controller();
    await first.start();
    expect(first.state, EntitlementState.active);
    expect(cache.snapshot!.paidThroughMs, millis(expiry));
    first.dispose();

    now = now.add(const Duration(minutes: 15));
    store.next = const UnavailableProof();
    final reopened = controller();
    addTearDown(reopened.dispose);
    await reopened.start();
    expect(reopened.value, isTrue);
    expect(cache.snapshot!.lastObservedMs, millis(now));
    now = expiry;
    elapsed = const Duration(minutes: 45);
    expect(reopened.value, isFalse);
    expect(reopened.state, EntitlementState.inactive);
  });

  test(
    'uses monotonic and persisted time to detect material rollback',
    () async {
      final expiry = now.add(const Duration(hours: 2));
      store.next = VerifiedAccess(
        BillingStore.apple,
        millis(now),
        millis(expiry),
      );
      final active = controller();
      await active.start();
      now = now.add(const Duration(minutes: 30));
      elapsed = const Duration(minutes: 30);
      store.next = const UnavailableProof();
      await active.start();
      expect(active.value, isTrue);
      now = now.subtract(const Duration(minutes: 2));
      expect(active.value, isTrue);
      now = now.subtract(const Duration(minutes: 4));
      expect(active.value, isFalse);
      active.dispose();

      final stored = cache.snapshot!;
      cache.snapshot = stored.observedAt(
        millis(now.add(const Duration(minutes: 6))),
      );
      final reopened = controller();
      addTearDown(reopened.dispose);
      await reopened.start();
      expect(reopened.value, isFalse);
    },
  );

  test(
    'retains the verified expiry on untrusted refresh and clears on revocation',
    () async {
      final date = millis(now);
      final expiry = millis(now.add(const Duration(days: 1)));
      store.next = VerifiedAccess(BillingStore.apple, date, expiry);
      final active = controller();
      addTearDown(active.dispose);
      await active.start();
      await active.apply(
        VerifiedAccess(BillingStore.google, date, expiry + 10000),
      );
      await active.apply(const UnavailableProof());
      expect(active.lease!.paidThroughMs, expiry);
      expect(cache.snapshot!.paidThroughMs, expiry);
      now = now.add(const Duration(minutes: 1));
      await active.apply(VerifiedRevocation(BillingStore.apple, millis(now)));
      expect(active.value, isFalse);
      expect(cache.snapshot, isNull);
      await active.apply(VerifiedAccess(BillingStore.apple, date, expiry));
      expect(active.value, isFalse);
      expect(cache.snapshot, isNull);
    },
  );

  test('defers protected iOS lease writes while locked', () async {
    final expiry = now.add(const Duration(hours: 1));
    store.next = VerifiedAccess(
      BillingStore.apple,
      millis(now),
      millis(expiry),
    );
    final active = controller();
    addTearDown(active.dispose);
    await active.start();
    store.next = const UnavailableProof();
    now = now.add(const Duration(minutes: 1));
    elapsed = const Duration(minutes: 1);
    cache.locked = true;
    active.didChangeAppLifecycleState(AppLifecycleState.paused);
    await active.apply(const UnavailableProof());
    expect(cache.snapshot, isNotNull);
    expect(cache.clearCount, 0);
    cache.locked = false;
    active.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await active.refresh();
    await active.apply(const UnavailableProof());
    expect(active.value, isTrue);
    expect(cache.snapshot!.paidThroughMs, millis(expiry));
  });

  test('retries an unavailable cached lease when unlocked offline', () async {
    final expiry = now.add(const Duration(hours: 1));
    cache.snapshot = AccessLease(
      store: BillingStore.apple,
      verifiedAtMs: millis(now),
      paidThroughMs: millis(expiry),
      lastObservedMs: millis(now),
    );
    cache.locked = true;
    final active = controller();
    addTearDown(active.dispose);
    await active.start();
    expect(active.value, isFalse);
    cache.locked = false;
    active.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await active.refresh();
    await active.apply(const UnavailableProof());
    expect(active.value, isTrue);
    expect(cache.snapshot!.paidThroughMs, millis(expiry));
  });

  test(
    'method channel publishes only the five bounded App Group lease fields',
    () async {
      const channel = MethodChannel('dev.scanner.qrscanner/lease');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Map<String, Object?>? snapshot;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'writeLease':
            snapshot = Map<String, Object?>.from(call.arguments as Map);
          case 'readLease':
            return snapshot;
          case 'clearLease':
            snapshot = null;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const storage = PlatformLeaseStore();
      final lease = AccessLease(
        store: BillingStore.apple,
        verifiedAtMs: millis(now),
        paidThroughMs: millis(now.add(const Duration(days: 1))),
        lastObservedMs: millis(now),
      );
      await storage.write(lease);
      expect(snapshot!.keys, {
        'schemaVersion',
        'store',
        'verifiedAtMs',
        'paidThroughMs',
        'lastObservedMs',
      });
      expect((await storage.read())!.toMap(), lease.toMap());
      snapshot!['unexpected'] = 'extra';
      expect(await storage.read(), isNull);
      await storage.clear();
      expect(await storage.read(), isNull);
    },
  );
}

class _MemoryLease implements LeaseStore {
  AccessLease? snapshot;
  bool locked = false;
  int clearCount = 0;

  void _checkUnlocked() {
    if (locked) {
      throw PlatformException(code: 'leaseProtectedDataUnavailable');
    }
  }

  @override
  Future<AccessLease?> read() async {
    _checkUnlocked();
    return snapshot;
  }

  @override
  Future<void> write(AccessLease lease) async {
    _checkUnlocked();
    snapshot = lease;
  }

  @override
  Future<void> clear() async {
    clearCount++;
    snapshot = null;
  }
}

class _Store implements StoreAdapter {
  StoreProof next = const UnavailableProof();

  @override
  BillingStore get store => BillingStore.apple;

  @override
  Stream<StoreProof> get updates => const Stream.empty();

  @override
  Future<StoreProof> refreshEntitlement() async => next;

  @override
  Future<List<BillingPlan>> fetchOfferings() async => const [];

  @override
  Future<PurchaseOutcome> purchase(BillingPlan displayed) async =>
      const PurchaseOutcome(PurchaseStatus.unavailable);

  @override
  Future<StoreProof> restore() async => next;

  @override
  Future<bool> manage() async => true;
}
