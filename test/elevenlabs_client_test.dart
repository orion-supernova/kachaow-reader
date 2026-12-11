import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_client.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';

/// All HTTP is mocked: these tests talk to a fake proxy, never ElevenLabs.
const _userId = r'$RCAnonymousID:test';

ElevenLabsClient _client(
  MockClientHandler handler, {
  String? userId = _userId,
  void Function(TtsQuota)? onQuota,
}) => ElevenLabsClient(
  auth: ProxyAuth(
    baseUrl: Uri.parse('https://proxy.invalid/'),
    appUserId: () async => userId,
  ),
  httpClient: MockClient(handler),
  onQuota: onQuota,
);

String _err(String code, [Map<String, Object?> extra = const {}]) =>
    jsonEncode({
      'error': {'code': code, 'message': 'nope', ...extra},
    });

void main() {
  group('proxy, voices, quota', () {
    test('lists voices from the proxy without any key or user id', () async {
      late http.BaseRequest seen;
      final client = _client((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'voices': [
              {
                'voice_id': 'a',
                'name': 'George',
                'category': 'premade',
                'preview_url': 'https://cdn.invalid/p.mp3',
                'labels': {'accent': 'British', 'description': 'warm'},
              },
            ],
          }),
          200,
        );
      }, userId: null);
      final voices = await client.listVoices();
      expect(voices.single.name, 'George');
      expect(voices.single.subtitle, 'British · warm');
      expect(seen.url.toString(), 'https://proxy.invalid/voices');
      expect(seen.headers.containsKey('xi-api-key'), isFalse);
      expect(seen.headers.containsKey(TtsProxyConfig.appUserHeader), isFalse);
    });

    test('no store customer id → unavailable without any request', () async {
      var calls = 0;
      final client = _client((_) async {
        calls++;
        return http.Response('{}', 200);
      }, userId: null);
      await expectLater(
        client.streamWithTimestamps(voiceId: 'v', text: 'x').toList(),
        throwsA(
          isA<ElevenLabsException>().having(
            (e) => e.kind,
            'kind',
            ElevenLabsErrorKind.unavailable,
          ),
        ),
      );
      expect(calls, 0);
    });

    test('quota sends the user id and parses the allowance', () async {
      late http.BaseRequest seen;
      TtsQuota? reported;
      final client = _client((req) async {
        seen = req;
        return http.Response(
          jsonEncode({
            'limit': 250000,
            'used': 1000,
            'remaining': 249000,
            'resetsAt': '2027-01-01T00:00:00.000Z',
          }),
          200,
        );
      }, onQuota: (q) => reported = q);
      final q = await client.quota();
      expect(seen.url.path, '/quota');
      expect(seen.headers[TtsProxyConfig.appUserHeader], _userId);
      expect(q!.remaining, 249000);
      expect(q.resetsAt, DateTime.utc(2027));
      expect(reported?.limit, 250000);
    });
  });

  group('error mapping', () {
    final cases = <(int, String, ElevenLabsErrorKind)>[
      (402, _err('not_pro'), ElevenLabsErrorKind.notPro),
      (429, _err('quota_exceeded'), ElevenLabsErrorKind.quotaExceeded),
      (429, _err('rate_limited'), ElevenLabsErrorKind.rateLimited),
      (503, _err('upstream_busy'), ElevenLabsErrorKind.rateLimited),
      (404, _err('voice_not_found'), ElevenLabsErrorKind.voiceNotFound),
      (401, _err('missing_app_user_id'), ElevenLabsErrorKind.unavailable),
      (401, _err('app_check_failed'), ElevenLabsErrorKind.unavailable),
      (503, _err('service_unavailable'), ElevenLabsErrorKind.unavailable),
      (503, _err('entitlement_unavailable'), ElevenLabsErrorKind.server),
      (502, _err('upstream_error'), ElevenLabsErrorKind.server),
      (413, _err('text_too_long'), ElevenLabsErrorKind.unknown),
      (503, 'Service Unavailable', ElevenLabsErrorKind.server),
      (402, '', ElevenLabsErrorKind.notPro),
    ];
    for (final (status, body, kind) in cases) {
      test('$status $body → ${kind.name}', () async {
        final client = _client((_) async => http.Response(body, status));
        await expectLater(
          client.quota(),
          throwsA(
            isA<ElevenLabsException>().having((e) => e.kind, 'kind', kind),
          ),
        );
      });
    }

    test('quota_exceeded carries the reset date and Retry-After', () {
      final e = ElevenLabsClient.errorFrom(
        429,
        _err('quota_exceeded', {'resetsAt': '2027-01-01T00:00:00.000Z'}),
        retryAfter: '3600',
      );
      expect(e.kind, ElevenLabsErrorKind.quotaExceeded);
      expect(e.resetsAt, DateTime.utc(2027));
      expect(e.retryAfter, const Duration(hours: 1));
      expect(e.isTransient, isFalse);
    });

    test('transport failures read as offline (and are transient)', () async {
      final client = _client(
        (_) async => throw http.ClientException('Failed host lookup'),
      );
      try {
        await client.listVoices();
        fail('should throw');
      } on ElevenLabsException catch (e) {
        expect(e.kind, ElevenLabsErrorKind.offline);
        expect(e.isTransient, isTrue);
      }
    });
  });

  group('streaming with timestamps', () {
    Map<String, Object?> chunk(String chars, List<int> pcm, double from) => {
      'audio_base64': base64Encode(pcm),
      'alignment': {
        'characters': chars.split(''),
        'character_start_times_seconds': [
          for (var i = 0; i < chars.length; i++) from + i * 0.1,
        ],
        'character_end_times_seconds': [
          for (var i = 0; i < chars.length; i++) from + (i + 1) * 0.1,
        ],
      },
      'normalized_alignment': null,
    };

    test('posts the request and parses chunks split anywhere', () async {
      late http.Request seen;
      TtsQuota? reported;
      final payload =
          '${jsonEncode(chunk('Hi ', [1, 2, 3, 4], 0))}\n'
          '${jsonEncode(chunk('you', [5, 6], 0.3))}\n';
      final client = _client((req) async {
        seen = req;
        return http.Response.bytes(
          utf8.encode(payload),
          200,
          headers: {'x-quota-limit': '100', 'x-quota-remaining': '94'},
        );
      }, onQuota: (q) => reported = q);
      final chunks = await client
          .streamWithTimestamps(
            voiceId: 'v1',
            text: 'Hi you',
            tier: StudioVoiceTier.premium,
            previousText: 'Before.',
            languageCode: 'tr',
          )
          .toList();
      expect(chunks, hasLength(2));
      expect(chunks[0].audio, [1, 2, 3, 4]);
      expect(chunks[1].alignment.characters.join(), 'you');
      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'https://proxy.invalid/tts');
      expect(seen.headers[TtsProxyConfig.appUserHeader], _userId);
      expect(seen.headers.containsKey('xi-api-key'), isFalse);
      final body = jsonDecode(seen.body) as Map;
      expect(body['voiceId'], 'v1');
      expect(body['text'], 'Hi you');
      expect(body['tier'], 'premium');
      expect(body.containsKey('modelId'), isFalse, reason: 'the server picks models');
      expect(body['previousText'], 'Before.');
      expect(body['languageCode'], 'tr');
      expect(body.containsKey('rate'), isFalse, reason: 'natural speed');
      expect(reported?.remaining, 94, reason: 'X-Quota-* headers reported');
    });

    test('sends stitching ids and reports the request id', () async {
      late http.Request seen;
      String? id;
      final client = _client((req) async {
        seen = req;
        return http.Response(
          '${jsonEncode(chunk('Hi', [1, 2], 0))}\n',
          200,
          headers: {'x-tts-request-id': 'abcDEF123456'},
        );
      });
      await client
          .streamWithTimestamps(
            voiceId: 'v1',
            text: 'Hi',
            previousRequestIds: ['prev12345678'],
            onRequestId: (v) => id = v,
          )
          .toList();
      final body = jsonDecode(seen.body) as Map;
      expect(body['previousRequestIds'], ['prev12345678']);
      expect(id, 'abcDEF123456');
    });

    test('splitter handles braces inside strings and partial input', () {
      final s = JsonObjectSplitter();
      expect(s.add('{"a":"}{"'), isEmpty);
      expect(s.add(',"b":{"c":1}}  {"d"'), ['{"a":"}{","b":{"c":1}}']);
      expect(s.add(':"\\""}'), ['{"d":"\\""}']);
    });

    test('an error status surfaces before any chunk', () async {
      final client = _client(
        (_) async => http.Response(_err('quota_exceeded'), 429),
      );
      await expectLater(
        client.streamWithTimestamps(voiceId: 'v', text: 'x').toList(),
        throwsA(
          isA<ElevenLabsException>().having(
            (e) => e.kind,
            'kind',
            ElevenLabsErrorKind.quotaExceeded,
          ),
        ),
      );
    });
  });
}
