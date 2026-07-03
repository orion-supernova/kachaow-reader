import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/audio/wav.dart';

void main() {
  // The audio itself can't be heard in CI, but the containers must be
  // structurally valid 16-bit mono PCM WAVs or SoLoud rejects them.
  void expectValidWav(List<int> bytes) {
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(bytes.sublist(12, 16)), 'fmt ');
    // audioFormat (1 = PCM), numChannels (1 = mono), bitsPerSample (16)
    expect(bytes[20] | (bytes[21] << 8), 1);
    expect(bytes[22] | (bytes[23] << 8), 1);
    expect(bytes[34] | (bytes[35] << 8), 16);
    expect(String.fromCharCodes(bytes.sublist(36, 40)), 'data');
    // File length matches the declared data chunk.
    final dataLen =
        bytes[40] | (bytes[41] << 8) | (bytes[42] << 16) | (bytes[43] << 24);
    expect(bytes.length, 44 + dataLen);
  }

  test('click is a short valid WAV', () {
    final wav = WavSynth.click();
    expectValidWav(wav);
    expect(wav.length, greaterThan(44));
  });

  test('noise loops are valid WAVs of the requested length', () {
    for (final wav in [
      WavSynth.whiteNoise(seconds: 1),
      WavSynth.pinkNoise(seconds: 1),
      WavSynth.brownNoise(seconds: 1),
    ]) {
      expectValidWav(wav);
      // 1 second, 44100 Hz, 16-bit mono → 88200 data bytes + 44 header.
      expect(wav.length, 44 + 44100 * 2);
    }
  });

  test('noise generation is deterministic for a given seed', () {
    expect(
      WavSynth.whiteNoise(seconds: 1, seed: 5),
      WavSynth.whiteNoise(seconds: 1, seed: 5),
    );
  });
}
