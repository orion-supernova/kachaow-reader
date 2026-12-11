import 'package:flutter/foundation.dart';

/// Build-time configuration for accounts and friends.
///
/// Everything here is public by nature (OAuth client ids ship inside every
/// app); set per build with `--dart-define` or `--dart-define-from-file`
/// (see `config/social.example.json`). With a value missing, that sign-in
/// button simply isn't offered and the rest keeps working.
abstract final class SocialConfig {
  /// The backend (self-hosted Convex) the app talks to. Functions are
  /// called over its HTTP API: `POST <url>/api/query|mutation|action`.
  static const backendUrl = String.fromEnvironment(
    'SOCIAL_BACKEND_URL',
    defaultValue: 'https://kachaow-api.walhallaa.com',
  );

  /// Compile-time kill switch: `--dart-define=SOCIAL=false` builds an app
  /// with no Friends tab and no account rows.
  static const enabled = bool.fromEnvironment('SOCIAL', defaultValue: true);

  /// Where invite links point; the server serves a small page there that
  /// opens the app (`kachaow://add/<code>`) or the stores.
  static String inviteUrl(String code) => '$backendUrl/v1/add/$code';

  /// Where book club invite links point (`kachaow://club/<code>` in the app).
  static String clubInviteUrl(String code) => '$backendUrl/v1/club/$code';

  /// The app's own link scheme (Info.plist / AndroidManifest).
  static const linkScheme = 'kachaow';

  /// Google Sign-In: the iOS OAuth client id (`….apps.googleusercontent.com`).
  /// Its reversed form must also be in Info.plist's URL types
  /// (`GOOGLE_REVERSED_CLIENT_ID` in ios/Flutter/Social.xcconfig).
  static const googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
  );

  /// Google Sign-In: the *web* OAuth client id, used as the server client
  /// id so Android's Credential Manager returns an ID token for us.
  static const googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );

  /// Sign in with Apple on Android (web flow): the Services ID and the
  /// server callback it returns to.
  static const appleServicesId = String.fromEnvironment('APPLE_SERVICES_ID');
  static String get appleRedirectUrl => '$backendUrl/v1/auth/apple/callback';

  static bool get _isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Sign in with Apple: native on iOS; on Android only with a Services ID.
  static bool get appleAvailable =>
      enabled && (_isIOS || (_isAndroid && appleServicesId.isNotEmpty));

  /// Google: iOS needs its client id, Android the server client id.
  static bool get googleAvailable =>
      enabled &&
      ((_isIOS && googleIosClientId.isNotEmpty) ||
          (_isAndroid && googleServerClientId.isNotEmpty));

  /// Whether this build can offer accounts at all. iOS always can (Sign in
  /// with Apple needs no setup in the app); Android once a Google client id
  /// or an Apple Services ID is configured. Desktop and web don't, and
  /// there the Friends tab simply isn't shown.
  static bool get supported => appleAvailable || googleAvailable;
}
