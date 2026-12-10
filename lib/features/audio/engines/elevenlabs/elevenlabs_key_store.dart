import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal secret store seam, so the key logic is testable without a
/// platform keychain.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Keychain (iOS/macOS) / Keystore-backed (Android) storage.
class PlatformSecretStore implements SecretStore {
  PlatformSecretStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // This device only, after first unlock: narration can run
            // with the screen locked, and the key must not sync to other
            // devices through iCloud Keychain.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            // The legacy file keychain needs no keychain-sharing
            // entitlement (the data-protection keychain does).
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
              usesDataProtectionKeychain: false,
            ),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory store for tests and unsupported platforms.
class MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// The user's ElevenLabs API key. Never logged, never put in settings or
/// SharedPreferences, never sent anywhere but ElevenLabs.
class ElevenLabsKeyStore extends ChangeNotifier {
  ElevenLabsKeyStore(this._store);

  static const storageKey = 'elevenlabs_api_key';

  final SecretStore _store;
  String? _cached;
  bool _loaded = false;

  bool get isLoaded => _loaded;

  /// Whether a key is stored (valid only after [read]/[load]).
  bool get hasKey => (_cached ?? '').isNotEmpty;

  /// A display-safe hint like `sk_…3f9a`, never the key itself.
  String? get maskedKey {
    final k = _cached;
    if (k == null || k.isEmpty) return null;
    final tail = k.length > 4 ? k.substring(k.length - 4) : '';
    final head = k.startsWith('sk_') ? 'sk_' : '';
    return '$head…$tail';
  }

  Future<void> load() async {
    await read();
  }

  Future<String?> read() async {
    if (_loaded) return _cached;
    try {
      _cached = await _store.read(storageKey);
    } catch (e) {
      // A keychain read can fail (locked device, corrupted item); treat it
      // as "no key" rather than crash narration.
      debugPrint('ElevenLabsKeyStore read failed: ${e.runtimeType}');
      _cached = null;
    }
    _loaded = true;
    notifyListeners();
    return _cached;
  }

  /// Saves a key (trimmed). Throws [ArgumentError] for an empty/blank key.
  Future<void> save(String key) async {
    final k = normalizeKey(key);
    if (k.isEmpty) throw ArgumentError('empty key');
    await _store.write(storageKey, k);
    _cached = k;
    _loaded = true;
    notifyListeners();
  }

  Future<void> clear() async {
    try {
      await _store.delete(storageKey);
    } catch (_) {}
    _cached = null;
    _loaded = true;
    notifyListeners();
  }

  /// Strips whitespace/newlines a paste often carries, and quotes.
  static String normalizeKey(String raw) =>
      raw.replaceAll(RegExp(r'''[\s"']'''), '');
}
