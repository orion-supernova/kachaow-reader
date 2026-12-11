import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/social/activity_reporter.dart';
import 'package:kachaow_reader/features/social/convex_client.dart';
import 'package:kachaow_reader/features/social/invite_links.dart';
import 'package:kachaow_reader/features/social/social_auth.dart';
import 'package:kachaow_reader/features/social/social_models.dart';
import 'package:kachaow_reader/features/social/username_rules.dart';

String _jwt(Map<String, Object?> payload) {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b64({'alg': 'RS256'})}.${b64(payload)}.sig';
}

class _MemoryStore implements SocialTokenStore {
  SocialTokens? tokens;
  @override
  Future<SocialTokens?> read() async => tokens;
  @override
  Future<void> write(SocialTokens? t) async => tokens = t;
}

class _FakeSink implements ActivitySink {
  bool sharingOn = true;
  final privateBooks = <String>{};
  final calls = <String>[];

  @override
  bool get sharing => sharingOn;
  @override
  bool isPrivateBook(String bookId) => privateBooks.contains(bookId);
  @override
  Future<void> beat(ActivityBook book, ActivityState state) async =>
      calls.add('beat:${state.name}');
  @override
  Future<void> end({required bool finished}) async =>
      calls.add('end:$finished');
  @override
  Future<void> clear() async => calls.add('clear');
}

