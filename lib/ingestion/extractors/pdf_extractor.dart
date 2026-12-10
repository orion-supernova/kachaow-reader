import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'extractor.dart';
import 'pdf/flow_assembler.dart';
import 'pdf/page_analyzer.dart';
import 'pdf/pdf_layout.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// A page whose text yield is below this many non-space characters is
/// treated as image-only (scanned, or a picture page).
const int kImageOnlyPageChars = 15;

/// Garbage share above which a page's text is considered unreadable.
const double kGarbledPageRatio = 0.3;

/// Thrown when the PDF has (almost) no text layer — pages are images. The
/// [scan] carries what *was* found so on-device OCR can fill the pages in.
class ScannedPdfException extends ExtractionException {
  const ScannedPdfException(this.scan)
    : super(
        'This PDF is scanned images (no selectable text), and text '
        'recognition isn’t available on this device.',
      );

  final PdfScan scan;
}

/// Thrown for a password-protected PDF we can't open.
class EncryptedPdfException extends ExtractionException {
  const EncryptedPdfException()
    : super(
        'This PDF is password-protected. Remove the password (for example '
        'by printing it to a new PDF) and import it again.',
      );
}

/// The result of reading every page of a PDF, before assembly: per-page
/// lines in reading order, the outline, metadata, and diagnostics. Kept
/// separate from the assembled block stream so pages can be replaced
/// (second text engine, OCR) before cleanup runs.
class PdfScan {
  PdfScan({
    required this.pages,
    required this.pageCount,
    this.outline = const [],
    this.title,
    this.author,
    this.subject,
    this.failedPages = const [],
  });

  final List<AnalyzedPage> pages;
  final int pageCount;
  final List<PdfOutlineEntry> outline;
  final String? title;
  final String? author;
  final String? subject;

  /// Pages the text engine threw on (damaged content streams).
  final List<int> failedPages;

  int get totalChars => pages.fold(0, (n, p) => n + p.charCount);

  /// Pages with (almost) no text.
  List<int> get imageOnlyPages => [
    for (final p in pages)
      if (p.charCount < kImageOnlyPageChars) p.pageIndex,
  ];

  /// Pages whose text is mostly unmappable glyphs.
  List<int> get garbledPages => [
    for (final p in pages)
      if (p.charCount >= kImageOnlyPageChars &&
          p.garbageRatio > kGarbledPageRatio)
        p.pageIndex,
  ];

  /// Too little text for the page count: a scan without a text layer.
  bool get looksScanned {
    if (pageCount == 0) return false;
    if (totalChars / pageCount < 20) return true;
    return imageOnlyPages.length >= pageCount * 0.8;
  }

  /// A copy with some pages replaced (by index).
  PdfScan replacing(Map<int, AnalyzedPage> replacements) => PdfScan(
    pages: [for (final p in pages) replacements[p.pageIndex] ?? p],
    pageCount: pageCount,
    outline: outline,
    title: title,
    author: author,
    subject: subject,
    failedPages: [
      for (final f in failedPages)
        if (!replacements.containsKey(f)) f,
    ],
  );
}

/// What the PDF path adds to [ExtractionResult]: counters and warnings
/// for the quality report.
class PdfExtractionResult extends ExtractionResult {
  const PdfExtractionResult({
    required super.blocks,
    super.title,
    super.author,
    super.pageCount,
    super.description,
    this.footnoteMarkersDropped = 0,
    this.pagesRecognized = 0,
    this.unreadablePages = 0,
    this.warnings = const [],
  });

  final int footnoteMarkersDropped;
  final int pagesRecognized;
  final int unreadablePages;
  final List<String> warnings;
}

/// PDF text extractor built on Syncfusion's pure-Dart text extraction.
///
/// Pages are read one at a time (so a 1000-page book never holds the
/// whole document's text twice), turned into positioned words, and handed
/// to [PdfPageAnalyzer] for reading order, columns and drop caps; then
/// [PdfFlowAssembler] moves asides out of the flow and applies the
/// bookmark outline. The shared cleanup passes do the rest.
///
/// Scanned and garbled pages are detected here; recovering them (second
/// text engine, on-device OCR) needs the platform and happens on the main
/// isolate in `pdf_import.dart`.
class PdfExtractor implements Extractor {
  const PdfExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final scan = scanPdf(bytes);
    if (scan.looksScanned) throw ScannedPdfException(scan);
    return buildPdfResult(scan, fileName: fileName);
  }
}

