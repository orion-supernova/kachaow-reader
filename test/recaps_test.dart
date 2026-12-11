import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/recaps/recap_cache.dart';
import 'package:kachaow_reader/features/recaps/recap_channel.dart';
import 'package:kachaow_reader/features/recaps/recap_engine.dart';
import 'package:kachaow_reader/features/recaps/recap_prompts.dart';
import 'package:kachaow_reader/features/recaps/recap_ranges.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';

/// A deterministic book: chapters of a heading and paragraphs whose words
/// carry their own position ("c1p3w12"), so any leak past a boundary shows.
List<Token> _book({int chapters = 4, int paras = 20, int seed = 3}) {
  final rnd = math.Random(seed);
  final blocks = <RawBlock>[];
  for (var c = 0; c < chapters; c++) {
    blocks.add(RawBlock('Chapter ${c + 1}', kind: BlockKind.heading));
    for (var p = 0; p < paras; p++) {
      final n = 8 + rnd.nextInt(90);
      final words = [
        for (var i = 0; i < n; i++) 'C${c}p${p}w$i${i % 11 == 10 ? '.' : ''}',
      ];
      blocks.add(RawBlock('${words.join(' ')}.'));
    }
  }
  return Tokenizer(FrequencySet(const ['the'])).tokenize(blocks);
}

