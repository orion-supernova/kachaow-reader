import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/model_downloads/model_mirror.dart';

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

  /// The archive's file name (same on our mirror and upstream).
  String get archiveFileName => Uri.parse(archiveUrl).pathSegments.last;

  /// Where to fetch the archive from, best first: our mirror, then
  /// [archiveUrl].
  List<Uri> get sources => modelArchiveSources(archiveFileName);

  /// Expected SHA-256 of the archive (see [kModelArchiveSha256]).
  String get sha256 => kModelArchiveSha256[archiveFileName]!;
}

// Catalog URLs follow the pattern:
// https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-<id>.tar.bz2
const List<NeuralVoice> kNeuralVoiceCatalog = [
  NeuralVoice(
    id: 'en_US-amy-medium',
    name: 'Amy',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_US-amy-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'en_US-lessac-medium',
    name: 'Lessac',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_US-lessac-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'en_GB-alba-medium',
    name: 'Alba',
    localeCode: 'en',
    sizeMb: 64,
    archiveUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-en_GB-alba-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'tr_TR-fahrettin-medium',
    name: 'Fahrettin',
    localeCode: 'tr',
    sizeMb: 64,
    archiveUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
        'tts-models/vits-piper-tr_TR-fahrettin-medium.tar.bz2',
  ),
  NeuralVoice(
    id: 'tr_TR-fettah-medium',
    name: 'Fettah',
    localeCode: 'tr',
    sizeMb: 64,
    archiveUrl:
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/'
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

  /// Why a voice last failed, kept so the UI can show the real reason. The
  /// cause used to be `debugPrint`-only — a no-op in release, which left a
  /// download that always failed with nothing to go on.
  final Map<String, String> _errors = {};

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

  /// 0..1 while downloading, or null when the size is unknown and progress
  /// is indeterminate (the server sent no Content-Length, or we've moved on
  /// to extracting); 1 when ready, 0 otherwise.
  double? progressOf(String id) {
    switch (statusOf(id)) {
      case NeuralVoiceStatus.downloading:
        return _progress[id];
      case NeuralVoiceStatus.ready:
        return 1.0;
      case NeuralVoiceStatus.notDownloaded:
      case NeuralVoiceStatus.failed:
        return 0.0;
    }
  }

  /// Why [id] last failed, for the UI. Null unless the status is failed.
  String? errorOf(String id) =>
      statusOf(id) == NeuralVoiceStatus.failed ? _errors[id] : null;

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
    _errors.remove(id);
    notifyListeners();

    File? partFile;
    Directory? voiceDir;
    try {
      // Inside the try: if resolving the root throws, the voice would
      // otherwise stay 'downloading' forever with its row tap disabled —
      // unrecoverable without an app restart.
      final root = await _resolveRoot();
      partFile = File('$root/$id.tar.bz2.part');
      voiceDir = Directory('$root/$id');

      // Our mirror first, the original release as the fallback; the
      // SHA-256 is checked before anything is unpacked.
      await fetchVerifiedArchive(
        sources: voice.sources,
        part: partFile,
        fileName: voice.archiveFileName,
        expectedSha256: voice.sha256,
        fetch: (url, file) => _downloadTo(url.toString(), file, (fraction) {
          _progress[id] = fraction;
          notifyListeners();
        }),
      );

      // Extraction has no measurable progress; let the UI spin.
      _progress.remove(id);
      notifyListeners();

      if (voiceDir.existsSync()) {
        voiceDir.deleteSync(recursive: true);
      }
      // Extracting a ~64MB bz2 is CPU-heavy: do it off the UI isolate.
      // Via a top-level function, NOT Isolate.run inline — see
      // [extractVoiceArchive].
      await extractVoiceArchive(partFile.path, voiceDir.path);
      if (partFile.existsSync()) partFile.deleteSync();

      final modelDir = _findModelDir(root, id);
      if (modelDir == null) {
        throw StateError('Unpacked voice files are incomplete');
      }
      _modelDirs[id] = modelDir;
      _progress[id] = 1.0;
      _status[id] = NeuralVoiceStatus.ready;
      notifyListeners();
    } catch (e) {
      debugPrint('NeuralVoiceStore download of $id failed: $e');
      if (partFile != null && voiceDir != null) _cleanup(partFile, voiceDir);
      _modelDirs.remove(id);
      _progress[id] = 0.0;
      _errors[id] = _describe(e);
      _status[id] = NeuralVoiceStatus.failed;
      notifyListeners();
    }
  }

  /// A short, human-readable cause for the settings row. Anything we throw
  /// ourselves already reads well; the rest get their type as a hint.
  static String _describe(Object e) {
    if (e is ArchiveIntegrityException) return ArchiveIntegrityException.code;
    if (e is StateError) return e.message;
    if (e is HttpException) return e.message;
    if (e is SocketException) return 'No connection';
    if (e is FileSystemException) return e.message;
    return e.toString();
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
    _errors.remove(id);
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
  /// ~1% steps so listeners aren't hammered on every chunk), and verifies
  /// that what landed is a complete bzip2 archive.
  Future<void> _downloadTo(
    String url,
    File target,
    void Function(double fraction) onProgress,
  ) async {
    final client = HttpClient();
    IOSink? sink;
    var received = 0;
    var total = -1;
    try {
      // HttpClient follows GitHub's 302 redirect to the CDN by default.
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: Uri.parse(url));
      }
      total = response.contentLength; // -1 when unknown
      sink = target.openWrite();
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

    // A connection dropped mid-stream ends the loop with a clean EOF rather
    // than an error, so a short file would otherwise reach the decoder and
    // fail there as an unexplained corrupt archive.
    if (total > 0 && received != total) {
      throw StateError('Download incomplete ($received of $total bytes)');
    }
    await _assertBzip2(target);
  }

  /// Cheap sanity check that [file] really is a bzip2 stream — an HTML error
  /// page served with a 200 would otherwise look like a corrupt archive.
  static Future<void> _assertBzip2(File file) async {
    final head = await file.openRead(0, 3).expand((c) => c).toList();
    if (head.length < 3 ||
        head[0] != 0x42 || // 'B'
        head[1] != 0x5A || // 'Z'
        head[2] != 0x68) {
      // 'h'
      throw StateError('Downloaded file is not a bzip2 archive');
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

  /// The extracted model dir for [id] if it holds every artifact sherpa-onnx
  /// needs, else null. Bundles extract to `<root>/<id>/vits-piper-<id>/`; a
  /// flat layout (`<root>/<id>/` directly) is accepted too.
  ///
  /// All three artifacts are checked, not just the model: a half-extracted
  /// bundle would otherwise be marked ready here and only blow up later
  /// inside the TTS isolate, where the failure is swallowed into a silent
  /// fallback to the system voice.
  static String? _findModelDir(String root, String id) {
    final voiceDir = '$root/$id';
    for (final candidate in ['$voiceDir/vits-piper-$id', voiceDir]) {
      if (File('$candidate/$id.onnx').existsSync() &&
          File('$candidate/tokens.txt').existsSync() &&
          Directory('$candidate/espeak-ng-data').existsSync()) {
        return candidate;
      }
    }
    return null;
  }
}

/// Extracts [archivePath] into [destDirPath] on a background isolate.
///
/// This hand-off is top-level ON PURPOSE and must stay that way. Dart gives a
/// scope a SINGLE closure context: `download`'s progress callback captures
/// `this`, so an `Isolate.run(() => ...)` written inside `download` shares
/// that context and drags the whole [NeuralVoiceStore] — plus the riverpod
/// element observing it, which holds a `_Future` — into the isolate message.
/// That throws "object is unsendable" before extraction ever starts, which is
/// exactly how every voice download used to fail the instant its bytes
/// landed. Out here the closure captures only two strings. Also used by the
/// Advanced model store (same .tar.bz2 bundles).
Future<void> extractVoiceArchive(String archivePath, String destDirPath) =>
    Isolate.run(() => _extractTarBz2(archivePath, destDirPath));

/// Decodes and extracts a .tar.bz2 archive. Top-level so [Isolate.run] can
/// execute it with only the two path strings crossing the isolate boundary.
///
/// Everything is streamed through files rather than buffered. The obvious
/// version — `decodeBytes` on the whole archive — holds the 64MB of
/// compressed bytes, the 81MB tar, the decoder's doubling output buffer and
/// a 63MB `readBytes()` of the model all at once: ~276MB of transient heap
/// on top of a running app, measured. That is jetsam territory on iOS, and
/// it killed the extraction isolate on device every time. Streaming holds
/// ~70MB instead.
void _extractTarBz2(String archivePath, String destDirPath) {
  final tarPath = '$archivePath.tar';
  try {
    final input = InputFileStream(archivePath);
    final output = OutputFileStream(tarPath);
    bool decoded;
    try {
      decoded = BZip2Decoder().decodeStream(input, output);
    } finally {
      input.closeSync();
      output.closeSync();
    }
    // decodeStream reports failure by returning false — and decodeBytes,
    // its buffered sibling, drops that flag and hands back empty bytes. An
    // unchecked decode is how a corrupt archive turns into the mystery
    // "missing .onnx" three steps later.
    if (!decoded) {
      throw StateError('Could not unpack the voice archive');
    }

    final dest = Directory(destDirPath);
    if (!dest.existsSync()) dest.createSync(recursive: true);

    final tarIn = InputFileStream(tarPath);
    try {
      final archive = TarDecoder().decodeStream(tarIn);
      for (final entry in archive) {
        // Normalize and reject anything that would escape the destination.
        final name = entry.name.replaceAll('\\', '/');
        if (name.isEmpty ||
            name.startsWith('/') ||
            name.split('/').contains('..')) {
          continue;
        }
        final outPath = '$destDirPath/$name';
        if (entry.isFile) {
          final file = File(outPath);
          file.parent.createSync(recursive: true);
          final fileOut = OutputFileStream(outPath);
          try {
            entry.writeContent(fileOut);
          } finally {
            fileOut.closeSync();
          }
        } else if (entry.isDirectory) {
          Directory(outPath).createSync(recursive: true);
        }
      }
    } finally {
      tarIn.closeSync();
    }
  } finally {
    final tar = File(tarPath);
    if (tar.existsSync()) {
      try {
        tar.deleteSync();
      } catch (_) {}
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
