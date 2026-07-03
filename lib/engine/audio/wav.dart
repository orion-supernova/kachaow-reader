import 'dart:math' as math;
import 'dart:typed_data';

/// Procedural audio: a percussive click and white/pink/brown noise loops,
/// all synthesized to 16-bit mono WAV so nothing has to ship as an asset.
abstract final class WavSynth {
  static const int _sampleRate = 44100;

  /// A short exponentially-decaying tick, used as the RSVP transition
  /// click. Pitch is adjusted at playback time via play-speed.
  static Uint8List click() {
    const seconds = 0.045;
    final count = (seconds * _sampleRate).round();
    final samples = Float64List(count);
    const freq = 1180.0;
    const tau = 0.009;
    for (var i = 0; i < count; i++) {
      final t = i / _sampleRate;
      samples[i] = math.sin(2 * math.pi * freq * t) * math.exp(-t / tau) * 0.6;
    }
    return _encode(samples);
  }

  static Uint8List whiteNoise({double seconds = 2.0, int seed = 1}) {
    final count = (seconds * _sampleRate).round();
    final rng = math.Random(seed);
    final samples = Float64List(count);
    for (var i = 0; i < count; i++) {
      samples[i] = (rng.nextDouble() * 2 - 1) * 0.6;
    }
    return _encode(samples);
  }

  /// Pink noise via Paul Kellet's economy filter (−3 dB/octave).
  static Uint8List pinkNoise({double seconds = 2.0, int seed = 2}) {
    final count = (seconds * _sampleRate).round();
    final rng = math.Random(seed);
    final samples = Float64List(count);
    var b0 = 0.0, b1 = 0.0, b2 = 0.0;
    for (var i = 0; i < count; i++) {
      final white = rng.nextDouble() * 2 - 1;
      b0 = 0.99765 * b0 + white * 0.0990460;
      b1 = 0.96300 * b1 + white * 0.2965164;
      b2 = 0.57000 * b2 + white * 1.0526913;
      samples[i] = (b0 + b1 + b2 + white * 0.1848) * 0.18;
    }
    return _encode(samples);
  }

  /// Brown noise via a leaky integral of white noise (−6 dB/octave).
  static Uint8List brownNoise({double seconds = 2.0, int seed = 3}) {
    final count = (seconds * _sampleRate).round();
    final rng = math.Random(seed);
    final samples = Float64List(count);
    var last = 0.0;
    for (var i = 0; i < count; i++) {
      final white = rng.nextDouble() * 2 - 1;
      last = (last + 0.02 * white) / 1.02;
      samples[i] = last * 3.5;
    }
    return _encode(samples);
  }

  /// Wraps float samples [-1, 1] into a 16-bit PCM mono WAV container.
  static Uint8List _encode(Float64List samples) {
    final dataLength = samples.length * 2;
    final buffer = ByteData(44 + dataLength);
    var offset = 0;

    void writeString(String s) {
      for (final c in s.codeUnits) {
        buffer.setUint8(offset++, c);
      }
    }

    void writeU32(int v) {
      buffer.setUint32(offset, v, Endian.little);
      offset += 4;
    }

    void writeU16(int v) {
      buffer.setUint16(offset, v, Endian.little);
      offset += 2;
    }

    writeString('RIFF');
    writeU32(36 + dataLength);
    writeString('WAVE');
    writeString('fmt ');
    writeU32(16); // PCM chunk size
    writeU16(1); // PCM
    writeU16(1); // mono
    writeU32(_sampleRate);
    writeU32(_sampleRate * 2); // byte rate
    writeU16(2); // block align
    writeU16(16); // bits per sample
    writeString('data');
    writeU32(dataLength);

    for (final sample in samples) {
      final clamped = sample.clamp(-1.0, 1.0);
      buffer.setInt16(offset, (clamped * 32767).round(), Endian.little);
      offset += 2;
    }
    return buffer.buffer.asUint8List();
  }
}
