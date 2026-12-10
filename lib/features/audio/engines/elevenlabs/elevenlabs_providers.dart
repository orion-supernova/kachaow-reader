import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../../providers.dart';
import '../../../reader/speech_engine.dart';
import '../timed_playback.dart';
import '../voice_tier.dart';
import 'elevenlabs_auth.dart';
import 'elevenlabs_cache.dart';
import 'elevenlabs_client.dart';
import 'elevenlabs_key_store.dart';
import 'elevenlabs_models.dart';
import 'elevenlabs_speech_engine.dart';

/// Platform keychain/keystore. Tests override with [MemorySecretStore].
final secretStoreProvider = Provider<SecretStore>((_) => PlatformSecretStore());

final elevenLabsKeyStoreProvider = ChangeNotifierProvider<ElevenLabsKeyStore>((
  ref,
) {
  final store = ElevenLabsKeyStore(ref.watch(secretStoreProvider));
  store.load();
  return store;
});

/// HTTP transport. Tests override with `MockClient`.
final elevenLabsHttpProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// How requests authenticate. Today: the user's own key. Swap this
/// provider for a [ProxyAuth] to ship an app-provided key via our backend.
final elevenLabsAuthProvider = Provider<ElevenLabsAuth>(
  (ref) => ByoKeyAuth(ref.watch(elevenLabsKeyStoreProvider.notifier)),
);

final elevenLabsClientProvider = Provider<ElevenLabsClient>(
  (ref) => ElevenLabsClient(
    auth: ref.watch(elevenLabsAuthProvider),
    httpClient: ref.watch(elevenLabsHttpProvider),
  ),
);

/// Non-secret ElevenLabs preferences (model, voice display names).
class ElevenLabsPrefs {
  ElevenLabsPrefs(this._ref);
  final Ref _ref;

  static const _modelKey = 'elevenlabs_model';
  static const _namePrefix = 'elevenlabs_voice_name_';

  String get modelId {
    final v = _ref.read(sharedPrefsProvider).getString(_modelKey);
    return ElevenLabsModels.all.contains(v)
        ? v!
        : ElevenLabsModels.defaultModel;
  }

  Future<void> setModelId(String id) =>
      _ref.read(sharedPrefsProvider).setString(_modelKey, id);

  /// Remembered so the settings row can label the voice offline.
  String? voiceName(String voiceId) =>
      _ref.read(sharedPrefsProvider).getString('$_namePrefix$voiceId');

  Future<void> rememberVoiceName(String voiceId, String name) =>
      _ref.read(sharedPrefsProvider).setString('$_namePrefix$voiceId', name);
}

final elevenLabsPrefsProvider = Provider<ElevenLabsPrefs>(ElevenLabsPrefs.new);

/// The user's ElevenLabs voices (re-fetched via `ref.invalidate`).
final elevenLabsVoicesProvider = FutureProvider<List<ElevenLabsVoice>>((
  ref,
) async {
  final keys = ref.watch(elevenLabsKeyStoreProvider);
  if (!keys.isLoaded) await keys.read();
  if (!keys.hasKey) return const [];
  return ref.watch(elevenLabsClientProvider).listVoices();
});

/// Usage this period, or null when unknown (scoped key without
/// `user_read`, offline).
final elevenLabsSubscriptionProvider = FutureProvider<ElevenLabsSubscription?>((
  ref,
) async {
  final keys = ref.watch(elevenLabsKeyStoreProvider);
  if (!keys.hasKey) return null;
  try {
    return await ref.watch(elevenLabsClientProvider).subscription();
  } on ElevenLabsException {
    return null;
  }
});

final elevenLabsHealthProvider = Provider<ElevenLabsHealth>((ref) {
  final health = ElevenLabsHealth();
  ref.onDispose(health.dispose);
  return health;
});

final elevenLabsCacheProvider = Provider<ElevenLabsAudioCache>(
  (ref) => ElevenLabsAudioCache(
    directory: () async {
      final base = await getApplicationCacheDirectory();
      return Directory('${base.path}/elevenlabs_audio');
    },
  ),
);

/// Shared audio output for the cloud and advanced engines.
final audioOutputProvider = Provider<AudioOutput>((_) => SoLoudAudioOutput());

final elevenLabsSpeechEngineProvider = Provider<ElevenLabsSpeechEngine>((ref) {
  final prefs = ref.watch(elevenLabsPrefsProvider);
  return ElevenLabsSpeechEngine(
    client: () => ref.read(elevenLabsClientProvider),
    cache: ref.watch(elevenLabsCacheProvider),
    output: ref.watch(audioOutputProvider),
    fallback: ref.watch(systemSpeechEngineProvider),
    health: ref.watch(elevenLabsHealthProvider),
    modelId: () => prefs.modelId,
    selectedVoiceId: () {
      final sel = VoiceSelection.parse(
        ref.read(settingsProvider).narrationVoice,
      );
      return sel.tier == VoiceTier.elevenLabs ? sel.id : null;
    },
  );
});
