import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/ask/ask_context.dart';
import 'package:kachaow_reader/features/ask/ask_controller.dart';
import 'package:kachaow_reader/features/ask/ask_engine.dart';
import 'package:kachaow_reader/features/ask/ask_models.dart';
import 'package:kachaow_reader/features/ask/ask_prompts.dart';
import 'package:kachaow_reader/features/ask/ask_quota.dart';
import 'package:kachaow_reader/features/ask/ask_store.dart';
import 'package:kachaow_reader/features/ask/ask_tier.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/recaps/recap_cache.dart';
import 'package:kachaow_reader/features/recaps/recap_prompts.dart';
import 'package:kachaow_reader/features/recaps/recap_ranges.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A deterministic book whose words name their own place ("C1p3w12"), so
/// any word past the reader's position is easy to spot.
List<Token> _book({int chapters = 5, int paras = 18, int seed = 7}) {
  final rnd = math.Random(seed);
  final blocks = <RawBlock>[];
  for (var c = 0; c < chapters; c++) {
    blocks.add(RawBlock('Chapter ${c + 1}', kind: BlockKind.heading));
    for (var p = 0; p < paras; p++) {
      final n = 10 + rnd.nextInt(80);
      blocks.add(
        RawBlock(
          '${[for (var i = 0; i < n; i++) 'C${c}p${p}w$i${i % 13 == 12 ? '.' : ''}'].join(' ')}.',
        ),
      );
    }
  }
  return Tokenizer(FrequencySet(const ['the'])).tokenize(blocks);
}

