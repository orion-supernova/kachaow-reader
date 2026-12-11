import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../reader/neural_voices.dart' show extractVoiceArchive;
import '../model_downloads/model_mirror.dart';
import 'resumable_download.dart';
import 'sherpa_tts_isolate.dart';

/// A large on-device model ("Advanced", free). One download serves several
/// voices (speakers inside the model).
@immutable
class AdvancedModel {
  const AdvancedModel({
    required this.id,
    required this.name,
    required this.family,
    required this.archiveUrl,
    required this.archiveBytes,
    required this.dirName,
    required this.languages,
    required this.licence,
  });

  final String id;
  final String name;
  final SherpaFamily family;
  final String archiveUrl;

  /// Exact archive size (for the size label, progress and verification).
  final int archiveBytes;

  /// Top-level directory inside the archive.
  final String dirName;

  /// Language codes the model speaks.
  final List<String> languages;
  final String licence;

  int get sizeMb => (archiveBytes / (1024 * 1024)).round();

  /// The archive's file name (same on our mirror and upstream).
  String get archiveFileName => Uri.parse(archiveUrl).pathSegments.last;

  /// Where to fetch the archive from, best first: our mirror, then
  /// [archiveUrl].
  List<Uri> get sources => modelArchiveSources(archiveFileName);

  /// Expected SHA-256 of the archive (see [kModelArchiveSha256]).
  String get sha256 => kModelArchiveSha256[archiveFileName]!;

  bool speaks(String localeCode) =>
      languages.contains(localeCode.toLowerCase().split(RegExp('[-_]')).first);

  /// Files that must exist for the model to be usable (relative to its dir).
  List<String> get requiredFiles => switch (family) {
    SherpaFamily.supertonic => const [
      'duration_predictor.int8.onnx',
      'text_encoder.int8.onnx',
      'vector_estimator.int8.onnx',
      'vocoder.int8.onnx',
      'tts.json',
      'unicode_indexer.bin',
      'voice.bin',
    ],
    SherpaFamily.kokoro => const [
      'model.int8.onnx',
      'voices.bin',
      'tokens.txt',
      'lexicon-us-en.txt',
      'lexicon-gb-en.txt',
      'espeak-ng-data/phontab',
    ],
    SherpaFamily.vits => const [],
  };

  /// Extracted files the app never uses (Kokoro's Chinese front end),
  /// deleted after unpacking to save ~17 MB.
  List<String> get prunable => switch (family) {
    SherpaFamily.kokoro => const [
      'dict',
      'lexicon-zh.txt',
      'date-zh.fst',
      'number-zh.fst',
      'phone-zh.fst',
    ],
    _ => const [],
  };
}

/// A voice (speaker) of an [AdvancedModel].
@immutable
class AdvancedVoice {
  const AdvancedVoice({
    required this.id,
    required this.modelId,
    required this.name,
    required this.sid,
    required this.female,
    this.accent,
  });

  /// Stable id used in settings (`advanced:ID`) and sample clip names.
  final String id;
  final String modelId;
  final String name;
  final int sid;
  final bool female;

  /// 'us' | 'gb' for Kokoro (picks the lexicon).
  final String? accent;

  AdvancedModel get model => advancedModelById(modelId)!;

  /// Bundled preview clip for [localeCode] (falls back to English).
  String sampleAsset(String localeCode) {
    final lang = localeCode.toLowerCase().split(RegExp('[-_]')).first;
    final use = model.speaks(lang) && lang == 'tr' ? 'tr' : 'en';
    return 'assets/voice_samples/advanced/${id}_$use.wav';
  }
}

const _release = kModelOriginBase;

/// The Advanced models, best first for this app's audience (EN + TR).
/// Sizes are the exact release-asset sizes (see docs/voices-research.md).
const List<AdvancedModel> kAdvancedModels = [
  AdvancedModel(
    id: 'supertonic3',
    name: 'Supertonic 3',
    family: SherpaFamily.supertonic,
    archiveUrl:
        '$_release/sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2',
    archiveBytes: 128774318,
    dirName: 'sherpa-onnx-supertonic-3-tts-int8-2026-05-11',
    languages: kSupertonic3Languages,
    licence: 'OpenRAIL-M',
  ),
  AdvancedModel(
    id: 'kokoro1',
    name: 'Kokoro',
    family: SherpaFamily.kokoro,
    archiveUrl: '$_release/kokoro-int8-multi-lang-v1_0.tar.bz2',
    archiveBytes: 132353410,
    dirName: 'kokoro-int8-multi-lang-v1_0',
    languages: ['en'],
    licence: 'Apache-2.0',
  ),
];

