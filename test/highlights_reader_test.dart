import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/annotations/annotation_painting.dart';
import 'package:kachaow_reader/features/reader/annotations/lookup_service.dart';
import 'package:kachaow_reader/features/reader/annotations/notes_export.dart';
import 'package:kachaow_reader/features/reader/annotations/reader_selection.dart';
import 'package:kachaow_reader/features/reader/annotations/selection_menu.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

/// Three chapters of eight 40-word paragraphs — the same shape as the
/// paged reader tests. Chapter 1's heading is tokens 0–1, its first
/// paragraph tokens 2–41 ("word100" … "word1039").
List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 3; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 8; p++)
      RawBlock([for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')),
  ],
]);

class _Harness {
  _Harness(this.container, this.db, this.tokens, this.shared);
  final ProviderContainer container;
  final AppDatabase db;
  final List<Token> tokens;
  final List<String> shared;
}

Future<_Harness> _pumpReader(
  WidgetTester tester, {
  PageTurnStyle style = PageTurnStyle.slide,
  AppSettings Function(AppSettings)? tweak,
  List<HighlightsCompanion> seed = const [],
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final tokens = _tokens();
  final shared = <String>[];
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
      shareTextProvider.overrideWithValue((
        String text, {
        String? subject,
        Rect? origin,
      }) async {
        shared.add(text);
      }),
    ],
  );
  addTearDown(container.dispose);
  container.read(settingsProvider.notifier).update((s) {
    final base = s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: style,
    );
    return tweak == null ? base : tweak(base);
  });
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Paged Book',
          author: const Value('Ada Writer'),
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 27,
          importedAt: DateTime(2026),
        ),
      );
  for (final h in seed) {
    await db.into(db.highlights).insert(h);
  }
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
  return _Harness(container, db, tokens, shared);
}

dynamic _pagedState(WidgetTester tester) =>
    tester.state(find.byType(PagedBookView));

ReaderSelection _selection(WidgetTester tester) =>
    _pagedState(tester).debugSelection as ReaderSelection;

List<Rect> _rects(WidgetTester tester, int start, int end) =>
    (_pagedState(tester).debugRangeRects(start, end) as List).cast<Rect>();

Rect _word(WidgetTester tester, int token) =>
    _rects(tester, token, token + 1).single;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<AppLocalizations> _l10n() =>
    AppLocalizations.delegate.load(const Locale('en'));

/// Long-presses token [t] and lets the menu come up.
Future<void> _select(WidgetTester tester, int t) async {
  await tester.longPressAt(_word(tester, t).center);
  await tester.pump();
  await tester.pump();
}

