// ignore_for_file: invalid_use_of_visible_for_testing_member
// Store screenshots: renders the real app surfaces (scenes.dart) on each
// store device, then frames them with a caption (frame.dart).
//
//   flutter test tool/marketing/marketing_shots_test.dart
//   MKT_DEVICES=iphone69 MKT_LOCALES=en MKT_SCENES=01_kachaow flutter test ...
//
// Output: build/marketing/<device>/<locale>/<scene>.png (opaque PNGs at the
// exact store size) and build/marketing/raw/ (the bare app captures).
// tool/marketing/export.sh copies them into store_assets/.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'frame.dart';
import 'marketing_kit.dart';
import 'scenes.dart';

List<String>? _filter(String key) {
  final v = Platform.environment[key];
  return v == null || v.isEmpty ? null : v.split(',');
}

void main() {
  setUpAll(loadFonts);
  final devices = _filter('MKT_DEVICES');
  final locales = _filter('MKT_LOCALES');
  final only = _filter('MKT_SCENES');

  for (final d in [iphone, ipad, android]) {
    if (devices != null && !devices.contains(d.name)) continue;
    for (final locale in ['en', 'tr']) {
      if (locales != null && !locales.contains(locale)) continue;
      for (final s in scenes) {
        if (only != null && !only.contains(s.id)) continue;
        testWidgets('${d.name} $locale ${s.id}', (tester) async {
          await s.run(tester, d, locale);
          final screen = await grab(tester, d.screenScale);
          await writeOpaquePng(
            tester,
            screen,
            'build/marketing/raw/${d.name}_${locale}_${s.id}.png',
          );
          // Tear the app down (and let its timers finish) before framing.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 5));

          tester.view.physicalSize = d.canvas;
          tester.view.devicePixelRatio = 1;
          tester.view.resetPadding();
          tester.view.resetViewPadding();
          final cap = s.caption(locale);
          await tester.pumpWidget(
            RepaintBoundary(
              key: shotKey,
              child: MarketingFrame(
                device: d,
                screen: screen,
                palette: Palette.of(s.theme),
                screenDark: s.dark,
                headline: cap.headline,
                subline: cap.subline,
                locale: locale,
              ),
            ),
          );
          await tester.pump();
          // No caption may be cut off.
          for (final e in find.byType(RichText).evaluate()) {
            expect(
              (e.renderObject! as RenderParagraph).didExceedMaxLines,
              isFalse,
              reason: 'caption truncated: ${cap.subline}',
            );
          }
          final framed = await grab(tester, d.canvasScale);
          expect(framed.width, (d.canvas.width * d.canvasScale).round());
          await writeOpaquePng(
            tester,
            framed,
            'build/marketing/${d.name}/$locale/${s.id}.png',
          );
          debugDisableShadows = true;
        });
      }
    }
  }

  if (devices == null || devices.contains('play_feature')) {
    for (final locale in ['en', 'tr']) {
      if (locales != null && !locales.contains(locale)) continue;
      testWidgets('play feature graphic $locale', (tester) async {
        final icon = (await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(
            File(
              'ios/Runner/Assets.xcassets/AppIcon.appiconset/'
              'Icon-App-1024x1024@1x.png',
            ).readAsBytesSync(),
          );
          return (await codec.getNextFrame()).image;
        }))!;
        tester.view.physicalSize = const Size(1024, 500);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final tr = locale == 'tr';
        await tester.pumpWidget(
          RepaintBoundary(
            key: shotKey,
            child: FeatureGraphic(
              icon: icon,
              tagline: tr
                  ? 'Hızlı oku, odaklan, dinle.\nKitaplarını kendi hızında oku.'
                  : 'Read faster. Focus. Listen.\nYour books, at your pace.',
              word: tr ? 'odak' : 'focus',
              pivot: 1,
            ),
          ),
        );
        await tester.pump();
        final img = await grab(tester, 1);
        await writeOpaquePng(
          tester,
          img,
          'build/marketing/play_feature/$locale/feature_graphic.png',
        );
      });
    }
  }
}
