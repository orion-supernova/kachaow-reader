import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/format/letter_case.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/styles/styles.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';

void main() {
  test('Turkish and Azerbaijani use the dotted capital İ', () {
    expect(upperCaseFor('istatistikler', 'tr'), 'İSTATİSTİKLER');
    expect(upperCaseFor('ılık ışık', 'tr'), 'ILIK IŞIK');
    expect(upperCaseFor('bilgi', 'az'), 'BİLGİ');
    expect(upperCaseFor('Görünüm ve İçerik', 'tr-TR'), 'GÖRÜNÜM VE İÇERİK');
    expect(upperCaseFor('bilgi', 'tr_TR'), 'BİLGİ');
  });

  test('other languages keep the usual rules', () {
    expect(upperCaseFor('reading list', 'en'), 'READING LIST');
    expect(upperCaseFor('reading list', null), 'READING LIST');
    expect(upperCaseFor('café', 'fr'), 'CAFÉ');
  });

  test('lower case pairs the same way', () {
    expect(lowerCaseFor('İSTANBUL IRMAK', 'tr'), 'istanbul ırmak');
    expect(lowerCaseFor('IRIS', 'en'), 'iris');
  });

  test('Turkish names are recognised by their letters', () {
    expect(looksTurkish('Ömer Seyfettin Şahin'), isTrue);
    expect(looksTurkish('Tevfik Fikret'), isFalse);
    expect(looksTurkish('Charles Dickens'), isFalse);
  });

  Future<void> pumpGroup(WidgetTester tester, Locale locale) =>
      tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Letterpress capitalises its labels (small caps).
          theme: buildThemeData(
            KaTheme.atelier.withStyle(KaStyles.of(KaStyle.letterpress)),
          ),
          home: const Scaffold(
            body: KaGroup(header: 'Bildirimler ve izinler', children: []),
          ),
        ),
      );

  testWidgets('shared section headers follow the app language', (
    tester,
  ) async {
    await pumpGroup(tester, const Locale('tr'));
    expect(find.text('BİLDİRİMLER VE İZİNLER'), findsOneWidget);
    await pumpGroup(tester, const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('BILDIRIMLER VE IZINLER'), findsOneWidget);
  });
}
