import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/pro/typography_tiers.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/repositories/settings_repository.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/pro/pro_badge.dart';
import 'package:kachaow_reader/features/reader/typography_controls.dart';
import 'package:kachaow_reader/features/stats/stats_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pro typography (fonts, page themes, presets), its lapsed fallback, and
/// the free / Pro split of the Stats dashboard.

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Widget home,
  bool pro = false,
  AppSettings? saved,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  if (saved != null) await SettingsRepository(prefs).save(saved);
  final c = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs), ...overrides],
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
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

/// The three typography pickers, wired to the settings as the reader's
/// sheet and Settings › Pages wire them.
class _Pickers extends ConsumerWidget {
  const _Pickers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    void set(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageThemePicker(
            settings: s,
            onChanged: (v) => set((x) => x.copyWith(pageTheme: v)),
          ),
          const SizedBox(height: 16),
          ReadingFontPicker(
            value: s.readingFont,
            onChanged: (f) => set((x) => x.copyWith(readingFont: f)),
          ),
          const SizedBox(height: 16),
          TypographyPresetRow(settings: s, onApply: set),
          const SizedBox(height: 16),
          TypographySample(settings: s),
        ],
      ),
    );
  }
}

/// Records paywall openings; [grant] simulates a purchase.
List<ProFeature?> _fakePaywall({ProviderContainer Function()? grant}) {
  final calls = <ProFeature?>[];
  final saved = ProPaywall.presenter;
  addTearDown(() => ProPaywall.presenter = saved);
  ProPaywall.presenter = (_, f) async {
    calls.add(f);
    final c = grant?.call();
    if (c == null) return false;
    c.read(proStatusProvider.notifier).set(true);
    return true;
  };
  return calls;
}

Finder _font(ReadingFont f) => find.byKey(ValueKey('reading-font-${f.name}'));
Finder _page(PageThemeId id) => find.byKey(ValueKey('page-theme-${id.name}'));

bool _rendersFamily(String family) => find
    .byWidgetPredicate(
      (w) => w is Text && w.textSpan?.style?.fontFamily == family,
    )
    .evaluate()
    .isNotEmpty;