/// The index of the last book word that appears in [text], or -1.
int _lastTokenIn(List<Token> tokens, String text) {
  final words = text.split(RegExp(r'\s+')).map((w) => w.replaceAll('…', ''));
  final set = words.toSet();
  final word = RegExp(r'^C\d+p\d+w\d+\.?$');
  var last = -1;
  for (var i = 0; i < tokens.length; i++) {
    if (word.hasMatch(tokens[i].text) && set.contains(tokens[i].text)) {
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

  group('spoiler-safe context', () {
    test('never includes a word at or past the position', () {
      final rnd = math.Random(11);
      for (var round = 0; round < 60; round++) {
        final pos = 1 + rnd.nextInt(tokens.length - 1);
        for (final budget in [800, 7000, 80000]) {
          final ctx = buildAskContext(
            tokens: tokens,
            paragraphs: paragraphs,
            chapters: chapters,
            position: pos,
            budgetChars: budget,
          );
          final text = ctx.render();
          expect(
            _lastTokenIn(tokens, text),
            lessThan(pos),
            reason: 'pos $pos budget $budget',
          );
          expect(ctx.reachedEnd, lessThanOrEqualTo(pos));
          expect(text.length, lessThan(budget + 1200));
        }
      }
    });

    test('ends exactly at the position: the last word read is in', () {
      final pos = chapters[2].startToken + 140;
      final ctx = buildAskContext(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: chapters,
        position: pos,
        budgetChars: 100000,
      );
      expect(_lastTokenIn(tokens, ctx.current), pos - 1);
      expect(ctx.chapterTitle, 'Chapter 3');
      expect(ctx.currentClipped, isFalse);
      // Both earlier chapters fit whole budgets as their last pages.
      expect(ctx.earlier.map((s) => s.title), ['Chapter 1', 'Chapter 2']);
    });

    test('a small window keeps the most recent text and names the rest', () {
      final pos = chapters[4].endToken - 5;
      final ctx = buildAskContext(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: chapters,
        position: pos,
        budgetChars: 3000,
      );
      expect(ctx.currentClipped, isTrue);
      expect(_lastTokenIn(tokens, ctx.current), pos - 1);
      expect(ctx.render().length, lessThan(3000 + 800));
      expect(ctx.earlierTitles, isNotEmpty);
      expect(ctx.idealChars, greaterThan(3000));
    });

    test('uses recaps, but only those written for pages already reached', () {
      final pos = chapters[2].startToken + 200;
      final ch1 = TokenSpan(chapters[0].startToken, chapters[0].endToken);
      final ch2 = TokenSpan(chapters[1].startToken, chapters[1].endToken);
      final ahead = TokenSpan(chapters[2].startToken, chapters[3].endToken);
      final summaries = askSummariesFrom({
        RecapCache.finalKey(RecapKind.chapter, ch1, 'en'): 'ONE SUMMARY',
        RecapCache.finalKey(RecapKind.chapter, ch2, 'en'): 'TWO SUMMARY',
        RecapCache.finalKey(RecapKind.chapter, ahead, 'en'): 'SPOILER',
        RecapCache.chunkKey(TokenSpan(pos, pos + 50), 'en'): 'SPOILER TOO',
        'v0:chapter:0-10:en': 'OLD PROMPT VERSION',
      }, position: pos);
      expect(summaries.map((s) => s.text), ['ONE SUMMARY', 'TWO SUMMARY']);
      final ctx = buildAskContext(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: chapters,
        position: pos,
        budgetChars: 20000,
        summaries: [
          ...summaries,
          AskSummary(ahead, 'SNEAKED IN'), // a caller passing a bad one
        ],
      );
      final text = ctx.render();
      expect(text, contains('ONE SUMMARY'));
      expect(text, contains('TWO SUMMARY'));
      expect(text, isNot(contains('SPOILER')));
      expect(text, isNot(contains('SNEAKED IN')));
      expect(ctx.earlier.every((s) => s.summary), isTrue);
    });

    test('nothing read: empty context', () {
      final ctx = buildAskContext(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: chapters,
        position: 0,
        budgetChars: 5000,
      );
      expect(ctx.isEmpty, isTrue);
    });

    test('the prompt tells the model where the reader stops', () {
      final ctx = buildAskContext(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: chapters,
        position: 300,
        budgetChars: 5000,
      );
      final prompt = askPrompt(
        context: ctx,
        history: [
          AskMessage(role: AskRole.reader, text: 'Who?', at: DateTime(2026)),
          AskMessage(role: AskRole.companion, text: 'Him.', at: DateTime(2026)),
        ],
        question: askQuestionText('Explain', AskQuickPrompt.explainRecent),
      );
      expect(prompt, contains("[THE READER'S POSITION."));
      expect(prompt, contains('Reader: Who?'));
      expect(prompt, contains('You: Him.'));
      expect(prompt.trim(), endsWith(')'));
      expect(
        askInstructions(title: 'T'),
        contains('Never reveal, hint at or guess anything'),
      );
    });

    test('recent history keeps the newest turns within the budget', () {
      final history = [
        for (var i = 0; i < 20; i++)
          AskMessage(
            role: i.isEven ? AskRole.reader : AskRole.companion,
            text: 'message $i ${'x' * 100}',
            at: DateTime(2026),
          ),
      ];
      final kept = askRecentHistory(history, 600);
      expect(kept, isNotEmpty);
      expect(kept.last.text, startsWith('message 19'));
      expect(kept.length, lessThan(6));
    });
  });

  group('free daily allowance', () {
    test('five a day for free, reset at midnight, unlimited for Pro', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = DateTime(2026, 12, 11, 22);
      final quota = AskQuota(prefs, now: () => now);
      expect(quota.remaining(AskTier.free), kFreeAsksPerDay);
      for (var i = 0; i < kFreeAsksPerDay; i++) {
        expect(quota.canAsk(AskTier.free), isTrue);
        await quota.record();
      }
      expect(quota.canAsk(AskTier.free), isFalse);
      expect(quota.remaining(AskTier.free), 0);
      expect(quota.canAsk(AskTier.pro), isTrue);
      expect(quota.remaining(AskTier.pro), isNull);
      expect(quota.canAsk(AskTier.ultra), isTrue);

      now = DateTime(2026, 12, 12, 0, 1);
      expect(quota.usedToday, 0);
      expect(quota.canAsk(AskTier.free), isTrue);
    });

    test('no prefs: nothing counted, nothing blocked', () async {
      final quota = AskQuota(null);
      await quota.record();
      expect(quota.usedToday, 0);
      expect(quota.canAsk(AskTier.free), isTrue);
    });
  });

  group('engine selection', () {
    const onDevice = AskNativeAvailability(
      apple: true,
      onDevice: AskModelStatus.available,
      onDeviceContext: 4096,
    );
    const both = AskNativeAvailability(
      apple: true,
      onDevice: AskModelStatus.available,
      onDeviceContext: 4096,
      privateCloud: AskModelStatus.available,
      privateCloudContext: 32768,
    );

    test('on device first when the context fits', () {
      final plan = planAskEngines(
        native: both,
        cloudAvailable: true,
        tier: AskTier.ultra,
        idealChars: 2000,
      );
      expect(plan.order, [
        AskEngineKind.onDevice,
        AskEngineKind.privateCloud,
        AskEngineKind.cloud,
      ]);
    });

    test('Private Cloud Compute first for long context', () {
      final plan = planAskEngines(
        native: both,
        cloudAvailable: false,
        tier: AskTier.free,
        idealChars: 40000,
      );
      expect(plan.order, [AskEngineKind.privateCloud, AskEngineKind.onDevice]);
    });

    test('the cloud only for Ultra', () {
      const none = AskNativeAvailability.none;
      for (final tier in [AskTier.free, AskTier.pro]) {
        final plan = planAskEngines(
          native: none,
          cloudAvailable: true,
          tier: tier,
          idealChars: 0,
        );
        expect(plan.canAsk, isFalse);
        expect(plan.blocker, AskBlocker.needsUltra);
      }
      expect(
        planAskEngines(
          native: none,
          cloudAvailable: true,
          tier: AskTier.ultra,
          idealChars: 0,
        ).order,
        [AskEngineKind.cloud],
      );
      // The server without a key: no cloud at all.
      expect(
        planAskEngines(
          native: none,
          cloudAvailable: false,
          tier: AskTier.ultra,
          idealChars: 0,
        ).blocker,
        AskBlocker.unsupported,
      );
    });

    test('explains what is missing', () {
      AskBlocker? blocker(AskNativeAvailability n) => planAskEngines(
        native: n,
        cloudAvailable: false,
        tier: AskTier.pro,
        idealChars: 0,
      ).blocker;
      expect(
        blocker(
          const AskNativeAvailability(
            apple: true,
            onDevice: AskModelStatus.off,
          ),
        ),
        AskBlocker.appleIntelligenceOff,
      );
      expect(
        blocker(const AskNativeAvailability(onDevice: AskModelStatus.notReady)),
        AskBlocker.notReady,
      );
      expect(
        blocker(
          const AskNativeAvailability(
            privateCloud: AskModelStatus.limitReached,
          ),
        ),
        AskBlocker.limitReached,
      );
      expect(blocker(onDevice), isNull);
    });

    test('reads the bridge map', () {
      final a = AskNativeAvailability.fromMap({
        'platform': 'apple',
        'onDevice': {
          'status': 'appleIntelligenceNotEnabled',
          'contextSize': 4096,
        },
        'privateCloud': {'status': 'available', 'contextSize': 32768},
      });
      expect(a.apple, isTrue);
      expect(a.onDevice, AskModelStatus.off);
      expect(a.privateCloud, AskModelStatus.available);
      expect(a.privateCloudContext, 32768);
    });
  });

  group('controller', () {
    late AskController c;
    late _FakeNative native;
    late _FakeCloud cloud;
    late _MemStore store;
    late SharedPreferences prefs;
    var tier = AskTier.free;
    var position = 0;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      native = _FakeNative();
      cloud = _FakeCloud();
      store = _MemStore();
      tier = AskTier.free;
      position = chapters[1].startToken + 100;
      c = AskController(
        book: AskBook(
          id: 'b',
          title: 'Book',
          tokens: tokens,
          paragraphs: paragraphs,
          chapters: chapters,
        ),
        position: () => position,
        native: native,
        cloud: cloud,
        store: store,
        recaps: _NoRecaps(),
        quota: AskQuota(prefs),
        tier: () => tier,
      );
      await c.start();
    });

    tearDown(() => c.dispose());

    test('answers, keeps the conversation and counts the question', () async {
      expect(c.phase, AskPhase.ready);
      expect(await c.send('What happened?'), isTrue);
      expect(c.messages.map((m) => m.role), [
        AskRole.reader,
        AskRole.companion,
      ]);
      expect(c.messages.last.text, 'An answer.');
      expect(c.messages.last.engine, AskEngineKind.onDevice);
      expect(store.saved['b']!.length, 2);
      expect(c.remaining, kFreeAsksPerDay - 1);
      // The model saw nothing past the reader's position.
      expect(_lastTokenIn(tokens, native.prompts.single), lessThan(position));
    });

    test('a free reader stops at the daily allowance', () async {
      for (var i = 0; i < kFreeAsksPerDay; i++) {
        expect(await c.send('Q$i'), isTrue);
      }
      expect(await c.send('One more'), isFalse);
      expect(c.outOfQuestions, isTrue);
      tier = AskTier.pro;
      expect(await c.send('One more'), isTrue);
    });

    test('hands over to Private Cloud Compute when on device fails', () async {
      native.availabilityValue = const AskNativeAvailability(
        apple: true,
        onDevice: AskModelStatus.available,
        onDeviceContext: 4096,
        privateCloud: AskModelStatus.available,
        privateCloudContext: 32768,
      );
      native.failOnDevice = AskFailure.context;
      position = 150; // a short context: on device comes first
      await c.refresh();
      expect(await c.send('Why?'), isTrue);
      expect(native.engines, [
        AskEngineKind.onDevice,
        AskEngineKind.privateCloud,
      ]);
      expect(c.messages.last.engine, AskEngineKind.privateCloud);
    });

    test('a failure leaves the question for "try again"', () async {
      native.failOnDevice = AskFailure.guardrail;
      expect(await c.send('Hmm?'), isFalse);
      expect(c.failure, AskFailure.guardrail);
      expect(c.messages.single.role, AskRole.reader);
      expect(c.remaining, kFreeAsksPerDay, reason: 'failures are not counted');
      native.failOnDevice = null;
      expect(await c.retry(), isTrue);
      expect(c.messages.length, 2);
    });

    test('clearing forgets the conversation', () async {
      await c.send('Q');
      await c.clear();
      expect(c.messages, isEmpty);
      expect(store.saved.containsKey('b'), isFalse);
    });

    test('blocked without any model', () async {
      native.availabilityValue = const AskNativeAvailability(
        apple: true,
        onDevice: AskModelStatus.off,
      );
      await c.refresh();
      expect(c.phase, AskPhase.blocked);
      expect(c.blocker, AskBlocker.appleIntelligenceOff);
      expect(await c.send('Q'), isFalse);
    });
  });

  test('the store round-trips and clears a conversation', () async {
    final dir = await Directory.systemTemp.createTemp('ask_store');
    addTearDown(() => dir.delete(recursive: true));
    final store = AskStore(root: () async => dir, maxMessages: 3);
    final msgs = [
      for (var i = 0; i < 5; i++)
        AskMessage(
          role: i.isEven ? AskRole.reader : AskRole.companion,
          text: 'm$i',
          at: DateTime(2026, 12, 11, 10, i),
          engine: i.isOdd ? AskEngineKind.privateCloud : null,
        ),
    ];
    await store.save('book/1', msgs);
    final back = await store.load('book/1');
    expect(back.map((m) => m.text), ['m2', 'm3', 'm4']);
    expect(back[1].engine, AskEngineKind.privateCloud);
    await store.clear('book/1');
    expect(await store.load('book/1'), isEmpty);
  });
}

