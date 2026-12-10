import 'dart:ui' show Size;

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
      // The book text range is 12–48 (wide enough for low vision).
      expect(wild.bookFontSize, kMaxBookFontSize);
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

  group('lastPagedTurnStyle', () {
    test('defaults to curl and round-trips', () {
      expect(decode({}).lastPagedTurnStyle, PageTurnStyle.curl);
      const original = AppSettings(
        pageTurnStyle: PageTurnStyle.scroll,
        lastPagedTurnStyle: PageTurnStyle.fade,
      );
      final s = AppSettings.decode(original.encode());
      expect(s.pageTurnStyle, PageTurnStyle.scroll);
      expect(s.lastPagedTurnStyle, PageTurnStyle.fade);
      expect(
        original.copyWith(lastPagedTurnStyle: PageTurnStyle.slide)
            .lastPagedTurnStyle,
        PageTurnStyle.slide,
      );
    });

    test('is never scroll and survives junk', () {
      expect(
        decode({'lastPagedTurnStyle': 'scroll'}).lastPagedTurnStyle,
        PageTurnStyle.curl,
      );
      expect(
        decode({'lastPagedTurnStyle': 'warp'}).lastPagedTurnStyle,
        PageTurnStyle.curl,
      );
    });
  });

  group('v4 reader light and spreads', () {
    test('a v3 blob keeps its lookback and gets the new defaults', () {
      final s = decode({
        'schemaVersion': 3,
        'lookbackWords': 4,
        'bookFontSize': 21.0,
      });
      // The v1→v2 reset must not fire for every older-than-current blob.
      expect(s.lookbackWords, 4);
      expect(s.bookFontSize, 21);
      expect(s.pageSpread, PageSpread.auto);
      expect(s.readerDim, 0);
      expect(s.warmLight, 0);
      expect(s.autoWarm, isFalse);
    });

    test('the new settings round-trip and stamp version 4', () {
      const original = AppSettings(
        pageSpread: PageSpread.double,
        readerDim: 0.35,
        warmLight: 0.6,
        autoWarm: true,
      );
      final json = original.toJson();
      expect(json['schemaVersion'], 4);
      final restored = AppSettings.decode(original.encode());
      expect(restored.pageSpread, PageSpread.double);
      expect(restored.readerDim, 0.35);
      expect(restored.warmLight, 0.6);
      expect(restored.autoWarm, isTrue);
    });

    test('out-of-range light values are clamped, bad enums fall back', () {
      final s = decode({
        'schemaVersion': 4,
        'readerDim': 0.95,
        'warmLight': -1,
        'pageSpread': 'triple',
      });
      expect(s.readerDim, kMaxReaderDim);
      expect(s.warmLight, 0);
      expect(s.pageSpread, PageSpread.auto);
    });

    test('auto spread: landscape and at least 900pt wide', () {
      expect(showsSpread(PageSpread.auto, const Size(1366, 1024)), isTrue);
      expect(showsSpread(PageSpread.auto, const Size(1024, 1366)), isFalse);
      expect(showsSpread(PageSpread.auto, const Size(844, 390)), isFalse);
      expect(showsSpread(PageSpread.single, const Size(1366, 1024)), isFalse);
      expect(showsSpread(PageSpread.double, const Size(390, 844)), isTrue);
    });
  });

  group('reader chrome fields', () {
    test('absent keys: curl to restore, hint not yet shown', () {
      final s = decode({'pageTurnStyle': 'scroll'});
      expect(s.pageTurnStyle, PageTurnStyle.scroll);
      expect(s.lastPagedTurnStyle, PageTurnStyle.curl);
      expect(s.fullscreenHintSeen, isFalse);
    });

    test('round-trip keeps the remembered paged turn and the hint flag', () {
      const original = AppSettings(
        pageTurnStyle: PageTurnStyle.scroll,
        lastPagedTurnStyle: PageTurnStyle.fade,
        fullscreenHintSeen: true,
      );
      final restored = AppSettings.decode(original.encode());
      expect(restored.pageTurnStyle, PageTurnStyle.scroll);
      expect(restored.lastPagedTurnStyle, PageTurnStyle.fade);
      expect(restored.fullscreenHintSeen, isTrue);
    });

    test('a stored scroll is never the paged turn to restore', () {
      final s = decode({'lastPagedTurnStyle': 'scroll'});
      expect(s.lastPagedTurnStyle, PageTurnStyle.curl);
    });
  });
}