void main() {
  group('the split', () {
    test('4 free fonts (both accessibility faces) and 6 Pro', () {
      expect(kFreeReadingFonts, {
        ReadingFont.serif,
        ReadingFont.sans,
        ReadingFont.atkinson,
        ReadingFont.openDyslexic,
      });
      expect(ReadingFont.values.where(readingFontIsPro).toSet(), {
        ReadingFont.sourceSerif,
        ReadingFont.ebGaramond,
        ReadingFont.lora,
        ReadingFont.crimsonPro,
        ReadingFont.ibmPlexSerif,
        ReadingFont.sourceSans,
      });
      // The defaults are free, so the fallback always lands on a free one.
      expect(readingFontIsPro(const AppSettings().readingFont), isFalse);
      expect(pageThemeIsPro(const AppSettings().pageTheme), isFalse);
    });

    test('core pages free, Ivory, Calm and Gray Pro', () {
      expect(PageThemeId.values.where(pageThemeIsPro).toSet(), {
        PageThemeId.ivory,
        PageThemeId.calm,
        PageThemeId.gray,
      });
    });
  });

  group('free users', () {
    testWidgets('see Pro fonts and pages badged (locked)', (tester) async {
      await _pump(tester, home: const _Pickers());
      expect(
        find.descendant(
          of: _font(ReadingFont.lora),
          matching: find.byType(ProBadge),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _font(ReadingFont.sans),
          matching: find.byType(ProBadge),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: _page(PageThemeId.ivory),
          matching: find.byKey(const ValueKey('pro-badge-locked')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _page(PageThemeId.sepia),
          matching: find.byType(ProBadge),
        ),
        findsNothing,
      );
    });

    testWidgets('tapping a Pro font opens the paywall, not the font', (
      tester,
    ) async {
      final calls = _fakePaywall();
      final c = await _pump(tester, home: const _Pickers());
      await tester.tap(_font(ReadingFont.lora));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.premiumTypography]);
      expect(c.read(settingsProvider).readingFont, ReadingFont.serif);
      expect(
        c.read(settingsProvider.notifier).saved.readingFont,
        ReadingFont.serif,
      );
    });

    testWidgets('tapping a Pro page theme opens the paywall, not the page', (
      tester,
    ) async {
      final calls = _fakePaywall();
      final c = await _pump(tester, home: const _Pickers());
      await tester.tap(_page(PageThemeId.calm));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.premiumTypography]);
      expect(c.read(settingsProvider).pageTheme, PageThemeId.auto);
    });

    testWidgets('a preset in a Pro font is gated too', (tester) async {
      final calls = _fakePaywall();
      final c = await _pump(tester, home: const _Pickers());
      await tester.tap(find.text('Comfort'));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.premiumTypography]);
      expect(c.read(settingsProvider).readingFont, ReadingFont.serif);
    });

    testWidgets('free fonts and pages apply at once', (tester) async {
      final calls = _fakePaywall();
      final c = await _pump(tester, home: const _Pickers());
      await tester.tap(_font(ReadingFont.sans));
      await tester.tap(_page(PageThemeId.sepia));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(c.read(settingsProvider).readingFont, ReadingFont.sans);
      expect(c.read(settingsProvider).pageTheme, PageThemeId.sepia);
    });

    testWidgets('buying Pro from the paywall applies the choice', (
      tester,
    ) async {
      late ProviderContainer c;
      final calls = _fakePaywall(grant: () => c);
      c = await _pump(tester, home: const _Pickers());
      await tester.tap(_font(ReadingFont.ebGaramond));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.premiumTypography]);
      expect(c.read(settingsProvider).readingFont, ReadingFont.ebGaramond);
    });
  });

  group('Pro users', () {
    testWidgets('apply Pro fonts and pages directly, badges unlocked', (
      tester,
    ) async {
      final calls = _fakePaywall();
      final c = await _pump(tester, home: const _Pickers(), pro: true);
      expect(
        find.descendant(
          of: _page(PageThemeId.gray),
          matching: find.byKey(const ValueKey('pro-badge-unlocked')),
        ),
        findsOneWidget,
      );
      await tester.tap(_font(ReadingFont.lora));
      await tester.tap(_page(PageThemeId.gray));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(c.read(settingsProvider).readingFont, ReadingFont.lora);
      expect(c.read(settingsProvider).pageTheme, PageThemeId.gray);
      expect(_rendersFamily('Lora'), isTrue);
    });
  });

  group('lapsed Pro', () {
    final proChoice = const AppSettings().copyWith(
      readingFont: ReadingFont.lora,
      pageTheme: PageThemeId.ivory,
      bookFontSize: 21,
    );

    testWidgets('renders the defaults but keeps the saved choice', (
      tester,
    ) async {
      final c = await _pump(tester, home: const _Pickers(), saved: proChoice);
      final s = c.read(settingsProvider);
      expect(s.readingFont, ReadingFont.serif);
      expect(s.pageTheme, PageThemeId.auto);
      expect(s.bookFontSize, 21, reason: 'everything else is untouched');
      expect(_rendersFamily('Lora'), isFalse);
      expect(_rendersFamily(readingFontFamily(ReadingFont.serif)), isTrue);
      expect(
        c.read(settingsProvider.notifier).saved.readingFont,
        ReadingFont.lora,
      );

      // Changing something else doesn't overwrite the hidden choice.
      c
          .read(settingsProvider.notifier)
          .update((x) => x.copyWith(bookFontSize: 22));
      await tester.pumpAndSettle();
      final prefs = c.read(sharedPrefsProvider);
      final stored = SettingsRepository(prefs).load();
      expect(stored.readingFont, ReadingFont.lora);
      expect(stored.pageTheme, PageThemeId.ivory);
      expect(stored.bookFontSize, 22);

      // Resubscribing brings it back.
      c.read(proStatusProvider.notifier).set(true);
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).readingFont, ReadingFont.lora);
      expect(c.read(settingsProvider).pageTheme, PageThemeId.ivory);
      expect(_rendersFamily('Lora'), isTrue);

      // And lapsing again falls back again.
      c.read(proStatusProvider.notifier).set(false);
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).readingFont, ReadingFont.serif);
    });

    testWidgets('picking a free font replaces the saved Pro one', (
      tester,
    ) async {
      final c = await _pump(tester, home: const _Pickers(), saved: proChoice);
      await tester.tap(_font(ReadingFont.sans));
      await tester.pumpAndSettle();
      expect(
        SettingsRepository(c.read(sharedPrefsProvider)).load().readingFont,
        ReadingFont.sans,
      );
      expect(
        SettingsRepository(c.read(sharedPrefsProvider)).load().pageTheme,
        PageThemeId.ivory,
      );
    });

    test('entitledTypography is a pure fallback', () {
      expect(entitledTypography(proChoice, pro: true), same(proChoice));
      final free = entitledTypography(proChoice, pro: false);
      expect(free.readingFont, ReadingFont.serif);
      expect(free.pageTheme, PageThemeId.auto);
      expect(free.bookFontSize, 21);
      final ok = const AppSettings().copyWith(
        readingFont: ReadingFont.openDyslexic,
        pageTheme: PageThemeId.black,
      );
      expect(entitledTypography(ok, pro: false), same(ok));
    });
  });

  group('stats', () {
    List<Override> history() {
      final now = DateTime.now();
      final totals = [
        for (var i = 0; i < 40; i++)
          DayTotal(
            dayKey: StatsRepository.dayKeyOf(
              DateTime(now.year, now.month, now.day - i),
            ),
            seconds: 900,
            words: 3000,
          ),
      ];
      return [
        dayTotalsProvider.overrideWith((ref) => Stream.value(totals)),
        timePerBookProvider.overrideWith(
          (ref) => Stream.value(const [
            BookTime(bookId: 'a', seconds: 3600, title: 'Dune'),
          ]),
        ),
        booksFinishedProvider.overrideWith((ref) => Stream.value(2)),
      ];
    }

    testWidgets('free users get today, 7 days, streak and a Pro teaser', (
      tester,
    ) async {
      final calls = _fakePaywall();
      await _pump(tester, home: const StatsScreen(), overrides: history());
      expect(find.text('Today'), findsWidgets);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Last 14 days'), findsNothing);
      expect(find.text('Current streak'), findsOneWidget);
      expect(find.byKey(const ValueKey('stats-pro-teaser')), findsOneWidget);
      expect(find.text('Time per book'), findsNothing);
      expect(find.text('See with Pro'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('stats-see-with-pro')),
      );
      await tester.tap(find.byKey(const ValueKey('stats-see-with-pro')));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.advancedStats]);
    });

    testWidgets('Pro users get the full dashboard', (tester) async {
      await _pump(
        tester,
        home: const StatsScreen(),
        overrides: history(),
        pro: true,
      );
      expect(find.byKey(const ValueKey('stats-pro-teaser')), findsNothing);
      expect(find.text('Last 14 days'), findsOneWidget);
      expect(find.text('Last 17 weeks'), findsOneWidget);
      expect(find.text('Time per book'), findsOneWidget);
      expect(find.text('Dune'), findsOneWidget);
      expect(find.text('See with Pro'), findsNothing);
    });
  });
}