/// Builds the extraction result from a (possibly repaired) scan.
PdfExtractionResult buildPdfResult(
  PdfScan scan, {
  required String fileName,
  int pagesRecognized = 0,
  List<int> unreadable = const [],
  List<String> extraWarnings = const [],
}) {
  final assembler = PdfFlowAssembler(scan.pages, outline: scan.outline);
  final blocks = assembler.assemble();
  final warnings = <String>[...extraWarnings];
  final unreadablePages = {...unreadable, ...scan.garbledPages};
  if (unreadablePages.isNotEmpty) {
    warnings.add(
      unreadablePages.length == 1
          ? '1 page uses a font without a text map; its text may be '
                'garbled or missing.'
          : '${unreadablePages.length} pages use fonts without a text map; '
                'their text may be garbled or missing.',
    );
  }
  if (scan.failedPages.isNotEmpty) {
    warnings.add(
      '${scan.failedPages.length} damaged page(s) could not be read.',
    );
  }
  final s = assembler.stats;
  if (s.footnotesMoved + s.marginalNotesMoved + s.captionsMoved > 0) {
    warnings.add(
      'Footnotes, margin notes and captions were moved to the end of '
      'their section.',
    );
  }
  final subject = scan.subject?.trim() ?? '';
  final title = scan.title?.trim() ?? '';
  return PdfExtractionResult(
    blocks: blocks,
    title: title.isNotEmpty ? title : titleFromFileName(fileName),
    author: scan.author?.trim() ?? '',
    pageCount: scan.pageCount,
    description: subject.isNotEmpty ? subject : null,
    footnoteMarkersDropped: scan.pages.fold(
      0,
      (n, p) => n + p.superscriptsDropped,
    ),
    pagesRecognized: pagesRecognized,
    unreadablePages: unreadablePages.length + scan.failedPages.length,
    warnings: warnings,
  );
}

/// Opens [bytes] with Syncfusion and analyzes every page. Throws
/// [ExtractionException] for encrypted, empty or unopenable files.
PdfScan scanPdf(Uint8List bytes) {
  PdfDocument? document;
  try {
    document = PdfDocument(inputBytes: bytes);
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('password') || msg.contains('encrypt')) {
      throw const EncryptedPdfException();
    }
    throw PdfOpenException('$e');
  }

  try {
    final pageCount = document.pages.count;
    if (pageCount == 0) {
      throw const ExtractionException('This PDF has no pages.');
    }
    const analyzer = PdfPageAnalyzer();
    final extractor = PdfTextExtractor(document);
    final pages = <AnalyzedPage>[];
    final failed = <int>[];
    for (var i = 0; i < pageCount; i++) {
      final page = document.pages[i];
      final size = page.size;
      List<TextLine> lines;
      try {
        lines = extractor.extractTextLines(startPageIndex: i, endPageIndex: i);
      } catch (_) {
        failed.add(i);
        lines = const [];
      }
      pages.add(
        analyzer.analyze(
          PdfPageInput(
            pageIndex: i,
            width: size.width,
            height: size.height,
            words: _wordsOf(lines),
          ),
        ),
      );
    }

    final info = document.documentInformation;
    return PdfScan(
      pages: pages,
      pageCount: pageCount,
      outline: _outline(document),
      title: info.title,
      author: info.author,
      subject: info.subject,
      failedPages: failed,
    );
  } finally {
    document.dispose();
  }
}

/// The file isn't a PDF Syncfusion can parse (broken xref, truncated
/// download). The import flow retries with the second engine.
class PdfOpenException extends ExtractionException {
  const PdfOpenException(this.detail)
    : super('This PDF could not be opened — the file looks damaged.');

  final String detail;
}

