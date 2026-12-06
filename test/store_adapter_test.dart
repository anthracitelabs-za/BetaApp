import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qrscanner/billing/store_adapter.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('purchases_flutter');

  test(
    'shares a setup attempt, retries failure, and keeps successful setup',
    () async {
      final firstSetup = Completer<void>();
      final setupStarted = Completer<void>();
      var setupCalls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'setLogLevel':
            return null;
          case 'setupPurchases':
            setupCalls++;
            if (setupCalls == 1) {
              setupStarted.complete();
              await firstSetup.future;
            }
            return null;
          case 'getOfferings':
            return {'all': <String, Object?>{}, 'current': null};
          default:
            throw StateError('Unexpected store method: ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final store = _AppleStore();
      addTearDown(store.dispose);

      final first = expectLater(
        store.fetchOfferings(),
        throwsA(isA<PlatformException>()),
      );
      final concurrent = expectLater(
        store.fetchOfferings(),
        throwsA(isA<PlatformException>()),
      );
      await setupStarted.future;
      firstSetup.completeError(PlatformException(code: 'setupUnavailable'));
      await Future.wait([first, concurrent]);
      expect(setupCalls, 1);

      expect(
        await Future.wait([store.fetchOfferings(), store.fetchOfferings()]),
        [isEmpty, isEmpty],
      );
      expect(await store.fetchOfferings(), isEmpty);
      expect(setupCalls, 2);
    },
  );
}

class _AppleStore extends RevenueCatStore {
  _AppleStore() : super(iosPublicKey: 'test_public_key');

  @override
  BillingStore get store => BillingStore.apple;
}
