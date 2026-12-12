// The contract every app style keeps (docs/app-styles.md): in every
// implemented style and every colour theme, the gallery renders, the tab
// bar is a row of labelled, selectable 44pt buttons that fits at 200%
// text and stops moving under reduce motion, titles are announced as
// headings, and the style's faces never steal semantics from components.
import 'package:flutter/material.dart';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/ka_nav_bar.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/styles/styles.dart';
import 'package:kachaow_reader/core/ui/ka_gallery.dart';
import 'package:kachaow_reader/core/ui/ka_style_preview.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/core/widgets/ka_page.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

final _themes = <KaTheme, ThemeData>{};

Widget _app(
  KaTheme ka,
  Widget child, {
  bool reduce = false,
  double textScale = 1,
}) => MaterialApp(
  // One ThemeData per theme, so a rebuild is not a theme change.
  theme: _themes.putIfAbsent(ka, () => buildThemeData(ka)),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      disableAnimations: reduce,
      textScaler: TextScaler.linear(textScale),
    ),
    child: AppIconScope(
      icons: const AppIconSet(AppIconStyle.phosphor),
      child: c!,
    ),
  ),
  home: Scaffold(body: child),
);

Widget _bar(int selected, ValueChanged<int> onSelected) => Align(
  alignment: Alignment.bottomCenter,
  child: KaNavBar(
    selectedIndex: selected,
    onSelected: onSelected,
    items: const [
      KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Library'),
      KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Stats'),
      KaNavItem(icon: Icons.book, activeIcon: Icons.book, label: 'Settings'),
    ],
  ),
);

void main() {
  test('the default style is implemented and listed first', () {
    expect(const AppSettings().appStyle, KaStyle.lamplit);
    expect(KaStyles.available.first, KaStyle.lamplit);
    expect(KaStyles.implementation(KaStyle.lamplit), isNotNull);
    // A briefed style resolves to the default until it lands.
    for (final s in KaStyle.values) {
      expect(
        KaStyles.of(s).id,
        KaStyles.implementation(s)?.id ?? KaStyle.lamplit,
      );
    }
  });

  test('the style survives a settings round trip', () {
    final s = const AppSettings().copyWith(appStyle: KaStyle.letterpress);
    expect(AppSettings.fromJson(s.toJson()).appStyle, KaStyle.letterpress);
    // An unknown stored value falls back to the default.
    final json = s.toJson()..['appStyle'] = 'chrome';
    expect(AppSettings.fromJson(json).appStyle, KaStyle.lamplit);
  });

  for (final style in KaStyles.available) {
    for (final id in KaThemeId.values) {
      final ka = KaTheme.resolve(id, style);
      final name = '${style.name} × ${id.name}';

      testWidgets('$name: the gallery renders every component', (tester) async {
        tester.view.physicalSize = const Size(390, 5200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(ka, const KaGallery()));
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name: tabs are labelled, selectable 44pt buttons', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        var picked = -1;
        await tester.pumpWidget(_app(ka, _bar(0, (i) => picked = i)));
        await tester.pump(const Duration(milliseconds: 600));
        for (final label in ['Library', 'Stats', 'Settings']) {
          final node = tester.getSemantics(find.bySemanticsLabel(label));
          final data = node.getSemanticsData();
          expect(data.hasFlag(SemanticsFlag.isButton), isTrue, reason: label);
          expect(data.hasAction(SemanticsAction.tap), isTrue, reason: label);
          expect(node.rect.height, greaterThanOrEqualTo(44), reason: label);
          expect(node.rect.width, greaterThanOrEqualTo(44), reason: label);
        }
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Library'))
              .getSemanticsData()
              .hasFlag(SemanticsFlag.isSelected),
          isTrue,
        );
        await tester.tap(find.bySemanticsLabel('Stats'));
        expect(picked, 1);
        handle.dispose();
      });

      testWidgets('$name: the tab bar fits at 200% text', (tester) async {
        await tester.pumpWidget(_app(ka, _bar(1, (_) {}), textScale: 2));
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name: nothing keeps moving under reduce motion', (
        tester,
      ) async {
        await tester.pumpWidget(_app(ka, _bar(0, (_) {}), reduce: true));
        await tester.pumpWidget(_app(ka, _bar(2, (_) {}), reduce: true));
        await tester.pump();
        // A change of tab lands at once: nothing is left ticking.
        expect(tester.hasRunningAnimations, isFalse);
      });

      testWidgets('$name: titles are announced as headings', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _app(
            ka,
            Column(
              children: [
                const KaLargeTitle(title: 'Display'),
                KaSheetHeader(title: 'Contents', onClose: () {}),
                const KaSectionHeader(title: 'Recently added'),
                const KaEmptyState(title: 'Nothing here yet'),
              ],
            ),
          ),
        );
        for (final t in [
          'Display',
          'Contents',
          'Recently added',
          'Nothing here yet',
        ]) {
          expect(
            tester
                .getSemantics(find.text(t))
                .getSemanticsData()
                .hasFlag(SemanticsFlag.isHeader),
            isTrue,
            reason: t,
          );
        }
        handle.dispose();
      });

      testWidgets('$name: the picker preview draws without touches', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(ka, SizedBox(width: 150, child: KaStylePreview(style: style))),
        );
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: find.byType(KaStylePreview),
            matching: find.byType(IgnorePointer),
          ),
          findsWidgets,
        );
      });
    }
  }
}
