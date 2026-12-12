// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/constants.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/licenses_screen.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mit = '''
MIT License

Copyright (c) 2020 Someone

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction.''';

const _bsd3 = '''
Copyright 2014 The Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

    * Neither the name of Google Inc. nor the names of its contributors may
      be used to endorse or promote products derived from this software.''';

const _bsd2 = '''
Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:
1. Redistributions of source code must retain the above copyright notice.''';

const _apache = '''
                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/''';

const _ofl = '''
Copyright 2020 The Lora Project Authors

This Font Software is licensed under the SIL Open Font License, Version 1.1.''';

const _isc = '''
Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.''';

const _zlib = '''
This software is provided 'as-is', without any express or implied
warranty. In no event will the authors be held liable for any damages.''';

const _custom = 'Use it kindly and say thanks to the zebra keeper.';

void _registerFakes() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['alpha_pkg'], _mit);
    yield const LicenseEntryWithLineBreaks(['beta_pkg'], _bsd3);
    // A second notice for alpha (merged), shared with gamma.
    yield const LicenseEntryWithLineBreaks(['alpha_pkg', 'gamma_pkg'], _apache);
    yield const LicenseEntryWithLineBreaks(['delta_pkg'], _custom);
    // Fonts: one by its family name, one by its OFL text.
    yield const LicenseEntryWithLineBreaks(['Lora'], _ofl);
    yield const LicenseEntryWithLineBreaks(['Mystery Sans'], _ofl);
  });
}

Future<void> _load(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a pushed route slide in and its content load.
Future<void> _settleRoute(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  KaTheme theme = KaTheme.atelier,
  Widget home = const LicensesScreen(fontFamilies: {'Lora'}),
  Locale? locale,
  TransitionBuilder? builder,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        theme: buildThemeData(theme),
        builder: builder,
        home: home,
      ),
    ),
  );
  await _load(tester);
}

void main() {
  setUp(LicenseRegistry.reset);
  tearDown(LicenseRegistry.reset);

  group('detectLicenseKind', () {
    test('recognises the common licences', () {
      expect(detectLicenseKind(_mit), 'MIT');
      expect(detectLicenseKind(_bsd3), 'BSD-3-Clause');
      expect(detectLicenseKind(_bsd2), 'BSD-2-Clause');
      expect(detectLicenseKind(_apache), 'Apache-2.0');
      expect(detectLicenseKind(_ofl), 'OFL-1.1');
      expect(detectLicenseKind(_isc), 'ISC');
      expect(detectLicenseKind(_zlib), 'Zlib');
      expect(
        detectLicenseKind('Mozilla Public License Version 2.0\n=========='),
        'MPL-2.0',
      );
      expect(
        detectLicenseKind('GNU LESSER GENERAL PUBLIC LICENSE Version 2.1'),
        'LGPL',
      );
      expect(
        detectLicenseKind('Boost Software License - Version 1.0'),
        'BSL-1.0',
      );
    });

    test('tolerates line breaks inside the key phrase', () {
      expect(
        detectLicenseKind('Permission is hereby\n   granted, free of\ncharge'),
        'MIT',
      );
    });

    test('returns null for unknown text', () {
      expect(detectLicenseKind(_custom), isNull);
      expect(detectLicenseKind(''), isNull);
    });
  });

  group('buildLicenseCatalog', () {
    test('groups by package, merges entries, and splits fonts', () async {
      final catalog = await buildLicenseCatalog(
        const [
          LicenseEntryWithLineBreaks(['zeta'], _mit),
          LicenseEntryWithLineBreaks(['Alpha'], _bsd3),
          LicenseEntryWithLineBreaks(['zeta', 'Alpha'], _apache),
          LicenseEntryWithLineBreaks(['Lora'], _ofl),
          LicenseEntryWithLineBreaks(['Lora'], _ofl),
          LicenseEntryWithLineBreaks(['OpenDyslexic'], _custom),
        ],
        fontFamilies: {'Lora', 'OpenDyslexic'},
      );

      expect(catalog.packages.map((p) => p.name), ['Alpha', 'zeta']);
      expect(catalog.fonts.map((p) => p.name), ['Lora', 'OpenDyslexic']);

      final zeta = catalog.packages.last;
      expect(zeta.entryCount, 2);
      expect(zeta.kinds, ['MIT', 'Apache-2.0']);
      final alpha = catalog.packages.first;
      expect(alpha.kinds, ['BSD-3-Clause', 'Apache-2.0']);

      // Duplicate kinds collapse; the family-name rule wins over text.
      expect(catalog.fonts.first.kinds, ['OFL-1.1']);
      expect(catalog.fonts.first.entryCount, 2);
      expect(catalog.fonts.last.isFont, isTrue);
      expect(catalog.fonts.last.kinds, isEmpty);
    });

    test('search matches name or licence text, case-insensitively', () async {
      final catalog = await buildLicenseCatalog(const [
        LicenseEntryWithLineBreaks(['Delta'], _custom),
      ], fontFamilies: const {});
      final p = catalog.packages.single;
      expect(p.matches('delt'), isTrue);
      expect(p.nameMatches('zebra'), isFalse);
      expect(p.matches('zebra'), isTrue);
      expect(p.matches('giraffe'), isFalse);
    });

    test('reads the registry stream', () async {
      _registerFakes();
      final catalog = await loadLicenseCatalog(fontFamilies: {'Lora'});
      expect(catalog.packages.map((p) => p.name), [
        'alpha_pkg',
        'beta_pkg',
        'delta_pkg',
        'gamma_pkg',
      ]);
      expect(catalog.fonts.map((p) => p.name), ['Lora', 'Mystery Sans']);
    });
  });

  group('LicensesScreen', () {
    testWidgets('shows a loading state, then fonts and packages', (
      tester,
    ) async {
      final gate = Completer<void>();
      LicenseRegistry.addLicense(() async* {
        await gate.future;
        yield const LicenseEntryWithLineBreaks(['alpha_pkg'], _mit);
      });
      await _pump(tester);
      expect(find.text('Gathering licenses…'), findsOneWidget);
      expect(find.text('alpha_pkg'), findsNothing);

      gate.complete();
      await _load(tester);
      expect(find.text('Gathering licenses…'), findsNothing);
      expect(find.text('alpha_pkg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('groups, counts and tags the registry', (tester) async {
      _registerFakes();
      await _pump(tester);

      expect(find.text('Licenses'), findsOneWidget);
      expect(find.text(kAppName), findsOneWidget);
      expect(find.text('Version $kAppVersion'), findsOneWidget);
      expect(find.text('4 packages'), findsOneWidget);
      expect(find.text('2 fonts'), findsOneWidget);
      expect(find.text('Fonts'), findsOneWidget);
      expect(find.text('Packages'), findsOneWidget);

      // Fonts come first, packages after.
      final loraY = tester.getTopLeft(find.text('Lora')).dy;
      final alphaY = tester.getTopLeft(find.text('alpha_pkg')).dy;
      expect(loraY, lessThan(alphaY));

      // alpha's two notices merged into one row, both kinds tagged.
      expect(find.text('alpha_pkg'), findsOneWidget);
      expect(find.text('2 licenses'), findsOneWidget);
      expect(find.text('MIT · Apache-2.0'), findsOneWidget);
      expect(find.text('BSD-3-Clause'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(find.text('OFL-1.1'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('search filters by name, then by licence text', (tester) async {
      _registerFakes();
      await _pump(tester);

      await tester.enterText(find.byType(TextField), 'BETA');
      await tester.pump();
      expect(find.text('beta_pkg'), findsOneWidget);
      expect(find.text('alpha_pkg'), findsNothing);
      expect(find.text('Lora'), findsNothing);
      expect(find.text('Fonts'), findsNothing);

      // A phrase only in delta's licence text.
      await tester.enterText(find.byType(TextField), 'zebra keeper');
      await tester.pump();
      expect(find.text('delta_pkg'), findsOneWidget);
      expect(find.text('Matches in license text'), findsOneWidget);
      expect(find.text('beta_pkg'), findsNothing);

      // Text search reaches fonts too.
      await tester.enterText(find.byType(TextField), 'open font license');
      await tester.pump();
      expect(find.text('Lora'), findsOneWidget);
      expect(find.text('Mystery Sans'), findsOneWidget);
      expect(find.text('Packages'), findsNothing);
    });

    testWidgets('shows an empty state, and clearing brings rows back', (
      tester,
    ) async {
      _registerFakes();
      await _pump(tester);

      await tester.enterText(find.byType(TextField), 'nothing-like-this');
      await tester.pump();
      expect(find.text('No matches'), findsOneWidget);
      expect(find.textContaining('nothing-like-this'), findsWidgets);
      expect(find.text('alpha_pkg'), findsNothing);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(find.text('No matches'), findsNothing);
      expect(find.text('alpha_pkg'), findsOneWidget);
    });

    testWidgets('an empty registry says so', (tester) async {
      await _pump(tester);
      expect(find.text('No licenses are registered.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a row opens the detail with the licence text', (tester) async {
      _registerFakes();
      await _pump(tester);

      await tester.tap(find.text('alpha_pkg'));
      await _settleRoute(tester);

      expect(find.byType(LicenseDetailScreen), findsOneWidget);
      expect(find.text('MIT · Apache-2.0 · 2 licenses'), findsOneWidget);
      expect(find.text('License 1 of 2'), findsOneWidget);
      expect(
        find.textContaining('Permission is hereby granted'),
        findsOneWidget,
      );
      expect(find.byType(SelectionArea), findsNWidgets(2));

      // The Apache header lines are centred by LicenseEntryWithLineBreaks.
      final centred = tester.widget<Text>(
        find.textContaining('Apache License', skipOffstage: false),
      );
      expect(centred.textAlign, TextAlign.center);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a font detail shows a specimen and its notice', (
      tester,
    ) async {
      _registerFakes();
      await _pump(tester, theme: KaTheme.obsidian);

      await tester.tap(find.text('Lora'));
      await _settleRoute(tester);
      expect(
        find.text('The quick brown fox jumps over the lazy dog.'),
        findsOneWidget,
      );
      expect(find.textContaining('SIL Open Font License'), findsOneWidget);
      expect(find.text('License 1 of 2'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lays out at 1.3x text in Turkish, right-to-left safe', (
      tester,
    ) async {
      _registerFakes();
      await _pump(
        tester,
        theme: KaTheme.velocity,
        locale: const Locale('tr'),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        ),
      );
      expect(find.text('Paketlerde ve lisans metninde ara'), findsOneWidget);
      expect(find.text('4 paket'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Settings › About › Licenses opens the custom screen', (
    tester,
  ) async {
    _registerFakes();
    await _pump(
      tester,
      home: const SettingsCategoryScreen(category: SettingsCategory.about),
    );
    await tester.tap(find.text('Licenses'));
    await _settleRoute(tester);
    expect(find.byType(LicensesScreen), findsOneWidget);
    expect(find.byType(LicensePage), findsNothing);
    expect(find.text('alpha_pkg'), findsOneWidget);
  });
}
