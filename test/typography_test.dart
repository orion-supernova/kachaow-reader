import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/page_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/book_paragraph.dart';
import 'package:kachaow_reader/features/reader/book_typography.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/typography_presets.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loads the bundled fonts, so weight and family changes measure for real
/// (the test font has one fixed advance for every glyph and weight).
Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest) {
    final loader = FontLoader(entry['family'] as String);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
}

const _prose =
    'It was a bright cold day in April, and the clocks were striking '
    'thirteen. The hallway smelt of boiled cabbage and old rag mats. At one '
    'end of it a coloured poster, too large for indoor display, had been '
    'tacked to the wall.';

final List<String> _proseWords = '$_prose $_prose'.split(' ');

String _words(int n, int seed) => [
  for (var i = 0; i < n; i++) _proseWords[(seed + i * 7) % _proseWords.length],
].join(' ');

List<Token> _book() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 4; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    // Paragraphs of many different lengths, so no setting can slip
    // through without moving a single line.
    for (var p = 0; p < 9; p++)
      RawBlock(_words(9 + (c * 13 + p * 17) % 70, c * 9 + p)),
  ],
]);

/// Every control, each moved well away from its default.
final Map<String, AppSettings Function(AppSettings)> _controls = {
  'letter spacing': (s) => s.copyWith(bookLetterSpacing: 0.08),
  'word spacing': (s) => s.copyWith(bookWordSpacing: 0.35),
  'paragraph spacing': (s) => s.copyWith(bookParagraphSpacing: 1.8),
  'no paragraph spacing': (s) => s.copyWith(bookParagraphSpacing: 0),
  'first-line indent': (s) => s.copyWith(bookIndent: BookIndent.book),
  'lighter weight': (s) => s.copyWith(bookWeight: BookWeight.light),
  'bolder weight': (s) => s.copyWith(bookWeight: BookWeight.bold),
  'largest size': (s) => s.copyWith(bookFontSize: kMaxBookFontSize),
  'smallest size': (s) => s.copyWith(bookFontSize: kMinBookFontSize),
  'font': (s) => s.copyWith(readingFont: ReadingFont.ebGaramond),
};

const _page = Size(320, 520);

BookLayout _layoutFor(List<Token> tokens, AppSettings s) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: bookTypographyFor(s, KaTheme.atelier, TextScaler.noScaling),
    pageSize: _page,
  );
}

List<BookPage> _pages(BookLayout l) => [
  for (var s = 0; s < l.sections.length; s++) ...l.ensureSection(s),
];

