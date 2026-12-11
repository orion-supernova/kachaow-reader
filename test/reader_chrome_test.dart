import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/reader_gesture_layer.dart';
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

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 3; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 8; p++)
      RawBlock([for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')),
  ],
]);

/// Pumps the reader on a phone-sized surface with [tweak] applied.
Future<ProviderContainer> _pumpReader(
  WidgetTester tester,
  AppSettings Function(AppSettings) tweak,
) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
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
      tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
    ],
  );
  addTearDown(container.dispose);
  container.read(settingsProvider.notifier).update(tweak);
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Chrome Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 27,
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
  return container;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// The top chrome's (the title line's) fade, the same probe the
/// integration test uses.
double _topBarOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byType(ReaderTitleLine),
        matching: find.byType(AnimatedOpacity),
      ),
    )
    .opacity;

/// Whether the one-time hint is up (1) or gone (0): it leaves the
/// floating-actions column once it has faded out.
double _hintOpacity(WidgetTester tester, String message) =>
    find.text(message).evaluate().isEmpty ? 0 : 1;

/// The toolbar's full-screen button (by its current tooltip).
KaIconButton _fsButton(WidgetTester tester, String tooltip) =>
    tester.widget<KaIconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(KaIconButton),
      ),
    );

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('Pages / Scroll', () {
    testWidgets('the bar toggle scrolls in place and pages come back with '
        'the last turn style', (tester) async {
      final c = await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.slide,
        ),
      );
      expect(find.byType(PagedBookView), findsOneWidget);
      // The switch is right there in the bottom bar, not buried in a sheet.
      expect(find.text(l10n.rc2LayoutPages), findsOneWidget);
      expect(find.text(l10n.rc2LayoutScroll), findsOneWidget);

      // Read on a couple of pages, then bring the chrome back.
      final RsvpController controller = tester
          .widget<PagedBookView>(find.byType(PagedBookView))
          .controller;
      await tester.tapAt(const Offset(370, 420));
      await _settle(tester);
      await tester.tapAt(const Offset(370, 420));
      await _settle(tester);
      final at = controller.index;
      expect(at, greaterThan(0));
      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);
      expect(_topBarOpacity(tester), 1.0);

      await tester.tap(find.text(l10n.rc2LayoutScroll));
      await _settle(tester);
      expect(find.byType(NormalBookView), findsOneWidget);
      expect(find.byType(PagedBookView), findsNothing);
      var s = c.read(settingsProvider);
      expect(s.pageTurnStyle, PageTurnStyle.scroll);
      expect(s.lastPagedTurnStyle, PageTurnStyle.slide);
      expect(controller.index, at, reason: 'scrolling opens on the same spot');
      // A toast names the new layout.
      expect(find.text(l10n.rc2LayoutNowScroll), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester);
      expect(controller.index, at, reason: 'settling keeps the spot');

      await tester.tap(find.text(l10n.rc2LayoutPages));
      await _settle(tester);
      expect(find.byType(PagedBookView), findsOneWidget);
      s = c.read(settingsProvider);
      expect(s.pageTurnStyle, PageTurnStyle.slide, reason: 'not a default');
      expect(controller.index, at);
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a turn picked elsewhere is the one Pages restores', (
      tester,
    ) async {
      final c = await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.fade,
        ),
      );
      await _settle(tester);
      // Opening on fade records it as the paged turn to come back to.
      expect(c.read(settingsProvider).lastPagedTurnStyle, PageTurnStyle.fade);
      // A settings sheet flips straight to scroll…
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
      await _settle(tester);
      expect(find.byType(NormalBookView), findsOneWidget);
      // …and the bar's Pages still brings fade back.
      await tester.tap(find.text(l10n.rc2LayoutPages));
      await _settle(tester);
      expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.fade);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('full screen', () {
    testWidgets('hides the chrome and system bars, hints once, and the '
        'chrome comes back offering the way out', (tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final c = await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.slide,
        ),
      );
      expect(_topBarOpacity(tester), 1.0);
      expect(c.read(settingsProvider).fullscreenHintSeen, isFalse);

      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(_topBarOpacity(tester), 0.0, reason: 'chrome away');
      expect(
        calls.where((m) => m.method == 'SystemChrome.setEnabledSystemUIMode'),
        isNotEmpty,
        reason: 'system bars away',
      );
      expect(_hintOpacity(tester, l10n.rc2FullscreenHintPage), 1.0);
      expect(c.read(settingsProvider).fullscreenHintSeen, isTrue);

      // The hint leaves on its own.
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(_hintOpacity(tester, l10n.rc2FullscreenHintPage), 0.0);

      // The old tap-the-middle toggle still brings the chrome back, and now
      // the button offers to leave full screen.
      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);
      expect(_topBarOpacity(tester), 1.0);
      expect(find.byTooltip(l10n.rc2ExitFullscreen), findsOneWidget);
      await tester.tap(find.byTooltip(l10n.rc2ExitFullscreen));
      await _settle(tester);
      expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
      expect(_topBarOpacity(tester), 1.0);

      // Second time: no hint.
      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(_topBarOpacity(tester), 0.0);
      expect(_hintOpacity(tester, l10n.rc2FullscreenHintPage), 0.0);

      // Esc leaves full screen before it would leave the book.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _settle(tester);
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(_topBarOpacity(tester), 1.0);
      expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one state: enter, peek with a tap, leave — the button '
        'always says what it will do and is never lit; reopening starts '
        'windowed', (tester) async {
      final modes = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
            modes.add(call.arguments);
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
      final c = await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.slide,
          fullscreenHintSeen: true,
        ),
      );
      expect(_fsButton(tester, l10n.rc2EnterFullscreen).selected, isFalse);

      // Enter: chrome and system bars away.
      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(_topBarOpacity(tester), 0.0);
      expect(modes.last, 'SystemUiMode.immersiveSticky');

      // Tap the middle: a peek. Still full screen (system bars stay
      // hidden), and the button offers the way out, not a lit state.
      final before = modes.length;
      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);
      expect(_topBarOpacity(tester), 1.0);
      expect(modes.length, before, reason: 'the system bars stay away');
      expect(find.byTooltip(l10n.rc2EnterFullscreen), findsNothing);
      final peek = _fsButton(tester, l10n.rc2ExitFullscreen);
      expect(peek.selected, isFalse, reason: 'never shown as active');
      expect(peek.filled, isFalse);

      // The menu's row reads the same state.
      await tester.tap(find.byTooltip(l10n.readerMenu));
      await tester.pumpAndSettle();
      expect(find.text(l10n.rc2ExitFullscreen), findsOneWidget);
      expect(find.text(l10n.rc2EnterFullscreen), findsNothing);
      await tester.tapAt(const Offset(195, 80));
      await tester.pumpAndSettle();

      // Tap the middle again: the peek ends, full screen goes on.
      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);
      expect(_topBarOpacity(tester), 0.0);
      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);

      // Leave from the button: bars back, button back to "Full screen".
      await tester.tap(find.byTooltip(l10n.rc2ExitFullscreen));
      await _settle(tester);
      expect(modes.last, 'SystemUiMode.edgeToEdge');
      expect(_topBarOpacity(tester), 1.0);
      expect(_fsButton(tester, l10n.rc2EnterFullscreen).selected, isFalse);

      // Full screen isn't persisted: closing the book while in it gives the
      // bars back, and the book reopens windowed.
      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(modes.last, 'SystemUiMode.immersiveSticky');
      await tester.pumpWidget(const SizedBox());
      expect(modes.last, 'SystemUiMode.edgeToEdge');
      final book = (await c.read(libraryRepositoryProvider).getBook('b1'))!;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.obsidian),
            home: ReaderScreen(book: book),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);
      expect(_topBarOpacity(tester), 1.0);
      expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
      expect(find.byTooltip(l10n.rc2ExitFullscreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on Ka-Chaow the first tap brings the controls back without '
        'starting playback', (tester) async {
      await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.word,
          fullscreenHintSeen: true,
        ),
      );
      final controller = tester
          .widget<ReaderGestureLayer>(find.byType(ReaderGestureLayer))
          .controller;
      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(_topBarOpacity(tester), 0.0);

      await tester.tapAt(const Offset(195, 420));
      await _settle(tester);
      expect(_topBarOpacity(tester), 1.0);
      expect(controller.isPlaying, isFalse);
      expect(find.byTooltip(l10n.rc2ExitFullscreen), findsOneWidget);

      // ⌃⌘F toggles it on desktop keyboards.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
      expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the mode picker moves between all four surfaces', (
    tester,
  ) async {
    final c = await _pumpReader(
      tester,
      (s) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: PageTurnStyle.slide,
      ),
    );
    // Each pick goes through the mode button's picker, which closes on a
    // choice.
    Future<void> pick(String label) async {
      await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
      await _settle(tester);
      expect(find.byType(ReaderModePicker), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(ReaderModePicker),
          matching: find.text(label),
        ),
      );
      await _settle(tester);
      expect(find.byType(ReaderModePicker), findsNothing);
    }

    await pick(l10n.readingModeKaChaow);
    expect(c.read(settingsProvider).readingMode, ReaderMode.kaChaow);
    expect(c.read(settingsProvider).kaChaowStyle, KaChaowStyle.word);

    // Ka-Chaow's own choice sits in its picker.
    await pick(l10n.readingModeSentence);
    expect(c.read(settingsProvider).kaChaowStyle, KaChaowStyle.sentence);

    await pick(l10n.readingModeBook);
    expect(c.read(settingsProvider).isGuidedBook, isTrue);

    // Back to Ka-Chaow remembers the sentence style.
    await pick(l10n.readingModeKaChaow);
    expect(c.read(settingsProvider).kaChaowStyle, KaChaowStyle.sentence);

    await pick(l10n.readingModeAudio);
    expect(c.read(settingsProvider).readingMode, ReaderMode.audio);

    await pick(l10n.readingModeNormal);
    expect(c.read(settingsProvider).readingMode, ReaderMode.normal);

    // The keyboard: M opens the picker, a digit picks.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await _settle(tester);
    expect(find.byType(ReaderModePicker), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await _settle(tester);
    expect(find.byType(ReaderModePicker), findsNothing);
    expect(c.read(settingsProvider).isGuidedBook, isTrue);
    expect(tester.takeException(), isNull);
  });

  group('Listen', () {
    testWidgets('the voice button is one tap away and the speed shown is '
        'the listening speed, never the reading WPM', (tester) async {
      await _pumpReader(
        tester,
        (s) => s.copyWith(readingMode: ReaderMode.audio, targetWpm: 450),
      );
      await _settle(tester);
      final button = find.byKey(const ValueKey('listen-voice-button'));
      expect(button, findsOneWidget);
      expect(find.text(l10n.listenVoiceButton), findsOneWidget);
      // Speed-read at 450 WPM, then Listen: the narrator is at 1.0×.
      expect(find.text('450'), findsNothing);
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.text(l10n.listenSpeedSuggested), findsOneWidget);

      await tester.tap(button);
      await _settle(tester);
      expect(find.text(l10n.listenVoiceSheetTitle), findsWidgets);
      expect(find.text(l10n.listenVoiceSwitch.toUpperCase()), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('other modes have no voice button', (tester) async {
      await _pumpReader(
        tester,
        (s) => s.copyWith(readingMode: ReaderMode.kaChaow),
      );
      expect(find.byKey(const ValueKey('listen-voice-button')), findsNothing);
    });
  });
}