/// Rebuilds words from glyph boxes. Syncfusion splits words only at space
/// characters, so two separately positioned text runs with a visible gap
/// but no space glyph ("was" + "under") would fuse, while a word split
/// into kerned runs is fine either way. Glyph geometry settles both: a
/// gap wider than ~0.12 em starts a new word.
List<PdfWord> _wordsOf(List<TextLine> lines) {
  final words = <PdfWord>[];
  for (final line in lines) {
    final vertical = _isVertical(line);
    final lastWord = line.wordCollection.lastWhere(
      (w) => w.text.trim().isNotEmpty,
      orElse: () => line.wordCollection.first,
    );
    for (final w in line.wordCollection) {
      if (w.text.trim().isEmpty) continue;
      // A lone line-end hyphen sometimes gets a bogus x position (left of
      // the word it ends); in content order it follows that word, so glue
      // it on rather than trusting its box.
      if (identical(w, lastWord) &&
          _hyphenOnly.hasMatch(w.text.trim()) &&
          words.isNotEmpty) {
        final prev = words.removeLast();
        words.add(prev.copyWith(text: '${prev.text}-'));
        continue;
      }
      final name = w.fontName.toLowerCase();
      final bold =
          w.fontStyle.contains(PdfFontStyle.bold) ||
          name.contains('bold') ||
          name.contains('black') ||
          name.contains('heavy') ||
          name.contains('semibold');
      final italic =
          w.fontStyle.contains(PdfFontStyle.italic) ||
          name.contains('italic') ||
          name.contains('oblique');
      // Producers that scale text through the matrix (Tf 1 + a scaled Tm)
      // report a nominal size of 1; the box height is the real size then.
      final boxHeight = w.bounds.height.abs();
      final fontSize = w.fontSize > 0 && w.fontSize >= boxHeight * 0.5
          ? w.fontSize
          : (boxHeight > 0 ? boxHeight : 10.0);
      final glyphs = w.glyphs;
      // A real gap stands out from the word's own glyph spacing: tracking
      // or imprecise glyph widths shift every gap a little, a missing
      // space glyph leaves one gap much wider than the rest.
      final gaps = <double>[
        for (var k = 1; k < glyphs.length; k++)
          glyphs[k].bounds.left - glyphs[k - 1].bounds.right,
      ]..sort();
      final typicalGap = gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2];
      final splitGap = [fontSize * 0.18, typicalGap * 2.5 + fontSize * 0.05]
          .reduce((a, b) => a > b ? a : b);
      if (glyphs.isEmpty || glyphs.length != w.text.length) {
        final b = w.bounds;
        words.add(
          PdfWord(
            w.text,
            left: b.left,
            top: b.top,
            right: b.right,
            bottom: b.bottom,
            fontSize: fontSize,
            bold: bold,
            italic: italic,
            rotated: vertical,
          ),
        );
        continue;
      }
      var buf = StringBuffer();
      double? l, t, r, b;
      var rotated = vertical;
      void emit() {
        if (buf.isNotEmpty && l != null) {
          words.add(
            PdfWord(
              buf.toString(),
              left: l!,
              top: t!,
              right: r!,
              bottom: b!,
              fontSize: fontSize,
              bold: bold,
              italic: italic,
              rotated: rotated,
            ),
          );
        }
        buf = StringBuffer();
        l = t = r = b = null;
        rotated = vertical;
      }

      for (final g in glyphs) {
        if (g.text.trim().isEmpty) {
          emit();
          continue;
        }
        final gb = g.bounds;
        if (r != null && gb.left - r! > splitGap) emit();
        buf.write(g.text);
        l = l == null ? gb.left : (gb.left < l! ? gb.left : l);
        t = t == null ? gb.top : (gb.top < t! ? gb.top : t);
        r = r == null ? gb.right : (gb.right > r! ? gb.right : r);
        b = b == null ? gb.bottom : (gb.bottom > b! ? gb.bottom : b);
        rotated = rotated || g.isRotated;
      }
      emit();
    }
  }
  return words;
}

final RegExp _hyphenOnly = RegExp(r'^[-\u00AD\u2010\u2011]$', unicode: true);

/// Text drawn rotated (spine text, sideways labels): Syncfusion reports
/// unrotated glyph boxes that step down or up the page instead of across.
bool _isVertical(TextLine line) {
  final glyphs = [
    for (final w in line.wordCollection)
      for (final g in w.glyphs)
        if (g.text.trim().isNotEmpty) g,
  ];
  if (glyphs.length < 3) return false;
  var vertical = 0;
  for (var i = 1; i < glyphs.length; i++) {
    final a = glyphs[i - 1].bounds;
    final b = glyphs[i].bounds;
    final fs = glyphs[i].fontSize > 0 ? glyphs[i].fontSize : b.height;
    if ((b.top - a.top).abs() > fs * 0.4 && (b.left - a.left).abs() < fs * 0.3) {
      vertical++;
    }
  }
  return vertical * 2 > glyphs.length - 1;
}

List<PdfOutlineEntry> _outline(PdfDocument document) {
  final out = <PdfOutlineEntry>[];
  void walk(PdfBookmarkBase base, int depth) {
    if (depth > 5) return;
    final count = base.count;
    for (var i = 0; i < count; i++) {
      try {
        final b = base[i];
        PdfPage? page;
        try {
          page = b.destination?.page ?? b.namedDestination?.destination?.page;
        } catch (_) {
          page = null;
        }
        if (page != null) {
          final index = document.pages.indexOf(page);
          final title = b.title.trim();
          if (index >= 0 && title.isNotEmpty) {
            out.add(PdfOutlineEntry(title, index, depth));
          }
        }
        walk(b, depth + 1);
      } catch (_) {
        // A broken outline entry shouldn't sink the import.
      }
    }
  }

  try {
    walk(document.bookmarks, 0);
  } catch (_) {}
  return out;
}
