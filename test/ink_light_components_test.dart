// The Ink & Light shared components: what they promise to every screen
// that composes them (targets, labels, behaviour, both themes).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/ka_nav_bar.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/styles/styles.dart';
import 'package:kachaow_reader/core/ui/ka_gallery.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/features/library/left_off_passage.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

Widget _app(
  Widget child, {
  KaTheme theme = KaTheme.atelier,
  bool reduce = false,
  Locale locale = const Locale('en'),
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: buildThemeData(theme),
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
    child: AppIconScope(
      icons: const AppIconSet(AppIconStyle.phosphor),
      child: c!,
    ),
  ),
  home: Scaffold(body: child),
);

Token _t(String text, {bool end = false, bool heading = false}) => Token(
  text: text,
  flags:
      (end ? TokenFlags.sentenceEnd : 0) | (heading ? TokenFlags.heading : 0),
  orpIndex: 0,
  bionicBoldEnd: 0,
);

void main() {
  group('KaCloseButton', () {
    testWidgets('is a labelled 44pt target that pops by default', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Center(
              child: KaButton(
                label: 'Open',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      body: Center(child: KaCloseButton(tooltip: 'Close')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final size = tester.getSize(find.byType(KaCloseButton));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(find.bySemanticsLabel('Close'), findsOneWidget);
      await tester.tap(find.byType(KaCloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(KaCloseButton), findsNothing);
      handle.dispose();
    });

    testWidgets('can carry the word in small capitals', (tester) async {
      await tester.pumpWidget(
        _app(const Center(child: KaCloseButton(word: 'Close'))),
      );
      expect(find.text('Close'), findsOneWidget);
    });
  });

  group('KaSearchField', () {
    testWidgets('clears with the close mark and reports the empty query', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      String? last;
      await tester.pumpWidget(
        _app(
          KaSearchField(
            controller: controller,
            hint: 'Search your library',
            clearLabel: 'Clear search',
            onChanged: (v) => last = v,
          ),
        ),
      );
      expect(find.text('Search your library'), findsOneWidget);
      expect(find.byKey(const ValueKey('ka-search-clear')), findsNothing);
      await tester.enterText(find.byType(TextField), 'whale');
      await tester.pump();
      expect(last, 'whale');
      expect(find.byKey(const ValueKey('ka-search-clear')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ka-search-clear')));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(last, '');
    });

    testWidgets('grows with large text', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: _app(KaSearchField(controller: controller, hint: 'Search')),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(KaSearchField)).height,
        greaterThanOrEqualTo(44),
      );
    });
  });

  group('KaMark', () {
    testWidgets('is silent unless given a label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          const Row(
            children: [
              KaMark.ask(),
              KaMark.seal(semanticLabel: 'Pro'),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Pro'), findsOneWidget);
      handle.dispose();
    });

    for (final theme in [KaTheme.atelier, KaTheme.obsidian]) {
      testWidgets('every mark paints in ${theme.id.name}', (tester) async {
        await tester.pumpWidget(
          _app(
            theme: theme,
            Wrap(
              children: [
                for (final k in KaMarkKind.values) ...[
                  KaMark(k),
                  KaMark(k, filled: true),
                ],
              ],
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byType(KaMark),
          findsNWidgets(KaMarkKind.values.length * 2),
        );
      });
    }
  });

  group('ink', () {
    testWidgets('small capitals use the app language (Turkish İ)', (
      tester,
    ) async {
      // Letterpress sets labels in small capitals.
      await tester.pumpWidget(
        _app(
          const KaSmallCaps('bildirimler'),
          theme: KaTheme.atelier.withStyle(KaStyles.of(KaStyle.letterpress)),
          locale: const Locale('tr'),
        ),
      );
      expect(find.text('BİLDİRİMLER'), findsOneWidget);
    });

    testWidgets('labels keep sentence case in Lamplit', (tester) async {
      await tester.pumpWidget(
        _app(const KaSmallCaps('Bildirimler'), locale: const Locale('tr')),
      );
      expect(find.text('Bildirimler'), findsOneWidget);
    });

    testWidgets('the loading pulse holds still under reduce motion', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const KaDotPulse(), reduce: true));
      // A running animation would never settle.
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the progress line clamps and paints', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              KaDotProgress(value: -1),
              KaDotProgress(value: 0.5),
              KaDotProgress(value: 4),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('KaSheet', () {
    for (final theme in [KaTheme.atelier, KaTheme.obsidian]) {
      testWidgets('showKaSheet opens the sheet material in ${theme.id.name}', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            theme: theme,
            Builder(
              builder: (context) => KaButton(
                label: 'Open',
                onPressed: () => showKaSheet<void>(
                  context,
                  builder: (_) => KaSheetHeader(
                    title: 'Contents',
                    onClose: () => Navigator.of(context).pop(),
                    closeTooltip: 'Close',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(find.byType(KaSheet), findsOneWidget);
        // The sheet draws its own tear line; no grey grabber from Material.
        expect(find.byType(KaGrabber), findsOneWidget);
        expect(find.byType(KaCloseButton), findsOneWidget);
        await tester.tap(find.byType(KaCloseButton));
        await tester.pumpAndSettle();
        expect(find.byType(KaSheet), findsNothing);
      });
    }
  });

  group('KaNavBar', () {
    Widget bar(int selected, ValueChanged<int> onSelected) => KaNavBar(
      selectedIndex: selected,
      onSelected: onSelected,
      items: const [
        KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Library'),
        KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Stats'),
        KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Settings'),
      ],
    );

    testWidgets('tabs are labelled, selectable buttons', (tester) async {
      final handle = tester.ensureSemantics();
      var picked = -1;
      await tester.pumpWidget(
        _app(
          Align(
            alignment: Alignment.bottomCenter,
            child: bar(0, (i) => picked = i),
          ),
        ),
      );
      expect(find.text('Library'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Library')),
        matchesSemantics(
          label: 'Library',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.bySemanticsLabel('Stats'));
      expect(picked, 1);
      handle.dispose();
    });

    testWidgets('fits at 200% text', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2),
          ),
          child: _app(
            Align(alignment: Alignment.bottomCenter, child: bar(2, (_) {})),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the left-off passage', () {
    final tokens = [
      _t('Chapter', heading: true),
      _t('One', heading: true),
      for (final w in 'It was a bright cold day in April.'.split(' '))
        _t(w, end: w.endsWith('.')),
      for (final w
          in 'The clocks were striking thirteen and Winston hurried.'.split(
            ' ',
          ))
        _t(w, end: w.endsWith('.')),
    ];

    test('runs from the sentence start to its end around the position', () {
      // "The clocks were striking | thirteen and Winston hurried."
      final at = tokens.indexWhere((t) => t.text == 'thirteen');
      final p = passageAt(tokens, at)!;
      expect(p.before, endsWith('The clocks were striking'));
      expect(p.after, 'thirteen and Winston hurried.');
      expect(p.truncatedStart, isFalse);
    });

    test('takes the previous sentence when barely into one', () {
      final at = tokens.indexWhere((t) => t.text == 'clocks');
      final p = passageAt(tokens, at)!;
      expect(p.before, startsWith('It was a bright'));
    });

    test('never includes headings and handles empty books', () {
      final p = passageAt(tokens, 3)!;
      expect(p.before, isNot(contains('Chapter')));
      expect(passageAt(const [], 0), isNull);
    });
  });

  for (final theme in [KaTheme.atelier, KaTheme.obsidian]) {
    testWidgets('the gallery renders every component in ${theme.id.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildThemeData(theme),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, c) => AppIconScope(
            icons: const AppIconSet(AppIconStyle.phosphor),
            child: c!,
          ),
          home: const KaGallery(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });
  }
}
