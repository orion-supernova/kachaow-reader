import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/neural_voices.dart';

/// Every downloadable voice must ship a preview clip: the whole point is to
/// audition a voice *before* paying for a ~64MB download, so a catalog entry
/// added without a clip would leave a dead play button. Clips live in
/// `assets/voice_samples/<id>.wav` and are rendered from the voice's own
/// model (see the plan) — a synthesized preview is impossible before the
/// model is on disk.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every catalog voice has a bundled sample clip', () async {
    for (final voice in kNeuralVoiceCatalog) {
      final key = 'assets/voice_samples/${voice.id}.wav';
      final data = await rootBundle.load(key);
      expect(
        data.lengthInBytes,
        greaterThan(1000),
        reason: '$key should be a real clip, not a stub',
      );
    }
  });

  test('catalog ids are unique and locale-tagged', () {
    final ids = kNeuralVoiceCatalog.map((v) => v.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final voice in kNeuralVoiceCatalog) {
      expect(voice.localeCode, isNotEmpty);
      expect(voice.archiveUrl, startsWith('https://'));
    }
  });
}
