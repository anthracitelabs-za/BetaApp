import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;
import 'package:url_launcher/url_launcher.dart';

enum BillingStore { apple, google }

enum BillingPeriod { weekly, monthly, yearly }

enum PurchaseStatus { completed, canceled, pending, changed, unavailable }

sealed class StoreProof {
  const StoreProof();
}

class VerifiedAccess extends StoreProof {
  const VerifiedAccess(this.store, this.verifiedAtMs, this.paidThroughMs);

  final BillingStore store;
  final int verifiedAtMs;
  final int paidThroughMs;
}

class VerifiedRevocation extends StoreProof {
  const VerifiedRevocation(this.store, this.verifiedAtMs);

  final BillingStore store;
  final int verifiedAtMs;
}

class UnavailableProof extends StoreProof {
  const UnavailableProof();
}

class BillingPlan {
  const BillingPlan({
    required this.period,
    required this.price,
    required this.hasTrial,
  });

  final BillingPeriod period;
  final String price;
  final bool hasTrial;
}

class PurchaseOutcome {
  const PurchaseOutcome(this.status, [this.proof = const UnavailableProof()]);

  final PurchaseStatus status;
  final StoreProof proof;
}

class StoreUnavailable implements Exception {
  const StoreUnavailable();
}

abstract interface class StoreAdapter {
  BillingStore? get store;
  Stream<StoreProof> get updates;
  Future<StoreProof> refreshEntitlement();
  Future<List<BillingPlan>> fetchOfferings();
  Future<PurchaseOutcome> purchase(BillingPlan displayed);
  Future<StoreProof> restore();
  Future<bool> manage();
}

class RevenueCatStore implements StoreAdapter {
  RevenueCatStore({
    String iosPublicKey = _iosKey,
    String androidPublicKey = _androidKey,
  }) : _iosPublicKey = iosPublicKey,
       _androidPublicKey = androidPublicKey;

  static const _entitlement = 'full_access';
  static const _iosKey = String.fromEnvironment('QRSCANNER_RC_IOS_PUBLIC_KEY');
  static const _androidKey = String.fromEnvironment(
    'QRSCANNER_RC_ANDROID_PUBLIC_KEY',
  );
  static const _productPrefix = 'qrscanner_full';
  static const _periods = {
    BillingPeriod.weekly: 'P1W',
    BillingPeriod.monthly: 'P1M',
    BillingPeriod.yearly: 'P1Y',
  };

  final String _iosPublicKey;
  final String _androidPublicKey;
  final _updates = StreamController<StoreProof>.broadcast();
  Future<void>? _configured;
  bool _listening = false;
  bool _disposed = false;

  @override
  BillingStore? get store => Platform.isIOS
      ? BillingStore.apple
      : Platform.isAndroid
      ? BillingStore.google
      : null;

  @override
  Stream<StoreProof> get updates => _updates.stream;

