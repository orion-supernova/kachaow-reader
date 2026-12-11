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
import 'image_info.dart';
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
      throw const ExtractionException(ImportIssueCode.epubOpenFailed);
    }
    _assertNotEncrypted(archive);

    final opfPath = OpfPackage.findOpfPath(archive);
    final pkg = opfPath == null ? null : OpfPackage.parse(archive, opfPath);
    if (pkg == null) {
      throw const ExtractionException(ImportIssueCode.epubUnreadable);
    }

    final toc = pkg.readToc(archive);
    final coverPath = _coverPath(archive, pkg);
    final pictures = EpubFigureResolver(archive, coverPath: coverPath);
    var book = _readSpine(archive, pkg, toc, pictures, strict: true);
    if (!book.blocks.any((b) => !b.isFigure)) {
      // Nothing but front matter / non-linear items: keep what there is
      // (a title page may be the only text in a picture book).
      book = _readSpine(
        archive,
        pkg,
        toc,
        EpubFigureResolver(archive, coverPath: coverPath),
        strict: false,
      );
    }
    if (!book.blocks.any((b) => !b.isFigure)) {
      throw const ExtractionException(ImportIssueCode.epubNoText);
    }

    final meta = pkg.metadata;
    return ExtractionResult(
      blocks: book.blocks,
      title: meta.title ?? book.fallbackTitle ?? titleFromFileName(fileName),
      author: meta.author ?? '',
      coverBytes: _coverBytes(archive, coverPath),
      language: meta.language,
      publisher: meta.publisher,
      description: meta.description,
      warnings: [
        if (book.fragmentary)
          const ImportIssue(ImportIssueCode.epubFixedLayout),
      ],
    );
  }

  _SpineRead _readSpine(
    EpubArchive archive,
    OpfPackage pkg,
    List<TocEntry> toc,
    EpubFigureResolver pictures, {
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
        collectFigures: true,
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
      // Pictures resolve against their own document's folder. Replaced in
      // place: block indices (the TOC's anchors) must not move.
      final blocks = conversion.blocks;
      for (var i = 0; i < blocks.length; i++) {
        final f = blocks[i].figure;
        if (f != null) {
          blocks[i] = RawBlock.figureBlock(pictures.resolve(dir, f));
        }
      }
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

    final blocks = normalizeHeadingLevels(applyTocHeadings(docs, toc))
      // Pictures that could not be found or read, decorations, the cover.
      ..removeWhere((b) => b.isFigure && b.figure?.bytes == null);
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

  /// The archive path of the cover image, if the book declares or
  /// plainly names one.
  String? _coverPath(EpubArchive archive, OpfPackage pkg) {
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
          final src = imageSource(el);
          if (src == null) continue;
          path = archive.resolve(EpubArchive.dirOf(page), src);
          if (path != null) break;
        }
      }
    }
    return path == null ? null : archive.find(path);
  }

  Uint8List? _coverBytes(EpubArchive archive, String? path) {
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
      throw const ExtractionException(ImportIssueCode.epubDrm);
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

/// Turns the pictures the HTML walker found into stored-ready images:
/// resolves each source against its document, reads and sizes it, and
/// leaves out what isn't an illustration — decorations under
/// [kMinFigurePixels], unreadable or vector images, and the cover (it is
/// already the book's cover). Each file is read once however often the
/// book shows it, and the whole book stays within a storage budget.
///
/// Memory: the budget is checked against each entry's *declared* size
/// before anything is decompressed, so a book far past the budget costs
/// no more than one within it; and [EpubArchive.bytes] keeps no copy, so
/// only the pictures that are kept stay in memory.
@visibleForTesting
class EpubFigureResolver {
  EpubFigureResolver(
    this.archive, {
    this.coverPath,
    this.maxTotalBytes = defaultMaxTotalBytes,
    this.maxFigures = defaultMaxFigures,
    this.maxImageBytes = defaultMaxImageBytes,
  });

  final EpubArchive archive;
  final String? coverPath;
  final int maxTotalBytes;
  final int maxFigures;
  final int maxImageBytes;

  final Map<String, SizedImage?> _cache = {};
  int _bytes = 0;
  int _count = 0;

  /// Room for illustrated books (art books run to a few hundred MB) while
  /// a pathological file can't fill the device.
  static const int defaultMaxTotalBytes = 300 << 20;
  static const int defaultMaxFigures = 4000;

  /// A single picture larger than this is left out: no book illustration
  /// needs it, and the reader decodes pictures at screen size anyway.
  static const int defaultMaxImageBytes = 20 << 20;

  /// Bytes of the pictures kept so far.
  int get keptBytes => _bytes;

  /// [figure] with bytes and size, or unchanged (no bytes) when it is to
  /// be left out.
  RawFigure resolve(String docDir, RawFigure figure) {
    final path = archive.resolve(docDir, figure.src);
    if (path == null) return figure;
    if (coverPath != null && path.toLowerCase() == coverPath!.toLowerCase()) {
      return figure;
    }
    final image = _cache.containsKey(path)
        ? _cache[path]
        : _cache[path] = _admit(path);
    if (image == null) return figure;
    return figure.copyWith(
      bytes: image.bytes,
      width: image.width,
      height: image.height,
    );
  }

  /// Reads [path] if it fits the budgets — judged first by its declared
  /// size, before decompressing, then by what it really holds — and
  /// counts it against them.
  SizedImage? _admit(String path) {
    if (_count >= maxFigures) return null;
    final declared = archive.declaredSize(path);
    if (declared == null || !_fits(declared)) return null;
    final bytes = archive.bytes(path);
    if (bytes == null || !_fits(bytes.length)) return null;
    final image = normalizeImage(bytes);
    if (image == null || !_fits(image.bytes.length)) return null;
    if (image.width < kMinFigurePixels || image.height < kMinFigurePixels) {
      return null;
    }
    _count++;
    _bytes += image.bytes.length;
    return image;
  }

  bool _fits(int size) =>
      size >= 64 && size <= maxImageBytes && _bytes + size <= maxTotalBytes;
}

class _SpineRead {
  const _SpineRead(this.blocks, this.fragmentary, this.fallbackTitle);
  final List<RawBlock> blocks;
  final bool fragmentary;
  final String? fallbackTitle;
}
