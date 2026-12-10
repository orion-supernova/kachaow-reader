import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/audio/sonic_engine.dart';
import 'package:kachaow_reader/models/app_settings.dart';

/// The audio device must only be held when something will actually play.
///
/// SoLoud starts a CoreAudio output unit on init and keeps it running, and on
/// iOS a running output unit is what tells the system the app is playing. The
/// reader used to initialize the engine unconditionally, for every mode, and
/// never tear it down — so the lock-screen button read "playing" from the
/// moment a book opened, before any narration had ever started, and no
/// playback-rate value could override it.
void main() {
  group('needsSonicEngine', () {
    test('silent config: nothing to play, so hold nothing', () {
      expect(
        needsSonicEngine(
          const AppSettings(clicksEnabled: false, noiseType: NoiseType.off),
        ),
        isFalse,
      );
    });

    test('audio mode with clicks on still needs nothing: narration would be '
        'clicked over, and the device must stay free', () {
      expect(
        needsSonicEngine(
          const AppSettings(
            readingMode: ReaderMode.audio,
            clicksEnabled: true,
            noiseType: NoiseType.off,
          ),
        ),
        isFalse,
      );
    });

    test('clicks in a flash mode need the engine', () {
      expect(
        needsSonicEngine(
          const AppSettings(
            readingMode: ReaderMode.kaChaow,
            clicksEnabled: true,
            noiseType: NoiseType.off,
          ),
        ),
        isTrue,
      );
    });

    test('the noise bed needs the engine in every mode, audio included', () {
      for (final mode in ReaderMode.values) {
        expect(
          needsSonicEngine(
            AppSettings(
              readingMode: mode,
              clicksEnabled: false,
              noiseType: NoiseType.pink,
            ),
          ),
          isTrue,
          reason: 'noise must keep playing in $mode',
        );
      }
    });
  });

  group('SonicEngine lifecycle', () {
    // There is no audio backend under `flutter test`, so this only checks
    // that overlapping acquire/release calls settle cleanly, in order.
    test('release racing an in-flight init completes after it', () async {
      final engine = SonicEngine();
      final events = <String>[];
      final a = engine.ensureInitialized().then((_) => events.add('init a'));
      final b = engine.ensureInitialized().then((_) => events.add('init b'));
      final r = engine.release().then((_) => events.add('released'));
      await Future.wait([a, b, r]);
      expect(events.last, 'released');
      await engine.dispose();
    });
  });
}
