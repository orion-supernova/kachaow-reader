// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_key_store.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_providers.dart';
import 'package:kachaow_reader/features/audio/engines/sherpa_tts_isolate.dart';
import 'package:kachaow_reader/features/audio/engines/voice_tier.dart';
import 'package:kachaow_reader/features/reader/neural_speech_engine.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReadyAdvanced extends AdvancedVoiceStore {
  @override
  Future<void> init() async {}
  @override
  AdvancedModelStatus statusOf(String modelId) => AdvancedModelStatus.ready;
  @override
  String? modelDirOf(String modelId) => '/models/$modelId';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VoiceSelection', () {
    test('parses and re-encodes every tier', () {
      for (final raw in [
        'system:com.apple.voice.premium.en-US.Zoe',
        'neural:en_US-amy-medium',
        'advanced:kokoro-3',
        'eleven:21m00Tcm4TlvDq8ikWAM',
      ]) {
        expect(VoiceSelection.parse(raw).encoded, raw);
      }
      expect(VoiceSelection.parse('auto'), VoiceSelection.auto);
      expect(VoiceSelection.parse('eleven:'), VoiceSelection.auto);
      expect(VoiceSelection.parse('garbage'), VoiceSelection.auto);
      expect(VoiceSelection.parse('advanced:x').tier, VoiceTier.advanced);
    });
  });

  group('tier gating', () {
    test('device, neural and advanced voices are free; cloud is Pro', () {
      expect(proFeatureForTier(VoiceTier.system), isNull);
      expect(proFeatureForTier(VoiceTier.neural), isNull);
      expect(proFeatureForTier(VoiceTier.advanced), isNull);
      expect(tierRequiresPro(VoiceTier.advanced), isFalse);
      expect(
        proFeatureForTier(VoiceTier.elevenLabs),
        ProFeature.elevenLabsVoices,
      );
      for (final tier in VoiceTier.values) {
        expect(tierAllowed(tier, isPro: true), isTrue);
      }
      expect(tierAllowed(VoiceTier.system, isPro: false), isTrue);
      expect(tierAllowed(VoiceTier.neural, isPro: false), isTrue);
      expect(tierAllowed(VoiceTier.advanced, isPro: false), isTrue);
      expect(tierAllowed(VoiceTier.elevenLabs, isPro: false), isFalse);
    });
  });

  group('narration routing', () {
    late ProviderContainer c;

    Future<void> boot({bool pro = false, bool key = true}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final secrets = MemorySecretStore();
      if (key) secrets.values[ElevenLabsKeyStore.storageKey] = 'sk_fake';
      c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          ttsServiceProvider.overrideWithValue(TtsService()),
          secretStoreProvider.overrideWithValue(secrets),
          advancedVoiceStoreProvider.overrideWith((_) => _ReadyAdvanced()),
        ],
      );
      addTearDown(c.dispose);
      c.read(proStatusProvider.notifier).set(pro);
      await c.read(elevenLabsKeyStoreProvider.notifier).load();
    }

    SpeechEngine route(String voice) {
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(narrationVoice: voice));
      final router = c.read(narrationEngineProvider) as NarrationRouter;
      return router.activeEngine();
    }

    test('without Pro, cloud voices quietly use the system voice', () async {
      await boot(pro: false);
      final system = c.read(systemSpeechEngineProvider);
      expect(route('eleven:abc'), same(system));
      expect(route('auto'), same(system));
    });

    test('without Pro, downloaded Advanced voices still narrate', () async {
      await boot(pro: false);
      expect(
        route('advanced:kokoro-3'),
        same(c.read(neuralSpeechEngineProvider)),
      );
    });

    test('with Pro, gated voices reach their engines', () async {
      await boot(pro: true);
      expect(
        route('advanced:kokoro-3'),
        same(c.read(neuralSpeechEngineProvider)),
      );
      expect(route('eleven:abc'), same(c.read(elevenLabsSpeechEngineProvider)));
    });

    test('ElevenLabs without a key falls back to the system voice', () async {
      await boot(pro: true, key: false);
      expect(route('eleven:abc'), same(c.read(systemSpeechEngineProvider)));
    });

    test('advanced voices resolve to the right sherpa spec', () {
      final kokoroGb = AdvancedVoiceStore.specForVoice(
        advancedVoiceById('kokoro-26')!,
        '/m',
      );
      expect(kokoroGb.family, SherpaFamily.kokoro);
      expect(kokoroGb.sid, 26);
      expect(kokoroGb.files['lexicon'], '/m/lexicon-gb-en.txt');
      final st = AdvancedVoiceStore.specForVoice(
        advancedVoiceById('supertonic3-5')!,
        '/s',
      );
      expect(st.family, SherpaFamily.supertonic);
      expect(st.sid, 5);
      expect(st.files['voiceStyle'], '/s/voice.bin');
      // Same model, different speaker: no reload.
      final other = AdvancedVoiceStore.specForVoice(
        advancedVoiceById('supertonic3-0')!,
        '/s',
      );
      expect(other.loadKey, st.loadKey);
    });

    test('NeuralSpeechEngine is the engine the router hands out', () async {
      await boot(pro: true);
      expect(c.read(neuralSpeechEngineProvider), isA<NeuralSpeechEngine>());
      expect(c.read(narrationEngineProvider), isA<LiveRateControl>());
      expect(c.read(narrationEngineProvider), isA<SpeechPrefetch>());
    });
  });

  test(
    'every advanced voice ships a sample clip per language it offers',
    () async {
      for (final v in kAdvancedVoices) {
        for (final lang in ['en', 'tr']) {
          final asset = v.sampleAsset(lang);
          final data = await rootBundle.load(asset);
          expect(data.lengthInBytes, greaterThan(1000), reason: asset);
        }
      }
      expect(kAdvancedVoices.first.sampleAsset('tr'), endsWith('_tr.wav'));
      expect(
        advancedVoiceById('kokoro-3')!.sampleAsset('tr'),
        endsWith('_en.wav'),
      );
    },
  );
}
