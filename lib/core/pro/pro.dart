import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart' show sharedPrefsProvider;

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

/// The Ultra entitlement: subscriptions only, with the large cloud
/// allowances. Ultra products carry `pro` too, so Ultra includes Pro.
const String kUltraEntitlement = 'ultra';

/// Store product identifiers (identical on the App Store and Google Play).
abstract final class ProProductIds {
  static const monthly = 'kachaow_pro_monthly';
  static const yearly = 'kachaow_pro_yearly';
  static const lifetime = 'kachaow_pro_lifetime';
  static const ultraMonthly = 'kachaow_ultra_monthly';
  static const ultraYearly = 'kachaow_ultra_yearly';
}

/// RevenueCat package identifiers of the Ultra plans in the "default"
/// offering (custom packages, next to the standard Pro ones).
abstract final class UltraPackageIds {
  static const monthly = 'ultra_monthly';
  static const yearly = 'ultra_annual';
}

/// Ultra store products (subscriptions only, never lifetime).
abstract final class UltraProductIds {
  static const monthly = 'kachaow_ultra_monthly';
  static const yearly = 'kachaow_ultra_yearly';
}

/// What the reader has: nothing, Pro (monthly, yearly or lifetime) or
/// Ultra (Pro plus the large cloud allowances). Features that differ by tier
/// read [proTierProvider]; on/off Pro gates keep using [proStatusProvider].
enum ProTier {
  free,
  pro,
  ultra;

  bool get isPro => this != ProTier.free;
  bool get isUltra => this == ProTier.ultra;
}

/// SharedPreferences key of the last tier the store confirmed.
const kProTierLastKnownKey = 'pro.lastKnownTier';

/// The current tier, kept in step with [proStatusProvider] by
/// `lib/features/pro/` (free until the store answers, or in tests).
final proTierProvider = NotifierProvider<ProTierStatus, ProTier>(
  ProTierStatus.new,
);

class ProTierStatus extends Notifier<ProTier> {
  @override
  ProTier build() {
    final pro = ref.read(proStatusProvider);
    if (!pro) return ProTier.free;
    try {
      final saved = ref.read(sharedPrefsProvider).getString(kProTierLastKnownKey);
      return saved == ProTier.ultra.name ? ProTier.ultra : ProTier.pro;
    } catch (_) {
      return ProTier.pro;
    }
  }

  /// Set by the purchases layer when the entitlements change.
  void set(ProTier tier) {
    state = tier;
    try {
      ref.read(sharedPrefsProvider).setString(kProTierLastKnownKey, tier.name);
    } catch (_) {}
  }
}

/// Features that can be gated behind Pro. Whether each is actually gated is
/// decided by [isProFeatureGated] (one switchboard, see docs/premium.html).
///
/// The downloadable on-device voices (neural and "Advanced") are free, so
/// they have no entry here.
enum ProFeature {
  /// Studio Voices: cloud voices we provide through our TTS proxy
  /// (ElevenLabs underneath). Never name the provider in user-facing copy.
  elevenLabsVoices,

  /// Rich lock-screen media controls with sleep-timer edit (the Android
  /// media notification). iOS shows the system Now Playing card only, so
  /// there this gates nothing and isn't advertised (`proBenefitsHere`).
  liveActivity,

  /// Highlights export, notebook export.
  annotationExport,

  /// Extra page themes and fonts beyond the free set.
  premiumTypography,

  /// Detailed reading statistics and history.
  advancedStats,

  /// Unlimited collections.
  unlimitedCollections,

  /// On-device recaps ("Previously in this book", chapter recaps) written
  /// by Apple Intelligence. iOS only, on eligible devices.
  recaps,
}

/// The current entitlement. `lib/features/pro/` overrides this with the
/// live RevenueCat-backed value; until then (and in tests) it is false.
final proStatusProvider = NotifierProvider<ProStatus, bool>(ProStatus.new);

/// SharedPreferences key of the last entitlement the store confirmed, so a
/// Pro reader's fonts and themes don't flash to the defaults at launch while
/// the store is still answering (or when it's offline).
const kProLastKnownKey = 'pro.lastKnown';

class ProStatus extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref.read(sharedPrefsProvider).getBool(kProLastKnownKey) ?? false;
    } catch (_) {
      return false; // No prefs (some tests).
    }
  }

  /// Set by the purchases layer when the entitlement changes.
  void set(bool active) {
    state = active;
    try {
      ref.read(sharedPrefsProvider).setBool(kProLastKnownKey, active);
    } catch (_) {}
  }
}

/// Whether [feature] requires Pro. Kept as data so the product decision
/// (docs/premium.html, "Free vs Pro") maps to code in one place.
///
/// The free app stays a complete reader: every reading mode, every import
/// format, system voices and every downloadable on-device voice (small
/// neural and large "Advanced" models alike), highlights and notes, themes,
/// the core fonts (including the accessibility faces), the daily goal and
/// streak. Pro adds what costs us money or serves power readers:
///
///  * Studio Voices (cloud voices);
///  * lock-screen sleep-timer controls on Android (plain lock-screen
///    controls stay free);
///  * exporting highlights and notebooks (copying one stays free);
///  * the extended font and page-theme library;
///  * full statistics history and charts (today, the week and the streak
///    stay free);
///  * more than three collections;
///  * on-device recaps (iOS with Apple Intelligence).
bool isProFeatureGated(ProFeature feature) => switch (feature) {
  ProFeature.elevenLabsVoices => true,
  ProFeature.liveActivity => true,
  ProFeature.annotationExport => true,
  ProFeature.premiumTypography => true,
  ProFeature.advancedStats => true,
  ProFeature.unlimitedCollections => true,
  ProFeature.recaps => true,
};

/// Collections a free library may hold ([ProFeature.unlimitedCollections]).
const int kFreeCollectionLimit = 3;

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
