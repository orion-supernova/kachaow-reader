import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:epub_pro/epub_pro.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;
import 'package:xml/xml.dart';

import 'extractor.dart';
import 'html_blocks.dart';
import 'raw_block.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// EPUB extractor. Reads the spine in linear reading order, converts each
/// XHTML document to blocks (preserving bold/italic), and pulls the cover.
/// DRM-encrypted books are detected and reported with a clear message.
class EpubExtractor implements Extractor {
  const EpubExtractor();

  static const _html = HtmlBlockConverter();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    _assertNotEncrypted(bytes);

    EpubBook? book;
    try {
      book = await EpubReader.readBook(bytes);
    } catch (_) {
      // epub_pro is strict about TOC/nav structure; many real books in the
      // wild are malformed. Fall back to reading the spine directly.
      book = null;
    }

    if (book != null) {
      final blocks = _extractInSpineOrder(book);
      if (blocks.isNotEmpty) {
        final meta = book.schema?.package?.metadata;
        return ExtractionResult(
          blocks: blocks,
          title: (book.title?.trim().isNotEmpty ?? false)
              ? book.title!.trim()
              : titleFromFileName(fileName),
          author: book.author?.trim() ?? _joinAuthors(book.authors),
          coverBytes: _coverBytes(book),
          language: _firstOrNull(meta?.languages),
          publisher: _firstOrNull(meta?.publishers),
          description: _clean(meta?.description),
        );
      }
    }

    // Manual fallback: container.xml -> OPF -> spine XHTML, bypassing the
    // TOC entirely.
    final fallback = _manualExtract(bytes, fileName);
    if (fallback != null && fallback.blocks.isNotEmpty) return fallback;

