import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:purchases_flutter/purchases_flutter.dart';

import '../../core/pro/pro.dart';
import 'pro_config.dart';
import 'purchases_gateway.dart';

/// The RevenueCat-backed store.
///
/// Expects, in the RevenueCat dashboard:
///  * entitlement `pro` ([kProEntitlement]) attached to all three products;
///  * an offering ([ProConfig.offeringId], `default`) marked current, with
///    the packages `$rc_monthly` → `kachaow_pro_monthly`, `$rc_annual` →
///    `kachaow_pro_yearly` and `$rc_lifetime` → `kachaow_pro_lifetime`.
///
/// Packages are matched by type first and by product id second, so custom
/// package identifiers also work as long as the product ids match.
class RevenueCatGateway implements PurchasesGateway {
  RevenueCatGateway({String? apiKey}) : _apiKey = apiKey ?? platformKey();

  final String _apiKey;
  final _updates = StreamController<ProEntitlement>.broadcast();
  bool _configured = false;
  Future<void>? _configuring;

  /// The SDK key for the running platform, or '' (store unavailable).
  /// Windows, Linux and web have no RevenueCat store.
  static String platformKey() {
    if (kIsWeb) return '';
    if (Platform.isIOS || Platform.isMacOS) return ProConfig.appleKey;
    if (Platform.isAndroid) return ProConfig.googleKey;
    return '';
  }

  @override
  bool get isConfigured => _apiKey.isNotEmpty;

  @override
  Future<void> configure() {
    if (_configured || !isConfigured) return Future.value();
    // One configuration even when the store and the cloud-voice client
    // ask at the same time; a failure lets the next call try again.
    return _configuring ??= _configure().whenComplete(
      () => _configuring = null,
    );
  }

  Future<void> _configure() async {
    if (kDebugMode) await Purchases.setLogLevel(LogLevel.info);
    await Purchases.configure(PurchasesConfiguration(_apiKey));
    Purchases.addCustomerInfoUpdateListener(
      (info) => _updates.add(_entitlementFrom(info)),
    );
    _configured = true;
  }

  @override
  Stream<ProEntitlement> get entitlementUpdates => _updates.stream;