/// Where every line of every page starts, and where each page starts: the
/// book's whole setting.
List<int> _lineStarts(BookLayout l) => [
  for (final p in _pages(l)) ...[
    -1,
    for (final line in p.lines) line.startToken,
  ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  group('pagination follows every control', () {
    late List<Token> tokens;
    late BookLayout base;
    late List<int> baseStarts;
    const defaults = AppSettings();

    setUpAll(() {
      tokens = _book();
      base = _layoutFor(tokens, defaults);
      baseStarts = _lineStarts(base);
    });
    tearDownAll(() => base.dispose());

    for (final MapEntry(key: name, value: change) in _controls.entries) {
      test('$name re-paginates, keeps the position and never overflows', () {
        final s = change(defaults);
        // The layout key changes, so the reader re-lays the book out.
        expect(
          bookTypographyFor(s, KaTheme.atelier, TextScaler.noScaling),
          isNot(
            bookTypographyFor(defaults, KaTheme.atelier, TextScaler.noScaling),
          ),
        );
        final layout = _layoutFor(tokens, s);
        addTearDown(layout.dispose);
        final pages = _pages(layout);
        expect(
          _lineStarts(layout),
          isNot(baseStarts),
          reason: 'the lines and pages should be set anew',
        );

        // Every token on exactly one page, in order.
        expect(pages.first.startToken, 0);
        expect(pages.last.endToken, tokens.length);
        for (var i = 1; i < pages.length; i++) {
          expect(pages[i].startToken, pages[i - 1].endToken);
        }

        // Nothing spills past the text block; lines are measured and
        // painted from the same painter, so a line's box is its ink.
        for (final page in pages) {
          for (final slot in page.slots) {
            expect(slot.top, greaterThanOrEqualTo(0));
            expect(
              slot.top + slot.height,
              lessThanOrEqualTo(_page.height + .5),
            );
          }
          for (final line in page.lines) {
            expect(line.bottom, lessThanOrEqualTo(_page.height + 0.5));
          }
        }
        for (var p = 0; p < layout.paragraphs.length; p++) {
          final laid = layout.paragraph(p);
          expect(
            laid.painter.width + laid.dx,
            lessThanOrEqualTo(_page.width + 0.5),
          );
          expect(laid.painter.didExceedMaxLines, isFalse);
        }

        // The reading position: whatever token was on screen is on the
        // page the new layout opens at.
        for (final anchor in [0, tokens.length ~/ 3, tokens.length - 1]) {
          final ref = layout.refForToken(anchor);
          expect(layout.page(ref).containsToken(anchor), isTrue);
        }
      });
    }
  });

  group('first-line indent', () {
    final tokens = Tokenizer(FrequencySet(const [])).tokenize([
      RawBlock('Opening paragraph of the book.'),
      RawBlock('Second paragraph, indented.'),
      RawBlock('A Heading', kind: BlockKind.heading),
      RawBlock('First after the heading: flush.'),
      RawBlock('Then indented again.'),
      RawBlock('A quotation stays flush.', quote: true),
    ]);
    final paragraphs = ReaderContext.paragraphs(tokens);

    test('only plain paragraphs, never first, after a heading or a quote', () {
      expect(
        [for (final p in paragraphs) bookParagraphIndents(p, tokens)],
        [false, true, false, false, true, false],
      );
    });

    test('the paged layout opens indented paragraphs with the indent', () {
      final s = const AppSettings().copyWith(bookIndent: BookIndent.book);
      final layout = BookLayout(
        tokens: tokens,
        paragraphs: paragraphs,
        chapters: buildChapters(paragraphs),
        typography: bookTypographyFor(s, KaTheme.atelier, TextScaler.noScaling),
        pageSize: _page,
      );
      addTearDown(layout.dispose);
      final em = bookFontSizeOf(s);
      for (var i = 0; i < paragraphs.length; i++) {
        final laid = layout.paragraph(i);
        final first = laid.charRangeOf(paragraphs[i].startToken);
        final x = laid.painter
            .getOffsetForCaret(TextPosition(offset: first.start), Rect.zero)
            .dx;
        if (bookParagraphIndents(paragraphs[i], tokens)) {
          expect(x, closeTo(em * bookIndentEm(BookIndent.book), 1));
        } else if (!paragraphs[i].isBlockquote) {
          expect(x, lessThan(1));
        }
        // The token map still lands on the right word.
        expect(laid.tokenAtChar(first.start), paragraphs[i].startToken);
      }
    });

    testWidgets('the scrolling surfaces set the same indent', (tester) async {
      final s = const AppSettings().copyWith(bookIndent: BookIndent.small);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildThemeData(KaTheme.atelier),
          home: Scaffold(
            body: Column(
              children: [
                for (final p in paragraphs.take(3))
                  BookParagraphText(
                    slice: p,
                    tokens: tokens,
                    settings: s,
                    color: Colors.black,
                  ),
              ],
            ),
          ),
        ),
      );
      final spans = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((r) => r.text)
          .toList();
      // The first leaf of the laid-out text is the indent placeholder.
      bool opensWithIndent(InlineSpan span) {
        InlineSpan? first;
        span.visitChildren((s) {
          if (s is WidgetSpan || (s is TextSpan && (s.text ?? '') != '')) {
            first = s;
            return false;
          }
          return true;
        });
        return first is WidgetSpan;
      }

      expect(spans.map(opensWithIndent).toList(), [false, true, false]);
    });
  });

  group('presets', () {
    test('each preset is recognised once applied, and reset restores', () {
      var s = const AppSettings().copyWith(pageTheme: PageThemeId.sepia);
      for (final p in TypographyPreset.values) {
        s = applyTypographyPreset(s, p);
        expect(activeTypographyPreset(s), p);
        expect(s.pageTheme, PageThemeId.sepia, reason: 'paper is separate');
      }
      s = resetTypography(s);
      expect(activeTypographyPreset(s), isNull);
      expect(TypographyValues.defaults.matches(s), isTrue);
      expect(s.pageTheme, PageThemeId.sepia);
    });

    test('presets stay within the controls\' ranges', () {
      for (final p in TypographyPreset.values) {
        final v = presetValues(p);
        expect(v.size, inInclusiveRange(kMinBookFontSize, kMaxBookFontSize));
        expect(
          v.letterSpacing,
          inInclusiveRange(kMinLetterSpacing, kMaxLetterSpacing),
        );
        expect(
          v.wordSpacing,
          inInclusiveRange(kMinWordSpacing, kMaxWordSpacing),
        );
        expect(v.paragraphSpacing, inInclusiveRange(0, kMaxParagraphSpacing));
        expect(v.lineHeight, inInclusiveRange(1.1, 2.2));
        expect(v.margin, inInclusiveRange(8, 64));
        // A preset survives a save and load unchanged.
        final s = AppSettings.decode(
          applyTypographyPreset(const AppSettings(), p).encode(),
        );
        expect(activeTypographyPreset(s), p);
      }
    });
  });

  group('page themes', () {
    test('Auto is the identity; the rest repaint paper, ink and chrome', () {
      for (final base in [
        KaTheme.obsidian,
        KaTheme.atelier,
        KaTheme.velocity,
      ]) {
        expect(pageKaTheme(base, PageThemeId.auto), same(base));
        for (final t in PageTheme.all) {
          final ka = pageKaTheme(base, t.id);
          expect(ka.readerCanvas, t.paper);
          expect(ka.readerInk, t.ink);
          expect(ka.ghostInk, t.ghost);
          expect(ka.brightness, t.brightness);
          expect(ka.canvas, t.paper);
          expect(ka.id, base.id, reason: 'the identity keeps its character');
          expect(ka.accent, t.accent ?? base.accent);
        }
      }
    });

    testWidgets('the reader route and its paged page take the paper', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(pageTheme: PageThemeId.sepia),
      );
      final ctx = tester.element(find.byType(PagedBookView));
      expect(KaTheme.of(ctx).readerCanvas, PageTheme.sepia.paper);
      expect(KaTheme.of(ctx).brightness, Brightness.light);
      final scaffold = tester.widget<Scaffold>(
        find
            .ancestor(
              of: find.byType(PagedBookView),
              matching: find.byType(Scaffold),
            )
            .last,
      );
      expect(scaffold.backgroundColor, PageTheme.sepia.paper);
    });
  });

  group('the paged reader keeps its place', () {
    for (final MapEntry(key: name, value: change) in _controls.entries) {
      testWidgets(name, (tester) async {
        final (container, _) = await _pumpReader(tester);
        // A few pages in.
        for (var i = 0; i < 3; i++) {
          await tester.tapAt(const Offset(370, 420));
          await _settle(tester);
        }
        final view = tester.state(find.byType(PagedBookView)) as dynamic;
        final before = view.debugLayoutCount as int;
        final at = _controllerOf(tester).index;
        expect(at, greaterThan(0));

        container.read(settingsProvider.notifier).update(change);
        await _settle(tester);

        expect(
          view.debugLayoutCount as int,
          greaterThan(before),
          reason: 're-paginated',
        );
        final status = _status(tester)!;
        expect(status.startToken, isNotNull);
        expect(
          at,
          inInclusiveRange(status.startToken!, status.endToken! - 1),
          reason: 'the token read last is still on screen',
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}

class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

Future<(ProviderContainer, List<Token>)> _pumpReader(
  WidgetTester tester, {
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final tokens = _book();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
    ],
  );
  addTearDown(container.dispose);
  // A Pro reader, so a Pro font change applies.
  container.read(proStatusProvider.notifier).set(true);
  container.read(settingsProvider.notifier).update((s) {
    final base = s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.slide,
    );
    return tweak == null ? base : tweak(base);
  });
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Typography Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 40,
          importedAt: DateTime(2026),
        ),
      );
  final book = (await container.read(libraryRepositoryProvider).getBook('b1'))!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: ReaderScreen(book: book),
      ),
    ),
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return (container, tokens);
}

dynamic _controllerOf(WidgetTester tester) =>
    tester.widget<PagedBookView>(find.byType(PagedBookView)).controller;

PageStatus? _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}
