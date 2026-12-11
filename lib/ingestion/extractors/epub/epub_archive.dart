import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../txt_extractor.dart' show decodeTextBytes;

/// Tolerant view of an EPUB's zip: paths are normalized (Windows tools
/// write `OEBPS\Text\ch1.xhtml`), and lookups fall back to a
/// case-insensitive match because hrefs written on case-insensitive file
/// systems often disagree with the stored names (`Chapter1.XHTML`).
class EpubArchive {
  EpubArchive._(this._files, this._lower);

  /// Null when [bytes] is not a readable zip.
  static EpubArchive? open(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (_) {
      return null;
    }
    final files = <String, ArchiveFile>{};
    final lower = <String, String>{};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final name = normalizePath(f.name);
      if (name.isEmpty) continue;
      files.putIfAbsent(name, () => f);
      lower.putIfAbsent(name.toLowerCase(), () => name);
    }
    if (files.isEmpty) return null;
    return EpubArchive._(files, lower);
  }

  final Map<String, ArchiveFile> _files;
  final Map<String, String> _lower;

  Iterable<String> get paths => _files.keys;

  /// The stored name for [path], exact or case-insensitive; null if absent.
  String? find(String path) {
    final p = normalizePath(path);
    if (_files.containsKey(p)) return p;
    return _lower[p.toLowerCase()];
  }

  /// The entry's uncompressed size as the zip's central directory
  /// declares it, without decompressing anything; null if absent. The
  /// declaration can lie (a damaged or hostile zip): use it to skip work
  /// early, and still check what [bytes] actually returns.
  int? declaredSize(String path) {
    final name = find(path);
    return name == null ? null : _files[name]!.size;
  }

  /// The entry's decompressed bytes, or null if absent or corrupt.
  ///
  /// The archive package caches every decompressed entry on its
  /// [ArchiveFile]; that cache is dropped again at once, so an entry's
  /// bytes stay in memory only as long as the caller keeps them (a whole
  /// illustrated book is never resident at once). Reading the same entry
  /// twice decompresses it twice — callers that need it again keep it.
  Uint8List? bytes(String path) {
    final name = find(path);
    if (name == null) return null;
    final file = _files[name]!;
    debugReads.add(name);
    try {
      return file.content;
    } catch (_) {
      return null; // corrupt entry
    } finally {
      // Drops the cached decompressed copy; the compressed data (a view
      // into the book's bytes) stays, so the entry can be read again.
      try {
        file.closeSync();
      } catch (_) {}
    }
  }

  /// Every entry [bytes] has decompressed, in order (tests: proves what
  /// was, and wasn't, read).
  @visibleForTesting
  final List<String> debugReads = [];

  /// Text content, decoded by BOM / UTF-8 / legacy code page.
  String? text(String path) {
    final b = bytes(path);
    if (b == null) return null;
    return decodeTextBytes(b);
  }

  /// Resolves [href] relative to the directory [baseDir] and finds it,
  /// trying the percent-decoded form first and the literal one second
  /// (a file genuinely named `a%20b.xhtml`).
  String? resolve(String baseDir, String href) {
    final decoded = resolveHref(baseDir, href);
    final found = find(decoded);
    if (found != null) return found;
    final literal = resolveHref(baseDir, href, decode: false);
    return find(literal);
  }

  static String normalizePath(String path) {
    var p = path.replaceAll(r'\', '/');
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    while (p.startsWith('./')) {
      p = p.substring(2);
    }
    return p;
  }

  /// Joins [href] onto [baseDir]: drops the fragment, percent-decodes
  /// ("Chapter%201.xhtml"), and normalizes `./` and `../` segments.
  static String resolveHref(String baseDir, String href, {bool decode = true}) {
    var path = href.trim().replaceAll(r'\', '/');
    final hash = path.indexOf('#');
    if (hash >= 0) path = path.substring(0, hash);
    final query = path.indexOf('?');
    if (query >= 0) path = path.substring(0, query);
    if (decode) {
      try {
        path = Uri.decodeFull(path);
      } catch (_) {
        // Malformed escape: use the href as written.
      }
    }
    final segments = <String>[];
    final joined = path.startsWith('/') ? path : '$baseDir$path';
    for (final part in joined.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isNotEmpty) segments.removeLast();
      } else {
        segments.add(part);
      }
    }
    return segments.join('/');
  }

  /// `OEBPS/Text/ch1.xhtml` → `OEBPS/Text/`.
  static String dirOf(String path) {
    final slash = path.lastIndexOf('/');
    return slash < 0 ? '' : path.substring(0, slash + 1);
  }
}