class _FakeNative implements AskNativeModel {
  AskNativeAvailability availabilityValue = const AskNativeAvailability(
    apple: true,
    onDevice: AskModelStatus.available,
    onDeviceContext: 4096,
  );
  AskFailure? failOnDevice;
  final engines = <AskEngineKind>[];
  final prompts = <String>[];

  @override
  Future<AskNativeAvailability> availability() async => availabilityValue;

  @override
  Future<String> generate({
    required String id,
    required AskEngineKind engine,
    required String instructions,
    required String prompt,
    required int maxTokens,
    void Function(String text)? onPartial,
  }) async {
    engines.add(engine);
    prompts.add(prompt);
    final fail = failOnDevice;
    if (engine == AskEngineKind.onDevice && fail != null) {
      throw AskException(fail);
    }
    onPartial?.call('An');
    return 'An answer.';
  }

  @override
  Future<void> cancel(String id) async {}
}

class _FakeCloud implements AskCloud {
  @override
  Future<bool> available() async => false;

  @override
  Future<String> ask(
    AskCloudRequest request, {
    void Function(String text)? onPartial,
  }) async => 'Cloud answer.';

  @override
  void cancel() {}
}

class _MemStore implements AskStoreLike {
  final saved = <String, List<AskMessage>>{};

  @override
  Future<List<AskMessage>> load(String bookId) async => saved[bookId] ?? [];

  @override
  Future<void> save(String bookId, List<AskMessage> messages) async =>
      saved[bookId] = List.of(messages);

  @override
  Future<void> clear(String bookId) async => saved.remove(bookId);
}

class _NoRecaps extends RecapCache {
  _NoRecaps() : super(root: () async => Directory.systemTemp);

  @override
  Future<Map<String, String>> entries(String bookId) async => const {};
}