void main() {
  group('UsernameRules (mirror of the server)', () {
    test('folds Turkish I and case', () {
      expect(UsernameRules.normalize('ELİF'), 'elif');
      expect(UsernameRules.normalize('elıf'), 'elif');
      expect(UsernameRules.normalize('@Elif.Reads'), 'elif.reads');
    });
    test('shape problems use the server codes', () {
      expect(UsernameRules.shapeProblem('ab'), 'too_short');
      expect(UsernameRules.shapeProblem('a' * 21), 'too_long');
      expect(UsernameRules.shapeProblem('şule'), 'invalid_chars');
      expect(UsernameRules.shapeProblem('.elif'), 'dot_edge');
      expect(UsernameRules.shapeProblem('el..if'), 'dot_double');
      expect(UsernameRules.shapeProblem('elif_23'), isNull);
    });
  });

  group('ConvexHttpClient', () {
    test('posts the function call and returns the value', () async {
      late http.Request seen;
      final client = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        httpClient: MockClient((r) async {
          seen = r;
          return http.Response(
            jsonEncode({'status': 'success', 'value': 42}),
            200,
          );
        }),
      );
      expect(await client.query('social/x:y', {'a': 1}, 'tok'), 42);
      expect(seen.url.toString(), 'https://api.example/api/query');
      expect(seen.headers['authorization'], 'Bearer tok');
      expect(jsonDecode(seen.body), {
        'path': 'social/x:y',
        'args': {'a': 1},
        'format': 'json',
      });
    });

    test('turns ConvexError data into a typed code', () async {
      final client = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'status': 'error',
              'errorMessage': 'Uncaught ConvexError',
              'errorData': {'code': 'username_cooldown', 'retryAt': 5},
            }),
            200,
          ),
        ),
      );
      await expectLater(
        client.mutation('p:q'),
        throwsA(
          isA<ConvexException>()
              .having((e) => e.code, 'code', 'username_cooldown')
              .having((e) => e.data?['retryAt'], 'retryAt', 5),
        ),
      );
    });

    test('a dead connection is replaced and the query retried', () async {
      var made = 0;
      var calls = 0;
      final client = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        retryDelays: const [Duration.zero, Duration.zero],
        clientFactory: () {
          made++;
          return MockClient((_) async {
            calls++;
            if (calls < 3) {
              throw http.ClientException(
                'Connection closed before full header',
              );
            }
            return http.Response(
              jsonEncode({'status': 'success', 'value': 1}),
              200,
            );
          });
        },
      );
      expect(await client.query('p:q'), 1);
      expect(calls, 3);
      expect(made, 3, reason: 'a fresh connection for each retry');
    });

    test('the tunnel reconnecting (502) is retried', () async {
      var calls = 0;
      final client = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        retryDelays: const [Duration.zero, Duration.zero],
        clientFactory: () => MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response('Bad gateway', 502)
              : http.Response(
                  jsonEncode({'status': 'success', 'value': 'ok'}),
                  200,
                );
        }),
      );
      expect(await client.mutation('p:q'), 'ok');
      expect(calls, 2);
    });

    test('a write retries once when unsent, never after a timeout', () async {
      var calls = 0;
      final unsent = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        retryDelays: const [Duration.zero, Duration.zero],
        clientFactory: () => MockClient((_) async {
          calls++;
          throw http.ClientException('refused');
        }),
      );
      await expectLater(
        unsent.mutation('p:q'),
        throwsA(isA<ConvexException>()),
      );
      expect(calls, 2, reason: 'one retry for a write');

      calls = 0;
      final slow = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        timeout: const Duration(milliseconds: 20),
        retryDelays: const [Duration.zero, Duration.zero],
        clientFactory: () => MockClient((_) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return http.Response(
            jsonEncode({'status': 'success', 'value': 1}),
            200,
          );
        }),
      );
      await expectLater(
        slow.mutation('p:q'),
        throwsA(
          isA<ConvexException>().having((e) => e.message, 'message', 'timeout'),
        ),
      );
      expect(calls, 1, reason: 'a timed-out write may have been applied');
    });

    test('network failures are their own kind', () async {
      final client = ConvexHttpClient(
        baseUrl: Uri.parse('https://api.example'),
        httpClient: MockClient((_) async => throw http.ClientException('x')),
      );
      await expectLater(
        client.query('p:q'),
        throwsA(
          isA<ConvexException>().having(
            (e) => e.kind,
            'kind',
            ConvexErrorKind.network,
          ),
        ),
      );
    });
  });

  group('SocialAuthController', () {
    test('signs in, refreshes an expiring token, signs out', () async {
      final store = _MemoryStore();
      final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 10;
      final later = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
      final calls = <Map<String, Object?>>[];
      final mock = MockClient((r) async {
        final body = jsonDecode(r.body) as Map<String, Object?>;
        calls.add(body);
        final args = body['args'] as Map;
        final token = args.containsKey('refreshToken')
            ? _jwt({'sub': 'u1|s1', 'exp': later})
            : _jwt({'sub': 'u1|s1', 'exp': soon});
        return http.Response(
          jsonEncode({
            'status': 'success',
            'value': body['path'] == 'auth:signOut'
                ? null
                : {
                    'tokens': {'token': token, 'refreshToken': 'r2'},
                  },
          }),
          200,
        );
      });
      final container = ProviderContainer(
        overrides: [
          socialTokenStoreProvider.overrideWithValue(store),
          socialHttpClientProvider.overrideWithValue(
            ConvexHttpClient(
              baseUrl: Uri.parse('https://api.example'),
              httpClient: mock,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final auth = container.read(socialAuthProvider.notifier);
      await auth.ready;
      expect(container.read(socialAuthProvider).signedIn, isFalse);

      await auth.signInWith(
        const ProviderCredential(provider: 'apple', idToken: 'id', nonce: 'n'),
      );
      expect(container.read(socialAuthProvider).signedIn, isTrue);
      expect(container.read(socialAuthProvider).userId, 'u1');
      expect((calls.first['args'] as Map)['provider'], 'apple');
      expect(store.tokens, isNotNull);

      // The first token expires within a minute: it is refreshed.
      final token = await auth.accessToken();
      expect(calls.last['args'], {'refreshToken': 'r2'});
      expect(
        SocialTokens(
          token: token!,
          refreshToken: '',
        ).expiresAt!.isAfter(DateTime.now().add(const Duration(minutes: 30))),
        isTrue,
      );

      await auth.signOut();
      expect(container.read(socialAuthProvider).signedIn, isFalse);
      expect(store.tokens, isNull);
    });
  });

  group('ActivitySession', () {
    const book = ActivityBook(id: 'b1', title: 'Dune', author: 'Herbert');

    test(
      'beats after the first delay, then every interval; never per word',
      () {
        fakeAsync((async) {
          final sink = _FakeSink();
          final s = ActivitySession(
            sink: sink,
            book: book,
            state: () => ActivityState.reading,
            isPlaying: () => false,
            isForeground: () => true,
          );
          async.elapse(const Duration(seconds: 19));
          expect(sink.calls, isEmpty);
          async.elapse(const Duration(seconds: 1));
          expect(sink.calls, ['beat:reading']);
          async.elapse(const Duration(minutes: 6));
          expect(sink.calls.length, 4);
          s.close(finished: true);
          async.flushMicrotasks();
          expect(sink.calls.last, 'end:true');
          async.elapse(const Duration(minutes: 10));
          expect(sink.calls.length, 5);
        });
      },
    );

    test('a quick peek announces nothing and ends nothing', () {
      fakeAsync((async) {
        final sink = _FakeSink();
        final s = ActivitySession(
          sink: sink,
          book: book,
          state: () => ActivityState.reading,
          isPlaying: () => false,
          isForeground: () => true,
        );
        async.elapse(const Duration(seconds: 5));
        s.close();
        async.elapse(const Duration(minutes: 5));
        expect(sink.calls, isEmpty);
      });
    });

    test('in the background only narration keeps beating', () {
      fakeAsync((async) {
        final sink = _FakeSink();
        var listening = false;
        ActivitySession(
          sink: sink,
          book: book,
          state: () =>
              listening ? ActivityState.listening : ActivityState.reading,
          isPlaying: () => listening,
          isForeground: () => false,
        );
        async.elapse(const Duration(minutes: 3));
        expect(sink.calls, isEmpty);
        listening = true;
        async.elapse(const Duration(minutes: 2));
        expect(sink.calls, ['beat:listening']);
      });
    });

    test('private session and private books clear and stay quiet', () {
      fakeAsync((async) {
        final sink = _FakeSink();
        final s = ActivitySession(
          sink: sink,
          book: book,
          state: () => ActivityState.reading,
          isPlaying: () => false,
          isForeground: () => true,
        );
        async.elapse(const Duration(seconds: 20));
        expect(sink.calls, ['beat:reading']);
        s.setPrivateSession(true);
        async.flushMicrotasks();
        expect(sink.calls.last, 'clear');
        async.elapse(const Duration(minutes: 4));
        expect(sink.calls.where((c) => c.startsWith('beat')).length, 1);
        s.setPrivateSession(false);
        async.elapse(const Duration(minutes: 2));
        expect(sink.calls.last, 'beat:reading');

        sink.privateBooks.add('b1');
        s.privacyChanged();
        async.flushMicrotasks();
        expect(sink.calls.last, 'clear');
        s.close();
        async.flushMicrotasks();
        expect(sink.calls.last, 'clear'); // nothing announced, no end
      });
    });

    test('sends nothing while sharing is off', () {
      fakeAsync((async) {
        final sink = _FakeSink()..sharingOn = false;
        ActivitySession(
          sink: sink,
          book: book,
          state: () => ActivityState.reading,
          isPlaying: () => false,
          isForeground: () => true,
        );
        async.elapse(const Duration(minutes: 10));
        expect(sink.calls, isEmpty);
      });
    });
  });

  group('invite links', () {
    test('reads the app scheme and the web form', () {
      expect(
        inviteCodeFromUri(Uri.parse('kachaow://add/abc234defg')),
        'abc234defg',
      );
      expect(
        inviteCodeFromUri(
          Uri.parse('https://kachaow-api.walhallaa.com/v1/add/ABC234DEFG'),
        ),
        'abc234defg',
      );
    });
    test('ignores anything else', () {
      expect(inviteCodeFromUri(Uri.parse('kachaow://open/abc234defg')), isNull);
      expect(
        inviteCodeFromUri(Uri.parse('https://evil.example/v1/add/abc234defg')),
        isNull,
      );
      expect(inviteCodeFromUri(Uri.parse('kachaow://add/x')), isNull);
      expect(inviteCodeFromUri(Uri.parse('file:///tmp/book.epub')), isNull);
    });
  });

  group('models', () {
    test('parse the feed leniently', () {
      final feed = ActivityFeed.fromJson({
        'now': [
          {
            'friend': {
              'userId': 'u',
              'displayName': 'Elif',
              'username': 'elif',
            },
            'state': 'listening',
            'bookTitle': 'Dune',
            'bookAuthor': 'Frank Herbert',
            'live': true,
            'lastBeatAt': 1,
            'minutes': 3,
          },
        ],
        'earlier': [
          {'friend': {}, 'bookTitle': 'X'},
        ],
      });
      expect(feed.now.single.state, ActivityState.listening);
      expect(feed.now.single.friend.name, 'Elif');
      expect(feed.earlier.single.minutes, 1);
    });
  });
}