    throw const ExtractionException(
      'This EPUB could not be read. It may be corrupt, empty, or use an '
      'unsupported structure.',
    );
  }

  /// TOC-independent extraction straight from the archive.
  ExtractionResult? _manualExtract(Uint8List bytes, String fileName) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (_) {
      return null;
    }
    String? fileText(String path) {
      final target = path.toLowerCase();
      for (final f in archive.files) {
        if (f.name.toLowerCase() == target) {
          return utf8.decode(f.content as List<int>, allowMalformed: true);
        }
      }
      return null;
    }

    // 1. container.xml -> OPF path
    final container = fileText('META-INF/container.xml');
    if (container == null) return null;
    final opfPath = RegExp(
      r'full-path="([^"]+)"',
    ).firstMatch(container)?.group(1);
    if (opfPath == null) return null;
    final opf = fileText(opfPath);
    if (opf == null) return null;
    final baseDir = opfPath.contains('/')
        ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1)
        : '';

    // 2. OPF manifest (id -> href) and spine (idref order). A malformed
    // OPF ends the salvage attempt; the caller reports a clean message.
    final XmlDocument opfDoc;
    try {
      opfDoc = XmlDocument.parse(opf);
    } on XmlException {
      return null;
    }
    final hrefById = <String, String>{};
    for (final item in opfDoc.findAllElements('item')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id != null && href != null) hrefById[id] = href;
    }
    final title = opfDoc
        .findAllElements('dc:title')
        .map((e) => e.innerText.trim())
        .firstWhere((t) => t.isNotEmpty, orElse: () => '');
    final author = opfDoc
        .findAllElements('dc:creator')
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .join(', ');
    String? dc(String tag) => opfDoc
        .findAllElements('dc:$tag')
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .firstOrNull;

    // 3. Read each spine item's XHTML in order.
    final blocks = <RawBlock>[];
    for (final ref in opfDoc.findAllElements('itemref')) {
      if (ref.getAttribute('linear') == 'no') continue;
      final idref = ref.getAttribute('idref');
      final href = idref == null ? null : hrefById[idref];
      if (href == null) continue;
      final html =
          fileText(resolveEpubHref(baseDir, href)) ?? fileText('$baseDir$href');
      if (html == null || html.isEmpty) continue;
      blocks.addAll(_html.convert(html));
    }

    if (blocks.isEmpty) return null;
    return ExtractionResult(
      blocks: blocks,
      title: title.isNotEmpty ? title : titleFromFileName(fileName),
      author: author,
      language: dc('language'),
      publisher: dc('publisher'),
      description: _clean(dc('description')),
    );
  }

  static String? _firstOrNull(List<String>? values) =>
      values?.map((v) => v.trim()).where((v) => v.isNotEmpty).firstOrNull;

  /// Descriptions in the wild often arrive as raw (X)HTML — strip tags and
  /// collapse whitespace so the details sheet gets plain prose.
  static String? _clean(String? raw) {
    if (raw == null) return null;
    final text = raw
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }

  /// Walks the OPF spine, resolving each linear item to its HTML content.
  /// Falls back to the flattened chapter tree if the spine can't be mapped.
  List<RawBlock> _extractInSpineOrder(EpubBook book) {
    final content = book.content;
    final spine = book.schema?.package?.spine;
    final manifest = book.schema?.package?.manifest;

    final blocks = <RawBlock>[];
    if (content != null && spine != null && manifest != null) {
      final hrefById = {
        for (final item in manifest.items)
          if (item.id != null && item.href != null) item.id!: item.href!,
      };
      for (final ref in spine.items) {
        if (!ref.isLinear) continue; // skip covers, nav docs
        final href = hrefById[ref.idRef];
        if (href == null) continue;
        final file = content.html[href] ?? content.html[_basename(href)];
        final htmlSource = file?.content;
        if (htmlSource == null || htmlSource.isEmpty) continue;
        blocks.addAll(_html.convert(htmlSource));
      }
    }

    if (blocks.isEmpty) {
      // Fallback: flattened chapter tree in reading order.
      for (final chapter in book.chapters) {
        _appendChapter(chapter, blocks);
      }
    }
    return blocks;
  }

  void _appendChapter(EpubChapter chapter, List<RawBlock> out) {
    final html = chapter.htmlContent;
    if (html != null && html.isNotEmpty) {
      out.addAll(_html.convert(html));
    }
    for (final sub in chapter.subChapters) {
      _appendChapter(sub, out);
    }
  }

  Uint8List? _coverBytes(EpubBook book) {
    final cover = book.coverImage;
    if (cover == null) return null;
    try {
      // Re-encode the decoded cover to PNG for a uniform on-disk format.
      return Uint8List.fromList(img.encodePng(cover));
    } catch (_) {
      return null;
    }
  }

  /// EPUB DRM leaves an `META-INF/encryption.xml`; parsing yields garbage,
  /// so detect it up front and fail with a helpful message.
  ///
  /// The same file is also used — far more often, by perfectly readable
  /// retail and indie books — for *font obfuscation* (IDPF / Adobe), which
  /// only scrambles embedded fonts we never read. So the book is rejected
  /// only when an encrypted resource is a content document.
  void _assertNotEncrypted(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      final file = archive.files
          .where((f) => f.name.toLowerCase() == 'meta-inf/encryption.xml')
          .firstOrNull;
      if (file == null) return;
      final xml = utf8.decode(file.content as List<int>, allowMalformed: true);
      if (encryptsContent(xml)) {
        throw const ExtractionException(
          'This EPUB is DRM-protected and cannot be imported.',
        );
      }
    } on ExtractionException {
      rethrow;
    } catch (_) {
      // Not a readable zip — let EpubReader surface the real error.
    }
  }

  /// Font-obfuscation algorithms: these never protect the text itself.
  static const _fontObfuscation = {
    'http://www.idpf.org/2008/embedding',
    'http://ns.adobe.com/pdf/enc#RC',
  };

  static final RegExp _contentDocument = RegExp(
    r'\.(x?html?|xml)$',
    caseSensitive: false,
  );

  /// True if [encryptionXml] lists an encrypted content document (real
  /// DRM), as opposed to only obfuscated fonts. An unparseable file is
  /// treated as DRM — we can't prove the text is readable.
  @visibleForTesting
  static bool encryptsContent(String encryptionXml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(encryptionXml);
    } on XmlException {
      return true;
    }
    for (final data in doc.findAllElements('EncryptedData', namespace: '*')) {
      final algorithm = data
          .findElements('EncryptionMethod', namespace: '*')
          .firstOrNull
          ?.getAttribute('Algorithm');
      if (algorithm != null && _fontObfuscation.contains(algorithm.trim())) {
        continue;
      }
      for (final ref in data.findAllElements(
        'CipherReference',
        namespace: '*',
      )) {
        var uri = ref.getAttribute('URI') ?? '';
        final hash = uri.indexOf('#');
        if (hash >= 0) uri = uri.substring(0, hash);
        if (_contentDocument.hasMatch(uri.trim())) return true;
      }
    }
    return false;
  }

  String _joinAuthors(List<String?> authors) =>
      authors.whereType<String>().where((a) => a.isNotEmpty).join(', ');

  /// Resolves a manifest [href] (relative to the OPF's [baseDir]) to an
  /// archive path: drops any fragment, percent-decodes ("Chapter%201.xhtml")
  /// and normalizes `./` and `../` segments ("../Text/ch1.xhtml").
  @visibleForTesting
  static String resolveEpubHref(String baseDir, String href) {
    var path = href;
    final hash = path.indexOf('#');
    if (hash >= 0) path = path.substring(0, hash);
    try {
      path = Uri.decodeFull(path);
    } catch (_) {
      // Malformed escape: use the href as written.
    }
    final segments = <String>[];
    for (final part in '$baseDir$path'.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isNotEmpty) segments.removeLast();
      } else {
        segments.add(part);
      }
    }
    return segments.join('/');
  }

  String _basename(String href) {
    final slash = href.lastIndexOf('/');
    return slash < 0 ? href : href.substring(slash + 1);
  }
}
