// Design-review harness for Settings › About › Licenses: the list (top and
// scrolled), a licence-text search, the empty state, a package's detail
// and a font's detail — in light (Atelier) and dark (Obsidian, Velocity)
// identities, with real fonts and real soft shadows.
//
//   flutter test tool/screenshots/licenses_shots_test.dart
//
// Output lands in build/shots/lic_*.png.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/licenses_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest) {
    final family = entry['family'] as String;
    final loader = FontLoader(family);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
  final mi = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (mi.existsSync()) {
    final l = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(mi.readAsBytesSync())));
    await l.load();
  }
}

const _mit = '''
MIT License

Copyright (c) 2019 The Authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.''';

const _bsd3 = '''
Copyright 2013 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES ARE DISCLAIMED.''';

const _apache = '''
                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.''';

void _register() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, text) in [
      ('async', _bsd3),
      ('characters', _bsd3),
      ('collection', _bsd3),
      ('drift', _mit),
      ('flutter', _bsd3),
      ('flutter_riverpod', _mit),
      ('flutter_soloud', _mit),
      ('flutter_tts', _mit),
      ('intl', _bsd3),
      ('pdfrx', _mit),
      ('phosphor_flutter', _mit),
      ('shared_preferences', _bsd3),
      ('sqlite3', _mit),
      ('window_manager', _mit),
      ('xml', _mit),
    ]) {
      yield LicenseEntryWithLineBreaks([name], text);
    }
    yield const LicenseEntryWithLineBreaks(['pdfium', 'skia'], _apache);
    yield const LicenseEntryWithLineBreaks(['pdfium'], _bsd3);
  });
  LicenseRegistry.addLicense(() async* {
    for (final (family, text) in _fontNotices) {
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}

/// The real bundled font notices, read once up front: a cached asset future
/// from an earlier test's fake-async zone never completes in a later one.
final _fontNotices = <(String, String)>[];

Future<void> _loadNotices() async {
  _fontNotices
    ..clear()
    ..add((
      'OpenDyslexic',
      await rootBundle.loadString('assets/fonts/OFL.txt', cache: false),
    ));
  for (final (family, file) in kReadingFontLicenses) {
    _fontNotices.add((
      family,
      await rootBundle.loadString('assets/fonts/licenses/$file', cache: false),
    ));
  }
}

final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('build/shots/lic_$name.png')..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _boot(WidgetTester tester, KaThemeId theme) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
  addTearDown(tester.view.reset);
  LicenseRegistry.reset();
  addTearDown(LicenseRegistry.reset);
  _register();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final ka = KaTheme.forId(theme);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(ka),
          builder: (context, child) => AppIconScope(
            icons: const AppIconSet(AppIconStyle.phosphor),
            child: child!,
          ),
          home: const SizedBox(),
        ),
      ),
    ),
  );
  final nav = tester.state<NavigatorState>(find.byType(Navigator));
  // Pushed (not home) so the back button shows as it does from Settings.
  nav.push(MaterialPageRoute<void>(builder: (_) => const LicensesScreen()));
  await _settle(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

Future<void> _scrollDown(WidgetTester tester, double dy) async {
  await tester.dragFrom(const Offset(24, 700), Offset(0, -dy));
  await _settle(tester, 8);
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    await _loadNotices();
  });

  for (final theme in [
    KaThemeId.atelier,
    KaThemeId.obsidian,
    KaThemeId.velocity,
  ]) {
    final t = theme.name;
    group(t, () {
      testWidgets('list', (tester) async {
        await _boot(tester, theme);
        await _snap(tester, '${t}_01_top');
        await _scrollDown(tester, 600);
        await _snap(tester, '${t}_02_scrolled');
      });

      testWidgets('search', (tester) async {
        await _boot(tester, theme);
        await tester.enterText(find.byType(TextField), 'endorse');
        await _settle(tester, 4);
        await _snap(tester, '${t}_03_search_text');
        await tester.enterText(find.byType(TextField), 'zzz');
        await _settle(tester, 4);
        await _snap(tester, '${t}_04_empty');
      });

      testWidgets('details', (tester) async {
        await _boot(tester, theme);
        await tester.enterText(find.byType(TextField), 'pdfium');
        await _settle(tester, 2);
        await tester.tap(find.text('pdfium').last);
        await _settle(tester);
        await _snap(tester, '${t}_05_detail_package');
        final nav = tester.state<NavigatorState>(find.byType(Navigator));
        nav.pop();
        await _settle(tester);
        await tester.enterText(find.byType(TextField), 'Fraunces');
        await _settle(tester, 2);
        await tester.tap(find.text('Fraunces').last);
        await _settle(tester);
        await _snap(tester, '${t}_06_detail_font');
      });
    });
  }
}
