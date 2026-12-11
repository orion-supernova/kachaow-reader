// The story the store screenshots tell, frame by frame: which real app
// surface is on screen, how it is reached, and its caption in EN and TR.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/goals/celebration.dart';
import 'package:kachaow_reader/features/goals/celebration_screen.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

import 'marketing_kit.dart';

class Caption {
  const Caption(this.headline, this.subline);
  final String headline;
  final String subline;
}

class Scene {
  const Scene({
    required this.id,
    required this.theme,
    required this.en,
    required this.tr,
    required this.run,
  });

  final String id;
  final KaThemeId theme;
  final Caption en;
  final Caption tr;

  /// Boots the app and brings the surface on screen.
  final Future<void> Function(WidgetTester tester, Device d, String locale) run;

  Caption caption(String locale) => locale == 'tr' ? tr : en;
  bool get dark => theme != KaThemeId.atelier;
}

AppSettings Function(AppSettings) mode(
  ReaderMode m, {
  KaChaowStyle style = KaChaowStyle.word,
  PageTurnStyle turn = PageTurnStyle.curl,
  int wpm = 300,
}) =>
    (s) => s.copyWith(
      readingMode: m,
      kaChaowStyle: style,
      pageTurnStyle: turn,
      targetWpm: wpm,
    );

Future<void> openReader(
  WidgetTester tester,
  Device d,
  String locale, {
  required KaThemeId theme,
  required AppSettings Function(AppSettings) tweak,
  required int Function(Content c, List tokens) at,
}) async {
  final c = Content(locale);
  await bootApp(
    tester,
    device: d,
    locale: locale,
    theme: theme,
    tweak: tweak,
    at: (t) => at(c, t),
    home: (book) => ReaderScreen(book: book),
  );
}

int heroAt(Content c, List t) {
  final (w, n) = c.heroWord;
  return tokenIndex(t.cast(), w, nth: n);
}

int chapterAt(Content c, List t) {
  final (w, n) = c.chapterWord;
  final tokens = t.cast<Token>();
  var i = tokenIndex(tokens, w, nth: n, heading: true);
  // Back up to the first word of that heading.
  while (i > 0 &&
      tokens[i - 1].isHeading &&
      tokens[i - 1].paragraphIndex == tokens[i].paragraphIndex) {
    i--;
  }
  return i;
}

Celebration goalCelebration(String locale) {
  final now = DateTime.now();
  return Celebration(
    kind: CelebrationKind.dailyGoal,
    dayKey: StatsRepository.dayKeyOf(now),
    at: now,
    minutes: 24,
    goalMinutes: 20,
    streak: 5,
    bookId: 'b0',
    bookTitle: Content(locale).sampleTitle,
  );
}

Offset centre(Device d) => Offset(d.screen.width / 2, d.screen.height * 0.45);

