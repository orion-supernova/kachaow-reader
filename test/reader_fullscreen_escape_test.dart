// The ways out of full screen, on every surface and under every overlay:
// a tap always brings the controls back (which offer "Exit full screen"),
// and the system back steps out of full screen before it leaves the book.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/features/reader/line_guide.dart';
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
      RawBlock('${[for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')}.'),
  ],
]);

const _phone = Size(390, 844);

/// Pushes the reader over a library stand-in (so a system back has
/// somewhere to go) on a phone-sized window, with [tweak] applied.
Future<ProviderContainer> _pumpReader(
  WidgetTester tester,
  AppSettings Function(AppSettings) tweak, {
  Size size = _phone,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );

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
  container
      .read(settingsProvider.notifier)
      .update((s) => tweak(s.copyWith(fullscreenHintSeen: true)));
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Escape Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 24,
          paragraphCount: 27,
          importedAt: DateTime(2026),
        ),
      );
  final book = (await container.read(libraryRepositoryProvider).getBook('b1'))!;
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: nav,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: const Scaffold(body: Text('Library')),
      ),
    ),
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  nav.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await _settle(tester);
  return container;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

double _topBarOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byType(ReaderTitleLine),
        matching: find.byType(AnimatedOpacity),
      ),
    )
    .opacity;

/// The middle of the Line Guide's band, in global coordinates.
Offset _bandCentre(WidgetTester tester) {
  final veil = find.byType(LineGuideVeil);
  expect(veil, findsOneWidget, reason: 'the guide is on screen');
  final w = tester.widget<LineGuideVeil>(veil);
  final origin = tester.getTopLeft(veil);
  final width = tester.getSize(veil).width;
  return origin + Offset(width / 2, w.bandTop + w.bandHeight / 2);
}

bool _guidePlaying(WidgetTester tester) =>
    tester.widget<LineGuideVeil>(find.byType(LineGuideVeil)).playing;

