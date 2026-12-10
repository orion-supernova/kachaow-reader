import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart'
    show ReaderSurface;
import 'package:kachaow_reader/features/settings/previews/mode_previews.dart';
import 'package:kachaow_reader/features/settings/previews/pacing_previews.dart';
import 'package:kachaow_reader/features/settings/previews/page_turn_previews.dart';
import 'package:kachaow_reader/features/settings/previews/preview_clock.dart';
import 'package:kachaow_reader/features/settings/previews/wellbeing_previews.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/settings/settings_search.dart';
import 'package:kachaow_reader/features/settings/settings_widgets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/l10n/app_localizations_en.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child, {bool reduce = false, KaTheme ka = KaTheme.atelier}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildThemeData(ka),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: Scaffold(body: child),
        ),
      ),
    );

/// Every preview in the library, at tile size.
List<Widget> _allPreviews(AppSettings s) => [
  for (final t in PageTurnStyle.values) PageTurnPreview(style: t, settings: s),
  for (final m in ReaderSurface.values) ModePreview(surface: m, settings: s),
  SentenceFlashPreview(settings: s),
  RsvpPreview(settings: s, showSpeed: true),
  PacingTapePreview(settings: s),
  FocusPointPreview(settings: s),
  BionicPreview(settings: s),
  const DailyGoalPreview(minutes: 20),
  const RestReminderPreview(),
  const PomodoroPreview(workMinutes: 25, breakMinutes: 5),
];

Future<WidgetRef> _pumpCategory(
  WidgetTester tester,
  SettingsCategory c, {
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  late WidgetRef captured;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: Consumer(
        builder: (context, ref, _) {
          captured = ref;
          return _app(SettingsCategoryScreen(category: c));
        },
      ),
    ),
  );
  if (tweak != null) {
    captured.read(settingsProvider.notifier).update(tweak);
  }
  await tester.pumpAndSettle();
  return captured;
}

Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 7));
  await tester.pumpAndSettle();
}

