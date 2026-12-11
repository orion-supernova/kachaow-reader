import 'dart:async';

import 'package:flutter/foundation.dart';

/// The store, seen through the few questions the app asks it. The real
/// implementation talks to RevenueCat (`revenuecat_gateway.dart`); tests
/// and the "no key configured" mode use their own, so the paywall and the
/// Pro state machine never touch the SDK directly.
abstract class PurchasesGateway {
  /// False when the store can't be used at all here (no SDK key for this
  /// platform, or an unsupported platform). Nothing else is called then.
  bool get isConfigured;

  /// Configures the SDK. Called once; may throw on a misconfiguration.
  Future<void> configure();

  /// Entitlement changes pushed by the store (renewals, refunds, purchases
  /// made on another device once the SDK refreshes).
  Stream<ProEntitlement> get entitlementUpdates;

  /// The current entitlement (cached by the SDK, refreshed as needed).
  Future<ProEntitlement> entitlement();

  /// The paywall's plans, with localized store prices.
  Future<List<ProPlan>> plans();

  Future<PurchaseOutcome> purchase(ProPlan plan);

  /// Restores previous purchases (App Store review requires a visible
  /// "Restore" action).
  Future<RestoreOutcome> restore();

  /// The store's customer id (RevenueCat `Purchases.appUserID`, anonymous
  /// or not), or null when the store isn't configured. Our cloud-voice
  /// proxy asks RevenueCat about this customer's `pro` entitlement.
  Future<String?> appUserId();
}

/// The plans the paywall offers: Pro monthly / yearly / lifetime, and Ultra
/// monthly / yearly (Ultra has no lifetime). Store product ids live in
/// `ProProductIds` (lib/core/pro/pro.dart).
enum ProPlanKind {
  monthly,
  yearly,
  lifetime,
  ultraMonthly,
  ultraYearly;

  /// An Ultra plan (Studio Voices hours, Premium voices, Ask in the cloud).
  bool get isUltra => this == ultraMonthly || this == ultraYearly;

  /// Billed every month.
  bool get isMonthly => this == monthly || this == ultraMonthly;

  /// Billed every year.
  bool get isYearly => this == yearly || this == ultraYearly;
}

/// A free trial (or other introductory offer) attached to a plan.
@immutable
class ProTrial {
  const ProTrial({required this.days, this.priceString});

  /// Length of the offer in days (a week = 7, a month = 30).
  final int days;

  /// The intro price for a paid intro offer; null for a free trial.
  final String? priceString;

  bool get isFree => priceString == null;
}

/// One purchasable plan, as the store prices it for this user.
@immutable
class ProPlan {
  const ProPlan({
    required this.kind,
    required this.productId,
    required this.priceString,
    required this.price,
    required this.currencyCode,
    this.trial,
    this.trialEligible = true,
    this.handle,
  });

  final ProPlanKind kind;
  final String productId;

  /// Localized, store-formatted price ("₺399,99", "$29.99").
  final String priceString;

  /// Raw price in [currencyCode], for savings maths.
  final double price;
  final String currencyCode;

  /// The introductory offer, when the product has one.
  final ProTrial? trial;

  /// Whether this user can still redeem [trial] (false after a previous
  /// trial or subscription in the same group).
  final bool trialEligible;

  /// The SDK's own package object, passed back on purchase.
  final Object? handle;

  bool get hasTrial => trial != null && trialEligible;

  bool get isSubscription => kind != ProPlanKind.lifetime;

  ProPlan copyWith({bool? trialEligible}) => ProPlan(
    kind: kind,
    productId: productId,
    priceString: priceString,
    price: price,
    currencyCode: currencyCode,
    trial: trial,
    trialEligible: trialEligible ?? this.trialEligible,
    handle: handle,
  );
}

/// Where a Pro entitlement came from (decides "Manage subscription").
enum ProStore { appStore, playStore, other }