/// Curated speakers. Supertonic voice.bin holds F1–F5 then M1–M5 (sid
/// 0–4 / 5–9, verified by pitch); Kokoro v1.0 speakers are alphabetical
/// (af_bella 2, af_heart 3, am_michael 16, am_onyx 17, bf_emma 21,
/// bm_george 26).
const List<AdvancedVoice> kAdvancedVoices = [
  AdvancedVoice(
    id: 'supertonic3-0',
    modelId: 'supertonic3',
    name: 'Ada',
    sid: 0,
    female: true,
  ),
  AdvancedVoice(
    id: 'supertonic3-3',
    modelId: 'supertonic3',
    name: 'Lale',
    sid: 3,
    female: true,
  ),
  AdvancedVoice(
    id: 'supertonic3-5',
    modelId: 'supertonic3',
    name: 'Kerem',
    sid: 5,
    female: false,
  ),
  AdvancedVoice(
    id: 'supertonic3-7',
    modelId: 'supertonic3',
    name: 'Arda',
    sid: 7,
    female: false,
  ),
  AdvancedVoice(
    id: 'kokoro-3',
    modelId: 'kokoro1',
    name: 'Heart',
    sid: 3,
    female: true,
    accent: 'us',
  ),
  AdvancedVoice(
    id: 'kokoro-2',
    modelId: 'kokoro1',
    name: 'Bella',
    sid: 2,
    female: true,
    accent: 'us',
  ),
  AdvancedVoice(
    id: 'kokoro-16',
    modelId: 'kokoro1',
    name: 'Michael',
    sid: 16,
    female: false,
    accent: 'us',
  ),
  AdvancedVoice(
    id: 'kokoro-17',
    modelId: 'kokoro1',
    name: 'Onyx',
    sid: 17,
    female: false,
    accent: 'us',
  ),
  AdvancedVoice(
    id: 'kokoro-21',
    modelId: 'kokoro1',
    name: 'Emma',
    sid: 21,
    female: true,
    accent: 'gb',
  ),
  AdvancedVoice(
    id: 'kokoro-26',
    modelId: 'kokoro1',
    name: 'George',
    sid: 26,
    female: false,
    accent: 'gb',
  ),
];

AdvancedModel? advancedModelById(String id) {
  for (final m in kAdvancedModels) {
    if (m.id == id) return m;
  }
  return null;
}

AdvancedVoice? advancedVoiceById(String id) {
  for (final v in kAdvancedVoices) {
    if (v.id == id) return v;
  }
  return null;
}

enum AdvancedModelStatus {
  notDownloaded,

  /// Partly downloaded and stopped; [AdvancedVoiceStore.download] resumes.
  paused,
  downloading,
  extracting,
  ready,
  failed,
}

/// Owns the Advanced model downloads: resumable (HTTP Range) with exact
/// progress, extraction off the UI isolate, pruning, and the runtime spec
/// for each voice.
///
/// Layout (resolved at runtime, never persisted — iOS may move the
/// container between updates):
///
///   `<appSupport>/advanced_voices/<modelId>.tar.bz2.part`   (while partial)
///   `<appSupport>/advanced_voices/<modelId>/<dirName>/...`  (ready)
class AdvancedVoiceStore extends ChangeNotifier {
  AdvancedVoiceStore({
    http.Client Function()? httpClient,
    Future<String> Function()? rootPath,
    Future<void> Function(String archive, String dest)? extract,
    List<Uri> Function(AdvancedModel model)? sources,
    Future<String> Function(String path)? hash,
  }) : _httpClient = httpClient ?? http.Client.new,
       _rootPathResolver = rootPath,
       _extract = extract ?? extractVoiceArchive,
       _sources = sources,
       _hash = hash ?? sha256OfFile;

  static const _dirName = 'advanced_voices';

  final http.Client Function() _httpClient;
  final Future<String> Function()? _rootPathResolver;
  final Future<void> Function(String archive, String dest) _extract;
  final List<Uri> Function(AdvancedModel model)? _sources;
  final Future<String> Function(String path) _hash;

  String? _root;
  final Map<String, AdvancedModelStatus> _status = {};
  final Map<String, int> _received = {};
  final Map<String, String> _errors = {};
  final Map<String, String> _modelDirs = {};
  final Map<String, DownloadCancelToken> _tokens = {};
  bool _initialized = false;

  bool get isInitialized => _initialized;

  Future<String> _resolveRoot() async {
    final cached = _root;
    if (cached != null) return cached;
    final custom = _rootPathResolver;
    final String root;
    if (custom != null) {
      root = await custom();
    } else {
      final support = await getApplicationSupportDirectory();
      root = '${support.path}/$_dirName';
    }
    Directory(root).createSync(recursive: true);
    return _root = root;
  }