void main() {
  const s = AppSettings();

  testWidgets('every preview builds, animates and settles, light and dark', (
    tester,
  ) async {
    for (final ka in [KaTheme.atelier, KaTheme.obsidian]) {
      await tester.pumpWidget(
        _app(
          ka: ka,
          SingleChildScrollView(
            child: Column(
              children: [
                for (final p in _allPreviews(s))
                  SizedBox(width: 300, height: 120, child: p),
              ],
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      // The shared clock breathes between cycles, so it goes idle.
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the loop moves with motion on and holds still with it off', (
    tester,
  ) async {
    PreviewTime? time;
    Widget loop() => PreviewLoop(
      stillAt: 1.5,
      builder: (context, t) {
        time = t;
        return const SizedBox(width: 50, height: 50);
      },
    );

    await tester.pumpWidget(_app(loop()));
    await tester.pump(const Duration(milliseconds: 100));
    final first = time!.playhead;
    await tester.pump(const Duration(milliseconds: 400));
    expect(time!.playhead, greaterThan(first));
    expect(time!.still, isFalse);

    await tester.pumpWidget(_app(loop(), reduce: true));
    await tester.pump();
    expect(time!.still, isTrue);
    expect(time!.t, 1.5);
    await tester.pump(const Duration(seconds: 1));
    expect(time!.t, 1.5);
    // No clock running: nothing left to draw.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a preview scrolled off screen stops following the clock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    PreviewTime? time;
    final controller = ScrollController();
    await tester.pumpWidget(
      _app(
        ListView(
          controller: controller,
          cacheExtent: 5000,
          children: [
            PreviewLoop(
              builder: (context, t) {
                time = t;
                return const SizedBox(height: 100);
              },
            ),
            const SizedBox(height: 3000),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    controller.jumpTo(1500);
    await tester.pump(const Duration(milliseconds: 50));
    final parked = time!.playhead;
    await tester.pump(const Duration(milliseconds: 800));
    expect(time!.playhead, parked);
    controller.jumpTo(0);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
    expect(time!.playhead, greaterThan(parked));
  });

  test('the stream schedule follows the engine pacing', () {
    final tokens = [
      const Token(text: 'calm', flags: 0, orpIndex: 1, bionicBoldEnd: 2),
      const Token(
        text: 'sea.',
        flags: TokenFlags.sentenceEnd,
        orpIndex: 1,
        bionicBoldEnd: 2,
      ),
    ];
    final sched = StreamSchedule(tokens, settings: s, wpm: 600, gapMs: 0);
    // 100 ms a word at 600 wpm, the sentence end held punctEndMul times.
    expect(sched.starts[1], closeTo(100, 1e-6));
    expect(sched.starts[2] - sched.starts[1], closeTo(100 * s.punctEndMul, 1e-6));
    expect(sched.indexAt(0.05), 0);
    expect(sched.indexAt(0.15), 1);
    final faster = StreamSchedule(tokens, settings: s, wpm: 1200, gapMs: 0);
    expect(faster.total, lessThan(sched.total));
  });

  testWidgets('reading mode tiles pick the mode', (tester) async {
    final ref = await _pumpCategory(tester, SettingsCategory.reading);
    await tester.tap(find.text('Listen'));
    await tester.pump();
    expect(ref.read(settingsProvider).readingMode, ReaderMode.audio);
    await tester.tap(find.text('Guided'));
    await tester.pump();
    expect(ref.read(settingsProvider).readingMode, ReaderMode.kaChaow);
    expect(ref.read(settingsProvider).kaChaowStyle, KaChaowStyle.book);
    await tester.tap(find.text('Ka-Chaow'));
    await tester.pump();
    expect(ref.read(settingsProvider).kaChaowStyle, KaChaowStyle.word);
    await tester.tap(find.text('Read'));
    await tester.pump();
    expect(ref.read(settingsProvider).readingMode, ReaderMode.normal);
    await _drain(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reading stays calm: one preview moves at a time', (
    tester,
  ) async {
    final ref = await _pumpCategory(
      tester,
      SettingsCategory.reading,
      tweak: (x) => x.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.word,
      ),
    );
    bool modePlaying(ReaderSurface m) => tester
        .widget<ModePreview>(
          find.byWidgetPredicate((w) => w is ModePreview && w.surface == m),
        )
        .playing;
    final speed = find.byWidgetPredicate(
      (w) => w is RsvpPreview && w.showSpeed,
    );
    bool speedPlaying() => tester.widget<RsvpPreview>(speed).playing;
    // Word-flashing previews that are playing right now.
    int flashersPlaying() => [
      ...tester.widgetList<RsvpPreview>(find.byType(RsvpPreview)),
    ].where((w) => w.playing).length +
        [
          ...tester.widgetList<FocusPointPreview>(
            find.byType(FocusPointPreview),
          ),
        ].where((w) => w.playing).length;

    // Only the chosen mode moves; the speed and focus previews rest.
    expect(modePlaying(ReaderSurface.kaChaow), isTrue);
    for (final m in [
      ReaderSurface.read,
      ReaderSurface.listen,
      ReaderSurface.guided,
    ]) {
      expect(modePlaying(m), isFalse, reason: '$m holds a still frame');
    }
    expect(speedPlaying(), isFalse);
    expect(flashersPlaying(), 1);

    // Tuning the speed brings its preview to life — and the mode tile
    // rests meanwhile, so two words never flash at once.
    ref
        .read(settingsProvider.notifier)
        .update((x) => x.copyWith(targetWpm: x.targetWpm + 50));
    await tester.pump();
    await tester.pump();
    expect(speedPlaying(), isTrue);
    expect(modePlaying(ReaderSurface.kaChaow), isFalse);
    expect(flashersPlaying(), 1);

    // A few seconds after the last change it rests on a word again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(speedPlaying(), isFalse);
    expect(modePlaying(ReaderSurface.kaChaow), isTrue);
    expect(flashersPlaying(), 1);

    // Picking another mode moves the motion with it.
    await tester.tap(find.text('Guided'));
    await tester.pump();
    expect(modePlaying(ReaderSurface.guided), isTrue);
    expect(modePlaying(ReaderSurface.kaChaow), isFalse);
    await _drain(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a resting preview holds its still frame', (tester) async {
    PreviewTime? time;
    var playing = false;
    late StateSetter set;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return PreviewLoop(
              stillAt: 1.5,
              playing: playing,
              builder: (context, t) {
                time = t;
                return const SizedBox(width: 10, height: 10);
              },
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(time!.still, isTrue);
    expect(time!.t, 1.5);
    set(() => playing = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(time!.still, isFalse);
    set(() => playing = false);
    await tester.pump();
    expect(time!.still, isTrue);
    expect(time!.t, 1.5);
    await tester.pumpAndSettle();
  });

  testWidgets('Pages animates only the chosen turn', (tester) async {
    await _pumpCategory(
      tester,
      SettingsCategory.pages,
      tweak: (x) => x.copyWith(pageTurnStyle: PageTurnStyle.slide),
    );
    final previews = tester.widgetList<PageTurnPreview>(
      find.byType(PageTurnPreview),
    );
    expect(
      [for (final p in previews) if (p.playing) p.style],
      [PageTurnStyle.slide],
    );
    await _drain(tester);
  });

  testWidgets('page turn tiles pick the style and remember the paged one', (
    tester,
  ) async {
    final ref = await _pumpCategory(tester, SettingsCategory.pages);
    await tester.tap(find.text('Fade'));
    await tester.pump();
    expect(ref.read(settingsProvider).pageTurnStyle, PageTurnStyle.fade);
    await tester.tap(find.text('Scroll'));
    await tester.pump();
    expect(ref.read(settingsProvider).pageTurnStyle, PageTurnStyle.scroll);
    expect(ref.read(settingsProvider).lastPagedTurnStyle, PageTurnStyle.fade);
    await _drain(tester);
  });

  testWidgets('the page-turn demo opens, swipes and applies a style', (
    tester,
  ) async {
    final ref = await _pumpCategory(tester, SettingsCategory.pages);
    await tester.tap(find.text('Try it').first);
    await tester.pumpAndSettle();
    expect(find.text('Turn a page'), findsOneWidget);
    // Swipe the page over.
    final stage = find.byKey(const ValueKey('pv3-turn-stage'));
    await tester.drag(stage, const Offset(-260, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Slide').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use Slide'));
    await tester.pumpAndSettle();
    expect(find.text('Turn a page'), findsNothing);
    expect(ref.read(settingsProvider).pageTurnStyle, PageTurnStyle.slide);
    await _drain(tester);
  });

  testWidgets('the speed, focus and mode demos open from Reading', (
    tester,
  ) async {
    final ref = await _pumpCategory(
      tester,
      SettingsCategory.reading,
      tweak: (x) => x.copyWith(readingMode: ReaderMode.kaChaow),
    );
    // Mode demo (the caption bar's Try it is first).
    await tester.tap(find.text('Try it').first);
    await tester.pumpAndSettle();
    expect(find.text('Read this way'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    // Speed demo: play, change the speed, keep it.
    await tester.tap(find.text('Try it').at(1));
    await tester.pumpAndSettle();
    expect(find.text('Find your speed'), findsOneWidget);
    await tester.tap(find.text('Use 250 wpm'));
    await tester.pumpAndSettle();
    expect(find.text('Find your speed'), findsNothing);

    // Focus demo: dragging moves the focus letter.
    final tries = find.text('Try it');
    await tester.ensureVisible(tries.at(2));
    await tester.pumpAndSettle();
    await tester.tap(tries.at(2));
    await tester.pumpAndSettle();
    expect(find.text('Move the focus point'), findsOneWidget);
    final before = ref.read(settingsProvider).orpOffsetPct;
    await tester.timedDrag(
      find.textContaining('in ·'),
      const Offset(200, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(ref.read(settingsProvider).orpOffsetPct, greaterThan(before));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await _drain(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pacing tape follows the last knob and its demo opens', (
    tester,
  ) async {
    await _pumpCategory(tester, SettingsCategory.pacing);
    PacingTapePreview tape() =>
        tester.widget<PacingTapePreview>(find.byType(PacingTapePreview).first);
    expect(tape().focus, PacingFocus.all);
    final slider = find.descendant(
      of: find.ancestor(
        of: find.text('Long words'),
        matching: find.byType(SettingSlider),
      ),
      matching: find.byType(KaSlider),
    );
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(40, 0));
    await tester.pump();
    expect(tape().focus, PacingFocus.tricky);
    await tester.scrollUntilVisible(
      find.text('Try it'),
      -300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try it'));
    await tester.pumpAndSettle();
    expect(find.text('With pauses'), findsOneWidget);
    await tester.tap(find.text('Even beat'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await _drain(tester);
  });

  test('settings search finds rows by name or description, in Turkish too', () {
    final l10n = AppLocalizationsEn();
    final index = settingsSearchIndex(l10n);
    String cat(SettingsCategory c) => c.name;
    final warm = searchSettings(index, 'warm', cat);
    expect(warm.first.label, l10n.rdWarmLight);
    final ramp = searchSettings(index, 'resume', cat);
    expect(ramp.any((e) => e.advanced), isTrue);
    expect(searchSettings(index, 'zzzz', cat), isEmpty);
    expect(normalizeForSearch('İsimler ŞEKİL'), 'isimler sekil');
  });

  testWidgets('search filters the index and jumps to the row', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: _app(const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'common');
    await tester.pumpAndSettle();
    expect(find.text('Common words'), findsOneWidget);
    expect(find.text('Reading'), findsNothing);
    await tester.tap(find.text('Common words'));
    await tester.pumpAndSettle();
    // Landed on Pacing, the row on screen and lit up.
    expect(find.byType(SettingsSpotlight), findsOneWidget);
    final y = tester.getTopLeft(find.byType(SettingsSpotlight)).dy;
    expect(y, inInclusiveRange(0, 800));
    await tester.pumpAndSettle();
  });
}
