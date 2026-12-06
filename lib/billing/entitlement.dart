import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:qrscanner/billing/store_adapter.dart';

enum EntitlementState { unknown, checking, active, inactive }

class AccessLease {
  const AccessLease({
    required this.store,
    required this.verifiedAtMs,
    required this.paidThroughMs,
    required this.lastObservedMs,
  });

  static const schemaVersion = 1;
  static const maxTimeMs = 253402300799999;
  static const clockToleranceMs = 5 * 60 * 1000;

  final BillingStore store;
  final int verifiedAtMs;
  final int paidThroughMs;
  final int lastObservedMs;

  bool get isValid =>
      verifiedAtMs > 0 &&
      paidThroughMs > verifiedAtMs &&
      lastObservedMs >= verifiedAtMs &&
      paidThroughMs <= maxTimeMs &&
      lastObservedMs <= maxTimeMs;

  AccessLease observedAt(int time) => AccessLease(
    store: store,
    verifiedAtMs: verifiedAtMs,
    paidThroughMs: paidThroughMs,
    lastObservedMs: max(time, lastObservedMs),
  );

  Map<String, Object> toMap() => {
    'schemaVersion': schemaVersion,
    'store': store.name,
    'verifiedAtMs': verifiedAtMs,
    'paidThroughMs': paidThroughMs,
    'lastObservedMs': lastObservedMs,
  };

  static AccessLease? fromMap(Map<String, Object?>? data) {
    if (data
        case {
          'schemaVersion': schemaVersion,
          'store': final String store,
          'verifiedAtMs': final int verified,
          'paidThroughMs': final int expiry,
          'lastObservedMs': final int observed,
        }
        when data.length == 5) {
      final origin = BillingStore.values.asNameMap()[store];
      if (origin == null) return null;
      final lease = AccessLease(
        store: origin,
        verifiedAtMs: verified,
        paidThroughMs: expiry,
        lastObservedMs: observed,
      );
      return lease.isValid ? lease : null;
    }
    return null;
  }
}

abstract interface class LeaseStore {
  Future<AccessLease?> read();
  Future<void> write(AccessLease lease);
  Future<void> clear();
}

class PlatformLeaseStore implements LeaseStore {
  const PlatformLeaseStore({
    this.channel = const MethodChannel('dev.scanner.qrscanner/lease'),
  });

  final MethodChannel channel;

  @override
  Future<AccessLease?> read() async => AccessLease.fromMap(
    await channel.invokeMapMethod<String, Object?>('readLease'),
  );

  @override
  Future<void> write(AccessLease lease) =>
      channel.invokeMethod<void>('writeLease', lease.toMap());

  @override
  Future<void> clear() => channel.invokeMethod<void>('clearLease');
}

