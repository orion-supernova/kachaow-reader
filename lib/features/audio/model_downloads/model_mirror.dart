import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../engines/resumable_download.dart' show DownloadCancelled;

/// Our own copy of every voice model archive the app downloads. The files
/// are byte-for-byte copies of the sherpa-onnx `tts-models` release assets
/// (licences kept next to each one), served read-only from the Ka-Chaow
/// box. Upstream links can vanish (Supertonic's repo is already archived),
/// so the mirror is tried first and the original URL is the fallback.
const String kModelMirrorBase =
    'https://kachaow-models.walhallaa.com/tts-models';

/// Where the original release assets live.
const String kModelOriginBase =
    'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';

/// The download sources for [fileName], best first: our mirror, then the
/// original release.
List<Uri> modelArchiveSources(String fileName) => [
  Uri.parse('$kModelMirrorBase/$fileName'),
  Uri.parse('$kModelOriginBase/$fileName'),
];

/// SHA-256 of every archive the app downloads, computed from the release
/// assets on 2026-12-11 (the mirror's SHA256SUMS holds the same list).
/// An archive that doesn't hash to its entry here is never unpacked.
const Map<String, String> kModelArchiveSha256 = {
  'vits-piper-en_US-amy-medium.tar.bz2':
      '9a5d1fc497f85e8022b785bff5f8105203b1e33099ee6265203efc70b0cb0264',
  'vits-piper-en_US-lessac-medium.tar.bz2':
      '9e3febfacf0abf4270172d2958bcec246032b7e88efc2720840cc80c93de334e',
  'vits-piper-en_GB-alba-medium.tar.bz2':
      'fcd45962906933eec4431d3688f7d74aaac8713c87c6717f91fd3b23463aa1a1',
  'vits-piper-tr_TR-fahrettin-medium.tar.bz2':
      '2ee3c18b5dc0a5faf913f995b027163befa6e7a6ad2f5c6b8a2e99fe1aad8b6d',
  'vits-piper-tr_TR-fettah-medium.tar.bz2':
      '314a9910616fb17be882c77f0bcf76796a1914d4d606f3c984f9094cb9abf1e5',
  'sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2':
      '82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427',
  'kokoro-int8-multi-lang-v1_0.tar.bz2':
      '72c347230107ef8a31098ec4d468a605244beef5f1ed00db97efa13518800653',
};

/// The downloaded archive didn't match its known SHA-256: it was damaged
/// on the way or isn't the file we expect. The part file is already gone
/// when this is thrown, so the next attempt starts clean.
class ArchiveIntegrityException implements Exception {
  const ArchiveIntegrityException(this.fileName);

  final String fileName;

  /// Stored as a store's error text; the settings UI swaps it for a
  /// friendly, localized sentence (see `modelDownloadErrorText`).
  static const String code = 'archive-integrity';

  @override
  String toString() => 'Archive $fileName failed its integrity check';
}

/// SHA-256 (lowercase hex) of [path], streamed on a background isolate so
/// hashing a 130 MB model never janks the UI. Top-level so only the path
/// string crosses the isolate boundary.
Future<String> sha256OfFile(String path) => Isolate.run(() => _sha256(path));

Future<String> _sha256(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}

/// Fetches one archive into [part] from [sources] in order, then checks its
/// SHA-256 against [expectedSha256].
///
/// * A source that fails (no connection, HTTP error, a dropped stream) hands
///   over to the next one. The part file is kept between sources: they
///   serve identical bytes, so the next one resumes where the last stopped.
/// * A finished file whose hash is wrong is deleted, and the next source
///   gets a clean try. When the last source is wrong too,
///   [ArchiveIntegrityException] is thrown.
/// * [DownloadCancelled] (a pause) is never retried elsewhere.
///
/// [fetch] streams one URL into the part (resumable or not, the caller's
/// choice); [hash] is injectable for tests.
Future<void> fetchVerifiedArchive({
  required List<Uri> sources,
  required File part,
  required String fileName,
  required String expectedSha256,
  required Future<void> Function(Uri url, File part) fetch,
  Future<String> Function(String path) hash = sha256OfFile,
}) async {
  assert(sources.isNotEmpty);
  Object? lastError;
  StackTrace? lastStack;
  for (final (i, url) in sources.indexed) {
    final isLast = i == sources.length - 1;
    try {
      await fetch(url, part);
    } on DownloadCancelled {
      rethrow;
    } catch (e, st) {
      debugPrint('Model download from ${url.host} failed: $e');
      lastError = e;
      lastStack = st;
      continue;
    }
    final actual = await hash(part.path);
    if (actual == expectedSha256.toLowerCase()) return;
    debugPrint('Model archive from ${url.host} has the wrong SHA-256');
    _deleteQuietly(part);
    lastError = ArchiveIntegrityException(fileName);
    lastStack = StackTrace.current;
    if (isLast) break;
  }
  Error.throwWithStackTrace(lastError!, lastStack ?? StackTrace.current);
}

void _deleteQuietly(File f) {
  try {
    if (f.existsSync()) f.deleteSync();
  } catch (_) {}
}
