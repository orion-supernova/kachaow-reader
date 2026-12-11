import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers.dart' show sharedPrefsProvider;
import '../audio/engines/elevenlabs/elevenlabs_providers.dart'
    show elevenLabsAuthProvider, elevenLabsHttpProvider;
import 'ask_channel.dart';
import 'ask_cloud.dart';
import 'ask_controller.dart';
import 'ask_engine.dart';
import 'ask_quota.dart';
import 'ask_store.dart';

/// The device's own models (iOS and Android; nothing elsewhere).
final askNativeProvider = Provider<AskNativeModel>((ref) => AskChannel());

/// The server's Ask endpoint (same base URL and customer id as Studio
/// Voices).
final askCloudProvider = Provider<AskCloud>(
  (ref) => AskCloudClient(
    auth: ref.watch(elevenLabsAuthProvider),
    httpClient: ref.watch(elevenLabsHttpProvider),
  ),
);

final askStoreProvider = Provider<AskStoreLike>((ref) => AskStore());

/// The free daily allowance, counted on the device.
final askQuotaProvider = Provider<AskQuota>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPrefsProvider);
  } catch (_) {
    prefs = null; // No prefs (some tests): nothing is counted.
  }
  return AskQuota(prefs);
});
