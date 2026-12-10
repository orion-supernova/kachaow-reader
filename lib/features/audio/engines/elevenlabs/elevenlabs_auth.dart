import 'elevenlabs_key_store.dart';

/// Where ElevenLabs requests go and how they authenticate.
///
/// Two shapes are planned:
///
///  * [ByoKeyAuth] (shipping now): the user's own API key, read from the
///    platform keychain/keystore, sent straight to `api.elevenlabs.io` as
///    `xi-api-key`. The key never leaves the device except to ElevenLabs.
///  * An app-provided key through OUR backend proxy (later). The app must
///    never embed an ElevenLabs key; instead it sends a short-lived app token
///    (e.g. derived from the RevenueCat customer id + App Attest / Play
///    Integrity) to a proxy that holds the real key, meters usage per user
///    and forwards the same REST paths. Implement it as another
///    [ElevenLabsAuth] — see [ProxyAuth] — and nothing else in the client,
///    cache or engine has to change.
abstract interface class ElevenLabsAuth {
  /// Base URL the REST paths (`/v1/...`) are appended to.
  Uri get baseUrl;

  /// Headers for one request, or null when not configured (no key yet).
  /// Called per request so a rotated/removed key takes effect immediately.
  Future<Map<String, String>?> headers();

  /// True when this auth is the user's own key (affects the error copy:
  /// "check your key" vs "try again later").
  bool get isUserKey;
}

/// Bring-your-own-key: the user's ElevenLabs API key from secure storage.
class ByoKeyAuth implements ElevenLabsAuth {
  ByoKeyAuth(this.keys);

  final ElevenLabsKeyStore keys;

  static final Uri defaultBaseUrl = Uri.parse('https://api.elevenlabs.io');

  @override
  Uri get baseUrl => defaultBaseUrl;

  @override
  bool get isUserKey => true;

  @override
  Future<Map<String, String>?> headers() async {
    final key = await keys.read();
    if (key == null || key.isEmpty) return null;
    return {'xi-api-key': key};
  }
}

/// App-provided access through our own backend proxy (NOT built yet).
///
/// The proxy is expected to expose the same paths as ElevenLabs
/// (`/v1/voices`, `/v1/user/subscription`,
/// `/v1/text-to-speech/{voice}/stream/with-timestamps`) and to accept
/// `Authorization: Bearer <app token>`. [tokenProvider] fetches/refreshes
/// that short-lived token (never an ElevenLabs key).
class ProxyAuth implements ElevenLabsAuth {
  ProxyAuth({required this.baseUrl, required this.tokenProvider});

  @override
  final Uri baseUrl;

  final Future<String?> Function() tokenProvider;

  @override
  bool get isUserKey => false;

  @override
  Future<Map<String, String>?> headers() async {
    final token = await tokenProvider();
    if (token == null || token.isEmpty) return null;
    return {'Authorization': 'Bearer $token'};
  }
}