/// The `pro` entitlement as the store sees it (and whether `ultra` is
/// active too).
@immutable
class ProEntitlement {
  const ProEntitlement({
    required this.active,
    this.ultra = false,
    this.productId,
    this.willRenew = false,
    this.isTrial = false,
    this.expiresAt,
    this.store = ProStore.other,
    this.managementUrl,
  });

  static const none = ProEntitlement(active: false);

  final bool active;

  /// The `ultra` entitlement is active (Ultra subscriptions also carry `pro`).
  final bool ultra;
  final String? productId;
  final bool willRenew;
  final bool isTrial;

  /// Null for a lifetime purchase.
  final DateTime? expiresAt;
  final ProStore store;

  /// The store's own management page for this subscription, when known.
  final String? managementUrl;

  bool get isLifetime => active && expiresAt == null;

  @override
  bool operator ==(Object other) =>
      other is ProEntitlement &&
      other.active == active &&
      other.ultra == ultra &&
      other.productId == productId &&
      other.willRenew == willRenew &&
      other.isTrial == isTrial &&
      other.expiresAt == expiresAt &&
      other.store == store &&
      other.managementUrl == managementUrl;

  @override
  int get hashCode => Object.hash(
    active,
    ultra,
    productId,
    willRenew,
    isTrial,
    expiresAt,
    store,
    managementUrl,
  );
}

/// How a purchase attempt ended.
enum PurchaseResultKind {
  success,

  /// The user closed the store sheet. Not an error: no message.
  cancelled,

  /// Awaiting approval (Ask to Buy, a pending card payment). Pro unlocks
  /// by itself when the store approves it.
  pending,

  /// The store says this account already owns it (a restore fixes it).
  alreadyOwned,

  /// Purchases are disabled on this device (parental controls, MDM).
  notAllowed,

  /// No connection, or the store timed out.
  network,

  /// The store reported a problem on its side.
  storeProblem,

  unknown,
}

@immutable
class PurchaseOutcome {
  const PurchaseOutcome(this.kind, {this.entitlement, this.message});

  final PurchaseResultKind kind;

  /// The entitlement after a successful purchase.
  final ProEntitlement? entitlement;

  /// The store's own message, for logs (never shown raw).
  final String? message;
}

enum RestoreResultKind { restored, nothingToRestore, network, failed }

@immutable
class RestoreOutcome {
  const RestoreOutcome(this.kind, {this.entitlement});

  final RestoreResultKind kind;
  final ProEntitlement? entitlement;
}

/// The store when it can't be used here (no key, unsupported platform).
class UnavailablePurchasesGateway implements PurchasesGateway {
  const UnavailablePurchasesGateway();

  @override
  bool get isConfigured => false;

  @override
  Future<void> configure() async {}

  @override
  Stream<ProEntitlement> get entitlementUpdates => const Stream.empty();

  @override
  Future<ProEntitlement> entitlement() async => ProEntitlement.none;

  @override
  Future<List<ProPlan>> plans() async => const [];

  @override
  Future<PurchaseOutcome> purchase(ProPlan plan) async =>
      const PurchaseOutcome(PurchaseResultKind.storeProblem);

  @override
  Future<RestoreOutcome> restore() async =>
      const RestoreOutcome(RestoreResultKind.failed);
  @override
  Future<String?> appUserId() async => null;
}

/// Days in a store period of [units] × [unit] (`day`, `week`, `month`,
/// `year`).
int periodDays(String unit, int units) => switch (unit) {
  'day' => units,
  'week' => units * 7,
  'month' => units * 30,
  'year' => units * 365,
  _ => units,
};

/// The yearly plan's saving against twelve months of the monthly plan, in
/// whole percent (0 when it saves nothing or prices are missing).
int yearlySavingsPercent(ProPlan? monthly, ProPlan? yearly) {
  if (monthly == null || yearly == null) return 0;
  if (monthly.currencyCode != yearly.currencyCode) return 0;
  final full = monthly.price * 12;
  if (full <= 0 || yearly.price <= 0 || yearly.price >= full) return 0;
  return ((1 - yearly.price / full) * 100).round();
}
