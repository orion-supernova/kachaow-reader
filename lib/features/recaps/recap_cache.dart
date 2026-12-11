import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'recap_prompts.dart';
import 'recap_ranges.dart';

/// Recaps already written, per book, so reopening one is instant and the
/// model never repeats work: final recaps by kind + range + language, and
/// the per-chunk summaries a long recap is built from (so a cancelled
/// chapter recap resumes where it stopped).
///
/// One small JSON file per book under Application Support/recaps/. It is
/// a cache: unreadable files are simply ignored and rewritten.
class RecapCache {
  RecapCache({Future<Directory> Function()? root, this.maxEntriesPerBook = 120})
    : _root = root ?? _defaultRoot;

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/recaps');

  final Future<Directory> Function() _root;
  final int maxEntriesPerBook;
  final Map<String, Map<String, _Entry>> _books = {};

  static String finalKey(RecapKind kind, TokenSpan span, String language) =>
      'v$kRecapPromptVersion:${kind.name}:${span.start}-${span.end}:$language';

  static String chunkKey(TokenSpan span, String language) =>
      'v$kRecapPromptVersion:chunk:${span.start}-${span.end}:$language';

  Future<String?> read(String bookId, String key) async =>
      (await _load(bookId))[key]?.text;

  /// Every recap and chunk summary kept for [bookId], by key (see
  /// [finalKey] and [chunkKey]). Ask reads these to give the model earlier
  /// chapters in brief.
  Future<Map<String, String>> entries(String bookId) async => {
    for (final e in (await _load(bookId)).entries) e.key: e.value.text,
  };

  /// Parses a [finalKey] or [chunkKey]: the kind ("chapter", "previously",
  /// "chunk"), its span and language. Null for keys of other prompt
  /// versions or any other shape.
  static ({String kind, TokenSpan span, String language})? parseKey(
    String key,
  ) {
    final m = RegExp(r'^v(\d+):(\w+):(\d+)-(\d+):(.+)$').firstMatch(key);
    if (m == null || int.parse(m.group(1)!) != kRecapPromptVersion) {
      return null;
    }
    final start = int.parse(m.group(3)!);
    final end = int.parse(m.group(4)!);
    if (end < start) return null;
    return (
      kind: m.group(2)!,
      span: TokenSpan(start, end),
      language: m.group(5)!,
    );
  }

  Future<void> write(String bookId, String key, String text) async {
    final entries = await _load(bookId);
    entries[key] = _Entry(text, DateTime.now().millisecondsSinceEpoch);
    if (entries.length > maxEntriesPerBook) {
      final oldest = entries.entries.toList()
        ..sort((a, b) => a.value.at.compareTo(b.value.at));
      for (final e in oldest.take(entries.length - maxEntriesPerBook)) {
        entries.remove(e.key);
      }
    }
    await _save(bookId, entries);
  }

  /// Drops [bookId]'s recaps (its file).
  Future<void> clear(String bookId) async {
    _books.remove(bookId);
    try {
      final f = await _file(bookId);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<File> _file(String bookId) async {
    final dir = await _root();
    final safe = bookId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return File('${dir.path}/$safe.json');
  }

  Future<Map<String, _Entry>> _load(String bookId) async {
    final cached = _books[bookId];
    if (cached != null) return cached;
    final entries = <String, _Entry>{};
    try {
      final f = await _file(bookId);
      if (await f.exists()) {
        final json = jsonDecode(await f.readAsString());
        final raw = (json as Map)['entries'] as Map;
        raw.forEach((k, v) {
          if (k is String && v is Map && v['text'] is String) {
            entries[k] = _Entry(v['text'] as String, (v['at'] as num).toInt());
          }
        });
      }
    } catch (_) {
      // A damaged cache is just an empty one.
    }
    return _books[bookId] = entries;
  }

  Future<void> _save(String bookId, Map<String, _Entry> entries) async {
    try {
      final f = await _file(bookId);
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'v': 1,
          'entries': {
            for (final e in entries.entries)
              e.key: {'text': e.value.text, 'at': e.value.at},
          },
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } catch (_) {
      // Caching is best effort.
    }
  }
}

class _Entry {
  const _Entry(this.text, this.at);
  final String text;
  final int at;
}
