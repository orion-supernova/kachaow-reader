import 'package:shared_preferences/shared_preferences.dart';

import '../../models/app_settings.dart';

/// Loads and saves the single [AppSettings] blob.
class SettingsRepository {
  SettingsRepository(this._prefs);

  static const _key = 'app_settings';
  final SharedPreferences _prefs;

  AppSettings load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return const AppSettings();
    return AppSettings.decode(raw);
  }

  Future<void> save(AppSettings settings) async {
    await _prefs.setString(_key, settings.encode());
  }
}
