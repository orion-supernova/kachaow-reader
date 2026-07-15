import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';

/// A downloadable on-device Piper voice (VITS model run by sherpa-onnx).
class NeuralVoice {
  final String id; // e.g. 'en_US-amy-medium'
  final String name; // display name, e.g. 'Amy'
  final String localeCode; // 'en' | 'tr'
  final int sizeMb; // approximate download size for the UI
  final String archiveUrl; // tar.bz2 bundle

  const NeuralVoice({
    required this.id,
    required this.name,
    required this.localeCode,
    required this.sizeMb,
    required this.archiveUrl,
  });
}

// Catalog URLs follow the pattern:
// https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-<id>.tar.bz2
const List<NeuralVoice> kNeuralVoiceCatalog = [
  NeuralVoice(
    id: 'en_US-amy-medium',
    name: 'Amy',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_US-amy-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'en_US-lessac-medium',
    name: 'Lessac',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_US-lessac-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'en_GB-alba-medium',
    name: 'Alba',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_GB-alba-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'tr_TR-fahrettin-medium',
    name: 'Fahrettin',
    localeCode: 'tr',
    sizeMb: 64,
    archiveUrl: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-tr_TR-fahrettin-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'tr_TR-fettah-medium',
    name: 'Fettah',
    localeCode: 'tr',
    sizeMb: 64,
    archiveUrl: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-tr_TR-fettah-medium.tar.bz2',
  ),
];

NeuralVoice? neuralVoiceById(String id) {
  for (final v in kNeuralVoiceCatalog) {
    if (v.id == id) return v;
  }
  return null;
}

enum NeuralVoiceStatus { notDownloaded, downloading, ready, failed }

/// Owns the on-disk voice bundles: knows what is downloaded, downloads and
/// extracts new voices with progress, and resolves model directories.
///
/// Storage layout (all under the app-support dir, which iOS may relocate
/// between updates — so absolute paths are never persisted, only resolved
/// fresh at runtime; presence on disk IS the download state):
///
///   `<appSupport>/neural_voices/<id>/vits-piper-<id>/<id>.onnx`
///                                                   `tokens.txt`
///                                                   `espeak-ng-data/`
class NeuralVoiceStore extends ChangeNotifier {
  static const String _dirName = 'neural_voices';

  /// Resolved fresh each launch (never persisted); null until [init] ran.
  String? _rootPath;

  final Map<String, NeuralVoiceStatus> _status = {};
  final Map<String, double> _progress = {};
  final Map<String, String> _modelDirs = {};

  bool _initialized = false;

  /// Scans disk and marks every fully-extracted voice as ready.
  Future<void> init() async {
    try {
      final root = await _resolveRoot();
      for (final voice in kNeuralVoiceCatalog) {
        // Never demote an in-flight download; init may race a download
        // started right after provider creation.
        if (_status[voice.id] == NeuralVoiceStatus.downloading) continue;
        final modelDir = _findModelDir(root, voice.id);
        if (modelDir != null) {
          _modelDirs[voice.id] = modelDir;
          _status[voice.id] = NeuralVoiceStatus.ready;
        } else {
          _status[voice.id] = NeuralVoiceStatus.notDownloaded;
        }
      }
      _initialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('NeuralVoiceStore init failed: $e');
    }
  }

  bool get isInitialized => _initialized;

  NeuralVoiceStatus statusOf(String id) =>
      _status[id] ?? NeuralVoiceStatus.notDownloaded;

  /// 0..1 while downloading; 1 when ready, 0 otherwise.
  double progressOf(String id) {
    switch (statusOf(id)) {
      case NeuralVoiceStatus.downloading:
        return _progress[id] ?? 0.0;
      case NeuralVoiceStatus.ready:
        return 1.0;
      case NeuralVoiceStatus.notDownloaded:
      case NeuralVoiceStatus.failed:
        return 0.0;
    }
  }

  /// Absolute extracted model dir for a ready voice, else null. Resolved at
  /// runtime — safe against the iOS container moving between app updates.
  String? modelDirOf(String id) {
    if (statusOf(id) != NeuralVoiceStatus.ready) return null;
    return _modelDirs[id];
  }

