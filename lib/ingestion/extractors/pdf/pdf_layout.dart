import '../raw_block.dart';

/// One positioned run of text on a PDF page, engine-neutral: Syncfusion
/// words, pdfrx character runs and OCR word boxes are all converted to
/// this before layout analysis, so drop caps, columns and headings work
/// the same whatever produced the text.
///
/// Coordinates are PDF points with a top-left origin (y grows downward).
class PdfWord {
  const PdfWord(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.fontSize,
    this.bold = false,
    this.italic = false,
    this.rotated = false,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double fontSize;
  final bool bold;
  final bool italic;

  /// Drawn at an angle (spine text, rotated tables): skipped from flow.
  final bool rotated;

  double get width => right - left;
  double get height => bottom - top;
  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;

  PdfWord copyWith({String? text, double? left, double? right}) => PdfWord(
    text ?? this.text,
    left: left ?? this.left,
    top: top,
    right: right ?? this.right,
    bottom: bottom,
    fontSize: fontSize,
    bold: bold,
    italic: italic,
    rotated: rotated,
  );
}

/// The words of one page plus its size — the analyzer's whole input.
class PdfPageInput {
  const PdfPageInput({
    required this.pageIndex,
    required this.width,
    required this.height,
    required this.words,
  });

  final int pageIndex;
  final double width;
  final double height;
  final List<PdfWord> words;
}

/// One entry of the document outline (bookmarks): its title, the page its
/// destination points at, and its nesting depth (0 = top level).
class PdfOutlineEntry {
  const PdfOutlineEntry(this.title, this.pageIndex, this.depth);

  final String title;
  final int pageIndex;
  final int depth;
}

/// A visual line after layout analysis: words joined with the right
/// spacing, styled spans, and its box.
class LayoutLine {
  LayoutLine({
    required this.text,
    required this.spans,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.fontSize,
    required this.column,
    this.isDropCap = false,
    this.leadInitial,
  });

  final String text;
  final List<StyleSpan> spans;
  double left;
  final double top;
  final double right;
  final double bottom;
  final double fontSize;

  /// Column index left to right; -1 for a line spanning the gutters.
  final int column;

  /// An oversized initial, emitted just before the line it starts.
  final bool isDropCap;

  /// Size/gap facts when the line starts with a lone capital letter kept
  /// inline (not lifted out as a drop cap).
  final LeadInitial? leadInitial;

  double get width => right - left;
}

/// One page after layout analysis: lines in reading order plus what the
/// analyzer learned about the page.
class AnalyzedPage {
  AnalyzedPage({
    required this.pageIndex,
    required this.width,
    required this.height,
    required this.lines,
    this.columnCount = 1,
    this.superscriptsDropped = 0,
    this.rotatedWordsSkipped = 0,
    this.charCount = 0,
    this.garbageRatio = 0,
  });

  final int pageIndex;
  final double width;
  final double height;
  final List<LayoutLine> lines;
  final int columnCount;
  final int superscriptsDropped;
  final int rotatedWordsSkipped;

  /// Non-space characters on the page (0 → an image-only page).
  final int charCount;

  /// Share of unmappable/garbled text (see `TextHygiene.garbageRatio`).
  final double garbageRatio;

  String get plainText => lines.map((l) => l.text).join('\n');
}
