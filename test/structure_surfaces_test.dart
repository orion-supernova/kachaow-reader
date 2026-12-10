import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopTicker implements RsvpTicker {
  @override
  bool get isActive => false;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void dispose() {}
}

/// Every structure the surfaces render, in a few paragraphs.
List<Token> _tokens() => Tokenizer(FrequencySet(const [])).tokenize([
  RawBlock('Part One', kind: BlockKind.heading, level: 1),
  RawBlock('An epigraph, set in the middle.', centered: true),
  RawBlock('Opening prose that runs across a line or two of the page.'),
  RawBlock(
    'Shall I compare thee\n'
    'to a summer day that lingers long and golden over every field and '
    'river and hill in all the wide green land\n'
    'Thou art more lovely',
  ),
  RawBlock('A quotation set apart from the prose around it.', quote: true),
  RawBlock('Its second paragraph follows close.', quote: true),
  RawBlock('A Section', kind: BlockKind.heading, level: 3),
  RawBlock('After the break, the story resumes.', breakBefore: true),
  for (var i = 0; i < 12; i++) RawBlock('Filler paragraph $i of plain text.'),
]);

void main() {
  testWidgets('scroll and guided views lay structure out identically', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final tokens = _tokens();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(libraryRepositoryProvider)
        .insertBook(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Structured',
            author: const Value('A. Writer'),
            format: 'epub',
            tokenCount: tokens.length,
            sentenceCount: 1,
            paragraphCount: 20,
            importedAt: DateTime(2026),
          ),
        );
    final book = (await container
        .read(libraryRepositoryProvider)
        .getBook('b1'))!;
    final paragraphs = ReaderContext.paragraphs(tokens);
    final controller = RsvpController(
      tokens: tokens,
      settings: const AppSettings(),
      tickerFactory: (_) => _NoopTicker(),
    );
    addTearDown(controller.dispose);

    Future<Map<String, double>> tops(Widget view) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.atelier),
            home: Scaffold(body: view),
          ),
        ),
      );
      await tester.pump();
      // In the list (the header band's running head repeats the part).
      double top(String text) => tester
          .getTopLeft(
            find.descendant(
              of: find.byType(ListView),
              matching: find.textContaining(text, findRichText: true),
            ),
          )
          .dy;
      return {
        for (final t in [
          'Part One',
          'An epigraph',
          'Opening prose',
          'Shall I compare',
          'A quotation',
          'Its second',
          'A Section',
          'After the break',
          'Filler paragraph 3',
        ])
          t: top(t),
      };
    }

    // The cursor sits in the last filler paragraph so neither view lights
    // (and re-spans) any of the measured ones.
    controller.seekTo(tokens.length - 1);
    final guided = await tops(
      GuidedBookView(
        controller: controller,
        paragraphs: paragraphs,
        initialOffset: 0,
      ),
    );
    final scroll = await tops(
      NormalBookView(
        book: book,
        controller: controller,
        paragraphs: paragraphs,
        initialOffset: 0,
      ),
    );
    expect(scroll, guided);

    // Structure shows: quotes sit closer together than prose paragraphs,
    // and the scene break opens a wider gap than a plain paragraph.
    Rect rect(String t) =>
        tester.getRect(find.textContaining(t, findRichText: true));
    final quoteGap = rect('Its second').top - rect('A quotation').bottom;
    final proseGap = rect('Opening prose').top - rect('An epigraph').bottom;
    expect(quoteGap, lessThan(proseGap));
    final breakGap = rect('After the break').top - rect('A Section').bottom;
    expect(breakGap, greaterThan(proseGap + 10));

    // The epigraph is centred; the quote is indented on both sides.
    final epigraph = tester.getRect(
      find.textContaining('An epigraph', findRichText: true),
    );
    final prose = tester.getRect(
      find.textContaining('Opening prose', findRichText: true),
    );
    final quote = tester.getRect(
      find.textContaining('A quotation', findRichText: true),
    );
    expect(quote.left, greaterThan(prose.left + 10));
    expect(quote.right, lessThan(prose.right - 10));
    expect(epigraph.width, prose.width, reason: 'full measure, centred text');

    // Highlights map across the verse break and the hanging indent: the
    // source line "Thou …" starts at the text's left edge, and the wrapped
    // continuation of the long middle line sits one indent in.
    final state = tester.state(find.byType(NormalBookView)) as dynamic;
    final thou = tokens.indexWhere((t) => t.text == 'Thou');
    final to = tokens.indexWhere((t) => t.text == 'to');
    final thouRect = (state.debugRangeRects(thou, thou + 1) as List)
        .cast<Rect>()
        .single;
    final toRect = (state.debugRangeRects(to, to + 1) as List)
        .cast<Rect>()
        .single;
    expect(thouRect.left, closeTo(toRect.left, 0.5));
    final line = (state.debugRangeRects(to, thou) as List).cast<Rect>();
    expect(line.length, greaterThanOrEqualTo(3), reason: 'wrapped once');
    expect(line[1].left, greaterThan(line[0].left + 10), reason: 'hang');

    await tester.pumpWidget(const SizedBox());
  });
}
