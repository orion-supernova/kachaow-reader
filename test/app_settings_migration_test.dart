import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/models/app_settings.dart';

/// The settings blob survives every historical shape of the reading-mode
/// fields: flashWord/flashSentence (pre-kaChaow), bookGuided (pre style),
/// and kaChaowGranularity (the style's former key).
void main() {
  AppSettings decode(Map<String, Object?> json) => AppSettings.fromJson(json);

  test('legacy flashWord becomes kaChaow · word', () {
    final s = decode({'readingMode': 'flashWord'});
    expect(s.readingMode, ReaderMode.kaChaow);
    expect(s.kaChaowStyle, KaChaowStyle.word);
  });

  test('legacy flashSentence becomes kaChaow · sentence', () {
    final s = decode({'readingMode': 'flashSentence'});
    expect(s.readingMode, ReaderMode.kaChaow);
    expect(s.kaChaowStyle, KaChaowStyle.sentence);
  });

  test('legacy bookGuided becomes kaChaow · book', () {
    final s = decode({'readingMode': 'bookGuided'});
    expect(s.readingMode, ReaderMode.kaChaow);
    expect(s.kaChaowStyle, KaChaowStyle.book);
    expect(s.isGuidedBook, isTrue);
  });

  test('bookGuided wins over a stale granularity key', () {
    final s = decode({
      'readingMode': 'bookGuided',
      'kaChaowGranularity': 'sentence',
    });
    expect(s.kaChaowStyle, KaChaowStyle.book);
  });

  test('legacy kaChaowGranularity key maps onto kaChaowStyle', () {
    final s = decode({
      'readingMode': 'kaChaow',
      'kaChaowGranularity': 'sentence',
    });
    expect(s.readingMode, ReaderMode.kaChaow);
    expect(s.kaChaowStyle, KaChaowStyle.sentence);
  });

  test('current kaChaowStyle key round-trips', () {
    const original = AppSettings(
      readingMode: ReaderMode.kaChaow,
      kaChaowStyle: KaChaowStyle.book,
    );
    final restored = AppSettings.decode(original.encode());
    expect(restored.readingMode, ReaderMode.kaChaow);
    expect(restored.kaChaowStyle, KaChaowStyle.book);
  });

  test('empty json falls back to defaults', () {
    final s = decode({});
    expect(s.readingMode, ReaderMode.kaChaow);
    expect(s.kaChaowStyle, KaChaowStyle.word);
    expect(s.isGuidedBook, isFalse);
  });

  test('bookGranularity is untouched by the style migration', () {
    final s = decode({
      'readingMode': 'bookGuided',
      'bookGranularity': 'sentence',
    });
    expect(s.bookGranularity, HighlightGranularity.sentence);
  });

  group('v1 → v2: rewind on resume', () {
    test('rewind on resume is off by default', () {
      expect(const AppSettings().lookbackWords, 0);
    });

    test('an unversioned blob drops its inherited lookback to 0', () {
      final s = decode({'lookbackWords': 3, 'targetWpm': 400});
      expect(s.lookbackWords, 0);
      // Only lookbackWords is migrated — everything else is preserved.
      expect(s.targetWpm, 400);
    });

    test('a v2 blob keeps a deliberately chosen lookback', () {
      final s = decode({
        'schemaVersion': kSettingsSchemaVersion,
        'lookbackWords': 5,
      });
      expect(s.lookbackWords, 5);
    });

    test('choosing a lookback survives a save/load round-trip', () {
      final restored = AppSettings.decode(
        const AppSettings(lookbackWords: 4).encode(),
      );
      expect(restored.lookbackWords, 4);
    });
  });

  group('v3 book page settings', () {
    test('a v2 blob keeps the book text size it was showing', () {
      // Book text used to be 44% of the flash word size.
      final s = decode({'schemaVersion': 2, 'readingFontSize': 50.0});
      expect(s.bookFontSize, 22);
      expect(s.readingFontSize, 50);
    });

    test('a fresh install gets the defaults', () {
      final s = decode({});
      expect(s.bookFontSize, const AppSettings().bookFontSize);
      expect(s.pageTurnStyle, PageTurnStyle.curl);
      expect(s.lineGuideEnabled, isFalse);
    });

    test('new fields round-trip and are clamped', () {
      const original = AppSettings(
        pageTurnStyle: PageTurnStyle.fade,
        bookFontSize: 24,
        bookLineHeight: 1.8,
        bookMargin: 40,
        bookJustify: true,
        lineGuideEnabled: true,
        lineGuideLines: 3,
        lineGuideAutoPace: true,
        lineGuideDim: 0.7,
      );
      final s = AppSettings.decode(original.encode());
      expect(s.pageTurnStyle, PageTurnStyle.fade);
      expect(s.bookFontSize, 24);
      expect(s.bookLineHeight, 1.8);
      expect(s.bookMargin, 40);
      expect(s.bookJustify, isTrue);
      expect(s.lineGuideEnabled, isTrue);
      expect(s.lineGuideLines, 3);
      expect(s.lineGuideAutoPace, isTrue);
      expect(s.lineGuideDim, 0.7);

      final wild = decode({
        'schemaVersion': 3,
        'bookFontSize': 400,
        'lineGuideLines': 99,
        'lineGuideDim': 3,
        'pageTurnStyle': 'warp',
      });
      expect(wild.bookFontSize, 40);
      expect(wild.lineGuideLines, 5);
      expect(wild.lineGuideDim, 0.85);
      expect(wild.pageTurnStyle, PageTurnStyle.curl);
    });

    test('isPagedRead only in Read mode with a paged turn style', () {
      expect(
        const AppSettings(readingMode: ReaderMode.normal).isPagedRead,
        isTrue,
      );
      expect(
        const AppSettings(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.scroll,
        ).isPagedRead,
        isFalse,
      );
      expect(const AppSettings().isPagedRead, isFalse);
    });
  });
}
