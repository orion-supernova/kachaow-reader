import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/models/app_settings.dart';

/// The settings blob survives every historical shape of the reading-mode
/// fields: flashWord/flashSentence (pre-kaChaow), bookGuided (pre style),
/// and kaChaowGranularity (the style's former key).
void main() {
  AppSettings decode(Map<String, Object?> json) =>
      AppSettings.fromJson(json);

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
}
