import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/device/install_identity.dart';
import 'convex_client.dart';
import 'social_config.dart';

/// A Convex Auth session: a short-lived JWT and the refresh token that
/// renews it.
@immutable
class SocialTokens {
  const SocialTokens({required this.token, required this.refreshToken});

  final String token;
  final String refreshToken;

  /// The JWT's `exp`, or null when unreadable.
  DateTime? get expiresAt {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final exp = payload is Map ? payload['exp'] : null;
      return exp is num
          ? DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000)
          : null;
    } catch (_) {
      return null;
    }
  }

  /// The `users` id inside the JWT subject (`<userId>|<sessionId>`).
  String? get userId {
    try {
      final parts = token.split('.');
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final sub = payload is Map ? payload['sub'] : null;
      return sub is String ? sub.split('|').first : null;
    } catch (_) {
      return null;
    }
  }
}

/// Where the session lives between launches: the Keychain / Keystore.
abstract class SocialTokenStore {
  Future<SocialTokens?> read();
  Future<void> write(SocialTokens? tokens);
}

class SecureSocialTokenStore implements SocialTokenStore {
  SecureSocialTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _tokenKey = 'social_jwt';
  static const _refreshKey = 'social_refresh';

  @override
  Future<SocialTokens?> read() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final refresh = await _storage.read(key: _refreshKey);
      if (token == null || refresh == null) return null;
      return SocialTokens(token: token, refreshToken: refresh);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(SocialTokens? tokens) async {
    try {
      if (tokens == null) {
        await _storage.delete(key: _tokenKey);
        await _storage.delete(key: _refreshKey);
      } else {
        await _storage.write(key: _tokenKey, value: tokens.token);
        await _storage.write(key: _refreshKey, value: tokens.refreshToken);
      }
    } catch (_) {
      // A locked keychain just means signing in again next launch.
    }
  }
}

/// A credential from the platform's own sign-in sheet.
@immutable
class ProviderCredential {
  const ProviderCredential({
    required this.provider,
    required this.idToken,
    this.nonce,
    this.name,
    this.authorizationCode,
  });

  /// `apple` or `google`.
  final String provider;
  final String idToken;

  /// The raw nonce whose hash Apple put in the token.
  final String? nonce;

  /// Name shared on first sign-in (Apple sends it only once).
  final String? name;

  /// Apple's one-time authorization code (used to revoke at deletion).
  final String? authorizationCode;
}

/// The person closed the sign-in sheet: not an error worth showing.
class SignInCancelled implements Exception {
  const SignInCancelled();
}

/// The platform sheets behind one interface, so tests can fake them.
abstract class SocialSignInMethods {
  Future<ProviderCredential> apple();
  Future<ProviderCredential> google();
  Future<void> signOutGoogle({bool disconnect = false});
}

class PlatformSignInMethods implements SocialSignInMethods {
  bool _googleReady = false;

  static String _nonce([int length = 32]) {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }

  @override
  Future<ProviderCredential> apple() async {
    final raw = _nonce();
    final hashed = sha256.convert(utf8.encode(raw)).toString();
    try {
      final c = await SignInWithApple.getAppleIDCredential(
        scopes: const [AppleIDAuthorizationScopes.fullName],
        nonce: hashed,
        webAuthenticationOptions: SocialConfig.appleServicesId.isEmpty
            ? null
            : WebAuthenticationOptions(
                clientId: SocialConfig.appleServicesId,
                redirectUri: Uri.parse(SocialConfig.appleRedirectUrl),
              ),
      );
      final token = c.identityToken;
      if (token == null) throw const SignInCancelled();
      final name = [
        c.givenName,
        c.familyName,
      ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');
      return ProviderCredential(
        provider: 'apple',
        idToken: token,
        nonce: raw,
        name: name.isEmpty ? null : name,
        authorizationCode: c.authorizationCode,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        throw const SignInCancelled();
      }
      rethrow;
    }
  }

  Future<void> _initGoogle() async {
    if (_googleReady) return;
    await GoogleSignIn.instance.initialize(
      clientId: SocialConfig.googleIosClientId.isEmpty
          ? null
          : SocialConfig.googleIosClientId,
      serverClientId: SocialConfig.googleServerClientId.isEmpty
          ? null
          : SocialConfig.googleServerClientId,
    );
    _googleReady = true;
  }

  @override
  Future<ProviderCredential> google() async {
    await _initGoogle();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const SignInCancelled();
      return ProviderCredential(
        provider: 'google',
        idToken: token,
        name: account.displayName,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted ||
          e.code == GoogleSignInExceptionCode.uiUnavailable) {
        throw const SignInCancelled();
      }
      rethrow;
    }
  }

  @override
  Future<void> signOutGoogle({bool disconnect = false}) async {
    if (!SocialConfig.googleAvailable) return;
    try {
      await _initGoogle();
      if (disconnect) {
        await GoogleSignIn.instance.disconnect();
      } else {
        await GoogleSignIn.instance.signOut();
      }
    } catch (_) {
      // Nothing to undo when Google was never used here.
    }
  }
}

enum SocialAuthStatus { loading, signedOut, signedIn }

@immutable
class SocialAuthState {
  const SocialAuthState(this.status, {this.userId});

  final SocialAuthStatus status;
  final String? userId;

  bool get signedIn => status == SocialAuthStatus.signedIn;
}

final socialHttpClientProvider = Provider<ConvexHttpClient>((ref) {
  final client = ConvexHttpClient(baseUrl: Uri.parse(SocialConfig.backendUrl));
  ref.onDispose(client.close);
  return client;
});

