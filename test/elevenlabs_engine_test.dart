import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_cache.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_client.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_key_store.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_speech_engine.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';

import 'support/fake_audio_output.dart';

/// Records what the fallback (system voice) was asked to do.
class _FakeFallback implements SpeechEngine, LiveRateControl {
  final spoken = <(String, int?)>[];
  int stops = 0;
  final _finish = StreamController<int?>.broadcast();

  @override
  Stream<int?> get onFinish => _finish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => const Stream.empty();
  @override
  Stream<String> get onError => const Stream.empty();
  @override
  Future<void> prepare(String locale) async {}
  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    spoken.add((text, requestId));
    return true;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<bool> setLiveRate(double rate) async => false;
}

/// Character alignment chunk: char i at [from] + i*0.1 s.
Map<String, Object?> _chunk(String chars, int pcmBytes, double from) => {
  'audio_base64': base64Encode(List<int>.filled(pcmBytes, 1)),
  'alignment': {
    'characters': chars.split(''),
    'character_start_times_seconds': [
      for (var i = 0; i < chars.length; i++) from + i * 0.1,
    ],
    'character_end_times_seconds': [
      for (var i = 0; i < chars.length; i++) from + (i + 1) * 0.1,
    ],
  },
};

void main() {
  late Directory tmp;
  late FakeAudioOutput output;
  late _FakeFallback fallback;
  late int requests;
  late http.Response Function(http.Request) respond;

  ElevenLabsSpeechEngine engine({String? voice = 'v1'}) {
    final keys = ElevenLabsKeyStore(
      MemorySecretStore()..values[ElevenLabsKeyStore.storageKey] = 'sk_fake',
    );
    final client = ElevenLabsClient(
      auth: ByoKeyAuth(keys),
      httpClient: MockClient((req) async {
        requests++;
        return respond(req);
      }),
    );
    return ElevenLabsSpeechEngine(
      client: () => client,
      cache: ElevenLabsAudioCache(directory: () async => tmp),
      output: output,
      fallback: fallback,
      selectedVoiceId: () => voice,
      modelId: () => ElevenLabsModels.multilingualV2,
    );
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('el_engine_test');
    output = FakeAudioOutput();
    fallback = _FakeFallback();
    requests = 0;
    const text = 'Hi you';
    respond = (_) => http.Response(
      '${jsonEncode(_chunk('Hi ', 4800, 0))}\n'
      '${jsonEncode(_chunk('you', 4800, 0.3))}\n',
      200,
    );
    expect(text.length, 6);
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 60));

  test('streams, highlights words on the audio clock, finishes once', () async {
    final e = engine();
    final words = <String>[];
    final finished = <int?>[];
    e.onWordBoundary.listen((w) => words.add(w.text));
    e.onFinish.listen(finished.add);

    expect(await e.speak(text: 'Hi you', rate: 0.5, requestId: 7), isTrue);
    await pump();
    final clip = output.last;
    expect(clip.streaming, isTrue);
    expect(clip.pcm.length, 9600); // both chunks fed to the stream
    expect(clip.streamEnded, isTrue);
    expect(words, ['Hi']); // position 0: only the first word

    clip.position = 0.35;
    await pump();
    expect(words, ['Hi', 'you']);
    expect(finished, isEmpty);

    clip.ended = true;
    await pump();
    expect(finished, [7]);
    await pump();
    expect(finished, [7], reason: 'onFinish fires exactly once');
  });

  test('a cached sentence replays with no request', () async {
    final e = engine();
    await e.speak(text: 'Hi you', rate: 0.5, requestId: 1);
    await pump();
    output.last.ended = true;
    await pump();
    expect(requests, 1);

    final words = <String>[];
    e.onWordBoundary.listen((w) => words.add(w.text));
    await e.speak(text: 'Hi you', rate: 0.5, requestId: 2);
    await pump();
    expect(requests, 1, reason: 'served from the cache');
    expect(output.last.streaming, isFalse);
    expect(output.buffers.last.length, 44 + 9600); // WAV header + PCM
    output.last.position = 0.31;
    await pump();
    expect(words, ['Hi', 'you']);
  });

  test('a stopped utterance emits nothing', () async {
    final e = engine();
    final events = <Object?>[];
    e.onWordBoundary.listen(events.add);
    e.onFinish.listen(events.add);
    await e.speak(text: 'Hi you', rate: 0.5, requestId: 3);
    await pump();
    events.clear();
    await e.stop();
    output.last.position = 1;
    output.last.ended = true;
    await pump();
    expect(events, isEmpty);
    expect(output.last.disposed, isTrue);
  });

  test('live rate changes the playing clip speed', () async {
    final e = engine();
    await e.speak(text: 'Hi you', rate: 0.5, requestId: 4);
    await pump();
    expect(output.last.speed, naturalSpeedForRate(0.5));
    expect(await e.setLiveRate(0.75), isTrue);
    expect(output.last.speed, naturalSpeedForRate(0.75));
  });

  test(
    'a bad key falls back to the system voice and opens the circuit',
    () async {
      respond = (_) => http.Response(
        jsonEncode({
          'detail': {'code': 'invalid_api_key', 'message': 'x'},
        }),
        401,
      );
      final e = engine();
      expect(await e.speak(text: 'One.', rate: 0.5, requestId: 5), isTrue);
      expect(fallback.spoken, [('One.', 5)]);
      expect(e.health.value?.kind, ElevenLabsErrorKind.invalidKey);

      await e.speak(text: 'Two.', rate: 0.5, requestId: 6);
      expect(requests, 1, reason: 'circuit open: no more doomed requests');
      expect(fallback.spoken.last, ('Two.', 6));

      e.resetCircuit();
      expect(e.health.value, isNull);
      respond = (_) =>
          http.Response('${jsonEncode(_chunk('Ok', 4800, 0))}\n', 200);
      await e.speak(text: 'Ok', rate: 0.5, requestId: 8);
      expect(requests, 2);
      expect(e.isOnFallback, isFalse);
    },
  );

  test('offline falls back, then retries after the back-off', () async {
    var now = DateTime(2026, 12, 10, 12);
    respond = (_) => throw const SocketException('offline');
    final keys = ElevenLabsKeyStore(
      MemorySecretStore()..values[ElevenLabsKeyStore.storageKey] = 'sk_fake',
    );
    final client = ElevenLabsClient(
      auth: ByoKeyAuth(keys),
      httpClient: MockClient((req) async {
        requests++;
        return respond(req);
      }),
    );
    final e = ElevenLabsSpeechEngine(
      client: () => client,
      cache: ElevenLabsAudioCache(directory: () async => tmp),
      output: output,
      fallback: fallback,
      selectedVoiceId: () => 'v1',
      modelId: () => ElevenLabsModels.flashV25,
      clock: () => now,
    );
    await e.speak(text: 'A', rate: 0.5, requestId: 1);
    expect(e.health.value?.kind, ElevenLabsErrorKind.offline);
    await e.speak(text: 'B', rate: 0.5, requestId: 2);
    expect(requests, 1);
    now = now.add(const Duration(minutes: 1));
    await e.speak(text: 'C', rate: 0.5, requestId: 3);
    expect(requests, 2, reason: 'transient errors retry after a pause');
    expect(fallback.spoken.map((s) => s.$1), ['A', 'B', 'C']);
  });

  test('quota exhausted mid-book keeps narration going', () async {
    respond = (_) => http.Response(
      jsonEncode({
        'detail': {'code': 'insufficient_credits', 'message': 'x'},
      }),
      402,
    );
    final e = engine();
    await e.speak(text: 'Page.', rate: 0.5, requestId: 9);
    expect(e.health.value?.kind, ElevenLabsErrorKind.quotaExceeded);
    expect(fallback.spoken.single.$2, 9);
  });

  test('prefetch fills the cache so speak needs no request', () async {
    final e = engine();
    await e.prefetch('Hi you', 0.5);
    expect(requests, 1);
    await e.speak(text: 'Hi you', rate: 0.5, requestId: 1);
    await pump();
    expect(requests, 1);
    expect(output.last.streaming, isFalse);
  });
}
