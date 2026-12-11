import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../providers.dart';

/// A stable, random id for this install plus a short model name, sent with
/// server features that count devices (Studio Voices' device limit) and with
/// sign-up / invite rate limits.
///
/// The id lives in the Keychain on Apple platforms (it survives a
/// reinstall, so reinstalling doesn't look like a new device) and in the
/// Keystore-backed secure storage on Android. If secure storage fails, the
/// app's preferences keep it instead. It says nothing about the person: it
/// is a random UUID, and the server stores only a hash of it.
abstract interface class InstallIdentity {
  Future<String> id();
  Future<String> deviceName();
}

class SecureInstallIdentity implements InstallIdentity {
  SecureInstallIdentity(
    this._prefs, {
    FlutterSecureStorage? storage,
    MethodChannel? channel,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _channel = channel ?? const MethodChannel('kachaow/device');

  final SharedPreferences _prefs;
  final FlutterSecureStorage _storage;
  final MethodChannel _channel;

  static const _key = 'kachaow_install_id';
  Future<String>? _id;
  Future<String>? _name;

  @override
  Future<String> id() => _id ??= _loadId();

  Future<String> _loadId() async {
    try {
      final stored = await _storage.read(key: _key);
      if (stored != null && stored.length >= 8) return stored;
    } catch (_) {
      // Locked or unavailable keychain: preferences below.
    }
    final fallback = _prefs.getString(_key);
    final id = fallback ?? const Uuid().v4();
    try {
      await _storage.write(key: _key, value: id);
    } catch (_) {}
    if (fallback == null) unawaited(_prefs.setString(_key, id));
    return id;
  }

  @override
  Future<String> deviceName() => _name ??= _loadName();

  Future<String> _loadName() async {
    try {
      final info = await _channel.invokeMapMethod<String, Object?>('model');
      final model = (info?['model'] as String?)?.trim() ?? '';
      if (model.isNotEmpty) return deviceLabel(model);
    } catch (_) {
      // No native side (desktop, tests): the platform name below.
    }
    return platformLabel();
  }

  /// Printable, at most 40 characters.
  static String deviceLabel(String raw) {
    final clean = raw.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    return clean.length > 40 ? clean.substring(0, 40) : clean;
  }

  static String platformLabel() {
    if (Platform.isIOS) return 'iPhone';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isMacOS) return 'Mac';
    if (Platform.isWindows) return 'Windows PC';
    if (Platform.isLinux) return 'Linux PC';
    return 'Device';
  }
}

final installIdentityProvider = Provider<InstallIdentity>(
  (ref) => SecureInstallIdentity(ref.watch(sharedPrefsProvider)),
);
