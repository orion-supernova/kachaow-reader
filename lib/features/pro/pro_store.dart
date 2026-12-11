import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../providers.dart';
import 'pro_config.dart';
import 'purchases_gateway.dart';
import 'revenuecat_gateway.dart';

/// The store the app uses. Overridden with a fake in tests; falls back to
/// [UnavailablePurchasesGateway] when no SDK key is configured for this
/// platform, so a build without keys simply shows "store unavailable".
final purchasesGatewayProvider = Provider<PurchasesGateway>((ref) {
  final rc = RevenueCatGateway();
  return rc.isConfigured ? rc : const UnavailablePurchasesGateway();
});

/// Whether the hidden developer menu (Pro debug toggle) is available.
/// A provider so tests can turn it on in any build mode.
final proDevMenuEnabledProvider = Provider<bool>(
  (ref) => ProConfig.devMenuEnabled,
);

enum ProStoreStatus {
  /// [ProStoreController.init] hasn't run yet.
  idle,

  /// Talking to the store.
  loading,

  /// Plans loaded (possibly empty if the offering has no packages).
  ready,

  /// No store here: no key configured, or an unsupported platform.
  unavailable,

  /// The store couldn't be reached; [ProStoreController.loadPlans] retries.
  error,
}

@immutable
class ProStoreState {
  const ProStoreState({
    this.status = ProStoreStatus.idle,
    this.plans = const [],
    this.entitlement = ProEntitlement.none,
    this.debugOverride,
    this.busy = false,
  });

  final ProStoreStatus status;
  final List<ProPlan> plans;
  final ProEntitlement entitlement;

  /// Developer override of the entitlement (null = follow the store).
  final bool? debugOverride;

  /// A purchase or restore is in flight.
  final bool busy;

  bool get isPro => debugOverride ?? entitlement.active;

  /// Free, Pro or Ultra (a developer "Pro on" override means Pro).
  ProTier get tier => !isPro
      ? ProTier.free
      : debugOverride == null && entitlement.ultra
      ? ProTier.ultra
      : ProTier.pro;

  ProPlan? plan(ProPlanKind kind) {
    for (final p in plans) {
      if (p.kind == kind) return p;
    }
    return null;
  }

  ProStoreState copyWith({
    ProStoreStatus? status,
    List<ProPlan>? plans,
    ProEntitlement? entitlement,
    bool? Function()? debugOverride,
    bool? busy,
  }) => ProStoreState(
    status: status ?? this.status,
    plans: plans ?? this.plans,
    entitlement: entitlement ?? this.entitlement,
    debugOverride: debugOverride == null ? this.debugOverride : debugOverride(),
    busy: busy ?? this.busy,
  );
}

/// SharedPreferences key of the developer Pro override ('on' / 'off').
const kProDebugOverrideKey = 'pro.debugOverride';

/// The purchases state machine: configures the store once, mirrors the
/// `pro` entitlement into [proStatusProvider] (what every feature reads),
/// loads the plans with their localized prices, and runs purchases and
/// restores with their outcomes mapped to calm, user-facing states.
class ProStoreController extends Notifier<ProStoreState> {
  StreamSubscription<ProEntitlement>? _sub;
  Future<void>? _init;

  PurchasesGateway get _gateway => ref.read(purchasesGatewayProvider);

  @override
  ProStoreState build() {
    ref.onDispose(() => _sub?.cancel());
    bool? override;
    if (ref.read(proDevMenuEnabledProvider)) {
      override = switch (ref
          .read(sharedPrefsProvider)
          .getString(kProDebugOverrideKey)) {
        'on' => true,
        'off' => false,
        _ => null,
      };
    }
    return ProStoreState(debugOverride: override);
  }

  void _set(ProStoreState next) {
    state = next;
    final status = ref.read(proStatusProvider);
    if (status != next.isPro) {
      ref.read(proStatusProvider.notifier).set(next.isPro);
    }
    if (ref.read(proTierProvider) != next.tier) {
      ref.read(proTierProvider.notifier).set(next.tier);
    }
  }

  /// Configures the store and loads the entitlement and plans. Safe to
  /// call repeatedly; the work runs once (plans can be reloaded with
  /// [loadPlans]).
  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    // Never touch state synchronously: init() is called from initState.
    await Future<void>.value();
    final gateway = _gateway;
    if (!gateway.isConfigured) {
      _set(state.copyWith(status: ProStoreStatus.unavailable));
      return;
    }
    _set(state.copyWith(status: ProStoreStatus.loading));
    try {
      await gateway.configure();
    } catch (e) {
      debugPrint('Pro: store configuration failed: $e');
      _set(state.copyWith(status: ProStoreStatus.unavailable));
      return;
    }
    _sub = gateway.entitlementUpdates.listen(
      (ent) => _set(state.copyWith(entitlement: ent)),
    );
    try {
      _set(state.copyWith(entitlement: await gateway.entitlement()));
    } catch (e) {
      // Offline at launch: the paywall retries; features stay as they were.
      debugPrint('Pro: entitlement fetch failed: $e');
    }
    await loadPlans();
  }

  /// (Re)loads the plans; a failure leaves [ProStoreStatus.error].
  Future<void> loadPlans() async {
    final gateway = _gateway;
    if (!gateway.isConfigured) {
      _set(state.copyWith(status: ProStoreStatus.unavailable));
      return;
    }
    _set(state.copyWith(status: ProStoreStatus.loading));
    try {
      final plans = await gateway.plans();
      _set(state.copyWith(status: ProStoreStatus.ready, plans: plans));
    } catch (e) {
      debugPrint('Pro: offerings failed: $e');
      _set(state.copyWith(status: ProStoreStatus.error));
    }
  }

  Future<PurchaseOutcome> purchase(ProPlan plan) async {
    if (state.busy) {
      return const PurchaseOutcome(PurchaseResultKind.unknown);
    }
    _set(state.copyWith(busy: true));
    try {
      final outcome = await _gateway.purchase(plan);
      _set(
        state.copyWith(
          busy: false,
          entitlement: outcome.entitlement ?? state.entitlement,
        ),
      );
      return outcome;
    } catch (e) {
      _set(state.copyWith(busy: false));
      return PurchaseOutcome(PurchaseResultKind.unknown, message: '$e');
    }
  }

  Future<RestoreOutcome> restore() async {
    if (state.busy) return const RestoreOutcome(RestoreResultKind.failed);
    if (!_gateway.isConfigured) {
      return const RestoreOutcome(RestoreResultKind.failed);
    }
    _set(state.copyWith(busy: true));
    try {
      final outcome = await _gateway.restore();
      _set(
        state.copyWith(
          busy: false,
          entitlement: outcome.entitlement ?? state.entitlement,
        ),
      );
      return outcome;
    } catch (_) {
      _set(state.copyWith(busy: false));
      return const RestoreOutcome(RestoreResultKind.failed);
    }
  }

  /// Developer override: true / false forces Pro on / off, null follows
  /// the store. Ignored unless the developer menu is enabled.
  void setDebugOverride(bool? value) {
    if (!ref.read(proDevMenuEnabledProvider)) return;
    final prefs = ref.read(sharedPrefsProvider);
    if (value == null) {
      prefs.remove(kProDebugOverrideKey);
    } else {
      prefs.setString(kProDebugOverrideKey, value ? 'on' : 'off');
    }
    _set(state.copyWith(debugOverride: () => value));
  }
}

final proStoreProvider = NotifierProvider<ProStoreController, ProStoreState>(
  ProStoreController.new,
);