  @override
  Future<String?> appUserId() async {
    if (!isConfigured) return null;
    try {
      await configure();
      final id = await Purchases.appUserID;
      return id.isEmpty ? null : id;
    } catch (e) {
      debugPrint('RevenueCat appUserID unavailable: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<ProEntitlement> entitlement() async =>
      _entitlementFrom(await Purchases.getCustomerInfo());

  @override
  Future<List<ProPlan>> plans() async {
    final offerings = await Purchases.getOfferings();
    final offering = offerings.all[ProConfig.offeringId] ?? offerings.current;
    if (offering == null) return const [];

    Package? find(PackageType type, String productId) {
      for (final p in offering.availablePackages) {
        if (p.packageType == type) return p;
      }
      for (final p in offering.availablePackages) {
        if (p.storeProduct.identifier == productId ||
            p.storeProduct.identifier.startsWith('$productId:')) {
          return p;
        }
      }
      return null;
    }

    // Ultra: custom packages, found by identifier (or product id).
    Package? findUltra(String packageId, String productId) {
      for (final p in offering.availablePackages) {
        if (p.identifier == packageId) return p;
      }
      for (final p in offering.availablePackages) {
        if (p.storeProduct.identifier == productId ||
            p.storeProduct.identifier.startsWith('$productId:')) {
          return p;
        }
      }
      return null;
    }

    final found = <(ProPlanKind, Package)>[
      if (find(PackageType.monthly, ProProductIds.monthly) case final p?)
        (ProPlanKind.monthly, p),
      if (find(PackageType.annual, ProProductIds.yearly) case final p?)
        (ProPlanKind.yearly, p),
      if (find(PackageType.lifetime, ProProductIds.lifetime) case final p?)
        (ProPlanKind.lifetime, p),
      if (findUltra(UltraPackageIds.monthly, ProProductIds.ultraMonthly)
          case final p?)
        (ProPlanKind.ultraMonthly, p),
      if (findUltra(UltraPackageIds.yearly, ProProductIds.ultraYearly)
          case final p?)
        (ProPlanKind.ultraYearly, p),
    ];

    // Trial eligibility: StoreKit knows it per product. On Google Play the
    // offer is only returned to eligible users, so a present free phase is
    // already the answer.
    var eligibility = <String, IntroEligibility>{};
    if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
      try {
        eligibility = await Purchases.checkTrialOrIntroductoryPriceEligibility([
          for (final (_, p) in found) p.storeProduct.identifier,
        ]);
      } catch (_) {
        // Unknown eligibility: show the offer, the store has the last word.
      }
    }

    return [
      for (final (kind, p) in found)
        _planFrom(kind, p, eligibility[p.storeProduct.identifier]),
    ];
  }

  ProPlan _planFrom(ProPlanKind kind, Package p, IntroEligibility? e) {
    final product = p.storeProduct;
    ProTrial? trial;
    final intro = product.introductoryPrice;
    final free = product.defaultOption?.freePhase;
    if (free?.billingPeriod case final period?) {
      trial = ProTrial(days: periodDays(period.unit.name, period.value));
    } else if (intro != null) {
      final days =
          periodDays(intro.periodUnit.name, intro.periodNumberOfUnits) *
          (intro.cycles < 1 ? 1 : intro.cycles);
      trial = ProTrial(
        days: days,
        priceString: intro.price == 0 ? null : intro.priceString,
      );
    }
    final eligible = switch (e?.status) {
      IntroEligibilityStatus.introEligibilityStatusIneligible => false,
      IntroEligibilityStatus.introEligibilityStatusNoIntroOfferExists => false,
      _ => true,
    };
    return ProPlan(
      kind: kind,
      productId: product.identifier,
      priceString: product.priceString,
      price: product.price,
      currencyCode: product.currencyCode,
      trial: trial,
      trialEligible: trial != null && eligible,
      handle: p,
    );
  }

  @override
  Future<PurchaseOutcome> purchase(ProPlan plan) async {
    final package = plan.handle;
    if (package is! Package) {
      return const PurchaseOutcome(PurchaseResultKind.unknown);
    }
    try {
      final result = await Purchases.purchase(PurchaseParams.package(package));
      final ent = _entitlementFrom(result.customerInfo);
      return PurchaseOutcome(
        ent.active ? PurchaseResultKind.success : PurchaseResultKind.pending,
        entitlement: ent,
      );
    } on PlatformException catch (e) {
      return PurchaseOutcome(_kindFor(e), message: e.message);
    }
  }

  @override
  Future<RestoreOutcome> restore() async {
    try {
      final ent = _entitlementFrom(await Purchases.restorePurchases());
      return RestoreOutcome(
        ent.active
            ? RestoreResultKind.restored
            : RestoreResultKind.nothingToRestore,
        entitlement: ent,
      );
    } on PlatformException catch (e) {
      return RestoreOutcome(
        _kindFor(e) == PurchaseResultKind.network
            ? RestoreResultKind.network
            : RestoreResultKind.failed,
      );
    }
  }

  static PurchaseResultKind _kindFor(
    PlatformException e,
  ) => switch (PurchasesErrorHelper.getErrorCode(e)) {
    PurchasesErrorCode.purchaseCancelledError => PurchaseResultKind.cancelled,
    PurchasesErrorCode.paymentPendingError => PurchaseResultKind.pending,
    PurchasesErrorCode.productAlreadyPurchasedError =>
      PurchaseResultKind.alreadyOwned,
    PurchasesErrorCode.purchaseNotAllowedError => PurchaseResultKind.notAllowed,
    PurchasesErrorCode.networkError ||
    PurchasesErrorCode.offlineConnectionError => PurchaseResultKind.network,
    PurchasesErrorCode.storeProblemError => PurchaseResultKind.storeProblem,
    _ => PurchaseResultKind.unknown,
  };

  static ProEntitlement _entitlementFrom(CustomerInfo info) {
    final ultra = info.entitlements.all[kUltraEntitlement];
    final ultraActive = ultra != null && ultra.isActive;
    // Ultra products carry `pro` too; prefer the Ultra entitlement's details.
    final e = ultraActive ? ultra : info.entitlements.all[kProEntitlement];
    if (e == null || !e.isActive) {
      return ProEntitlement(active: false, managementUrl: info.managementURL);
    }
    return ProEntitlement(
      active: true,
      ultra: ultraActive,
      productId: e.productIdentifier,
      willRenew: e.willRenew,
      isTrial: e.periodType == PeriodType.trial,
      expiresAt: e.expirationDate == null
          ? null
          : DateTime.tryParse(e.expirationDate!),
      store: switch (e.store) {
        Store.appStore || Store.macAppStore => ProStore.appStore,
        Store.playStore => ProStore.playStore,
        _ => ProStore.other,
      },
      managementUrl: info.managementURL,
    );
  }
}