  Future<void> init() async {
    try {
      final root = await _resolveRoot();
      for (final model in kAdvancedModels) {
        final s = _status[model.id];
        if (s == AdvancedModelStatus.downloading ||
            s == AdvancedModelStatus.extracting) {
          continue;
        }
        final dir = _findModelDir(root, model);
        if (dir != null) {
          _modelDirs[model.id] = dir;
          _status[model.id] = AdvancedModelStatus.ready;
          continue;
        }
        final part = File('$root/${model.id}.tar.bz2.part');
        if (part.existsSync() && part.lengthSync() > 0) {
          _received[model.id] = part.lengthSync();
          _status[model.id] = AdvancedModelStatus.paused;
        } else {
          _status[model.id] = AdvancedModelStatus.notDownloaded;
        }
      }
      _initialized = true;
      notifyListeners();
    } catch (e) {
      debugPrint('AdvancedVoiceStore init failed: $e');
    }
  }

  AdvancedModelStatus statusOf(String modelId) =>
      _status[modelId] ?? AdvancedModelStatus.notDownloaded;

  /// 0..1 of the download (also while paused), 1 when ready.
  double progressOf(String modelId) {
    final model = advancedModelById(modelId);
    if (model == null) return 0;
    if (statusOf(modelId) == AdvancedModelStatus.ready) return 1;
    return ((_received[modelId] ?? 0) / model.archiveBytes).clamp(0.0, 1.0);
  }

  int receivedBytesOf(String modelId) => _received[modelId] ?? 0;

  String? errorOf(String modelId) =>
      statusOf(modelId) == AdvancedModelStatus.failed ? _errors[modelId] : null;

  String? modelDirOf(String modelId) =>
      statusOf(modelId) == AdvancedModelStatus.ready
      ? _modelDirs[modelId]
      : null;

  /// The runtime spec for [voiceId], or null unless its model is ready.
  SherpaModelSpec? specFor(String voiceId) {
    final voice = advancedVoiceById(voiceId);
    if (voice == null) return null;
    final dir = modelDirOf(voice.modelId);
    if (dir == null) return null;
    return specForVoice(voice, dir);
  }

  @visibleForTesting
  static SherpaModelSpec specForVoice(AdvancedVoice voice, String dir) {
    switch (voice.model.family) {
      case SherpaFamily.supertonic:
        return SherpaModelSpec(
          family: SherpaFamily.supertonic,
          files: {
            'durationPredictor': '$dir/duration_predictor.int8.onnx',
            'textEncoder': '$dir/text_encoder.int8.onnx',
            'vectorEstimator': '$dir/vector_estimator.int8.onnx',
            'vocoder': '$dir/vocoder.int8.onnx',
            'ttsJson': '$dir/tts.json',
            'unicodeIndexer': '$dir/unicode_indexer.bin',
            'voiceStyle': '$dir/voice.bin',
          },
          sid: voice.sid,
          // Flow-matching steps: fewer leave a faint grain on the voice.
          // 8 (sherpa's own default example) measured ~0.35x real time on
          // an M1 with 2 threads (10: ~0.44x, 6: ~0.28x), so even a phone
          // 1.5-2x slower stays well ahead of playback with the two-
          // utterance prefetch.
          numSteps: 8,
        );
      case SherpaFamily.kokoro:
        final lexicon = voice.accent == 'gb'
            ? 'lexicon-gb-en.txt'
            : 'lexicon-us-en.txt';
        return SherpaModelSpec(
          family: SherpaFamily.kokoro,
          files: {
            'model': '$dir/model.int8.onnx',
            'voices': '$dir/voices.bin',
            'tokens': '$dir/tokens.txt',
            'dataDir': '$dir/espeak-ng-data',
            'lexicon': '$dir/$lexicon',
          },
          sid: voice.sid,
        );
      case SherpaFamily.vits:
        throw StateError('not an advanced family');
    }
  }