Future<void> _tapAction(WidgetTester tester, String label) async {
  final f = find.text(label);
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

HighlightsCompanion _seed(
  int start,
  int end,
  HighlightColor color, {
  String? note,
}) => HighlightsCompanion.insert(
  bookId: 'b1',
  startToken: start,
  endToken: end,
  color: color,
  note: Value(note),
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

/// [text] inside the open sheet (the page behind may show it too).
Finder _inSheet(String text) =>
    find.descendant(of: find.byType(KaSheet), matching: find.text(text));

void main() {
  group('paged surface', () {
    testWidgets('long-press selects the word under the finger', (tester) async {
      final h = await _pumpReader(tester);
      final l10n = await _l10n();
      expect(h.tokens[5].text, 'word103');
      await _select(tester, 5);
      expect(_selection(tester).range, const TokenRange(5, 6));
      expect(_selection(tester).isEditing, isFalse);
      // The menu offers the create actions (and no Delete yet).
      expect(find.text(l10n.hlHighlight), findsOneWidget);
      expect(find.text(l10n.hlLookUp), findsOneWidget);
      // Page turns are off while selecting: a swipe doesn't turn…
      final page = (_pagedState(tester).widget as PagedBookView)
          .normalController!
          .status
          .value!
          .page;
      await tester.flingFrom(
        const Offset(340, 700),
        const Offset(-200, 0),
        1200,
      );
      await _settle(tester);
      expect(
        (_pagedState(tester).widget as PagedBookView)
            .normalController!
            .status
            .value!
            .page,
        page,
      );
      // …and a tap (even in the turn zone) just puts the selection down.
      await tester.tapAt(const Offset(375, 420));
      await _settle(tester);
      expect(_selection(tester).isActive, isFalse);
      expect(find.text(l10n.hlHighlight), findsNothing);
      expect(
        (_pagedState(tester).widget as PagedBookView)
            .normalController!
            .status
            .value!
            .page,
        page,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('hold-and-drag after the long-press extends by word', (
      tester,
    ) async {
      await _pumpReader(tester);
      final g = await tester.startGesture(_word(tester, 5).center);
      await tester.pump(const Duration(milliseconds: 400));
      expect(_selection(tester).range, const TokenRange(5, 6));
      await g.moveTo(_word(tester, 9).center);
      await tester.pump();
      expect(_selection(tester).range, const TokenRange(5, 10));
      // Backwards past the anchor flips the range around it.
      await g.moveTo(_word(tester, 3).center);
      await tester.pump();
      expect(_selection(tester).range, const TokenRange(3, 6));
      await g.up();
      await tester.pump();
    });

    testWidgets(
      'dragging the end handle extends; Highlight stores the exact tokens',
      (tester) async {
        final h = await _pumpReader(tester);
        final l10n = await _l10n();
        await _select(tester, 5);
        final first = _word(tester, 5);
        // Grab the end handle by its knob, below the line, and drag it to
        // a word on a later line.
        final target = _word(tester, 20);
        expect(target.top, greaterThan(first.bottom), reason: 'next line');
        final grab = Offset(first.right, first.bottom + 8);
        final g = await tester.startGesture(grab);
        await tester.pump();
        await g.moveBy(const Offset(0, 4));
        await g.moveTo(grab + (target.centerRight - first.centerRight));
        await tester.pump();
        await g.up();
        await tester.pump();
        expect(_selection(tester).range, const TokenRange(5, 21));

        // One tap highlights in the last-used (default yellow) ink.
        await _tapAction(tester, l10n.hlHighlight);
        final rows = await h.db.select(h.db.highlights).get();
        expect(rows, hasLength(1));
        expect((rows.single.startToken, rows.single.endToken), (5, 21));
        expect(rows.single.color, HighlightColor.yellow);
        // The menu stays on the new highlight, now in edit mode.
        expect(_selection(tester).highlightId, rows.single.id);
        expect(find.text(l10n.hlHighlight), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('dragging the start handle moves the start', (tester) async {
      await _pumpReader(tester);
      await _select(tester, 12);
      final first = _word(tester, 12);
      final target = _word(tester, 4);
      final grab = Offset(first.left, first.top - 8);
      final g = await tester.startGesture(grab);
      await tester.pump();
      await g.moveTo(grab + (target.centerLeft - first.centerLeft));
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(_selection(tester).range, const TokenRange(4, 13));
    });

    testWidgets('tapping a highlight opens the edit menu: recolour, note, '
        'delete', (tester) async {
      final h = await _pumpReader(
        tester,
        seed: [_seed(6, 10, HighlightColor.blue)],
      );
      final l10n = await _l10n();
      final semantics = tester.ensureSemantics();
      await tester.tapAt(_word(tester, 8).center);
      await tester.pump();
      await tester.pump();
      expect(_selection(tester).range, const TokenRange(6, 10));
      expect(_selection(tester).isEditing, isTrue);
      expect(find.bySemanticsLabel(l10n.hlDelete), findsOneWidget);

      // Recolour.
      await tester.tap(
        find.bySemanticsLabel(l10n.hlColorSemantics(l10n.hlColorGreen)),
      );
      await tester.pump();
      await tester.pump();
      var row = (await h.db.select(h.db.highlights).get()).single;
      expect(row.color, HighlightColor.green);
      expect(
        h.container.read(lastHighlightColorProvider),
        HighlightColor.green,
      );

      // Underline style toggles.
      await tester.tap(find.bySemanticsLabel(l10n.hlUnderline));
      await tester.pump();
      await tester.pump();
      row = (await h.db.select(h.db.highlights).get()).single;
      expect(row.underline, isTrue);

      // Note: the editor shows the quote, saves on Done.
      await _tapAction(tester, l10n.hlNote);
      await tester.pumpAndSettle();
      expect(find.text(l10n.hlAddNote), findsOneWidget);
      expect(find.text('word104 word105 word106 word107'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Remember this.');
      await tester.tap(find.text(l10n.hlDone));
      await tester.pumpAndSettle();
      row = (await h.db.select(h.db.highlights).get()).single;
      expect(row.note, 'Remember this.');

      // Delete from the edit menu, with an undo.
      await tester.tapAt(_word(tester, 7).center);
      await tester.pump();
      await tester.pump();
      expect(find.text(l10n.hlEditNote), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(l10n.hlDelete));
      await tester.pump();
      await tester.pump();
      expect(await h.db.select(h.db.highlights).get(), isEmpty);
      expect(_selection(tester).isActive, isFalse);
      expect(find.text(l10n.hlHighlightRemoved), findsOneWidget);
      // The toast's Undo (the reader's own jump pill is built but hidden).
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text(l10n.undo).last);
      await tester.pump();
      await tester.pump();
      row =(await h.db.select(h.db.highlights).get()).single;
      expect(
        (row.startToken, row.endToken, row.note),
        (6, 10, 'Remember this.'),
      );
      semantics.dispose();
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('Note from a fresh selection creates the highlight too', (
      tester,
    ) async {
      final h = await _pumpReader(tester);
      final l10n = await _l10n();
      await _select(tester, 5);
      await _tapAction(tester, l10n.hlNote);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'A first thought');
      // Closing the sheet any way saves — here, a swipe-free barrier tap.
      await tester.tapAt(const Offset(195, 40));
      await tester.pumpAndSettle();
      final row = (await h.db.select(h.db.highlights).get()).single;
      expect((row.startToken, row.endToken), (5, 6));
      expect(row.note, 'A first thought');
    });

    testWidgets('Copy, Share, Search and Bookmark act on the passage', (
      tester,
    ) async {
      final h = await _pumpReader(tester);
      final l10n = await _l10n();
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await _select(tester, 5);
      await _tapAction(tester, l10n.hlCopy);
      expect(clipboard, 'word103');
      expect(_selection(tester).isActive, isFalse);

      await _select(tester, 5);
      await _tapAction(tester, l10n.hlShare);
      expect(h.shared.single, '“word103”\n— Paged Book, Ada Writer');

      await _select(tester, 6);
      await _tapAction(tester, l10n.hlBookmark);
      final marks = await h.db.select(h.db.bookmarks).get();
      expect(marks.single.tokenIndex, 6);

      await _select(tester, 5);
      await _tapAction(tester, l10n.hlSearch);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'word103');
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('Look Up and Translate go through the lookup channel', (
      tester,
    ) async {
      await _pumpReader(tester);
      final l10n = await _l10n();
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        LookupService.channel,
        (call) async {
          calls.add(call);
          return true;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          LookupService.channel,
          null,
        ),
      );

      await _select(tester, 5);
      await _tapAction(tester, l10n.hlLookUp);
      expect(calls.single.method, 'lookUp');
      final args = calls.single.arguments as Map;
      expect(args['text'], 'word103');
      expect(args['width'], greaterThan(0), reason: 'anchored at the word');
      expect(_selection(tester).isActive, isFalse);

      await _select(tester, 5);
      await _tapAction(tester, l10n.hlTranslate);
      expect(calls.last.method, 'translate');
      expect((calls.last.arguments as Map)['text'], 'word103');
      expect((calls.last.arguments as Map)['targetLanguage'], 'en');

      // A platform that can't look up says so instead of failing silently.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        LookupService.channel,
        (call) async => false,
      );
      await _select(tester, 5);
      await _tapAction(tester, l10n.hlLookUp);
      expect(find.text(l10n.hlLookupUnavailable), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a long-press on the Line Guide band still drags the guide', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(lineGuideEnabled: true, lineGuideLines: 1),
      );
      // The band starts on the first line: the chapter heading.
      await tester.longPressAt(_word(tester, 0).center);
      await tester.pump();
      expect(_selection(tester).isActive, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('highlights follow their words across a font change', (
      tester,
    ) async {
      final h = await _pumpReader(
        tester,
        seed: [_seed(5, 8, HighlightColor.pink)],
      );
      final before = _rects(tester, 5, 8);
      expect(before, isNotEmpty);
      h.container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(bookFontSize: s.bookFontSize + 6));
      await _settle(tester);
      final after = _rects(tester, 5, 8);
      expect(after, isNotEmpty);
      expect(after.first, isNot(before.first), reason: 're-laid out');
      final row = (await h.db.select(h.db.highlights).get()).single;
      expect((row.startToken, row.endToken), (5, 8));
    });
  });

  group('notebook', () {
    testWidgets('lists highlights by chapter, filters, and jumps with undo', (
      tester,
    ) async {
      final tokens = _tokens();
      final ch2 = tokens.indexWhere((t) => t.text == 'word2010');
      final h = await _pumpReader(
        tester,
        seed: [
          _seed(5, 8, HighlightColor.yellow, note: 'Opening thought'),
          _seed(ch2, ch2 + 2, HighlightColor.green),
        ],
      );
      final l10n = await _l10n();
      await tester.tap(find.byTooltip(l10n.readerMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.readerContents));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.hlNotesTab));
      await tester.pumpAndSettle();

      expect(_inSheet('Chapter 1'), findsOneWidget);
      expect(_inSheet('Chapter 2'), findsOneWidget);
      expect(find.text('word103 word104 word105'), findsOneWidget);
      expect(find.text('Opening thought'), findsOneWidget);
      expect(find.text('word2010 word2011'), findsOneWidget);

      // Filter by ink.
      final semantics = tester.ensureSemantics();
      await tester.tap(find.bySemanticsLabel(l10n.hlColorGreen));
      await tester.pumpAndSettle();
      expect(_inSheet('Chapter 1'), findsNothing);
      expect(find.text('word2010 word2011'), findsOneWidget);
      semantics.dispose();

      await tester.tap(find.text('word2010 word2011'));
      await tester.pumpAndSettle();
      final c = (_pagedState(tester).widget as PagedBookView).controller;
      expect(c.index, ch2);
      expect(
        (_pagedState(tester).widget as PagedBookView)
            .normalController!
            .status
            .value!
            .chapterTitle,
        'Chapter 2',
      );
      expect(find.text(l10n.undo), findsOneWidget);
      expect(h.tokens[c.index].text, 'word2010');
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });

    testWidgets('swipe deletes; export shares the exact Markdown', (
      tester,
    ) async {
      final h = await _pumpReader(
        tester,
        seed: [
          _seed(5, 8, HighlightColor.yellow, note: 'Opening thought'),
          _seed(12, 14, HighlightColor.blue),
        ],
      );
      final l10n = await _l10n();
      await tester.tap(find.byTooltip(l10n.readerMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.readerContents));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.hlNotesTab));
      await tester.pumpAndSettle();

      await tester.drag(find.text('word1010 word1011'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('word1010 word1011'), findsNothing);
      final left = await h.db.select(h.db.highlights).get();
      expect(left.single.startToken, 5);

      // Exporting the notebook is Pro (sharing one passage stays free).
      h.container.read(proStatusProvider.notifier).set(true);
      await tester.pump();
      await tester.tap(find.byTooltip(l10n.hlExport));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.hlExportShare));
      await tester.pumpAndSettle();
      expect(
        h.shared.single,
        '# Paged Book\n'
        '_Ada Writer_\n'
        '\n'
        '## Chapter 1\n'
        '\n'
        '> word103 word104 word105\n'
        '\n'
        'Opening thought\n'
        '\n'
        '_Yellow_\n',
      );
      await tester.pumpAndSettle(const Duration(seconds: 6));
    });
  });

  test('Markdown export: chapters, multi-paragraph quotes, notes, ink', () {
    final tokens = Tokenizer(FrequencySet(const [])).tokenize([
      RawBlock('Opening', kind: BlockKind.heading),
      RawBlock('First words here.'),
      RawBlock('Second para now.'),
      RawBlock('Later', kind: BlockKind.heading),
      RawBlock('Last bit.'),
    ]);
    final paragraphs = ReaderContext.paragraphs(tokens);
    final chapters = buildChapters(paragraphs);
    Highlight h(
      int id,
      int s,
      int e,
      HighlightColor c, {
      String? note,
      bool u = false,
    }) => Highlight(
      id: id,
      bookId: 'b',
      startToken: s,
      endToken: e,
      color: c,
      underline: u,
      note: note,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final later = tokens.indexWhere((t) => t.text == 'Last');
    final md = buildNotesMarkdown(
      title: 'A Book',
      author: '',
      tokens: tokens,
      chapters: chapters,
      // Out of order on purpose: export sorts by position.
      highlights: [
        h(2, later, later + 2, HighlightColor.purple, u: true),
        h(1, 2, 7, HighlightColor.pink, note: 'Line one\nLine two'),
      ],
      labels: NotesExportLabels(
        colorName: (c) => c.name,
        underline: 'Underline',
        untitledChapter: 'Beginning',
      ),
    );
    expect(
      md,
      '# A Book\n'
      '\n'
      '## Opening\n'
      '\n'
      '> words here.\n'
      '>\n'
      '> Second para now.\n'
      '\n'
      'Line one\nLine two\n'
      '\n'
      '_pink_\n'
      '\n'
      '## Later\n'
      '\n'
      '> Last bit.\n'
      '\n'
      '_purple · Underline_\n',
    );
    expect(shareText(quote: 'q', title: 'T', author: ' '), '“q”\n— T');
  });

  test('selection menu placement stays on screen', () {
    const screen = Size(390, 844);
    const pad = EdgeInsets.only(top: 47, bottom: 34);
    const menu = Size(366, 100);
    Offset place(Rect anchor) => SelectionMenuLayout(
      anchor: anchor,
      padding: pad,
    ).getPositionForChild(screen, menu);
    // Room above: sits above, centred, clamped to the margin.
    final above = place(const Rect.fromLTWH(20, 400, 40, 20));
    expect(above.dy, 400 - SelectionMenuLayout.gapAbove - 100);
    expect(above.dx, SelectionMenuLayout.margin);
    // Near the top: drops below, clear of the end handle.
    final below = place(const Rect.fromLTWH(300, 60, 60, 20));
    expect(below.dy, 80 + SelectionMenuLayout.gapBelow);
    expect(below.dx + menu.width, lessThanOrEqualTo(390 - 12));
    // A selection filling the page: pinned inside the safe area.
    final pinned = place(const Rect.fromLTWH(20, 50, 350, 780));
    expect(pinned.dy, 47 + SelectionMenuLayout.margin);
  });

  test('handle drag and long-press ranges never go below one word', () {
    const r = TokenRange(10, 15);
    expect(dragHandle(r, start: false, token: 3), const TokenRange(10, 11));
    expect(dragHandle(r, start: true, token: 40), const TokenRange(14, 15));
    expect(dragHandle(r, start: true, token: 7), const TokenRange(7, 15));
    expect(rangeBetween(10, 10), const TokenRange(10, 11));
    expect(rangeBetween(10, 4), const TokenRange(4, 11));
  });

  group('scroll surface', () {
    testWidgets('long-press selects, Highlight stores it, tap edits', (
      tester,
    ) async {
      final h = await _pumpReader(tester, style: PageTurnStyle.scroll);
      final l10n = await _l10n();
      expect(find.byType(NormalBookView), findsOneWidget);
      final state = tester.state(find.byType(NormalBookView)) as dynamic;
      Rect word(int t) {
        final r = (state.debugRangeRects(t, t + 1) as List).cast<Rect>().single;
        return r.shift(tester.getTopLeft(find.byType(NormalBookView)));
      }

      await tester.longPressAt(word(5).center);
      await tester.pump();
      await tester.pump();
      final sel = state.debugSelection as ReaderSelection;
      expect(sel.range, const TokenRange(5, 6));

      // Drag the end handle a few words on.
      final first = word(5);
      final target = word(9);
      final grab = Offset(first.right, first.bottom + 8);
      final g = await tester.startGesture(grab);
      await tester.pump();
      await g.moveTo(grab + (target.centerRight - first.centerRight));
      await tester.pump();
      await g.up();
      await tester.pump();
      expect(sel.range, const TokenRange(5, 10));

      await _tapAction(tester, l10n.hlHighlight);
      final row = (await h.db.select(h.db.highlights).get()).single;
      expect((row.startToken, row.endToken), (5, 10));

      // Tap off the selection to put it down, then on the highlight.
      await tester.tapAt(word(30).center);
      await tester.pump();
      expect(sel.isActive, isFalse);
      await tester.tapAt(word(7).center);
      await tester.pump();
      await tester.pump();
      expect(sel.highlightId, row.id);
      expect(find.text(l10n.hlNote), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