final scenes = <Scene>[
  Scene(
    id: '01_kachaow',
    theme: KaThemeId.obsidian,
    en: const Caption(
      'One word. Full focus.',
      'Ka-Chaow flashes each word on a red focus letter, so your eyes stay still.',
    ),
    tr: const Caption(
      'Tek kelime, tam odak.',
      'Kelimeler tek tek, kırmızı bir odak harfiyle gelir. Gözlerin sabit kalır, sen sadece okursun.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.obsidian,
        tweak: mode(ReaderMode.kaChaow, wpm: 450),
        at: heroAt,
      );
    },
  ),
  Scene(
    id: '02_modes',
    theme: KaThemeId.atelier,
    en: const Caption(
      'Four ways to read.',
      'Read, Listen, Guided or Ka-Chaow. Switch any time and keep your place.',
    ),
    tr: const Caption(
      'Nasıl istersen öyle oku.',
      'Oku, Dinle, Rehberli ya da Ka-Chaow. Modu değiştirsen de kaldığın yer kaybolmaz.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.atelier,
        tweak: mode(ReaderMode.kaChaow, wpm: 450),
        at: heroAt,
      );
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
      await settle(tester, 8);
    },
  ),
  Scene(
    id: '03_guided',
    theme: KaThemeId.obsidian,
    en: const Caption(
      'Let the page lead.',
      'Guided mode lights up the text at your pace and turns the page for you.',
    ),
    tr: const Caption(
      'Bırak, sayfa yol göstersin.',
      'Rehberli modda vurgu senin hızınla ilerler, sayfayı da kendisi çevirir.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.obsidian,
        tweak: mode(ReaderMode.kaChaow, style: KaChaowStyle.book, wpm: 320),
        at: chapterAt,
      );
      await tester.tapAt(centre(d));
      for (var i = 0; i < 70; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
  ),
  Scene(
    id: '04_read',
    theme: KaThemeId.atelier,
    en: const Caption(
      'Reads like paper.',
      'Page curl or scroll, careful hyphenation and calm themes for long reading.',
    ),
    tr: const Caption(
      'Kâğıt gibi sayfalar.',
      'Sayfa çevirerek ya da kaydırarak oku. Özenli heceleme ve uzun okumalara uygun sakin temalar.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.atelier,
        tweak: (s) => mode(ReaderMode.normal)(
          s,
        ).copyWith(bookHyphenation: BookHyphenation.on, bookJustify: true),
        at: chapterAt,
      );
      await tester.tapAt(centre(d));
      await settle(tester, 8);
    },
  ),
  Scene(
    id: '05_listen',
    theme: KaThemeId.obsidian,
    en: const Caption(
      'Listen along.',
      'Voices read aloud while the text follows. Change speed live, set a sleep timer.',
    ),
    tr: const Caption(
      'Dinleyerek oku.',
      'Kitap sesli okunurken metin de ekranda akar. Hızı anında ayarla, uyku zamanlayıcısı kur.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.obsidian,
        tweak: mode(ReaderMode.audio, wpm: 220),
        at: (c, t) => heroAt(c, t) - 6,
      );
    },
  ),
  Scene(
    id: '06_typography',
    theme: KaThemeId.atelier,
    en: const Caption(
      'Make it yours.',
      'Fonts, size, spacing, margins and page themes, previewed live.',
    ),
    tr: const Caption(
      'Sayfanı kendine göre ayarla.',
      'Yazı tipi, boyut, satır aralığı, kenar boşlukları, sayfa temaları. Değişikliği anında gör.',
    ),
    run: (tester, d, locale) async {
      await openReader(
        tester,
        d,
        locale,
        theme: KaThemeId.atelier,
        tweak: (s) =>
            mode(ReaderMode.normal)(s).copyWith(pageTheme: PageThemeId.ivory),
        at: chapterAt,
      );
      showAppearanceSheet(
        tester.element(find.byType(ReaderScreen)),
        readMode: true,
      );
      await settle(tester, 12);
      await tester.dragFrom(
        Offset(24, d.screen.height * 0.8),
        Offset(0, -d.screen.height * 0.26),
      );
      await settle(tester, 8);
    },
  ),
  Scene(
    id: '07_goals',
    theme: KaThemeId.obsidian,
    en: const Caption(
      'Build a reading habit.',
      'Set a daily goal, keep your streak alive and celebrate every win.',
    ),
    tr: const Caption(
      'Okumayı alışkanlık yap.',
      'Günlük hedefini koy, serini bozma, her başarını kutla.',
    ),
    run: (tester, d, locale) async {
      await bootApp(
        tester,
        device: d,
        locale: locale,
        theme: KaThemeId.obsidian,
        todayMinutes: 24,
        home: (_) => CelebrationScreen(celebration: goalCelebration(locale)),
      );
      for (var i = 0; i < 34; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    },
  ),
  Scene(
    id: '08_library',
    theme: KaThemeId.atelier,
    en: const Caption(
      'Bring any book.',
      'EPUB, PDF, DOCX, TXT, Markdown, MOBI and more, cleaned up for comfortable reading.',
    ),
    tr: const Caption(
      'Tüm kitapların tek yerde.',
      'EPUB, PDF, DOCX, TXT, MOBI ve dahası. Hepsi rahat okunacak şekilde düzenlenir.',
    ),
    run: (tester, d, locale) async {
      await bootApp(
        tester,
        device: d,
        locale: locale,
        theme: KaThemeId.atelier,
        shelf: true,
        home: (_) => const HomeShell(),
      );
      await settle(tester, 10);
    },
  ),
];
