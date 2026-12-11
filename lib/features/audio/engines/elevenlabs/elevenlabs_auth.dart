/// Where cloud-voice requests go and how they identify the customer.
///
/// Cloud voices are a Ka-Chaow Pro feature that WE pay for per character,
/// so the app never holds an ElevenLabs key. Every request goes to our TTS
/// proxy, which checks the RevenueCat `pro` entitlement, meters a monthly
/// character allowance and forwards to the voice provider with a key only
/// the server holds. The client is backend-agnostic: it only relies on the
/// HTTP contract (`GET /voices`, `POST /tts` streaming NDJSON
/// `{audio_base64, alignment}` chunks of 24 kHz s16le mono PCM,
/// `GET /quota`, the `X-RC-App-User-Id` header and the
/// `{"error": {"code", ...}}` error bodies documented in
/// server/tts-proxy/README.md).
abstract final class TtsProxyConfig {
  /// The proxy's base URL; `/voices`, `/tts` and `/quota` are appended.
  ///
  /// Override per build: `--dart-define=TTS_PROXY_URL=https://…`.
  static const baseUrl = String.fromEnvironment(
    'TTS_PROXY_URL',
    defaultValue: 'https://kachaow-api.walhallaa.com/v1',
  );

  /// Compile-time kill switch: `--dart-define=STUDIO_VOICES=false` builds
  /// an app whose Studio Voices section only shows the calm "taking a
  /// short break" card and whose narration never calls the proxy.
  static const enabled = bool.fromEnvironment(
    'STUDIO_VOICES',
    defaultValue: true,
  );

  /// Header carrying the RevenueCat app user id (`Purchases.appUserID`).
  static const appUserHeader = 'X-RC-App-User-Id';

  /// This install's random id and model name (the soft device limit).
  static const deviceIdHeader = 'X-Device-Id';
  static const deviceNameHeader = 'X-Device-Name';

  /// Optional header for a device-attestation token (unused for now; a
  /// backend may ignore it).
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
    this.deviceId,
    this.deviceName,
    this.appCheckToken,
  });

  @override
  final Uri baseUrl;

  /// The RevenueCat app user id, or null when there's no store here.
  final Future<String?> Function() appUserId;

  /// This install's stable random id and its model name.
  final Future<String> Function()? deviceId;
  final Future<String> Function()? deviceName;

  /// A device-attestation token, when one is wired up (not yet: the
  /// proxy's enforcement flag defaults to off, see the README).
  final Future<String?> Function()? appCheckToken;

  @override
  Future<Map<String, String>?> headers() async {
    final id = await appUserId();
    if (id == null || id.isEmpty) return null;
    final token = await appCheckToken?.call();
    final device = await deviceId?.call();
    final name = await deviceName?.call();
    return {
      TtsProxyConfig.appUserHeader: id,
      if (device != null && device.isNotEmpty)
        TtsProxyConfig.deviceIdHeader: device,
      // Header values must be ASCII: drop anything else from the model name.
      if (name != null && name.isNotEmpty)
        TtsProxyConfig.deviceNameHeader: name.replaceAll(
          RegExp(r'[^\x20-\x7e]'),
          '',
        ),
      if (token != null && token.isNotEmpty)
        TtsProxyConfig.appCheckHeader: token,
    };
  }
}