final socialTokenStoreProvider = Provider<SocialTokenStore>(
  (ref) => SecureSocialTokenStore(),
);

final socialSignInMethodsProvider = Provider<SocialSignInMethods>(
  (ref) => PlatformSignInMethods(),
);

/// The account session. Signing in is optional: everything else in the
/// app works the same signed out.
class SocialAuthController extends Notifier<SocialAuthState> {
  SocialTokens? _tokens;
  Future<SocialTokens?>? _refreshing;
  final _ready = Completer<void>();

  ConvexHttpClient get _client => ref.read(socialHttpClientProvider);
  SocialTokenStore get _store => ref.read(socialTokenStoreProvider);

  @override
  SocialAuthState build() {
    if (!SocialConfig.enabled) {
      if (!_ready.isCompleted) _ready.complete();
      return const SocialAuthState(SocialAuthStatus.signedOut);
    }
    unawaited(_load());
    return const SocialAuthState(SocialAuthStatus.loading);
  }

  Future<void> _load() async {
    final tokens = await _store.read();
    _tokens = tokens;
    state = tokens == null
        ? const SocialAuthState(SocialAuthStatus.signedOut)
        : SocialAuthState(SocialAuthStatus.signedIn, userId: tokens.userId);
    if (!_ready.isCompleted) _ready.complete();
  }

  /// Resolves once the stored session has been read.
  Future<void> get ready => _ready.future;

  Future<void> _set(SocialTokens? tokens) async {
    _tokens = tokens;
    await _store.write(tokens);
    state = tokens == null
        ? const SocialAuthState(SocialAuthStatus.signedOut)
        : SocialAuthState(SocialAuthStatus.signedIn, userId: tokens.userId);
  }

  static SocialTokens? _parseTokens(Object? value) {
    if (value is! Map) return null;
    final t = value['tokens'];
    if (t is! Map) return null;
    final token = t['token'];
    final refresh = t['refreshToken'];
    if (token is! String || refresh is! String) return null;
    return SocialTokens(token: token, refreshToken: refresh);
  }

  /// Exchanges a provider credential for a session.
  Future<void> signInWith(ProviderCredential c) async {
    // New accounts are rate-limited per install on the server.
    String? deviceId;
    try {
      deviceId = await ref.read(installIdentityProvider).id();
    } catch (_) {}
    final result = await _client.action('auth:signIn', {
      'provider': c.provider,
      'params': {
        'idToken': c.idToken,
        'nonce': ?c.nonce,
        'name': ?c.name,
        'deviceId': ?deviceId,
      },
    });
    final tokens = _parseTokens(result);
    if (tokens == null) {
      throw const ConvexException(ConvexErrorKind.server, 'no session');
    }
    await _set(tokens);
  }

  /// A valid access token, refreshed when it is about to expire. Null when
  /// signed out (or the session ended on the server).
  Future<String?> accessToken({bool forceRefresh = false}) async {
    await ready;
    final tokens = _tokens;
    if (tokens == null) return null;
    final exp = tokens.expiresAt;
    final fresh =
        exp != null &&
        exp.isAfter(DateTime.now().add(const Duration(seconds: 60)));
    if (fresh && !forceRefresh) return tokens.token;
    final renewed = await (_refreshing ??= _refresh(
      tokens,
    ).whenComplete(() => _refreshing = null));
    return renewed?.token;
  }

  Future<SocialTokens?> _refresh(SocialTokens tokens) async {
    try {
      final result = await _client.action('auth:signIn', {
        'refreshToken': tokens.refreshToken,
      });
      final next = _parseTokens(result);
      // The server answers `tokens: null` for a revoked or expired session.
      await _set(next);
      return next;
    } on ConvexException catch (e) {
      if (e.kind == ConvexErrorKind.network) {
        // Offline: keep the session, try again next time.
        return null;
      }
      await _set(null);
      return null;
    }
  }

  /// Runs [call] with a token, renewing once if the server refuses it.
  Future<Object?> authed(
    Future<Object?> Function(ConvexHttpClient client, String token) call,
  ) async {
    final token = await accessToken();
    if (token == null) {
      throw const ConvexException(
        ConvexErrorKind.unauthenticated,
        'signed out',
        code: 'not_signed_in',
      );
    }
    try {
      return await call(_client, token);
    } on ConvexException catch (e) {
      final expired =
          e.kind == ConvexErrorKind.unauthenticated ||
          e.code == 'not_signed_in';
      if (!expired) rethrow;
      final renewed = await accessToken(forceRefresh: true);
      if (renewed == null) rethrow;
      return call(_client, renewed);
    }
  }

  /// Ends the session here and on the server.
  Future<void> signOut() async {
    final token = _tokens?.token;
    if (token != null) {
      try {
        await _client.action('auth:signOut', const {}, token);
      } catch (_) {
        // Signing out locally is what matters.
      }
    }
    await ref.read(socialSignInMethodsProvider).signOutGoogle();
    await _set(null);
  }

  /// After the server deleted the account: forget everything locally.
  Future<void> forget() async {
    await ref.read(socialSignInMethodsProvider).signOutGoogle(disconnect: true);
    await _set(null);
  }
}

final socialAuthProvider =
    NotifierProvider<SocialAuthController, SocialAuthState>(
      SocialAuthController.new,
    );

/// True while a platform channel is unavailable (tests, desktop).
bool isMissingPlugin(Object e) => e is MissingPluginException;
