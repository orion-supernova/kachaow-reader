import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal secret store seam, so the cleanup is testable without a
/// platform keychain.
abstract interface class SecretStore {
  Future<void> delete(String key);
}

/// Keychain (iOS/macOS) / Keystore-backed (Android) storage, with the same
/// options the old bring-your-own-key store wrote with (so delete finds
/// the item).
class PlatformSecretStore implements SecretStore {
  PlatformSecretStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
              usesDataProtectionKeychain: false,
            ),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Up to 0.1.19 Pro users could paste their own ElevenLabs API key, kept in
/// the keychain under this name. Cloud voices now go through our proxy, so
/// the key is deleted on upgrade: nothing should hold a credential the app
/// no longer uses.
const kLegacyElevenLabsKeyName = 'elevenlabs_api_key';

/// SharedPreferences flag: the legacy key has been purged.
const kLegacyElevenLabsKeyPurgedPref = 'elevenlabs.byokKeyPurged';

/// Deletes the bring-your-own ElevenLabs key once. Never throws: a locked
/// keychain just means another try on the next launch.
Future<void> purgeLegacyElevenLabsKey(
  SharedPreferences prefs, {
  SecretStore? store,
}) async {
  if (prefs.getBool(kLegacyElevenLabsKeyPurgedPref) ?? false) return;
  try {
    await (store ?? PlatformSecretStore()).delete(kLegacyElevenLabsKeyName);
    await prefs.setBool(kLegacyElevenLabsKeyPurgedPref, true);
  } catch (e) {
    debugPrint('Legacy ElevenLabs key purge failed: ${e.runtimeType}');
  }
}
