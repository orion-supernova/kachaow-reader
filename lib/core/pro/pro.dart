import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ka-Chaow Pro: the shared entitlement interface.
///
/// Every feature that is (or may become) Pro-only asks this file, never
/// RevenueCat directly, so the paywall, purchases and the gating rules live
/// in one place (`lib/features/pro/`) and can change without touching the
/// features.
///
/// The RevenueCat entitlement identifier is [kProEntitlement]; store
/// product identifiers are [ProProductIds].
const String kProEntitlement = 'pro';

/// Store product identifiers (identical on the App Store and Google Play).
abstract final class ProProductIds {
  static const monthly = 'kachaow_pro_monthly';
  static const yearly = 'kachaow_pro_yearly';
  static const lifetime = 'kachaow_pro_lifetime';
}

/// Features that can be gated behind Pro. Whether each is actually gated is
/// decided by [isProFeatureGated] (one switchboard, see docs/premium.html).
enum ProFeature {
  /// Cloud voices through ElevenLabs.
  elevenLabsVoices,

  /// "Advanced" on-device neural voices (large local models).
  advancedVoices,

  /// Lock-screen Live Activity / rich media controls with sleep-timer edit.
  liveActivity,

  /// Highlights export, notebook export.
  annotationExport,

  /// Extra page themes and fonts beyond the free set.
  premiumTypography,

  /// Detailed reading statistics and history.
  advancedStats,

  /// Unlimited collections.
  unlimitedCollections,
}

/// The current entitlement. `lib/features/pro/` overrides this with the
/// live RevenueCat-backed value; until then (and in tests) it is false.
final proStatusProvider = NotifierProvider<ProStatus, bool>(ProStatus.new);

class ProStatus extends Notifier<bool> {
  @override
  bool build() => false;

  /// Set by the purchases layer when the entitlement changes.
  // ignore: use_setters_to_change_properties
  void set(bool active) => state = active;
}

/// Whether [feature] requires Pro. Kept as data so the product decision
/// (docs/premium.html) maps to code in one place.
bool isProFeatureGated(ProFeature feature) => switch (feature) {
  ProFeature.elevenLabsVoices => true,
  ProFeature.advancedVoices => true,
  ProFeature.liveActivity => false,
  ProFeature.annotationExport => false,
  ProFeature.premiumTypography => false,
  ProFeature.advancedStats => false,
  ProFeature.unlimitedCollections => false,
};

/// True when the user may use [feature] now.
bool canUseProFeature(WidgetRef ref, ProFeature feature) =>
    !isProFeatureGated(feature) || ref.read(proStatusProvider);

/// Presents the paywall for [feature]. Returns true if the user now has
/// access. `lib/features/pro/` registers the real presenter at startup via
/// [ProPaywall.presenter]; the default just reports "no access".
abstract final class ProPaywall {
  static Future<bool> Function(BuildContext context, ProFeature? feature)
  presenter = (_, _) async => false;

  /// Gate helper: returns true immediately if allowed, otherwise shows the
  /// paywall and returns whether access was gained.
  static Future<bool> ensure(
    BuildContext context,
    WidgetRef ref,
    ProFeature feature,
  ) async {
    if (canUseProFeature(ref, feature)) return true;
    return presenter(context, feature);
  }
}
