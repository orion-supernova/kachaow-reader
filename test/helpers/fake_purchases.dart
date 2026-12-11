import 'dart:async';

import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/features/onboarding/goal_reminders.dart';
import 'package:kachaow_reader/features/pro/purchases_gateway.dart';

/// A scriptable store for paywall / purchases tests and screenshots.
class FakePurchasesGateway implements PurchasesGateway {
  FakePurchasesGateway({
    this.configured = true,
    List<ProPlan>? plans,
    this.purchaseResult = PurchaseResultKind.success,
    this.restoreResult = RestoreResultKind.nothingToRestore,
    this.failPlans = false,
    this.entitlementAtStart = ProEntitlement.none,
  }) : plansList = plans ?? samplePlans();

  final bool configured;
  List<ProPlan> plansList;
  PurchaseResultKind purchaseResult;
  RestoreResultKind restoreResult;
  bool failPlans;
  ProEntitlement entitlementAtStart;

  /// Completes plans() only when set and completed (loading state).
  Completer<void>? plansGate;

  final updates = StreamController<ProEntitlement>.broadcast();
  int purchases = 0;
  int restores = 0;

  /// Called with every plan bought.
  void Function(ProPlan plan)? onPurchase;
  int configures = 0;

  static const activeYearly = ProEntitlement(
    active: true,
    productId: ProProductIds.yearly,
    willRenew: true,
    store: ProStore.appStore,
  );

  static List<ProPlan> samplePlans({bool trialEligible = true}) => [
    const ProPlan(
      kind: ProPlanKind.monthly,
      productId: ProProductIds.monthly,
      priceString: r'$4.99',
      price: 4.99,
      currencyCode: 'USD',
    ),
    ProPlan(
      kind: ProPlanKind.yearly,
      productId: ProProductIds.yearly,
      priceString: r'$29.99',
      price: 29.99,
      currencyCode: 'USD',
      trial: const ProTrial(days: 7),
      trialEligible: trialEligible,
    ),
    const ProPlan(
      kind: ProPlanKind.lifetime,
      productId: ProProductIds.lifetime,
      priceString: r'$69.99',
      price: 69.99,
      currencyCode: 'USD',
    ),
  ];

  /// [samplePlans] plus the two Ultra plans.
  static List<ProPlan> samplePlansWithUltra() => [
    ...samplePlans(),
    const ProPlan(
      kind: ProPlanKind.ultraMonthly,
      productId: ProProductIds.ultraMonthly,
      priceString: r'$14.99',
      price: 14.99,
      currencyCode: 'USD',
    ),
    const ProPlan(
      kind: ProPlanKind.ultraYearly,
      productId: ProProductIds.ultraYearly,
      priceString: r'$99.99',
      price: 99.99,
      currencyCode: 'USD',
      trial: ProTrial(days: 7),
    ),
  ];

  @override
  bool get isConfigured => configured;

  @override
  Future<void> configure() async => configures++;

  @override
  Stream<ProEntitlement> get entitlementUpdates => updates.stream;

  @override
  Future<ProEntitlement> entitlement() async => entitlementAtStart;

  @override
  Future<List<ProPlan>> plans() async {
    final gate = plansGate;
    if (gate != null) await gate.future;
    if (failPlans) throw StateError('offline');
    return plansList;
  }

  @override
  Future<PurchaseOutcome> purchase(ProPlan plan) async {
    purchases++;
    onPurchase?.call(plan);
    if (purchaseResult == PurchaseResultKind.success) {
      return const PurchaseOutcome(
        PurchaseResultKind.success,
        entitlement: activeYearly,
      );
    }
    return PurchaseOutcome(purchaseResult);
  }

  @override
  Future<String?> appUserId() async => configured ? appUserIdValue : null;

  /// What [appUserId] answers when configured.
  String appUserIdValue = r'$RCAnonymousID:test';

  @override
  Future<RestoreOutcome> restore() async {
    restores++;
    if (restoreResult == RestoreResultKind.restored) {
      return const RestoreOutcome(
        RestoreResultKind.restored,
        entitlement: activeYearly,
      );
    }
    return RestoreOutcome(restoreResult);
  }
}

/// Records reminder calls instead of touching the OS.
class FakeReminderScheduler implements GoalReminderScheduler {
  FakeReminderScheduler({this.supported = true, this.grant = true});

  final bool supported;
  final bool grant;
  int permissionAsks = 0;
  (int, int)? scheduled;
  bool cancelled = false;

  @override
  bool get isSupported => supported;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return grant;
  }

  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    scheduled = (hour, minute);
  }

  @override
  Future<void> cancel() async => cancelled = true;
}
