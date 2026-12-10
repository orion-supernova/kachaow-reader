import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Languages Supertonic 3 speaks (passed per call as `extra.lang`).
const List<String> kSupertonic3Languages = [
  'en', 'ko', 'ja', 'ar', 'bg', 'cs', 'da', 'de', 'el', 'es', 'et', //
  'fi', 'fr', 'hi', 'hr', 'hu', 'id', 'it', 'lt', 'lv', 'nl', 'pl', //
  'pt', 'ro', 'ru', 'sk', 'sl', 'sv', 'tr', 'uk', 'vi',
];

/// Model families the local engine can run through sherpa-onnx.
enum SherpaFamily { vits, kokoro, supertonic }

/// Everything needed to load one on-device model and pick a speaker in it.
/// Paths are absolute and resolved at runtime (never persisted).
@immutable
class SherpaModelSpec {
  const SherpaModelSpec({
    required this.family,
    required this.files,
    this.sid = 0,
    this.lang,
    this.numSteps = 5,
  });

  /// Piper voice: `<id>.onnx`, `tokens.txt`, `espeak-ng-data/`.
  factory SherpaModelSpec.vits(String modelDir, String voiceId) =>
      SherpaModelSpec(
        family: SherpaFamily.vits,
        files: {
          'model': '$modelDir/$voiceId.onnx',
          'tokens': '$modelDir/tokens.txt',
          'dataDir': '$modelDir/espeak-ng-data',
        },
      );

  final SherpaFamily family;

  /// Family-specific file paths (see the isolate's `load`).
  final Map<String, String> files;

  /// Speaker id inside a multi-speaker model.
  final int sid;

  /// Language for multilingual models (Supertonic: 'en', 'tr', ...).
  final String? lang;

  /// Flow-matching steps (Supertonic): quality vs. speed.
  final int numSteps;

  /// Identity of the loaded model: same key = no reload when only the
  /// speaker or language changes.
  String get loadKey {
    final keys = files.keys.toList()..sort();
    return '${family.name}|${[for (final k in keys) '$k=${files[k]}'].join('|')}';
  }

  Map<String, Object?> toMessage() => {'family': family.name, 'files': files};

  @override
  bool operator ==(Object other) =>
      other is SherpaModelSpec &&
      other.loadKey == loadKey &&
      other.sid == sid &&
      other.lang == lang &&
      other.numSteps == numSteps;

  @override
  int get hashCode => Object.hash(loadKey, sid, lang, numSteps);
}

/// Handle to a long-lived synthesis isolate. sherpa-onnx FFI objects can't
/// cross isolates, so the model lives its whole life on the other side and
/// only paths/text go in and Float32List samples come out. One model is
/// loaded at a time (swapping frees the previous one), which matters with
/// the ~120 MB Advanced models.
class SherpaTtsIsolate {
  SherpaTtsIsolate._(this._commands);

  final SendPort _commands;

  static Future<SherpaTtsIsolate> spawn() async {
    final ready = ReceivePort();
    await Isolate.spawn(
      _ttsIsolateMain,
      ready.sendPort,
      debugName: 'neural-tts',
    );
    final commands = await ready.first as SendPort;
    return SherpaTtsIsolate._(commands);
  }

  Future<Map<String, Object?>> _request(Map<String, Object?> message) async {
    final reply = ReceivePort();
    _commands.send({...message, 'reply': reply.sendPort});
    final raw = await reply.first as Map<Object?, Object?>;
    final response = raw.cast<String, Object?>();
    if (response['ok'] != true) {
      throw StateError('neural tts isolate: ${response['error']}');
    }
    return response;
  }

  /// Loads (or swaps to) [spec]'s model; a no-op on the isolate side when
  /// the same model is already loaded.
  Future<void> load(SherpaModelSpec spec) =>
      _request({'cmd': 'load', ...spec.toMessage()});

  Future<({Float32List samples, int sampleRate})> generate({
    required String text,
    required double speed,
    int sid = 0,
    String? lang,
    int numSteps = 5,
  }) async {
    final response = await _request({
      'cmd': 'generate',
      'text': text,
      'speed': speed,
      'sid': sid,
      'lang': ?lang,
      'numSteps': numSteps,
    });
    return (
      samples: response['samples'] as Float32List,
      sampleRate: response['sampleRate'] as int,
    );
  }