/// The highest token index whose text appears in [text] (by its unique
/// word), or -1.
int _lastTokenIn(List<Token> tokens, String text) {
  final words = text.split(RegExp(r'\s+')).toSet();
  final word = RegExp(r'^C\d+p\d+w\d+\.?$');
  var last = -1;
  for (var i = 0; i < tokens.length; i++) {
    if (word.hasMatch(tokens[i].text) && words.contains(tokens[i].text)) {
      last = i;
    }
  }
  return last;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tokens = _book();
  final paragraphs = ReaderContext.paragraphs(tokens);
  final chapters = buildChapters(paragraphs);

  group('previously', () {
    test('due only after a long enough break with enough read', () {
      final now = DateTime(2026, 12, 11, 20);
      expect(
        previouslyDue(
          lastOpenedAt: now.subtract(const Duration(days: 3)),
          now: now,
          position: 2000,
        ),
        isTrue,
      );
      expect(
        previouslyDue(
          lastOpenedAt: now.subtract(const Duration(days: 2, hours: 23)),
          now: now,
          position: 2000,
        ),
        isFalse,
      );
      expect(
        previouslyDue(lastOpenedAt: null, now: now, position: 2000),
        isFalse,
      );
      expect(
        previouslyDue(
          lastOpenedAt: now.subtract(const Duration(days: 30)),
          now: now,
          position: 100,
        ),
        isFalse,
      );
    });

    test('span ends exactly at the position and starts on a paragraph', () {
      for (final position in [400, 1234, 2500, tokens.length - 7]) {
        final span = previouslySpan(
          position: position,
          paragraphs: paragraphs,
          words: 900,
        )!;
        expect(span.end, position);
        expect(span.start, lessThanOrEqualTo(math.max(0, position - 900)));
        expect(
          paragraphs.any((p) => p.startToken == span.start) || span.start == 0,
          isTrue,
        );
        // No word past the position reaches the model.
        final text = spanText(tokens, paragraphs, span);
        expect(_lastTokenIn(tokens, text), lessThan(position));
        expect(_lastTokenIn(tokens, text), position - 1);
      }
    });

    test('nothing to recap near the start', () {
      expect(previouslySpan(position: 100, paragraphs: paragraphs), isNull);
      expect(previouslySpan(position: 5000, paragraphs: const []), isNull);
    });
  });

  group('chapter recap span (no spoilers)', () {
    final second = chapters[1];

    test('a finished chapter is recapped whole', () {
      final s = chapterRecapSpan(second, reached: second.endToken)!;
      expect(s.partial, isFalse);
      expect(s.span, TokenSpan(second.startToken, second.endToken));
      final later = chapterRecapSpan(second, reached: tokens.length)!;
      expect(later.span, s.span);
    });

    test('the current chapter stops where the reader is', () {
      final reached = second.startToken + 300;
      final s = chapterRecapSpan(second, reached: reached)!;
      expect(s.partial, isTrue);
      expect(s.span, TokenSpan(second.startToken, reached));
      final text = spanText(tokens, paragraphs, s.span);
      expect(_lastTokenIn(tokens, text), reached - 1);
    });

    test('a chapter not reached (or barely started) is locked', () {
      expect(chapterRecapSpan(chapters[2], reached: second.endToken), isNull);
      expect(
        chapterRecapSpan(chapters[2], reached: chapters[2].startToken + 10),
        isNull,
      );
    });
  });

  group('chunking', () {
    final span = TokenSpan(chapters[0].startToken, chapters[2].endToken);

    for (final maxChars in [400, 1500, 9000, 100000]) {
      test('chunks of at most $maxChars cover the span in order', () {
        final chunks = chunkSpan(tokens, paragraphs, span, maxChars: maxChars);
        expect(chunks, isNotEmpty);
        expect(chunks.first.span.start, span.start);
        expect(chunks.last.span.end, span.end);
        for (var i = 0; i < chunks.length; i++) {
          final c = chunks[i];
          expect(c.text.length, lessThanOrEqualTo(maxChars));
          expect(c.span.start, greaterThanOrEqualTo(span.start));
          expect(c.span.end, lessThanOrEqualTo(span.end));
          expect(c.text.trim(), isNotEmpty);
          if (i > 0) expect(c.span.start, chunks[i - 1].span.end);
        }
        // Every word of the span is in exactly one chunk, none outside.
        final all = chunks.map((c) => c.text).join(' ');
        final words = all.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        expect(words.length, span.length);
        if (maxChars >= 100000) expect(chunks, hasLength(1));
      });
    }

    test('a paragraph longer than a chunk is cut at sentence ends', () {
      final p = paragraphs.reduce(
        (a, b) => a.text.length >= b.text.length ? a : b,
      );
      final chunks = chunkSpan(
        tokens,
        paragraphs,
        TokenSpan(p.startToken, p.endToken),
        maxChars: p.text.length ~/ 3,
      );
      expect(chunks.length, greaterThanOrEqualTo(3));
      for (final c in chunks.take(chunks.length - 1)) {
        expect(
          tokens[c.span.end - 1].flags & TokenFlags.sentenceEnd,
          isNot(0),
          reason: 'chunk ${c.span} should end on a sentence',
        );
      }
    });

    test('budget follows the context window', () {
      expect(maxChunkChars(4096), greaterThan(7000));
      expect(maxChunkChars(4096), lessThan(9000));
      expect(maxChunkChars(8192), greaterThan(maxChunkChars(4096)));
      expect(maxChunkChars(0), maxChunkChars(4096));
    });

    test('summaries are grouped to fit, in order', () {
      final items = List.generate(9, (i) => 'x' * (100 + i));
      final groups = groupForCombine(items, 350);
      expect(groups.expand((g) => g).toList(), items);
      for (final g in groups) {
        final size =
            g.fold<int>(0, (n, s) => n + s.length) + 2 * (g.length - 1);
        expect(size <= 350 || g.length == 1, isTrue);
      }
    });
  });

  group('language', () {
    const en = RecapLanguageOption(
      code: 'en',
      name: 'English',
      englishName: 'English',
    );
    const tr = RecapLanguageOption(
      code: 'tr',
      name: 'Turkish',
      englishName: 'Turkish',
    );
    const de = RecapLanguageOption(
      code: 'de',
      name: 'German',
      englishName: 'German',
    );

    test('the book language when supported', () {
      final c = pickRecapLanguage(
        bookLanguage: 'tr-TR',
        deviceLanguage: 'en',
        supported: const [en, tr],
      );
      expect(c.option.code, 'tr');
      expect(c.fellBack, isFalse);
    });

    test('falls back to the device language, then English, and says so', () {
      var c = pickRecapLanguage(
        bookLanguage: 'tr',
        deviceLanguage: 'de',
        supported: const [en, de],
      );
      expect(c.option.code, 'de');
      expect(c.fellBack, isTrue);
      expect(c.bookLanguage, 'tr');
      c = pickRecapLanguage(
        bookLanguage: 'tr',
        deviceLanguage: 'tr',
        supported: const [de, en],
      );
      expect(c.option.code, 'en');
      expect(c.fellBack, isTrue);
    });

    test('unknown book language is not a fallback', () {
      final c = pickRecapLanguage(
        bookLanguage: null,
        deviceLanguage: 'en',
        supported: const [en],
      );
      expect(c.option.code, 'en');
      expect(c.fellBack, isFalse);
      expect(primaryLanguage('und'), isNull);
      expect(primaryLanguage('nb_NO'), 'no');
      expect(primaryLanguage('pt-BR'), 'pt');
    });
  });

  group('channel', () {
    test('parses availability', () {
      final a = RecapChannel.parseAvailability({
        'status': 'appleIntelligenceNotEnabled',
        'contextSize': 4096,
        'languages': [
          {'code': 'tr', 'name': 'Türkçe', 'englishName': 'Turkish'},
        ],
      });
      expect(a.status, RecapStatus.appleIntelligenceOff);
      expect(a.status.visible, isTrue);
      expect(a.contextSize, 4096);
      expect(a.languages.single.englishName, 'Turkish');
      expect(
        RecapChannel.parseAvailability({
          'status': 'deviceNotEligible',
        }).status.visible,
        isFalse,
      );
      expect(
        RecapChannel.parseAvailability({'status': '???'}).status,
        RecapStatus.unsupported,
      );
    });

    test('reports unsupported off iOS without calling the platform', () async {
      final ch = RecapChannel(isIOS: false);
      final a = await ch.availability(displayLanguage: 'en');
      expect(a.status, RecapStatus.unsupported);
    });

    test('maps platform errors', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('test/recaps');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            throw PlatformException(code: 'guardrail');
          });
      final ch = RecapChannel(channel: channel, isIOS: true);
      await expectLater(
        ch.generate(id: 'a', instructions: 'i', prompt: 'p'),
        throwsA(
          isA<RecapException>().having(
            (e) => e.failure,
            'failure',
            RecapFailure.guardrail,
          ),
        ),
      );
    });
  });

  group('engine', () {
    late Directory dir;
    late RecapCache cache;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('recaps');
      cache = RecapCache(root: () async => dir);
    });
    tearDown(() => dir.delete(recursive: true));

    RecapRequest request(TokenSpan span, {int contextSize = 4096}) =>
        RecapRequest(
          bookId: 'b1',
          bookTitle: 'Test',
          kind: RecapKind.chapter,
          span: span,
          tokens: tokens,
          paragraphs: paragraphs,
          language: const RecapLanguageOption(
            code: 'en',
            name: 'English',
            englishName: 'English',
          ),
          contextSize: contextSize,
        );

    test('short text: one streamed request, then cached', () async {
      final model = _FakeModel();
      final engine = RecapEngine(model: model, cache: cache);
      final span = TokenSpan(
        chapters[1].startToken,
        chapters[1].startToken + 200,
      );
      final updates = await engine.run(request(span)).toList();
      expect(model.prompts, hasLength(1));
      expect(updates.whereType<RecapWriting>(), isNotEmpty);
      final done = updates.last as RecapDone;
      expect(done.cached, isFalse);
      expect(done.text, startsWith('S'));

      final again = await engine.run(request(span)).toList();
      expect((again.single as RecapDone).cached, isTrue);
      expect(model.prompts, hasLength(1));
    });

    test('long text: chunk, merge, final; never past the span', () async {
      final model = _FakeModel(echoLength: 300);
      final engine = RecapEngine(model: model, cache: cache);
      final span = TokenSpan(chapters[0].startToken, chapters[2].endToken);
      // A tiny window forces many chunks and at least one merge level.
      final updates = await engine
          .run(request(span, contextSize: 1500))
          .toList();
      expect(updates.last, isA<RecapDone>());
      final chunkCalls = model.prompts.where((p) => p.contains('PASSAGE:'));
      final mergeCalls = model.prompts.where((p) => p.startsWith('These are'));
      expect(chunkCalls.length, greaterThan(3));
      expect(mergeCalls, isNotEmpty);
      for (final p in chunkCalls) {
        expect(_lastTokenIn(tokens, p), lessThan(span.end));
      }
      expect(
        updates.whereType<RecapReading>().map((r) => r.done),
        containsAllInOrder([0, 1, 2]),
      );
    });

    test('a request over the window is split and retried', () async {
      final model = _FakeModel(maxPromptChars: 2500);
      final engine = RecapEngine(model: model, cache: cache);
      final span = TokenSpan(chapters[1].startToken, chapters[1].endToken);
      final updates = await engine.run(request(span)).toList();
      expect(updates.last, isA<RecapDone>());
      expect(model.overflows, greaterThan(0));
    });

    test('a blocked passage is skipped, the rest still recapped', () async {
      final model = _FakeModel(blockFirstChunk: true);
      final engine = RecapEngine(model: model, cache: cache);
      final span = TokenSpan(chapters[0].startToken, chapters[1].endToken);
      final updates = await engine
          .run(request(span, contextSize: 1500))
          .toList();
      expect(updates.last, isA<RecapDone>());
    });

    test('cancel ends with cancelled', () async {
      final model = _FakeModel(delay: const Duration(milliseconds: 30));
      final engine = RecapEngine(model: model, cache: cache);
      final span = TokenSpan(chapters[0].startToken, chapters[2].endToken);
      final updates = <RecapUpdate>[];
      final done = Completer<void>();
      engine
          .run(request(span, contextSize: 1500))
          .listen(updates.add, onDone: done.complete);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      engine.cancel();
      await done.future;
      expect((updates.last as RecapFailed).failure, RecapFailure.cancelled);
    });

    test('cache survives a new instance and keys on the range', () async {
      await cache.write('b1', 'k', 'hello');
      final fresh = RecapCache(root: () async => dir);
      expect(await fresh.read('b1', 'k'), 'hello');
      expect(await fresh.read('b2', 'k'), isNull);
      expect(
        RecapCache.finalKey(RecapKind.chapter, const TokenSpan(1, 2), 'en'),
        isNot(
          RecapCache.finalKey(RecapKind.chapter, const TokenSpan(1, 3), 'en'),
        ),
      );
    });
  });
}

