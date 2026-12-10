import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'elevenlabs_alignment.dart';

/// A synthesized sentence: raw PCM plus its character alignment.
class CachedSpeech {
  const CachedSpeech({
    required this.pcm,
    required this.sampleRate,
    required this.alignment,
  });

  final Uint8List pcm;
  final int sampleRate;
  final CharAlignment alignment;

  double get durationSeconds => pcm.length / 2 / sampleRate;
}

/// On-disk cache of synthesized sentences, so re-listening (rewinding a
/// paragraph, re-opening a chapter) costs no credits and no network.
///
/// One entry per (voice, model, format, text): `<sha1>.pcm` + `<sha1>.json`.
/// Bounded by [maxBytes]; the least-recently-used entries go first (reads
/// touch the file's mtime). Lives in the OS cache dir, so the system may
/// also purge it under storage pressure — that only costs a re-synthesis.
class ElevenLabsAudioCache {
  ElevenLabsAudioCache({
    required Future<Directory> Function() directory,
    this.maxBytes = 200 * 1024 * 1024,
  }) : _directory = directory;

  final Future<Directory> Function() _directory;
  final int maxBytes;
  Directory? _dir;

  Future<Directory> _root() async {
    final cached = _dir;
    if (cached != null) return cached;
    final d = await _directory();
    if (!d.existsSync()) d.createSync(recursive: true);
    return _dir = d;
  }

  static String keyFor({
    required String voiceId,
    required String modelId,
    required String format,
    required String text,
  }) => sha1
      .convert(utf8.encode('v1|$voiceId|$modelId|$format|$text'))
      .toString();

  Future<bool> contains(String key) async {
    try {
      final root = await _root();
      return File('${root.path}/$key.pcm').existsSync() &&
          File('${root.path}/$key.json').existsSync();
    } catch (_) {
      return false;
    }
  }

  Future<CachedSpeech?> read(String key) async {
    try {
      final root = await _root();
      final pcmFile = File('${root.path}/$key.pcm');
      final metaFile = File('${root.path}/$key.json');
      if (!pcmFile.existsSync() || !metaFile.existsSync()) return null;
      final meta = jsonDecode(await metaFile.readAsString()) as Map;
      final pcm = await pcmFile.readAsBytes();
      final now = DateTime.now();
      try {
        pcmFile.setLastModifiedSync(now);
      } catch (_) {}
      return CachedSpeech(
        pcm: pcm,
        sampleRate: (meta['sampleRate'] as num).toInt(),
        alignment: CharAlignment.fromJson(meta['alignment']),
      );
    } catch (e) {
      debugPrint('ElevenLabsAudioCache read failed: $e');
      return null;
    }
  }

  Future<void> write(String key, CachedSpeech speech) async {
    if (speech.pcm.isEmpty) return;
    try {
      final root = await _root();
      // Meta first, PCM last: read() requires both, so a crash between the
      // two writes leaves an entry that is simply ignored.
      final metaTmp = File('${root.path}/$key.json.tmp');
      await metaTmp.writeAsString(
        jsonEncode({
          'sampleRate': speech.sampleRate,
          'alignment': speech.alignment.toJson(),
        }),
      );
      await metaTmp.rename('${root.path}/$key.json');
      final pcmTmp = File('${root.path}/$key.pcm.tmp');
      await pcmTmp.writeAsBytes(speech.pcm, flush: true);
      await pcmTmp.rename('${root.path}/$key.pcm');
      await _trim(root);
    } catch (e) {
      debugPrint('ElevenLabsAudioCache write failed: $e');
    }
  }

  Future<void> _trim(Directory root) async {
    final entries = <(File, int, DateTime)>[];
    var total = 0;
    for (final f in root.listSync().whereType<File>()) {
      if (!f.path.endsWith('.pcm')) continue;
      final stat = f.statSync();
      entries.add((f, stat.size, stat.modified));
      total += stat.size;
    }
    if (total <= maxBytes) return;
    entries.sort((a, b) => a.$3.compareTo(b.$3)); // oldest first
    for (final (file, size, _) in entries) {
      if (total <= maxBytes) break;
      final base = file.path.substring(0, file.path.length - 4);
      try {
        file.deleteSync();
        final meta = File('$base.json');
        if (meta.existsSync()) meta.deleteSync();
      } catch (_) {}
      total -= size;
    }
  }

  /// Total bytes on disk (for a "clear cache" row).
  Future<int> sizeBytes() async {
    try {
      final root = await _root();
      var total = 0;
      for (final f in root.listSync().whereType<File>()) {
        total += f.lengthSync();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clear() async {
    try {
      final root = await _root();
      for (final f in root.listSync()) {
        try {
          f.deleteSync(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }
}
