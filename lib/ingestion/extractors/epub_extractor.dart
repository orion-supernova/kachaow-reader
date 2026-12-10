import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:html/parser.dart' as html_parser;
import 'package:image/image.dart' as img;
import 'package:xml/xml.dart';

import 'epub/epub_archive.dart';
import 'epub/opf_package.dart';
import 'epub/toc_headings.dart';
import 'extractor.dart';
import 'html/css.dart';
import 'html/text_hygiene.dart';
import 'html_blocks.dart';
import 'raw_block.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// EPUB 2/3 extractor, written to read the files people actually have
/// rather than the ones the spec describes.
///
/// It reads the zip directly (no all-or-nothing EPUB library: a single
/// malformed TOC or missing image used to fail the whole import) and
/// tolerates: a missing or wrong `container.xml` / `mimetype`, OPF files in
/// odd places, malformed XML, backslash and case-mismatched paths,
/// percent-encoded and `../` hrefs, missing spine items, duplicate
/// idrefs, and legacy-encoded documents.
///
/// Reading order is the spine; `linear="no"` items, the navigation
/// document, and declared front matter (cover, title page, copyright,
/// contents) are skipped unless nothing else has text. Chapter structure
/// comes from the TOC (nav or NCX) — see [applyTocHeadings] — and each
/// document's own markup and CSS — see [HtmlBlockConverter].
class EpubExtractor implements Extractor {
  const EpubExtractor();

  static const _html = HtmlBlockConverter();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final archive = EpubArchive.open(bytes);
    if (archive == null) {
      throw const ExtractionException(
        'This EPUB could not be opened. The file may be damaged or not '
        'actually an EPUB.',
      );
    }
    _assertNotEncrypted(archive);

    final opfPath = OpfPackage.findOpfPath(archive);
    final pkg = opfPath == null ? null : OpfPackage.parse(archive, opfPath);
    if (pkg == null) {
      throw const ExtractionException(
        'This EPUB could not be read. It may be corrupt, empty, or use an '
        'unsupported structure.',
      );
    }

    final toc = pkg.readToc(archive);
    var book = _readSpine(archive, pkg, toc, strict: true);
    if (book.blocks.isEmpty) {
      // Nothing but front matter / non-linear items: keep what there is
      // (a title page may be the only text in a picture book).
      book = _readSpine(archive, pkg, toc, strict: false);
    }
    if (book.blocks.isEmpty) {
      throw const ExtractionException(
        'This EPUB has no readable text. It may contain only images.',
      );
    }