class _FakeModel implements RecapModel {
  _FakeModel({
    this.echoLength = 120,
    this.maxPromptChars,
    this.blockFirstChunk = false,
    this.delay = Duration.zero,
  });

  final int echoLength;
  final int? maxPromptChars;
  final bool blockFirstChunk;
  final Duration delay;
  final prompts = <String>[];
  int overflows = 0;
  bool _blocked = false;

  @override
  Future<RecapAvailability> availability({
    required String displayLanguage,
  }) async =>
      const RecapAvailability(status: RecapStatus.available, contextSize: 4096);

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<String?> detectLanguage(String text) async => 'en';

  @override
  Future<String> generate({
    required String id,
    required String instructions,
    required String prompt,
    int? maxTokens,
    void Function(String text)? onPartial,
  }) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (maxPromptChars != null && prompt.length > maxPromptChars!) {
      overflows++;
      throw const RecapException(RecapFailure.context);
    }
    if (blockFirstChunk && !_blocked && prompt.contains('PASSAGE:')) {
      _blocked = true;
      throw const RecapException(RecapFailure.guardrail);
    }
    prompts.add(prompt);
    final out = 'S${prompts.length} ${'z' * echoLength}';
    onPartial?.call(out.substring(0, out.length ~/ 2));
    onPartial?.call(out);
    return out;
  }
}