/// Simulates the system back (Android's back button / gesture).
Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  Future<void> enterFullscreen(WidgetTester tester) async {
    await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
    await _settle(tester);
    expect(_topBarOpacity(tester), 0.0, reason: 'full screen hides chrome');
  }

  /// From hidden chrome in full screen: leaves by the toolbar's button and
  /// checks the reader is still open, windowed, with its chrome.
  Future<void> exitByButton(WidgetTester tester) async {
    expect(_topBarOpacity(tester), 1.0, reason: 'the controls came back');
    await tester.tap(find.byTooltip(l10n.rc2ExitFullscreen));
    await _settle(tester);
    expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
    expect(_topBarOpacity(tester), 1.0);
  }

  group('Read mode with the Line Guide (the reported trap)', () {
    for (final paged in [true, false]) {
      final layout = paged ? 'pages' : 'scroll';
      AppSettings guide(AppSettings s, {bool autoPace = true}) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: paged ? PageTurnStyle.slide : PageTurnStyle.scroll,
        lineGuideEnabled: true,
        lineGuideTapToMove: true,
        lineGuideAutoPace: autoPace,
      );

      testWidgets('$layout, auto-pace: a tap on the band brings the '
          'controls back in full screen', (tester) async {
        await _pumpReader(tester, guide);
        await enterFullscreen(tester);
        expect(_guidePlaying(tester), isFalse);

        // Above / below the band still step the guide, as before.
        final band = _bandCentre(tester);
        await tester.tapAt(band);
        await _settle(tester);
        expect(_guidePlaying(tester), isFalse, reason: 'no hidden start');
        await exitByButton(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$layout, auto-pace: playing hides the controls, the '
          'band tap pauses and brings them back', (tester) async {
        await _pumpReader(tester, guide);
        await enterFullscreen(tester);
        // Reveal, then start from the band with the controls up.
        await tester.tapAt(_bandCentre(tester));
        await _settle(tester);
        expect(_topBarOpacity(tester), 1.0);
        await tester.tapAt(_bandCentre(tester));
        await _settle(tester);
        expect(_guidePlaying(tester), isTrue);
        expect(_topBarOpacity(tester), 0.0, reason: 'reading again');

        await tester.tapAt(_bandCentre(tester));
        await _settle(tester);
        expect(_guidePlaying(tester), isFalse);
        await exitByButton(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$layout, guide without auto-pace: the band toggles the '
          'controls', (tester) async {
        await _pumpReader(tester, (s) => guide(s, autoPace: false));
        await enterFullscreen(tester);
        await tester.tapAt(_bandCentre(tester));
        await _settle(tester);
        await exitByButton(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$layout: the system back leaves full screen first, '
          'then the book', (tester) async {
        await _pumpReader(tester, guide);
        await enterFullscreen(tester);
        await _systemBack(tester);
        expect(find.byType(ReaderScreen), findsOneWidget);
        expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
        expect(_topBarOpacity(tester), 1.0);
        await _systemBack(tester);
        await tester.pumpAndSettle();
        expect(find.byType(ReaderScreen), findsNothing);
        expect(find.text('Library'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the full-screen hint names the band, once', (tester) async {
      final c = await _pumpReader(
        tester,
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.scroll,
          lineGuideEnabled: true,
          lineGuideAutoPace: true,
        ),
      );
      await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
      await _settle(tester);
      expect(find.text(l10n.rc2FullscreenHintGuide), findsOneWidget);
      expect(c.read(settingsProvider).fullscreenGuideHintSeen, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('Read mode without the guide', () {
    for (final paged in [true, false]) {
      testWidgets('${paged ? 'pages' : 'scroll'}: the middle tap and the '
          'system back both get out', (tester) async {
        await _pumpReader(
          tester,
          (s) => s.copyWith(
            readingMode: ReaderMode.normal,
            pageTurnStyle: paged ? PageTurnStyle.slide : PageTurnStyle.scroll,
          ),
        );
        await enterFullscreen(tester);
        await tester.tapAt(const Offset(195, 420));
        await _settle(tester);
        await exitByButton(tester);
        await enterFullscreen(tester);
        await _systemBack(tester);
        expect(find.byType(ReaderScreen), findsOneWidget);
        expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('pacing surfaces', () {
    final surfaces = <String, AppSettings Function(AppSettings)>{
      'Guided': (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
      ),
      'Ka-Chaow word': (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.word,
      ),
      'Ka-Chaow sentence': (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.sentence,
      ),
      'Listen': (s) => s.copyWith(readingMode: ReaderMode.audio),
    };

    for (final MapEntry(key: name, value: tweak) in surfaces.entries) {
      for (final focus in [true, false]) {
        testWidgets('$name (focus mode ${focus ? 'on' : 'off'}): a tap '
            'brings the controls back, and the button and the system back '
            'leave full screen', (tester) async {
          await _pumpReader(
            tester,
            (s) => tweak(s).copyWith(focusModeOnPlay: focus),
          );
          await enterFullscreen(tester);
          await tester.tapAt(const Offset(195, 420));
          await _settle(tester);
          await exitByButton(tester);

          await enterFullscreen(tester);
          await _systemBack(tester);
          expect(find.byType(ReaderScreen), findsOneWidget);
          expect(find.byTooltip(l10n.rc2EnterFullscreen), findsOneWidget);
          expect(_topBarOpacity(tester), 1.0);
          expect(tester.takeException(), isNull);
        });
      }
    }

    RsvpController controllerOf(WidgetTester tester) {
      final layer = find.byType(ReaderGestureLayer);
      if (layer.evaluate().isNotEmpty) {
        return tester.widget<ReaderGestureLayer>(layer).controller;
      }
      return tester
          .widget<GuidedBookView>(find.byType(GuidedBookView))
          .controller;
    }

    for (final name in ['Guided', 'Ka-Chaow word', 'Ka-Chaow sentence']) {
      testWidgets('$name playing in full screen (auto-hide): a tap pauses '
          'and brings the controls back, even under the scrub lock', (
        tester,
      ) async {
        await _pumpReader(tester, surfaces[name]!);
        await enterFullscreen(tester);
        await tester.tapAt(const Offset(195, 420));
        await _settle(tester);
        // Lock the position, then play from the transport.
        await tester.tap(find.byTooltip(l10n.tooltipLockScrub));
        await _settle(tester);
        final controller = controllerOf(tester);
        controller.play();
        await _settle(tester);
        expect(_topBarOpacity(tester), 0.0, reason: 'auto-hide while playing');

        await tester.tapAt(const Offset(195, 420));
        await _settle(tester);
        expect(controller.isPlaying, isFalse);
        await exitByButton(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