    final meta = pkg.metadata;
    return ExtractionResult(
      blocks: book.blocks,
      title: meta.title ?? book.fallbackTitle ?? titleFromFileName(fileName),
      author: meta.author ?? '',
      coverBytes: _coverBytes(archive, pkg),
      language: meta.language,
      publisher: meta.publisher,
      description: meta.description,
      warnings: [
        if (book.fragmentary)
          'This is a fixed-layout book whose text is stored in scattered '
              'pieces; some words or line breaks may be out of place.',
      ],
    );
  }

  _SpineRead _readSpine(
    EpubArchive archive,
    OpfPackage pkg,
    List<TocEntry> toc, {
    required bool strict,
  }) {
    final frontMatter = strict
        ? pkg.frontMatterPaths(archive)
        : const <String>{};
    final navPath = pkg.navItem?.path;
    final sheets = <String, CssStyleSheet?>{};
    final seen = <String>{};
    final docs = <SpineDocument>[];
    final deferred = <ManifestItem>[];
    var fragmentary = false;
    String? fallbackTitle;

    CssStyleSheet? loadSheet(String docDir, String href) {
      final path =
          archive.resolve(docDir, href) ??
          EpubArchive.resolveHref(docDir, href);
      return sheets.putIfAbsent(path, () {
        final css = archive.text(path);
        return css == null ? null : CssStyleSheet.parse(css);
      });
    }

    void read(ManifestItem item, {required bool fixedLayout}) {
      final source = archive.text(item.path);
      if (source == null || source.trim().isEmpty) return; // missing file
      final dir = EpubArchive.dirOf(item.path);
      final conversion = _html.convertDocument(
        source,
        loadStylesheet: (href) => loadSheet(dir, href),
        fixedLayout: fixedLayout,
        skipFrontMatter: strict,
      );
      fallbackTitle ??= conversion.firstHeading;
      if (conversion.blocks.isEmpty) return;
      if (strict) {
        final small = conversion.textChars < 3000;
        if (small && frontMatter.contains(item.path)) return;
        if (small && _frontMatterName.hasMatch(_basename(item.path))) return;
        if (_isContentsPage(conversion)) return;
      }
      if (conversion.fragmentary) fragmentary = true;
      docs.add(SpineDocument(item.path, conversion));
    }

    for (final ref in pkg.spine) {
      final item = pkg.manifest[ref.idref];
      if (item == null || !item.isDocument) continue;
      if (!seen.add(item.path)) continue; // duplicate idref
      if (item.path == navPath && strict) continue;
      if (!ref.linear) {
        deferred.add(item);
        continue;
      }
      final fixed =
          pkg.fixedLayout ||
          ref.properties.contains('rendition:layout-pre-paginated');
      read(item, fixedLayout: fixed);
    }
    if (!strict) {
      // Non-linear items (pop-up notes, answer keys, covers) only when
      // the linear reading order had nothing.
      for (final item in deferred) {
        read(item, fixedLayout: pkg.fixedLayout);
      }
    }
    if (docs.isEmpty && pkg.spine.isEmpty && !strict) {
      // No spine at all: every content document, in manifest order.
      for (final item in pkg.manifest.values) {
        if (item.isDocument && item.path != navPath && seen.add(item.path)) {
          read(item, fixedLayout: pkg.fixedLayout);
        }
      }
    }

    final blocks = normalizeHeadingLevels(applyTocHeadings(docs, toc));
    return _SpineRead(blocks, fragmentary, fallbackTitle);
  }

  static final RegExp _frontMatterName = RegExp(
    r'^(cover|cover-?page|titlepage|title-page|title_page|title|halftitle|'
    r'half-title|toc|contents|copyright|copyright-?page|imprint|colophon|'
    r'nav)(\d*)\.(x?html?|xml)$',
    caseSensitive: false,
  );

  /// An HTML table of contents in the spine (EPUB 2 books, or a visible
  /// contents page beside the nav): nearly all of its text is links.
  static bool _isContentsPage(HtmlConversion c) =>
      c.blocks.length >= 3 &&
      c.textChars > 0 &&
      c.linkChars >= c.textChars * 0.6;

  static String _basename(String path) {
    final slash = path.lastIndexOf('/');
    return slash < 0 ? path : path.substring(slash + 1);
  }

  // -------------------------------------------------------------------------
  // Cover

  Uint8List? _coverBytes(EpubArchive archive, OpfPackage pkg) {
    String? path = pkg.coverId == null ? null : pkg.manifest[pkg.coverId]?.path;
    if (path != null && !(pkg.manifest[pkg.coverId]?.isImage ?? false)) {
      path = null;
    }
    path ??= pkg.manifest.values
        .where(
          (i) =>
              i.isImage &&
              (i.id.toLowerCase().contains('cover') ||
                  i.path.toLowerCase().contains('cover')),
        )
        .firstOrNull
        ?.path;
    if (path == null) {
      // The guide's cover page: its first image.
      for (final (type, page) in pkg.guide) {
        if (type != 'cover') continue;
        final source = archive.text(page);
        if (source == null) continue;
        final doc = html_parser.parse(prepareMarkup(source));
        for (final el in doc.querySelectorAll('img, image')) {
          final src =
              el.attributes['src'] ??
              el.attributes['xlink:href'] ??
              el.attributes['href'];
          if (src == null) continue;
          path = archive.resolve(EpubArchive.dirOf(page), src);
          if (path != null) break;
        }
      }
    }
    if (path == null) return null;
    final bytes = archive.bytes(path);
    if (bytes == null) return null;
    try {
      final image = img.decodeImage(bytes);
      if (image == null) return null;
      // Re-encode the decoded cover to PNG for a uniform on-disk format.
      return Uint8List.fromList(img.encodePng(image));
    } catch (_) {
      return null;
    }
  }

  // -------------------------------------------------------------------------
  // DRM

  /// EPUB DRM leaves an `META-INF/encryption.xml`; parsing yields garbage,
  /// so detect it up front and fail with a helpful message.
  ///
  /// The same file is also used — far more often, by perfectly readable
  /// retail and indie books — for *font obfuscation* (IDPF / Adobe), which
  /// only scrambles embedded fonts we never read. So the book is rejected
  /// only when an encrypted resource is a content document.
  void _assertNotEncrypted(EpubArchive archive) {
    final xml = archive.text('META-INF/encryption.xml');
    if (xml == null) return;
    if (encryptsContent(xml)) {
      throw const ExtractionException(
        'This EPUB is DRM-protected and cannot be imported.',
      );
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

  /// Resolves a manifest [href] (relative to the OPF's [baseDir]) to an
  /// archive path: drops any fragment, percent-decodes ("Chapter%201.xhtml")
  /// and normalizes `./` and `../` segments ("../Text/ch1.xhtml").
  @visibleForTesting
  static String resolveEpubHref(String baseDir, String href) =>
      EpubArchive.resolveHref(baseDir, href);
}

class _SpineRead {
  const _SpineRead(this.blocks, this.fragmentary, this.fallbackTitle);
  final List<RawBlock> blocks;
  final bool fragmentary;
  final String? fallbackTitle;
}
