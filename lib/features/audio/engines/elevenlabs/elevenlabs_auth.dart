/// Where cloud-voice requests go and how they identify the customer.
///
/// Cloud voices are a Ka-Chaow Pro feature that WE pay for per character,
/// so the app never holds an ElevenLabs key. Every request goes to our TTS
/// proxy (`server/tts-proxy`, Firebase Cloud Functions), which checks the
/// RevenueCat `pro` entitlement, meters a monthly character allowance and
/// forwards to ElevenLabs with the key it keeps in Secret Manager.
abstract final class TtsProxyConfig {
  /// The proxy's base URL; `/voices`, `/tts` and `/quota` are appended.
  ///
  /// Override per build: `--dart-define=TTS_PROXY_URL=https://…`. The
  /// default is the Cloud Functions URL of the `kachaow-reader` Firebase
  /// project (see server/tts-proxy/README.md).
  static const baseUrl = String.fromEnvironment(
    'TTS_PROXY_URL',
    defaultValue: 'https://us-central1-kachaow-reader.cloudfunctions.net',
  );

  /// Header carrying the RevenueCat app user id (`Purchases.appUserID`).
  static const appUserHeader = 'X-RC-App-User-Id';

  /// Header carrying a Firebase App Check token, once the app sends one.
  static const appCheckHeader = 'X-Firebase-AppCheck';

  /// Longest text the proxy accepts per request (its MAX_CHARS_PER_REQUEST).
  /// Longer sentences are narrated on-device instead.
  static const maxCharsPerRequest = 2500;
}

/// How requests reach the proxy.
abstract interface class ElevenLabsAuth {
  /// Base URL the endpoint names are appended to.
  Uri get baseUrl;

  /// Headers for one request, or null when the customer can't be
  /// identified (no store configured on this build/platform).
  Future<Map<String, String>?> headers();
}

/// Identifies the customer by their RevenueCat app user id; the proxy asks
/// RevenueCat whether that customer is Pro.
class ProxyAuth implements ElevenLabsAuth {
  ProxyAuth({
    required this.baseUrl,
    required this.appUserId,
    this.appCheckToken,
  });

  @override
  final Uri baseUrl;

  /// The RevenueCat app user id, or null when there's no store here.
  final Future<String?> Function() appUserId;

  /// A Firebase App Check token, when App Check is wired up (not yet: the
  /// proxy's enforcement flag defaults to off, see the README).
  final Future<String?> Function()? appCheckToken;

  @override
  Future<Map<String, String>?> headers() async {
    final id = await appUserId();
    if (id == null || id.isEmpty) return null;
    final token = await appCheckToken?.call();
    return {
      TtsProxyConfig.appUserHeader: id,
      if (token != null && token.isNotEmpty)
        TtsProxyConfig.appCheckHeader: token,
    };
  }
}