class EntitlementController extends ChangeNotifier
    with WidgetsBindingObserver
    implements ValueListenable<bool> {
  EntitlementController({
    required this.store,
    LeaseStore storage = const PlatformLeaseStore(),
    DateTime Function()? clock,
    Duration Function()? elapsed,
    this.observeLifecycle = true,
  }) : _storage = storage,
       _clock = clock ?? DateTime.now,
       _elapsed = elapsed ?? _monotonicClock();

  final StoreAdapter store;
  final LeaseStore _storage;
  final DateTime Function() _clock;
  final Duration Function() _elapsed;
  final bool observeLifecycle;

  AccessLease? _lease;
  Future<void>? _startup;
  Future<void>? _refresh;
  Future<void> _writes = Future.value();
  StreamSubscription<StoreProof>? _updates;
  Timer? _tick;
  bool _started = false;
  bool _observing = false;
  bool _foreground = true;
  bool _disposed = false;
  bool _trySoon = false;
  bool _retryCachedLease = false;
  int _lastProof = 0;
  int? _lastRevocation;
  int _anchorWall = 0;
  int _anchorElapsed = 0;
  int _refreshedAtElapsed = 0;

  AccessLease? get lease => _lease;

  EntitlementState get state {
    if (value) return EntitlementState.active;
    if (_refresh != null) return EntitlementState.checking;
    return _started ? EntitlementState.inactive : EntitlementState.unknown;
  }

  @override
  bool get value {
    final current = _lease;
    if (current == null || _disposed) return false;
    final sample = _sampleTime();
    return sample.plausible && current.paidThroughMs > sample.effective;
  }

  Future<void> start() => _startup ??= _start();

  static bool _protectedDataUnavailable(Object error) =>
      error is PlatformException &&
      error.code == 'leaseProtectedDataUnavailable';

  Future<void> _loadCachedLease() async {
    try {
      final cached = await _storage.read();
      _retryCachedLease = false;
      if (_disposed) return;
      if (cached != null &&
          cached.isValid &&
          cached.store == store.store &&
          cached.verifiedAtMs >= _lastProof &&
          _lastRevocation != cached.verifiedAtMs) {
        _lease = cached;
        _lastProof = cached.verifiedAtMs;
      }
    } catch (error) {
      _retryCachedLease = _protectedDataUnavailable(error);
    }
  }

  Future<void> _start() async {
    await _loadCachedLease();
    if (_disposed) return;
    _started = true;
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _updates = store.updates.listen((proof) => unawaited(apply(proof)));
    _notify();
    _scheduleTick();
    await _persistTime();
    await refresh();
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    if (!_started) return start();
    final existing = _refresh;
    if (existing != null) return existing;
    final task = _refreshFromStore();
    _refresh = task;
    _notify();
    return task;
  }

  Future<void> _refreshFromStore() async {
    try {
      final proof = await store.refreshEntitlement();
      if (_disposed) return;
      _trySoon = proof is UnavailableProof;
      await apply(proof);
    } catch (_) {
      _trySoon = true;
    } finally {
      _refreshedAtElapsed = _elapsed().inMilliseconds;
      _refresh = null;
      _notify();
      _scheduleTick();
    }
  }

  Future<void> apply(StoreProof proof) => _queue(() async {
    if (_disposed) return;
    final sample = _sampleTime();
    switch (proof) {
      case VerifiedRevocation(:final store, :final verifiedAtMs):
        if (!_isCurrentProof(store, verifiedAtMs)) return;
        _lastProof = verifiedAtMs;
        _lastRevocation = verifiedAtMs;
        _retryCachedLease = false;
        _lease = null;
        _notify();
        await _clear();
      case VerifiedAccess(
        :final store,
        :final verifiedAtMs,
        :final paidThroughMs,
      ):
        if (!sample.plausible ||
            !_isCurrentProof(store, verifiedAtMs) ||
            verifiedAtMs > sample.wall + AccessLease.clockToleranceMs ||
            _lastRevocation == verifiedAtMs)
          return;
        final next = AccessLease(
          store: store,
          verifiedAtMs: verifiedAtMs,
          paidThroughMs: paidThroughMs,
          lastObservedMs: max(verifiedAtMs, sample.effective),
        );
        if (!next.isValid) return;
        _lastProof = verifiedAtMs;
        if (_lease case final old?
            when old.paidThroughMs > next.paidThroughMs) {
          // Apply a verified reduction before the asynchronous storage write.
          _lease = null;
          _notify();
        }
        try {
          await _storage.write(next);
          _lease = next;
        } catch (error) {
          if (!_protectedDataUnavailable(error) || _lease == null) {
            _retryCachedLease = false;
            _lease = null;
            await _clear();
          }
        }
      case UnavailableProof():
        return;
    }
    _notify();
    _scheduleTick();
  });

  bool _isCurrentProof(BillingStore origin, int time) =>
      origin == store.store &&
      time > 0 &&
      time >= _lastProof &&
      time <= AccessLease.maxTimeMs;

  ({int wall, int effective, bool plausible}) _sampleTime() {
    final wall = _clock().millisecondsSinceEpoch;
    final elapsed = _elapsed().inMilliseconds;
    final projected = _anchorWall == 0
        ? wall
        : _anchorWall + max<int>(0, elapsed - _anchorElapsed);
    final highWater = max<int>(projected, _lease?.lastObservedMs ?? 0);
    final plausible =
        wall > 0 &&
        wall <= AccessLease.maxTimeMs &&
        wall + AccessLease.clockToleranceMs >= highWater;
    final effective = max<int>(wall, highWater);
    if (_anchorWall == 0 || (plausible && effective > projected)) {
      _anchorWall = effective;
      _anchorElapsed = elapsed;
    }
    return (wall: wall, effective: effective, plausible: plausible);
  }

  Future<void> _persistTime() => _queue(() async {
    final current = _lease;
    if (current == null || _disposed) return;
    final time = _sampleTime();
    if (!time.plausible || time.effective <= current.lastObservedMs) return;
    final next = current.observedAt(time.effective);
    try {
      await _storage.write(next);
      _lease = next;
    } catch (error) {
      if (_protectedDataUnavailable(error)) return;
      _lease = null;
      await _clear();
      _notify();
    }
  });

  Future<void> _clear() async {
    try {
      await _storage.clear();
    } catch (_) {
      // The in-memory lease remains denied if native storage is inaccessible.
    }
  }

  Future<void> _queue(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void _scheduleTick() {
    _tick?.cancel();
    if (!_observing || !_foreground || _disposed) return;
    const interval = Duration(seconds: 30);
    final current = _lease;
    final left = current == null
        ? 0
        : current.paidThroughMs - _sampleTime().effective;
    final delay = left > 0
        ? Duration(milliseconds: min(left, interval.inMilliseconds))
        : interval;
    _tick = Timer(delay, () {
      _notify();
      unawaited(_persistTime());
      final elapsed = _elapsed().inMilliseconds - _refreshedAtElapsed;
      if (elapsed >= (_trySoon ? 30000 : 5 * 60 * 1000)) unawaited(refresh());
      _scheduleTick();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _retryCachedLease) {
      unawaited(
        _queue(() async {
          if (_retryCachedLease && !_disposed) {
            await _loadCachedLease();
            _notify();
          }
        }),
      );
    }
    unawaited(_persistTime());
    _notify();
    _scheduleTick();
    if (_foreground) unawaited(refresh());
  }

  static Duration Function() _monotonicClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    unawaited(_updates?.cancel());
    super.dispose();
  }
}
