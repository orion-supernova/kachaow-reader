import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/recaps/recap_cache.dart';
import 'package:kachaow_reader/features/recaps/recap_channel.dart';
import 'package:kachaow_reader/features/recaps/recap_prompts.dart';
import 'package:kachaow_reader/features/recaps/recap_providers.dart';
import 'package:kachaow_reader/features/recaps/recap_ranges.dart';
import 'package:kachaow_reader/features/recaps/recap_sheet.dart';
import 'package:kachaow_reader/features/recaps/recap_toc_button.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/l10n/app_localizations_en.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _tokens = Tokenizer(FrequencySet(const ['the'])).tokenize([
  for (var c = 0; c < 3; c++) ...[
    RawBlock('Chapter ${c + 1}', kind: BlockKind.heading),
    for (var p = 0; p < 12; p++)
      RawBlock('${List.generate(40, (i) => 'Word$c$p$i').join(' ')}. The end.'),
  ],
]);
final _paragraphs = ReaderContext.paragraphs(_tokens);
final _chapters = buildChapters(_paragraphs);

RecapBook _book(String? language) => RecapBook(
  id: 'b',
  title: 'The Book',
  language: language,
  tokens: _tokens,
  paragraphs: _paragraphs,
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required _Model model,
  bool pro = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      recapModelProvider.overrideWithValue(model),
      recapCacheProvider.overrideWithValue(_MemCache()),
    ],
  );
  addTearDown(c.dispose);
  c.read(proStatusProvider.notifier).set(pro);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
        home: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  final l10n = AppLocalizationsEn();

  testWidgets('Apple Intelligence off, then on: streams the recap', (
    tester,
  ) async {
    final model = _Model(RecapStatus.appleIntelligenceOff);
    await _pump(
      tester,
      RecapSheet(
        target: RecapTarget(
          book: _book('en'),
          kind: RecapKind.previously,
          span: TokenSpan(0, 300),
        ),
      ),
      model: model,
    );
    await _settle(tester);
    expect(find.text(l10n.recapOffTitle), findsOneWidget);
    expect(model.calls, 0);

    model.status = RecapStatus.available;
    await tester.tap(find.text(l10n.recapCheckAgain));
    await _settle(tester);
    expect(find.text('A short recap.'), findsOneWidget);
    expect(find.text(l10n.recapPrivacyNote), findsOneWidget);
    expect(model.calls, 1);
  });

  testWidgets('a Turkish book on a device without Turkish says so', (
    tester,
  ) async {
    final model = _Model(RecapStatus.available, languages: const ['en']);
    await _pump(
      tester,
      RecapSheet(
        target: RecapTarget(
          book: _book('tr'),
          kind: RecapKind.chapter,
          span: TokenSpan(0, 300),
          chapterTitle: 'Chapter 1',
        ),
      ),
      model: model,
    );
    await _settle(tester);
    expect(
      find.text(l10n.recapLanguageFallback('Turkish', 'English')),
      findsOneWidget,
    );
    expect(model.lastInstructions, contains('Always write in English.'));
  });

  testWidgets('nothing read yet: no request', (tester) async {
    final model = _Model(RecapStatus.available);
    await _pump(
      tester,
      RecapSheet(
        target: RecapTarget(
          book: _book('en'),
          kind: RecapKind.chapter,
          span: null,
        ),
      ),
      model: model,
    );
    await _settle(tester);
    expect(find.text(l10n.recapNothingTitle), findsOneWidget);
    expect(model.calls, 0);
  });

  group('contents button', () {
    Widget buttons(int current) => Column(
      children: [
        for (final c in _chapters)
          RecapChapterButton(
            key: ValueKey(c.index),
            book: _book('en'),
            chapter: c,
            currentToken: current,
          ),
      ],
    );

    testWidgets('only chapters reached, only where it can run', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      // In chapter 2: chapters 1 and 2 (so far) show, chapter 3 doesn't.
      final current = _chapters[1].startToken + 150;
      await _pump(
        tester,
        buttons(current),
        model: _Model(RecapStatus.available),
      );
      await _settle(tester);
      expect(find.byTooltip(l10n.recapTocTooltip), findsNWidgets(2));
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('hidden on ineligible devices and off iOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _pump(
        tester,
        buttons(_tokens.length),
        model: _Model(RecapStatus.deviceNotEligible),
      );
      await _settle(tester);
      expect(find.byTooltip(l10n.recapTocTooltip), findsNothing);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _pump(
        tester,
        buttons(_tokens.length),
        model: _Model(RecapStatus.available),
      );
      await _settle(tester);
      expect(find.byTooltip(l10n.recapTocTooltip), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

class _Model implements RecapModel {
  _Model(this.status, {this.languages = const ['en', 'tr']});

  RecapStatus status;
  final List<String> languages;
  int calls = 0;
  String? lastInstructions;

  @override
  Future<RecapAvailability> availability({
    required String displayLanguage,
  }) async => RecapAvailability(
    status: status,
    contextSize: 4096,
    languages: [
      for (final l in languages)
        RecapLanguageOption(
          code: l,
          name: l == 'en' ? 'English' : 'Turkish',
          englishName: l == 'en' ? 'English' : 'Turkish',
        ),
    ],
  );

  @override
  Future<void> cancel(String id) async {}

  @override
  Future<String?> detectLanguage(String text) async => null;

  @override
  Future<String> generate({
    required String id,
    required String instructions,
    required String prompt,
    int? maxTokens,
    void Function(String text)? onPartial,
  }) async {
    calls++;
    lastInstructions = instructions;
    onPartial?.call('A short');
    return 'A short recap.';
  }
}

class _MemCache extends RecapCache {
  final _m = <String, String>{};

  @override
  Future<String?> read(String bookId, String key) async => _m['$bookId/$key'];

  @override
  Future<void> write(String bookId, String key, String text) async =>
      _m['$bookId/$key'] = text;
}

/// The sheet's loader and the Pro badge's shine never settle: pump a few
/// frames instead.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
