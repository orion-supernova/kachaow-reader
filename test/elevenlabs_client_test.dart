import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_client.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_key_store.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';

/// All HTTP is mocked: these tests never reach ElevenLabs, and the key is a
/// fake.
const _fakeKey = 'sk_fake_for_tests_only_0000';

Future<ElevenLabsKeyStore> _keys({String? key = _fakeKey}) async {
  final mem = MemorySecretStore();
  if (key != null) mem.values[ElevenLabsKeyStore.storageKey] = key;
  final store = ElevenLabsKeyStore(mem);
  await store.load();
  return store;
}

Future<ElevenLabsClient> _client(
  MockClientHandler handler, {
  String? key = _fakeKey,
}) async => ElevenLabsClient(
  auth: ByoKeyAuth(await _keys(key: key)),
  httpClient: MockClient(handler),
);

String _err(String code, {String field = 'code'}) => jsonEncode({
  'detail': {field: code, 'message': 'nope'},
});

void main() {
  group('auth and voices', () {
    test('sends the key as xi-api-key and pages through voices', () async {
      final seen = <http.BaseRequest>[];
      final client = await _client((req) async {
        seen.add(req);
        final token = req.url.queryParameters['next_page_token'];
        return http.Response(
          jsonEncode({
            'voices': [
              {
                'voice_id': token == null ? 'a' : 'b',
                'name': token == null ? 'Rachel' : 'George',
                'category': 'premade',
                'preview_url': 'https://cdn.invalid/p.mp3',
                'labels': {'accent': 'American', 'description': 'calm'},
              },
            ],
            'has_more': token == null,
            'next_page_token': token == null ? 'p2' : null,
          }),
          200,
        );
      });
      final voices = await client.listVoices();
      expect(voices.map((v) => v.name), ['Rachel', 'George']);
      expect(voices.first.subtitle, 'American · calm');
      expect(seen, hasLength(2));
      for (final r in seen) {
        expect(r.headers['xi-api-key'], _fakeKey);
        expect(r.url.host, 'api.elevenlabs.io');
        expect(r.url.path, '/v2/voices');
      }
    });

    test('no key → noKey without any request', () async {
      var calls = 0;
      final client = await _client((_) async {
        calls++;
        return http.Response('{}', 200);
      }, key: null);
      await expectLater(
        client.listVoices(),
        throwsA(
          isA<ElevenLabsException>().having(
            (e) => e.kind,
            'kind',
            ElevenLabsErrorKind.noKey,
          ),
        ),
      );
      expect(calls, 0);
    });

    test('subscription parses usage', () async {
      final client = await _client(
        (_) async => http.Response(
          jsonEncode({
            'tier': 'creator',
            'character_count': 100,
            'character_limit': 1000,
            'next_character_count_reset_unix': 1800000000,
          }),
          200,
        ),
      );
      final s = await client.subscription();
      expect(s.remaining, 900);
      expect(s.resetsAt, isNotNull);
    });

    test('a proxy auth swaps base URL and header, nothing else', () async {
      late http.BaseRequest seen;
      final client = ElevenLabsClient(
        auth: ProxyAuth(
          baseUrl: Uri.parse('https://proxy.invalid'),
          tokenProvider: () async => 'app-token',
        ),
        httpClient: MockClient((req) async {
          seen = req;
          return http.Response('{"voices": [], "has_more": false}', 200);
        }),
      );
      await client.listVoices();
      expect(seen.url.host, 'proxy.invalid');
      expect(seen.headers['Authorization'], 'Bearer app-token');
      expect(seen.headers.containsKey('xi-api-key'), isFalse);
    });
  });

  group('error mapping', () {
    final cases = <(int, String, ElevenLabsErrorKind)>[
      (401, _err('invalid_api_key'), ElevenLabsErrorKind.invalidKey),
      (
        401,
        _err('quota_exceeded', field: 'status'),
        ElevenLabsErrorKind.quotaExceeded,
      ),
      (402, _err('insufficient_credits'), ElevenLabsErrorKind.quotaExceeded),
      (403, _err('voice_access_denied'), ElevenLabsErrorKind.missingPermission),
      (
        401,
        _err('missing_permissions', field: 'status'),
        ElevenLabsErrorKind.missingPermission,
      ),
      (404, _err('voice_not_found'), ElevenLabsErrorKind.voiceNotFound),
      (429, _err('concurrent_limit_exceeded'), ElevenLabsErrorKind.rateLimited),
      (429, _err('system_busy'), ElevenLabsErrorKind.rateLimited),
      (503, 'Service Unavailable', ElevenLabsErrorKind.server),
      (
        422,
        jsonEncode({
          'detail': [
            {'msg': 'bad'},
          ],
        }),
        ElevenLabsErrorKind.unknown,
      ),
      (401, '', ElevenLabsErrorKind.invalidKey),
    ];
    for (final (status, body, kind) in cases) {
      test('$status $body → ${kind.name}', () async {
        final client = await _client((_) async => http.Response(body, status));
        await expectLater(
          client.listVoices(),
          throwsA(
            isA<ElevenLabsException>().having((e) => e.kind, 'kind', kind),
          ),
        );
      });
    }

    test('transport failures read as offline (and are transient)', () async {
      final client = await _client(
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
      final payload =
          '${jsonEncode(chunk('Hi ', [1, 2, 3, 4], 0))}\n'
          '${jsonEncode(chunk('you', [5, 6], 0.3))}\n';
      final client = await _client((req) async {
        seen = req;
        return http.Response.bytes(utf8.encode(payload), 200);
      });
      final chunks = await client
          .streamWithTimestamps(
            voiceId: 'v1',
            text: 'Hi you',
            modelId: ElevenLabsModels.flashV25,
            previousText: 'Before.',
            languageCode: 'tr',
          )
          .toList();
      expect(chunks, hasLength(2));
      expect(chunks[0].audio, [1, 2, 3, 4]);
      expect(chunks[1].alignment.characters.join(), 'you');
      expect(seen.url.path, '/v1/text-to-speech/v1/stream/with-timestamps');
      expect(seen.url.queryParameters['output_format'], 'pcm_24000');
      final body = jsonDecode(seen.body) as Map;
      expect(body['model_id'], 'eleven_flash_v2_5');
      expect(body['previous_text'], 'Before.');
      expect(body['language_code'], 'tr');
      expect(body['apply_text_normalization'], 'on');
    });

    test('splitter handles braces inside strings and partial input', () {
      final s = JsonObjectSplitter();
      expect(s.add('{"a":"}{"'), isEmpty);
      expect(s.add(',"b":{"c":1}}  {"d"'), ['{"a":"}{","b":{"c":1}}']);
      expect(s.add(':"\\""}'), ['{"d":"\\""}']);
    });

    test('an error status surfaces before any chunk', () async {
      final client = await _client(
        (_) async => http.Response(_err('insufficient_credits'), 402),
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

  group('key store', () {
    test('save, mask, clear — never stores blanks', () async {
      final mem = MemorySecretStore();
      final keys = ElevenLabsKeyStore(mem);
      await keys.load();
      expect(keys.hasKey, isFalse);
      await keys.save('  "sk_abcdef123456"\n');
      expect(mem.values[ElevenLabsKeyStore.storageKey], 'sk_abcdef123456');
      expect(keys.maskedKey, 'sk_…3456');
      expect(keys.maskedKey, isNot(contains('abcdef')));
      expect(() => keys.save('   '), throwsArgumentError);
      await keys.clear();
      expect(keys.hasKey, isFalse);
      expect(mem.values, isEmpty);
      expect(await ByoKeyAuth(keys).headers(), isNull);
    });

    test('a failing keychain reads as "no key", not a crash', () async {
      final keys = ElevenLabsKeyStore(_ThrowingStore());
      expect(await keys.read(), isNull);
      expect(keys.isLoaded, isTrue);
    });
  });
}

class _ThrowingStore implements SecretStore {
  @override
  Future<String?> read(String key) => Future.error(StateError('locked'));
  @override
  Future<void> write(String key, String value) async {}
  @override
  Future<void> delete(String key) async {}
}