  /// Downloads and extracts the voice bundle, reporting progress through
  /// [progressOf] + [notifyListeners]. A failed voice can be re-downloaded.
  Future<void> download(String id) async {
    final voice = neuralVoiceById(id);
    if (voice == null) {
      debugPrint('NeuralVoiceStore: unknown voice $id');
      return;
    }
    // Guard against concurrent downloads of the same voice.
    if (_status[id] == NeuralVoiceStatus.downloading) return;
    if (_status[id] == NeuralVoiceStatus.ready) return;

    _status[id] = NeuralVoiceStatus.downloading;
    _progress[id] = 0.0;
    notifyListeners();

    final root = await _resolveRoot();
    final partFile = File('$root/$id.tar.bz2.part');
    final voiceDir = Directory('$root/$id');

    try {
      await _downloadTo(voice.archiveUrl, partFile, (fraction) {
        _progress[id] = fraction;
        notifyListeners();
      });

      // Extraction of a ~64MB bz2 is CPU-heavy: do it all off the UI isolate.
      if (voiceDir.existsSync()) {
        voiceDir.deleteSync(recursive: true);
      }
      final archivePath = partFile.path;
      final destPath = voiceDir.path;
      await Isolate.run(() => _extractTarBz2(archivePath, destPath));
      if (partFile.existsSync()) partFile.deleteSync();

      final modelDir = _findModelDir(root, id);
      if (modelDir == null) {
        throw StateError('extracted bundle is missing $id.onnx');
      }
      _modelDirs[id] = modelDir;
      _progress[id] = 1.0;
      _status[id] = NeuralVoiceStatus.ready;
      notifyListeners();
    } catch (e) {
      debugPrint('NeuralVoiceStore download of $id failed: $e');
      _cleanup(partFile, voiceDir);
      _modelDirs.remove(id);
      _progress[id] = 0.0;
      _status[id] = NeuralVoiceStatus.failed;
      notifyListeners();
    }
  }

  Future<void> delete(String id) async {
    if (_status[id] == NeuralVoiceStatus.downloading) return;
    try {
      final root = await _resolveRoot();
      final voiceDir = Directory('$root/$id');
      if (voiceDir.existsSync()) {
        voiceDir.deleteSync(recursive: true);
      }
    } catch (e) {
      debugPrint('NeuralVoiceStore delete of $id failed: $e');
    }
    _modelDirs.remove(id);
    _progress[id] = 0.0;
    _status[id] = NeuralVoiceStatus.notDownloaded;
    notifyListeners();
  }

  Future<String> _resolveRoot() async {
    final cached = _rootPath;
    if (cached != null) return cached;
    final support = await getApplicationSupportDirectory();
    final root = Directory('${support.path}/$_dirName');
    if (!root.existsSync()) {
      root.createSync(recursive: true);
    }
    return _rootPath = root.path;
  }

  /// Streams [url] into [target], reporting 0..1 fractions (throttled to
  /// ~1% steps so listeners aren't hammered on every chunk).
  Future<void> _downloadTo(
    String url,
    File target,
    void Function(double fraction) onProgress,
  ) async {
    final client = HttpClient();
    IOSink? sink;
    try {
      // HttpClient follows GitHub's 302 redirect to the CDN by default.
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      final total = response.contentLength; // -1 when unknown
      sink = target.openWrite();
      var received = 0;
      var lastReported = 0.0;
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final fraction = (received / total).clamp(0.0, 1.0);
          if (fraction - lastReported >= 0.01 || fraction >= 1.0) {
            lastReported = fraction;
            onProgress(fraction);
          }
        }
      }
      await sink.flush();
    } finally {
      await sink?.close();
      client.close();
    }
  }

  void _cleanup(File partFile, Directory voiceDir) {
    try {
      if (partFile.existsSync()) partFile.deleteSync();
    } catch (_) {}
    try {
      if (voiceDir.existsSync()) voiceDir.deleteSync(recursive: true);
    } catch (_) {}
  }

  /// The extracted model dir for [id] if it holds the .onnx, else null.
  /// Bundles extract to `<root>/<id>/vits-piper-<id>/`; a flat layout
  /// (`<root>/<id>/` directly) is accepted too.
  static String? _findModelDir(String root, String id) {
    final voiceDir = '$root/$id';
    for (final candidate in ['$voiceDir/vits-piper-$id', voiceDir]) {
      if (File('$candidate/$id.onnx').existsSync()) return candidate;
    }
    return null;
  }
}

/// Decodes and extracts a .tar.bz2 archive. Top-level so [Isolate.run] can
/// execute it with only the two path strings crossing the isolate boundary.
void _extractTarBz2(String archivePath, String destDirPath) {
  final compressed = File(archivePath).readAsBytesSync();
  final tarBytes = BZip2Decoder().decodeBytes(compressed);
  final archive = TarDecoder().decodeBytes(tarBytes);
  final dest = Directory(destDirPath);
  if (!dest.existsSync()) dest.createSync(recursive: true);
  for (final entry in archive) {
    // Normalize and reject anything that would escape the destination.
    final name = entry.name.replaceAll('\\', '/');
    if (name.isEmpty || name.startsWith('/') || name.split('/').contains('..')) {
      continue;
    }
    final outPath = '$destDirPath/$name';
    if (entry.isFile) {
      final bytes = entry.readBytes();
      if (bytes == null) continue;
      final file = File(outPath);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes);
    } else if (entry.isDirectory) {
      Directory(outPath).createSync(recursive: true);
    }
  }
}

final neuralVoiceStoreProvider = ChangeNotifierProvider<NeuralVoiceStore>((
  ref,
) {
  final store = NeuralVoiceStore();
  unawaited(store.init());
  return store;
});