  Future<void> _configure() {
    if (_disposed) throw const StoreUnavailable();
    return _configured ??= _initialize().onError<Object>((error, stackTrace) {
      _configured = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  Future<void> _initialize() async {
    final key = switch (store) {
      BillingStore.apple => _iosPublicKey,
      BillingStore.google => _androidPublicKey,
      null => '',
    };
    if (key.isEmpty) throw const StoreUnavailable();
    await rc.Purchases.setLogLevel(rc.LogLevel.error);
    final configuration = rc.PurchasesConfiguration(key)
      ..entitlementVerificationMode =
          rc.EntitlementVerificationMode.informational
      ..deviceIdentifierCollectionMode =
          rc.DeviceIdentifierCollectionMode.manualOnly
      ..shouldShowInAppMessagesAutomatically = false;
    await rc.Purchases.configure(configuration);
    if (!_disposed) {
      rc.Purchases.addCustomerInfoUpdateListener(_onInfo);
      _listening = true;
    }
  }

  void _onInfo(rc.CustomerInfo info) {
    if (!_disposed) _updates.add(_proof(info));
  }

  StoreProof _proof(rc.CustomerInfo info) {
    final platform = store;
    final requestTime = DateTime.tryParse(info.requestDate)
        ?.millisecondsSinceEpoch;
    final verified =
        info.entitlements.verification == rc.VerificationResult.verified;
    final local =
        info.entitlements.verification ==
        rc.VerificationResult.verifiedOnDevice;
    if (platform == null ||
        requestTime == null ||
        requestTime <= 0 ||
        (!verified && !local)) {
      return const UnavailableProof();
    }
    final entitlement = info.entitlements.active[_entitlement];
    if (entitlement == null || !entitlement.isActive) {
      return verified
          ? VerifiedRevocation(platform, requestTime)
          : const UnavailableProof();
    }
    final expected = platform == BillingStore.apple
        ? rc.Store.appStore
        : rc.Store.playStore;
    final expiry = DateTime.tryParse(entitlement.expirationDate ?? '')
        ?.millisecondsSinceEpoch;
    final trusted =
        entitlement.verification == rc.VerificationResult.verified ||
        (platform == BillingStore.apple &&
            entitlement.verification == rc.VerificationResult.verifiedOnDevice);
    if (!trusted ||
        entitlement.store != expected ||
        expiry == null ||
        expiry <= requestTime) {
      return const UnavailableProof();
    }
    final productAllowed = switch (platform) {
      BillingStore.apple => BillingPeriod.values.any(
        (period) =>
            entitlement.productIdentifier == '${_productPrefix}_${period.name}',
      ),
      BillingStore.google => _isPlayProduct(entitlement.productIdentifier),
    };
    return productAllowed
        ? VerifiedAccess(platform, requestTime, expiry)
        : const UnavailableProof();
  }

  @override
  Future<StoreProof> refreshEntitlement() async {
    try {
      await _configure();
      await rc.Purchases.invalidateCustomerInfoCache();
      return _proof(await rc.Purchases.getCustomerInfo());
    } catch (_) {
      return const UnavailableProof();
    }
  }

  @override
  Future<StoreProof> restore() async {
    try {
      await _configure();
      return _proof(await rc.Purchases.restorePurchases());
    } catch (_) {
      return const UnavailableProof();
    }
  }

  @override
  Future<List<BillingPlan>> fetchOfferings() async => (await _loadOffers())
      .values
      .map((offer) => offer.plan)
      .toList(growable: false);

  Future<Map<BillingPeriod, ({BillingPlan plan, rc.PurchaseParams parameters})>>
  _loadOffers() async {
    await _configure();
    final offering = (await rc.Purchases.getOfferings()).current;
    final packages = offering?.availablePackages ?? const <rc.Package>[];
    final eligibility = store == BillingStore.apple
        ? await _appleEligibility(packages)
        : const <String, rc.IntroEligibility>{};
    final choices =
        <BillingPeriod, ({BillingPlan plan, rc.PurchaseParams parameters})>{};
    for (final period in BillingPeriod.values) {
      final packageType = switch (period) {
        BillingPeriod.weekly => rc.PackageType.weekly,
        BillingPeriod.monthly => rc.PackageType.monthly,
        BillingPeriod.yearly => rc.PackageType.annual,
      };
      final package = packages
          .where((item) => item.packageType == packageType)
          .firstOrNull;
      if (package == null) continue;
      final product = package.storeProduct;
      if (store == BillingStore.apple) {
        if (product.identifier != '${_productPrefix}_${period.name}' ||
            product.subscriptionPeriod != _periods[period] ||
            product.priceString.isEmpty ||
            product.price <= 0)
          continue;
        final intro = product.introductoryPrice;
        final eligible =
            eligibility[product.identifier]?.status ==
            rc.IntroEligibilityStatus.introEligibilityStatusEligible;
        choices[period] = (
          plan: BillingPlan(
            period: period,
            price: product.priceString,
            hasTrial:
                eligible &&
                intro != null &&
                intro.price == 0 &&
                intro.cycles == 1 &&
                _oneWeek(intro.period),
          ),
          parameters: rc.PurchaseParams.package(package),
        );
      } else if (_isPlayProduct(product.identifier)) {
        final options =
            product.subscriptionOptions ?? const <rc.SubscriptionOption>[];
        final basePlan = period == BillingPeriod.yearly
            ? 'yearly'
            : period.name;
        final defaultOption = product.defaultOption;
        final trial = defaultOption?.freePhase;
        final offeredTrial =
            defaultOption != null &&
            _matchesPlan(defaultOption, basePlan, period) &&
            !defaultOption.isPrepaid &&
            defaultOption.introPhase == null &&
            trial != null &&
            trial.price.amountMicros == 0 &&
            trial.billingCycleCount == 1 &&
            _oneWeek(trial.billingPeriod?.iso8601);
        final chosen = offeredTrial
            ? defaultOption
            : options
                  .where(
                    (option) =>
                        option.isBasePlan &&
                        !option.isPrepaid &&
                        _matchesPlan(option, basePlan, period),
                  )
                  .firstOrNull;
        final price = chosen?.fullPricePhase?.price;
        if (chosen == null ||
            price == null ||
            price.amountMicros <= 0 ||
            price.formatted.isEmpty)
          continue;
        choices[period] = (
          plan: BillingPlan(
            period: period,
            price: price.formatted,
            hasTrial: offeredTrial,
          ),
          parameters: rc.PurchaseParams.subscriptionOption(chosen),
        );
      }
    }
    return choices;
  }

  static bool _isPlayProduct(String product) =>
      product == _productPrefix || product.startsWith('$_productPrefix:');

  static bool _oneWeek(String? period) => period == 'P7D' || period == 'P1W';

  static bool _matchesPlan(
    rc.SubscriptionOption option,
    String id,
    BillingPeriod period,
  ) =>
      _isPlayProduct(option.productId) &&
      (option.id == id ||
          option.id.startsWith('$id:') ||
          option.storeProductId == '$_productPrefix:$id') &&
      option.billingPeriod?.iso8601 == _periods[period];

  static Future<Map<String, rc.IntroEligibility>> _appleEligibility(
    List<rc.Package> packages,
  ) async {
    if (packages.isEmpty) return const {};
    try {
      return await rc.Purchases.checkTrialOrIntroductoryPriceEligibility(
        packages
            .map((package) => package.storeProduct.identifier)
            .toList(growable: false),
      );
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<PurchaseOutcome> purchase(BillingPlan displayed) async {
    try {
      final current = (await _loadOffers())[displayed.period];
      if (current == null ||
          current.plan.price != displayed.price ||
          current.plan.hasTrial != displayed.hasTrial) {
        return const PurchaseOutcome(PurchaseStatus.changed);
      }
      final result = await rc.Purchases.purchase(current.parameters);
      return PurchaseOutcome(
        PurchaseStatus.completed,
        _proof(result.customerInfo),
      );
    } on PlatformException catch (error) {
      return PurchaseOutcome(switch (rc.PurchasesErrorHelper.getErrorCode(
        error,
      )) {
        rc.PurchasesErrorCode.purchaseCancelledError => PurchaseStatus.canceled,
        rc.PurchasesErrorCode.paymentPendingError => PurchaseStatus.pending,
        _ => PurchaseStatus.unavailable,
      });
    } catch (_) {
      return const PurchaseOutcome(PurchaseStatus.unavailable);
    }
  }

  @override
  Future<bool> manage() async {
    final destination = switch (store) {
      BillingStore.apple => Uri.https(
        'apps.apple.com',
        '/account/subscriptions',
      ),
      BillingStore.google => Uri.https(
        'play.google.com',
        '/store/account/subscriptions',
      ),
      null => null,
    };
    if (destination == null) return false;
    return launchUrl(destination, mode: LaunchMode.externalApplication);
  }

  void dispose() {
    _disposed = true;
    if (_listening) rc.Purchases.removeCustomerInfoUpdateListener(_onInfo);
    unawaited(_updates.close());
  }
}
