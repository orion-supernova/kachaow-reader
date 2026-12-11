import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_cache.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_client.dart';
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
  late FutureOr<http.Response> Function(http.Request) respond;
  late List<Map<String, Object?>> bodies;

  ElevenLabsClient fakeProxy() => ElevenLabsClient(
    auth: ProxyAuth(
      baseUrl: Uri.parse('https://proxy.invalid'),
      appUserId: () async => 'rc-user',
    ),
    httpClient: MockClient((req) async {
      requests++;
      if (req.body.isNotEmpty) {
        bodies.add((jsonDecode(req.body) as Map).cast<String, Object?>());
      }
      return respond(req);
    }),
  );

  ElevenLabsSpeechEngine engine({
    String? voice = 'v1',
    DateTime Function()? clock,
  }) {
    final client = fakeProxy();
    return ElevenLabsSpeechEngine(
      client: () => client,
      cache: ElevenLabsAudioCache(directory: () async => tmp),
      output: output,
      fallback: fallback,
      selectedVoiceId: () => voice,
      tier: () => StudioVoiceTier.standard,
      clock: clock,
    );
  }

  String proxyError(String code, [Map<String, Object?> extra = const {}]) =>
      jsonEncode({
        'error': {'code': code, 'message': 'x', ...extra},
      });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('el_engine_test');
    output = FakeAudioOutput();
    fallback = _FakeFallback();
    requests = 0;
    bodies = [];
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
    // Both chunks, then 0.1 s of silence so the pitch filter (live speed)
    // doesn't swallow the last syllable.
    expect(clip.pcm.length, 9600 + 4800);
    expect(clip.streamEnded, isTrue);
    // Position 0: the sound is still inside the pitch filter.
    expect(words, isEmpty);
    clip.position = 0.1;
    await pump();
    expect(words, ['Hi']);

    // 'you' starts at 0.3 s; the filter holds the sound ~0.1 s behind the
    // clock, so it isn't heard (or highlighted) at 0.35 yet.
    clip.position = 0.35;
    await pump();
    expect(words, ['Hi']);
    clip.position = 0.39;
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
    expect(output.buffers.last.length, 44 + 9600 + 4800); // header+PCM+pad
    output.last.position = 0.41;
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

  test('Pro gate: not Pro falls back to the device voice and opens the '
      'circuit until Pro changes', () async {
    respond = (_) => http.Response(proxyError('not_pro'), 402);
    final e = engine();
    expect(await e.speak(text: 'One.', rate: 0.5, requestId: 5), isTrue);
    expect(fallback.spoken, [('One.', 5)]);
    expect(e.health.value?.kind, ElevenLabsErrorKind.notPro);

    await e.speak(text: 'Two.', rate: 0.5, requestId: 6);
    expect(requests, 1, reason: 'circuit open: no more doomed requests');
    expect(fallback.spoken.last, ('Two.', 6));

    // A purchase/restore resets the circuit (the provider does this).
    e.resetCircuit();
    expect(e.health.value, isNull);
    respond = (_) =>
        http.Response('${jsonEncode(_chunk('Ok', 4800, 0))}\n', 200);
    await e.speak(text: 'Ok', rate: 0.5, requestId: 8);
    expect(requests, 2);
    expect(e.isOnFallback, isFalse);
  });

  test('offline falls back, then retries after the back-off', () async {
    var now = DateTime(2026, 12, 10, 12);
    respond = (_) => throw const SocketException('offline');
    final e = engine(clock: () => now);
    await e.speak(text: 'A', rate: 0.5, requestId: 1);
    expect(e.health.value?.kind, ElevenLabsErrorKind.offline);
    await e.speak(text: 'B', rate: 0.5, requestId: 2);
    expect(requests, 1);
    now = now.add(const Duration(minutes: 1));
    await e.speak(text: 'C', rate: 0.5, requestId: 3);
    expect(requests, 2, reason: 'transient errors retry after a pause');
    expect(fallback.spoken.map((s) => s.$1), ['A', 'B', 'C']);
  });

  test('a server error keeps narration going and heals by itself', () async {
    var now = DateTime(2026, 12, 10, 12);
    respond = (_) => http.Response(proxyError('upstream_error'), 502);
    final e = engine(clock: () => now);
    expect(await e.speak(text: 'A', rate: 0.5, requestId: 1), isTrue);
    expect(fallback.spoken.single, ('A', 1));
    expect(e.health.value?.kind, ElevenLabsErrorKind.server);

    respond = (_) =>
        http.Response('${jsonEncode(_chunk('Hi ', 4800, 0))}\n', 200);
    now = now.add(const Duration(minutes: 1));
    await e.speak(text: 'Hi', rate: 0.5, requestId: 2);
    await pump();
    expect(e.isOnFallback, isFalse);
    expect(output.last.streaming, isTrue);
    expect(e.health.value, isNull, reason: 'a success clears the problem');
  });

  test(
    'a stream that breaks mid-sentence re-speaks it on the device voice',
    () async {
      final client = ElevenLabsClient(
        auth: ProxyAuth(
          baseUrl: Uri.parse('https://proxy.invalid'),
          appUserId: () async => 'rc-user',
        ),
        httpClient: MockClient.streaming((req, _) async {
          final body = StreamController<List<int>>();
          body.add(utf8.encode('${jsonEncode(_chunk('Hi ', 4800, 0))}\n'));
          unawaited(
            Future<void>.delayed(const Duration(milliseconds: 10), () {
              body.addError(const SocketException('reset'));
              return body.close();
            }),
          );
          return http.StreamedResponse(body.stream, 200);
        }),
      );
      final e = ElevenLabsSpeechEngine(
        client: () => client,
        cache: ElevenLabsAudioCache(directory: () async => tmp),
        output: output,
        fallback: fallback,
        selectedVoiceId: () => 'v1',
        tier: () => StudioVoiceTier.standard,
      );
      expect(await e.speak(text: 'Hi you', rate: 0.5, requestId: 4), isTrue);
      await pump();
      expect(fallback.spoken, [('Hi you', 4)]);
      expect(e.health.value?.kind, ElevenLabsErrorKind.offline);
    },
  );

  test('quota exhausted: device voice until the reset date', () async {
    var now = DateTime.utc(2026, 12, 20, 12);
    respond = (_) => http.Response(
      proxyError('quota_exceeded', {
        'resetsAt': '2027-01-01T00:00:00.000Z',
        'remaining': 0,
      }),
      429,
    );
    final e = engine(clock: () => now);
    await e.speak(text: 'Page.', rate: 0.5, requestId: 9);
    expect(e.health.value?.kind, ElevenLabsErrorKind.quotaExceeded);
    expect(e.health.value?.resetsAt, DateTime.utc(2027));
    expect(fallback.spoken.single, ('Page.', 9));

    now = DateTime.utc(2026, 12, 31, 23);
    await e.speak(text: 'Next.', rate: 0.5, requestId: 10);
    expect(requests, 1, reason: 'no requests until the allowance renews');
    expect(fallback.spoken.last, ('Next.', 10));

    respond = (_) =>
        http.Response('${jsonEncode(_chunk('Ok', 4800, 0))}\n', 200);
    now = DateTime.utc(2027, 1, 1, 0, 1);
    await e.speak(text: 'Ok', rate: 0.5, requestId: 11);
    expect(requests, 2, reason: 'the new month brings cloud audio back');
    expect(e.isOnFallback, isFalse);
  });

  test(
    'a run-on sentence over the request limit uses the device voice',
    () async {
      final e = engine();
      final long = 'word ' * 600;
      await e.speak(text: long, rate: 0.5, requestId: 1);
      expect(requests, 0);
      expect(fallback.spoken.single.$2, 1);
      expect(e.health.value, isNull, reason: 'not an error worth showing');
    },
  );

  test('prefetch learning "not Pro" sends the next sentence straight to the '
      'device voice', () async {
    respond = (_) => http.Response(proxyError('not_pro'), 402);
    final e = engine();
    await e.prefetch('Next one.', 0.5);
    expect(requests, 1);
    await e.speak(text: 'Next one.', rate: 0.5, requestId: 3);
    expect(requests, 1);
    expect(fallback.spoken.single, ('Next one.', 3));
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

  test(
    'speak waits for an in-flight prefetch instead of paying twice',
    () async {
      final gate = Completer<void>();
      final body =
          '${jsonEncode(_chunk('Hi ', 4800, 0))}\n'
          '${jsonEncode(_chunk('you', 4800, 0.3))}\n';
      respond = (_) async {
        await gate.future;
        return http.Response(body, 200);
      };
      final e = engine();
      final pre = e.prefetch('Hi you', 0.5);
      await pump();
      final spoke = e.speak(text: 'Hi you', rate: 0.5, requestId: 1);
      await pump();
      gate.complete();
      await pre;
      expect(await spoke, isTrue);
      expect(requests, 1, reason: 'one synthesis, shared');
      expect(output.last.streaming, isFalse, reason: 'played from the cache');
    },
  );

  test('look-ahead uses the sentence before it as context', () async {
    final e = engine();
    await e.speak(text: 'One.', rate: 0.5, requestId: 1);
    await e.prefetch('Two.', 0.5);
    await e.prefetch('Three.', 0.5);
    expect(bodies.map((b) => b['text']), ['One.', 'Two.', 'Three.']);
    expect(bodies[1]['previousText'], 'One.');
    expect(bodies[2]['previousText'], 'Two.');
  });

  test('stitches each request to the one before by request id', () async {
    var now = DateTime(2026, 12, 11, 12);
    var serial = 0;
    final body =
        '${jsonEncode(_chunk('Hi ', 4800, 0))}\n'
        '${jsonEncode(_chunk('you', 4800, 0.3))}\n';
    respond = (_) => http.Response(
      body,
      200,
      headers: {'x-tts-request-id': 'req${++serial}aaaaaaaa'},
    );
    final e = engine(clock: () => now);
    expect(e.groupsShortSentences, isTrue);
    await e.speak(text: 'One.', rate: 0.5, requestId: 1);
    await pump();
    await e.prefetch('Two.', 0.5);
    expect(bodies[0].containsKey('previousRequestIds'), isFalse);
    expect(bodies[1]['previousText'], 'One.');
    expect(bodies[1]['previousRequestIds'], ['req1aaaaaaaa']);
    // Ids older than two hours are no longer accepted upstream.
    now = now.add(const Duration(hours: 2));
    await e.prefetch('Three.', 0.5);
    expect(bodies[2]['previousText'], 'Two.');
    expect(bodies[2].containsKey('previousRequestIds'), isFalse);
  });

  test('look-ahead queued behind a stop never reaches the proxy', () async {
    final e = engine();
    final pre = e.prefetch('Later.', 0.5);
    await e.stop(); // before the cache check finished
    await pre;
    expect(requests, 0);
  });
}
