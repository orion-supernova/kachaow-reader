import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:epub_pro/epub_pro.dart';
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

    // 2. OPF manifest (id -> href) and spine (idref order).
    final opfDoc = XmlDocument.parse(opf);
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
      final html = fileText('$baseDir$href');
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
  void _assertNotEncrypted(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      final hasEncryption = archive.files.any(
        (f) => f.name.toLowerCase() == 'meta-inf/encryption.xml',
      );
      if (hasEncryption) {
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

  String _joinAuthors(List<String?> authors) =>
      authors.whereType<String>().where((a) => a.isNotEmpty).join(', ');

  String _basename(String href) {
    final slash = href.lastIndexOf('/');
    return slash < 0 ? href : href.substring(slash + 1);
  }
}