  void dispose() => _commands.send({'cmd': 'dispose'});
}

sherpa.OfflineTtsModelConfig _modelConfig(
  String family,
  Map<String, String> f,
) {
  // Two threads: fast enough on A15+ while leaving cores for the UI.
  const threads = 2;
  switch (family) {
    case 'kokoro':
      return sherpa.OfflineTtsModelConfig(
        kokoro: sherpa.OfflineTtsKokoroModelConfig(
          model: f['model']!,
          voices: f['voices']!,
          tokens: f['tokens']!,
          dataDir: f['dataDir']!,
          lexicon: f['lexicon'] ?? '',
          dictDir: f['dictDir'] ?? '',
          lang: f['lang'] ?? '',
        ),
        numThreads: threads,
        debug: false,
      );
    case 'supertonic':
      return sherpa.OfflineTtsModelConfig(
        supertonic: sherpa.OfflineTtsSupertonicModelConfig(
          durationPredictor: f['durationPredictor']!,
          textEncoder: f['textEncoder']!,
          vectorEstimator: f['vectorEstimator']!,
          vocoder: f['vocoder']!,
          ttsJson: f['ttsJson']!,
          unicodeIndexer: f['unicodeIndexer']!,
          voiceStyle: f['voiceStyle']!,
        ),
        numThreads: threads,
        debug: false,
      );
    default:
      return sherpa.OfflineTtsModelConfig(
        vits: sherpa.OfflineTtsVitsModelConfig(
          model: f['model']!,
          tokens: f['tokens']!,
          dataDir: f['dataDir']!,
        ),
        numThreads: threads,
        debug: false,
      );
  }
}

/// Entry point of the synthesis isolate. Protocol: maps with a 'cmd' key
/// ('load' | 'generate' | 'dispose') and a 'reply' SendPort; replies are
/// {'ok': true, ...} or {'ok': false, 'error': String}.
void _ttsIsolateMain(SendPort ready) {
  final port = ReceivePort();
  ready.send(port.sendPort);

  var bindingsReady = false;
  sherpa.OfflineTts? tts;
  String? loadedKey;

  port.listen((Object? message) {
    final msg = (message as Map<Object?, Object?>).cast<String, Object?>();
    final reply = msg['reply'] as SendPort?;
    try {
      switch (msg['cmd']) {
        case 'load':
          if (!bindingsReady) {
            sherpa.initBindings();
            bindingsReady = true;
          }
          final family = msg['family'] as String;
          final files = (msg['files'] as Map).cast<String, String>();
          final key = SherpaModelSpec(
            family: SherpaFamily.values.byName(family),
            files: files,
          ).loadKey;
          if (loadedKey != key) {
            tts?.free();
            tts = null;
            loadedKey = null;
            tts = sherpa.OfflineTts(
              sherpa.OfflineTtsConfig(model: _modelConfig(family, files)),
            );
            loadedKey = key;
          }
          reply?.send({'ok': true});
        case 'generate':
          final engine = tts;
          if (engine == null) {
            throw StateError('generate before load');
          }
          final lang = msg['lang'] as String?;
          final audio = engine.generateWithConfig(
            text: msg['text'] as String,
            config: sherpa.OfflineTtsGenerationConfig(
              sid: msg['sid'] as int? ?? 0,
              speed: msg['speed'] as double,
              numSteps: msg['numSteps'] as int? ?? 5,
              extra: {'lang': ?lang},
            ),
          );
          reply?.send({
            'ok': true,
            'samples': audio.samples,
            'sampleRate': audio.sampleRate,
          });
        case 'dispose':
          tts?.free();
          tts = null;
          loadedKey = null;
          port.close();
          reply?.send({'ok': true});
        default:
          throw StateError('unknown command ${msg['cmd']}');
      }
    } catch (e) {
      reply?.send({'ok': false, 'error': '$e'});
    }
  });
}