  /// Starts or resumes the download of [modelId].
  Future<void> download(String modelId) async {
    final model = advancedModelById(modelId);
    if (model == null) return;
    final s = statusOf(modelId);
    if (s == AdvancedModelStatus.downloading ||
        s == AdvancedModelStatus.extracting ||
        s == AdvancedModelStatus.ready) {
      return;
    }
    final token = DownloadCancelToken();
    _tokens[modelId] = token;
    _status[modelId] = AdvancedModelStatus.downloading;
    _errors.remove(modelId);
    notifyListeners();

    final client = _httpClient();
    File? part;
    try {
      final root = await _resolveRoot();
      part = File('$root/$modelId.tar.bz2.part');
      // Our mirror first, the original release as the fallback; the
      // SHA-256 is checked before anything is unpacked.
      await fetchVerifiedArchive(
        sources: _sources?.call(model) ?? model.sources,
        part: part,
        fileName: model.archiveFileName,
        expectedSha256: model.sha256,
        hash: _hash,
        fetch: (url, file) async {
          await downloadResumable(
            client: client,
            url: url,
            part: file,
            expectedBytes: model.archiveBytes,
            cancel: token,
            onProgress: (received, _) {
              _received[modelId] = received;
              notifyListeners();
            },
          );
          try {
            if (file.lengthSync() != model.archiveBytes) {
              throw StateError('Download size mismatch');
            }
            await _assertBzip2(file);
          } on StateError {
            // Wrong bytes can't be resumed by the next source.
            if (file.existsSync()) file.deleteSync();
            _received[modelId] = 0;
            rethrow;
          }
        },
      );

      _status[modelId] = AdvancedModelStatus.extracting;
      notifyListeners();
      final dest = Directory('$root/$modelId');
      if (dest.existsSync()) dest.deleteSync(recursive: true);
      await _extract(part.path, dest.path);
      final dir = _findModelDir(root, model);
      if (dir == null) throw StateError('Unpacked model files are incomplete');
      for (final p in model.prunable) {
        final f = FileSystemEntity.typeSync('$dir/$p');
        try {
          if (f == FileSystemEntityType.directory) {
            Directory('$dir/$p').deleteSync(recursive: true);
          } else if (f == FileSystemEntityType.file) {
            File('$dir/$p').deleteSync();
          }
        } catch (_) {}
      }
      if (part.existsSync()) part.deleteSync();
      _modelDirs[modelId] = dir;
      _received[modelId] = model.archiveBytes;
      _status[modelId] = AdvancedModelStatus.ready;
    } on DownloadCancelled {
      _status[modelId] = AdvancedModelStatus.paused;
    } catch (e) {
      debugPrint('AdvancedVoiceStore download of $modelId failed: $e');
      final keepPart =
          part != null &&
          part.existsSync() &&
          e is! StateError &&
          e is! ArchiveIntegrityException;
      if (!keepPart) {
        // A corrupt/complete-but-wrong file can't be resumed; start over.
        try {
          if (part != null && part.existsSync()) part.deleteSync();
        } catch (_) {}
        _received[modelId] = 0;
      }
      _errors[modelId] = _describe(e);
      _status[modelId] = AdvancedModelStatus.failed;
    } finally {
      _tokens.remove(modelId);
      client.close();
      notifyListeners();
    }
  }

  /// Pauses a running download; the partial file is kept for [download].
  void pause(String modelId) => _tokens[modelId]?.cancel();

  Future<void> delete(String modelId) async {
    final s = statusOf(modelId);
    if (s == AdvancedModelStatus.downloading ||
        s == AdvancedModelStatus.extracting) {
      return;
    }
    try {
      final root = await _resolveRoot();
      final dir = Directory('$root/$modelId');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      final part = File('$root/$modelId.tar.bz2.part');
      if (part.existsSync()) part.deleteSync();
    } catch (e) {
      debugPrint('AdvancedVoiceStore delete of $modelId failed: $e');
    }
    _modelDirs.remove(modelId);
    _received.remove(modelId);
    _errors.remove(modelId);
    _status[modelId] = AdvancedModelStatus.notDownloaded;
    notifyListeners();
  }

  static String _describe(Object e) {
    if (e is ArchiveIntegrityException) return ArchiveIntegrityException.code;
    if (e is StateError) return e.message;
    if (e is HttpException) return e.message;
    if (e is SocketException || e is http.ClientException) {
      return 'No connection';
    }
    if (e is FileSystemException) return e.message;
    return e.toString();
  }

  static Future<void> _assertBzip2(File file) async {
    final head = await file.openRead(0, 3).expand((c) => c).toList();
    if (head.length < 3 ||
        head[0] != 0x42 ||
        head[1] != 0x5A ||
        head[2] != 0x68) {
      throw StateError('Downloaded file is not a bzip2 archive');
    }
  }

  static String? _findModelDir(String root, AdvancedModel model) {
    final base = '$root/${model.id}';
    for (final candidate in ['$base/${model.dirName}', base]) {
      if (model.requiredFiles.every(
        (f) =>
            FileSystemEntity.typeSync('$candidate/$f') !=
            FileSystemEntityType.notFound,
      )) {
        return candidate;
      }
    }
    return null;
  }
}

final advancedVoiceStoreProvider = ChangeNotifierProvider<AdvancedVoiceStore>((
  ref,
) {
  final store = AdvancedVoiceStore();
  unawaited(store.init());
  return store;
});
