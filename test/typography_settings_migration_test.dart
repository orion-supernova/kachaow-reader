import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/book_typography.dart';
import 'package:kachaow_reader/models/app_settings.dart';

/// Reading fonts, page themes and the finer typography (ty3) load from
/// every older settings blob, survive a save and load, and never let a bad
/// stored value through.
void main() {
  AppSettings decode(Map<String, Object?> json) => AppSettings.fromJson(json);

  group('older blobs', () {
    for (final version in [1, 2, 3, 4]) {
      test('a v$version blob gets the "as before" typography', () {
        final s = decode({
          'schemaVersion': version,
          'readingFont': 'serif',
          'bookFontSize': 21,
          'bookLineHeight': 1.6,
          'bookJustify': true,
        });
        expect(s.readingFont, ReadingFont.serif);
        expect(s.pageTheme, PageThemeId.auto);
        expect(s.bookLetterSpacing, 0);
        expect(s.bookWordSpacing, 0);
        expect(s.bookParagraphSpacing, kDefaultParagraphSpacing);
        expect(s.bookIndent, BookIndent.none);
        expect(s.bookWeight, BookWeight.regular);
        expect(s.bookFontSize, 21);
        expect(s.bookJustify, isTrue);
      });
    }

    test('the paragraph gap the book surfaces always used is unchanged', () {
      // Before it was a setting, the paged gap was 0.7 em.
      const s = AppSettings();
      expect(s.bookParagraphSpacing, 0.7);
      expect(bookTileBase(s), 6.0);
    });

    test('the three original fonts keep their stored names', () {
      for (final name in ['serif', 'sans', 'openDyslexic']) {
        expect(decode({'readingFont': name}).readingFont.name, name);
      }
    });
  });

  group('round-trip', () {
    test('every reading font', () {
      for (final f in ReadingFont.values) {
        final s = AppSettings.decode(AppSettings(readingFont: f).encode());
        expect(s.readingFont, f);
      }
    });

    test('every page theme, spacing, indent and weight', () {
      for (final t in PageThemeId.values) {
        final original = const AppSettings().copyWith(
          pageTheme: t,
          bookLetterSpacing: 0.04,
          bookWordSpacing: 0.15,
          bookParagraphSpacing: 1.3,
          bookIndent: BookIndent.small,
          bookWeight: BookWeight.bold,
          bookFontSize: 46,
        );
        final s = AppSettings.decode(original.encode());
        expect(s.pageTheme, t);
        expect(s.bookLetterSpacing, 0.04);
        expect(s.bookWordSpacing, 0.15);
        expect(s.bookParagraphSpacing, 1.3);
        expect(s.bookIndent, BookIndent.small);
        expect(s.bookWeight, BookWeight.bold);
        expect(s.bookFontSize, 46, reason: 'sizes past 40 now stick');
      }
    });
  });

  group('junk falls back safely', () {
    test('unknown names fall back to the defaults', () {
      final s = decode({
        'readingFont': 'comicSans',
        'pageTheme': 'neon',
        'bookIndent': 'huge',
        'bookWeight': 'black',
      });
      expect(s.readingFont, ReadingFont.serif);
      expect(s.pageTheme, PageThemeId.auto);
      expect(s.bookIndent, BookIndent.none);
      expect(s.bookWeight, BookWeight.regular);
    });

    test('wrong types fall back, out-of-range values clamp', () {
      final wrong = decode({
        'pageTheme': 3,
        'bookLetterSpacing': 'wide',
        'bookWordSpacing': true,
        'bookParagraphSpacing': null,
      });
      expect(wrong.pageTheme, PageThemeId.auto);
      expect(wrong.bookLetterSpacing, 0);
      expect(wrong.bookWordSpacing, 0);
      expect(wrong.bookParagraphSpacing, kDefaultParagraphSpacing);

      final wild = decode({
        'bookLetterSpacing': 9,
        'bookWordSpacing': -4,
        'bookParagraphSpacing': 50,
        'bookFontSize': 4,
      });
      expect(wild.bookLetterSpacing, kMaxLetterSpacing);
      expect(wild.bookWordSpacing, kMinWordSpacing);
      expect(wild.bookParagraphSpacing, kMaxParagraphSpacing);
      expect(wild.bookFontSize, kMinBookFontSize);
    });

    test('a corrupt blob still opens with defaults', () {
      final s = AppSettings.decode('{"pageTheme": ');
      expect(s.pageTheme, PageThemeId.auto);
      expect(s.readingFont, ReadingFont.serif);
    });
  });
}
