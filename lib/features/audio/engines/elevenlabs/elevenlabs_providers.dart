import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../../core/device/install_identity.dart';
import '../../../../core/pro/pro.dart';
import '../../../../providers.dart';
import '../../../pro/pro_store.dart';
import '../../../reader/speech_engine.dart';
import '../timed_playback.dart';
import '../voice_tier.dart';
import 'elevenlabs_auth.dart';
import 'elevenlabs_cache.dart';
import 'elevenlabs_client.dart';
import 'elevenlabs_models.dart';
import 'elevenlabs_speech_engine.dart';

/// HTTP transport. Tests override with `MockClient`.
final elevenLabsHttpProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Where cloud-voice requests go: our TTS proxy, identifying the customer
/// by their RevenueCat app user id. Never an ElevenLabs key.
final elevenLabsAuthProvider = Provider<ElevenLabsAuth>(
  (ref) => ProxyAuth(
    baseUrl: Uri.parse(TtsProxyConfig.baseUrl),
    appUserId: () => ref.read(purchasesGatewayProvider).appUserId(),
    deviceId: () => ref.read(installIdentityProvider).id(),
    deviceName: () => ref.read(installIdentityProvider).deviceName(),
  ),
);

/// This month's cloud-voice allowance as last reported by the proxy (null
/// until known). Updated by every synthesis and by [refreshElevenLabsQuota].
final elevenLabsQuotaProvider = Provider<ValueNotifier<TtsQuota?>>((ref) {
  final quota = ValueNotifier<TtsQuota?>(null);
  ref.onDispose(quota.dispose);
  return quota;
});

final elevenLabsClientProvider = Provider<ElevenLabsClient>((ref) {
  final quota = ref.watch(elevenLabsQuotaProvider);
  return ElevenLabsClient(
    auth: ref.watch(elevenLabsAuthProvider),
    httpClient: ref.watch(elevenLabsHttpProvider),
    onQuota: (q) => quota.value = q.mergedWith(quota.value),
  );
});

/// Asks the proxy for the allowance (Pro only; failures leave it unknown).
Future<void> refreshElevenLabsQuota(WidgetRef ref) async {
  if (!ref.read(proStatusProvider)) return;
  try {
    await ref.read(elevenLabsClientProvider).quota();
  } on ElevenLabsException catch (e) {
    if (e.kind == ElevenLabsErrorKind.notPro ||
        e.kind == ElevenLabsErrorKind.deviceLimit ||
        e.kind == ElevenLabsErrorKind.deviceRemoved) {
      ref.read(elevenLabsHealthProvider).report(e);
    }
  }
}

/// Non-secret Studio Voices preferences (quality tier, voice display names).
class ElevenLabsPrefs {
  ElevenLabsPrefs(this._ref);
  final Ref _ref;

  static const _tierKey = 'studio_voice_tier';
  static const _namePrefix = 'elevenlabs_voice_name_';

  /// Standard unless the listener picked Premium. (The old raw-model
  /// preference is ignored: the server now picks models.)
  StudioVoiceTier get tier => StudioVoiceTier.parse(
    _ref.read(sharedPrefsProvider).getString(_tierKey),
  );

  Future<void> setTier(StudioVoiceTier tier) =>
      _ref.read(sharedPrefsProvider).setString(_tierKey, tier.id);

  /// Remembered so the settings row can label the voice offline.
  String? voiceName(String voiceId) =>
      _ref.read(sharedPrefsProvider).getString('$_namePrefix$voiceId');

  Future<void> rememberVoiceName(String voiceId, String name) =>
      _ref.read(sharedPrefsProvider).setString('$_namePrefix$voiceId', name);
}

final elevenLabsPrefsProvider = Provider<ElevenLabsPrefs>(ElevenLabsPrefs.new);

/// The cloud voices we offer, from the proxy (re-fetched via
/// `ref.invalidate`). Listed for everyone; choosing one needs Pro.
final elevenLabsVoicesProvider = FutureProvider<List<ElevenLabsVoice>>(
  (ref) => ref.watch(elevenLabsClientProvider).listVoices(),
);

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
  final health = ref.watch(elevenLabsHealthProvider);
  final engine = ElevenLabsSpeechEngine(
    client: () => ref.read(elevenLabsClientProvider),
    cache: ref.watch(elevenLabsCacheProvider),
    output: ref.watch(audioOutputProvider),
    fallback: ref.watch(systemSpeechEngineProvider),
    health: health,
    tier: () => prefs.tier,
    selectedVoiceId: () {
      final sel = VoiceSelection.parse(
        ref.read(settingsProvider).narrationVoice,
      );
      return sel.tier == VoiceTier.elevenLabs ? sel.id : null;
    },
  );
  // A purchase, restore or lapse changes what the proxy will say: retry.
  ref.listen<bool>(proStatusProvider, (was, isPro) {
    if (was == isPro) return;
    engine.resetCircuit();
    ref.read(elevenLabsQuotaProvider).value = null;
  });
  return engine;
});
