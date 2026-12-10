import 'package:flutter/foundation.dart';

/// Every store / legal value Ka-Chaow Pro depends on, in one place.
///
/// ## RevenueCat public SDK keys
///
/// RevenueCat's *public* SDK keys (`appl_…`, `goog_…`) are designed to ship
/// inside apps, so they are set at build time without any secret handling:
///
/// ```sh
/// flutter build ipa \
///   --dart-define=RC_APPLE_KEY=appl_xxxxxxxxxxxxxxxxxxxxxxxxxxx \
///   --dart-define=RC_GOOGLE_KEY=goog_xxxxxxxxxxxxxxxxxxxxxxxxxxx
/// ```
///
/// or from a file: `--dart-define-from-file=config/revenuecat.json` holding
/// `{"RC_APPLE_KEY": "appl_…", "RC_GOOGLE_KEY": "goog_…"}` (see
/// `config/revenuecat.example.json`).
///
/// With no key for the running platform the app runs in a graceful
/// "store unavailable" mode: the paywall says so and nothing crashes.
abstract final class ProConfig {
  /// RevenueCat public SDK key for the App Store (iOS, iPadOS, macOS).
  /// Public by design (RevenueCat ships it in every app); a
  /// `--dart-define=RC_APPLE_KEY=…` overrides it, and an empty override
  /// (`--dart-define=RC_APPLE_KEY=`) runs the store-unavailable mode.
  static const appleKey = String.fromEnvironment(
    'RC_APPLE_KEY',
    defaultValue: kDefaultAppleKey,
  );

  /// The project's App Store public SDK key.
  static const kDefaultAppleKey = 'appl_TIDYJLSaJfZPKqpXAvHDVasvMFq';

  /// RevenueCat public SDK key for Google Play. Empty for now (no Play
  /// account yet), so Android runs in the store-unavailable mode until a
  /// `goog_…` key is set here or with `--dart-define=RC_GOOGLE_KEY=…`.
  static const googleKey = String.fromEnvironment('RC_GOOGLE_KEY');

  /// The RevenueCat offering the paywall shows. When it is missing the app
  /// falls back to the offering marked *current* in the dashboard.
  static const offeringId = String.fromEnvironment(
    'RC_OFFERING',
    defaultValue: 'default',
  );

  /// Shows the hidden developer menu (Pro debug toggle) in release builds
  /// too: `--dart-define=KA_DEV_MENU=true`. Always on in debug builds.
  static const devMenuFlag = bool.fromEnvironment('KA_DEV_MENU');

  static bool get devMenuEnabled => kDebugMode || devMenuFlag;

  /// The Android application id / iOS bundle id, for store deep links.
  static const packageName = 'com.walhallaa.kachaowReader.v02';

  /// The free-trial length the copy assumes when the store does not say
  /// (the yearly plan's introductory offer). The store's own value wins.
  static const fallbackTrialDays = 7; // The yearly plan: a 1-week free trial.
}

/// Legal and store links shown on the paywall and in Settings.
///
/// [terms] and [privacy] are PLACEHOLDERS: replace them with the published
/// pages before submitting (App Store Schedule 2 §3.8(b), guideline
/// 5.1.1(i); Google Play subscriptions policy).
abstract final class ProLinks {
  /// PLACEHOLDER: the Terms of Use (EULA). Apple's standard EULA is a valid
  /// choice: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
  static const terms = 'https://kachaow.app/terms';

  /// PLACEHOLDER: the Privacy Policy.
  static const privacy = 'https://kachaow.app/privacy';

  /// App Store subscription management (iOS, iPadOS, macOS).
  static const appleManage = 'https://apps.apple.com/account/subscriptions';

  /// Google Play subscription management, optionally for one product.
  static String googleManage([String? productId]) => productId == null
      ? 'https://play.google.com/store/account/subscriptions'
      : 'https://play.google.com/store/account/subscriptions'
            '?sku=${Uri.encodeQueryComponent(productId)}'
            '&package=${ProConfig.packageName}';
}
