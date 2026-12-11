import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/haptics.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/continue_reading_card.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Widget _app(Widget child, {KaTheme theme = KaTheme.atelier}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildThemeData(theme),
  builder: (context, c) =>
      AppIconScope(icons: const AppIconSet(AppIconStyle.phosphor), child: c!),
  home: Scaffold(body: child),
);

void main() {
  group('motion tokens', () {
    test('stagger grows by step and is capped', () {
      expect(KaMotion.stagger(0), Duration.zero);
      expect(KaMotion.stagger(2), KaMotion.staggerStep * 2);
      expect(KaMotion.stagger(100), KaMotion.staggerMax);
    });

    testWidgets('durations are zero under reduce motion', (tester) async {
      late Duration d;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              d = KaMotion.duration(context, KaMotion.page);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(d, Duration.zero);
    });
  });

  group('ambient light keeps text legible', () {
    // At its brightest (both pools fully overlapping at their budgeted
    // strength), every text tier on the lit canvas — and muted text on a
    // recessed field over it — must still hold WCAG AA.
    for (final ka in [KaTheme.atelier, KaTheme.obsidian, KaTheme.velocity]) {
      for (final tone in const [
        Color(0xFFFFFFFF),
        Color(0xFF000000),
        Color(0xFFE53935),
        Color(0xFFFFEB3B),
        Color(0xFF1B5E20),
        Color(0xFF64B5F6),
        Color(0xFF9C27B0),
        Color(0xFF00BCD4),
      ]) {
        for (final faint in [true, false]) {
          test('${ka.id.name} on $tone (faint guarded: $faint)', () {
            final light = KaAmbientGlow.lightFor(tone, ka);
            final b = KaAmbientGlow.budget(light, ka, faint: faint);
            final echo = KaAmbientGlow.echoOf(light);
            // The two pools composited at their painted alphas.
            final lit = Color.alphaBlend(
              echo.withValues(alpha: b * 0.4),
              Color.alphaBlend(light.withValues(alpha: b * 0.62), ka.canvas),
            );
            final field = Color.alphaBlend(ka.fill, lit);
            expect(_contrast(ka.ink, lit), greaterThanOrEqualTo(7));
            expect(_contrast(ka.inkMuted, lit), greaterThanOrEqualTo(4.5));
            expect(_contrast(ka.inkMuted, field), greaterThanOrEqualTo(4.5));
            if (faint) {
              expect(_contrast(ka.inkFaint, lit), greaterThanOrEqualTo(4.5));
            }
          });
        }
      }
      test('${ka.id.name} keeps a visible light for a typical cover', () {
        final light = KaAmbientGlow.lightFor(const Color(0xFF2E5D4B), ka);
        expect(KaAmbientGlow.budget(light, ka, faint: false), greaterThan(0.3));
      });
    }
  });

  testWidgets('KaEntrance shows its child at once under reduce motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: KaEntrance(index: 3, child: Text('hello')),
        ),
      ),
    );
    expect(find.text('hello'), findsOneWidget);
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('KaEntrance settles fully visible', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: KaEntrance(index: 2, child: Text('hello')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Opacity), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('KaEmptyState announces its title as a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    var tapped = false;
    await tester.pumpWidget(
      _app(
        KaEmptyState(
          icon: Icons.search,
          title: 'Nothing here',
          message: 'Try something else.',
          action: KaButton(label: 'Add', onPressed: () => tapped = true),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Nothing here')),
      matchesSemantics(label: 'Nothing here', isHeader: true),
    );
    expect(find.text('Try something else.'), findsOneWidget);
    await tester.tap(find.text('Add'));
    expect(tapped, isTrue);
    semantics.dispose();
  });

  testWidgets('KaSectionHeader shows its detail and action', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _app(
        KaSectionHeader(
          title: 'All books',
          detail: '9 books',
          actionLabel: 'See all',
          onAction: () => tapped = true,
        ),
      ),
    );
    expect(find.text('9 books'), findsOneWidget);
    await tester.tap(find.text('See all'));
    expect(tapped, isTrue);
  });

  for (final theme in [KaTheme.atelier, KaTheme.obsidian]) {
    testWidgets('KaGlass paints in ${theme.id.name}', (tester) async {
      await tester.pumpWidget(
        _app(
          theme: theme,
          Center(
            child: KaGlass.recipe(
              KaGlassRecipe.panel,
              ka: theme,
              borderRadius: BorderRadius.circular(20),
              child: const SizedBox(width: 120, height: 60),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });
  }

  testWidgets('the continue hero stacks at 200% text without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 1400),
            textScaler: TextScaler.linear(2),
          ),
          child: _app(
            SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ContinueReadingCard(
                book: Book(
                  id: 'b0',
                  title: 'The Left Hand of Darkness',
                  author: 'Ursula K. Le Guin',
                  format: 'epub',
                  coverSeed: 7,
                  tokenCount: 1000,
                  sentenceCount: 50,
                  paragraphCount: 10,
                  currentToken: 420,
                  importedAt: DateTime(2026),
                  qualityJson: '{}',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    // Stacked: the title sits below the cover, both centred.
    final title = tester.getRect(find.text('The Left Hand of Darkness'));
    final continueBtn = tester.getRect(find.text('Continue'));
    expect(title.bottom, lessThan(continueBtn.top));
    expect(
      tester.widget<Text>(find.text('The Left Hand of Darkness')).textAlign,
      TextAlign.center,
    );
  });

  test('haptics expose a boundary intent', () {
    // A compile-time guard that the vocabulary stays complete.
    expect(Haptics.boundary, isA<Function>());
  });

  test('glass recipes pick the identity opacity', () {
    expect(
      KaGlassRecipe.chrome.opacity(KaTheme.obsidian),
      KaGlassRecipe.chrome.darkOpacity,
    );
    expect(
      KaGlassRecipe.chrome.opacity(KaTheme.atelier),
      KaGlassRecipe.chrome.lightOpacity,
    );
    expect(KaShadows.of(KaTheme.atelier, KaElevation.flat), isNull);
    expect(KaShadows.of(KaTheme.obsidian, KaElevation.overlay), isNotEmpty);
  });
}
