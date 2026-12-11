import 'dart:typed_data';

/// Inline style run over a [RawBlock]'s text, in code-unit offsets.
class StyleSpan {
  const StyleSpan(
    this.start,
    this.end, {
    this.italic = false,
    this.bold = false,
  });

  final int start;
  final int end; // exclusive
  final bool italic;
  final bool bold;

  StyleSpan shift(int delta) =>
      StyleSpan(start + delta, end + delta, italic: italic, bold: bold);
}

enum BlockKind {
  /// A logical paragraph (already complete).
  paragraph,

  /// A heading/title block.
  heading,

  /// One *physical* line from a layout-based source (PDF, hard-wrapped
  /// TXT). Lines are candidates for merge/strip passes before they become
  /// paragraphs.
  line,

  /// An illustration ([RawBlock.figure]) between paragraphs. Never text:
  /// the tokenizer records it beside the token stream, not in it.
  figure,
}

/// A picture found in the source, travelling through extraction as a
/// [BlockKind.figure] block. The HTML walker fills in [src] (as written in
/// the markup); the format's extractor then resolves it and supplies
/// [bytes] and the pixel size. A figure that never gets bytes is dropped.
class RawFigure {
  const RawFigure({
    required this.src,
    this.alt,
    this.caption,
    this.bytes,
    this.width = 0,
    this.height = 0,
  });

  final String src;
  final String? alt;
  final String? caption;
  final Uint8List? bytes;
  final int width;
  final int height;

  RawFigure copyWith({
    String? caption,
    Uint8List? bytes,
    int? width,
    int? height,
  }) => RawFigure(
    src: src,
    alt: alt,
    caption: caption ?? this.caption,
    bytes: bytes ?? this.bytes,
    width: width ?? this.width,
    height: height ?? this.height,
  );
}

/// Layout facts about a line whose first word is a lone capital letter
/// ("A long time…"), measured by the PDF analyzer. They tell a
/// decorative initial set apart from its word (join) from the one-letter
/// word "A"/"I"/"O" (keep the space).
class LeadInitial {
  const LeadInitial({required this.scale, this.wideGap = false});

  /// The initial's font size over the size of the rest of the line.
  final double scale;

  /// The gap after the initial is a layout gap (much wider than the
  /// line's word spaces), not an ordinary space.
  final bool wideGap;
}

/// The common intermediate representation every extractor emits and every
/// cleanup pass transforms. Layout metadata ([pageIndex], [y]...) is only
/// present for coordinate-based sources and lets the PDF passes detect
/// running headers, footers and page numbers.
class RawBlock {
  RawBlock(
    this.text, {
    this.kind = BlockKind.paragraph,
    this.spans = const [],
    this.pageIndex,
    this.y,
    this.x,
    this.width,
    this.pageHeight,
    this.pageWidth,
    this.fontSize,
    this.leadInitial,
    this.level,
    this.quote = false,
    this.centered = false,
    this.breakBefore = false,
    this.figure,
  });

  /// A [BlockKind.figure] block for [figure].
  RawBlock.figureBlock(RawFigure this.figure)
    : text = '',
      kind = BlockKind.figure,
      spans = const [],
      pageIndex = null,
      y = null,
      x = null,
      width = null,
      pageHeight = null,
      pageWidth = null,
      fontSize = null,
      leadInitial = null,
      level = null,
      quote = false,
      centered = false,
      breakBefore = false;

  /// The picture of a [BlockKind.figure] block; null for text blocks.
  final RawFigure? figure;

  bool get isFigure => kind == BlockKind.figure;

  /// The text. A `\n` inside a paragraph is a line break the source meant
  /// (verse, an address) and is kept as one; everything else is spaces.
  final String text;
  final BlockKind kind;

  /// Heading level 1–6 for [BlockKind.heading] (null = unknown → 1).
  final int? level;

  /// A block quotation.
  final bool quote;

  /// Centred in the source (epigraph, dedication, title page).
  final bool centered;

  /// A scene/section break (`* * *`, `<hr>`) comes before this block.
  final bool breakBefore;
  final List<StyleSpan> spans;

  final int? pageIndex;
  final double? y;
  final double? x;
  final double? width;
  final double? pageHeight;
  final double? pageWidth;
  final double? fontSize;

  /// See [LeadInitial]; null when unknown or the line doesn't start with
  /// a lone capital.
  final LeadInitial? leadInitial;

  bool get hasCoordinates => pageIndex != null && y != null;

  RawBlock withText(String newText, {List<StyleSpan>? newSpans}) => RawBlock(
    newText,
    kind: kind,
    spans: newSpans ?? spans,
    pageIndex: pageIndex,
    y: y,
    x: x,
    width: width,
    pageHeight: pageHeight,
    pageWidth: pageWidth,
    fontSize: fontSize,
    leadInitial: leadInitial,
    level: level,
    quote: quote,
    centered: centered,
    breakBefore: breakBefore,
    figure: figure,
  );

  /// A copy with structural attributes changed.
  RawBlock withStructure({
    BlockKind? kind,
    int? level,
    bool? quote,
    bool? centered,
    bool? breakBefore,
  }) => RawBlock(
    text,
    kind: kind ?? this.kind,
    spans: spans,
    pageIndex: pageIndex,
    y: y,
    x: x,
    width: width,
    pageHeight: pageHeight,
    pageWidth: pageWidth,
    fontSize: fontSize,
    leadInitial: leadInitial,
    level: level ?? this.level,
    quote: quote ?? this.quote,
    centered: centered ?? this.centered,
    breakBefore: breakBefore ?? this.breakBefore,
    figure: figure,
  );

  RawBlock withKind(BlockKind newKind) => RawBlock(
    text,
    kind: newKind,
    spans: spans,
    pageIndex: pageIndex,
    y: y,
    x: x,
    width: width,
    pageHeight: pageHeight,
    pageWidth: pageWidth,
    fontSize: fontSize,
    leadInitial: leadInitial,
    level: level,
    quote: quote,
    centered: centered,
    breakBefore: breakBefore,
    figure: figure,
  );

  /// Applies [transform] to each styled segment of the text independently
  /// and rebuilds the span offsets. Safe for transforms that change
  /// segment length (e.g. ligature expansion) because offsets are
  /// recomputed from the transformed segments.
  RawBlock mapSegments(String Function(String segment) transform) {
    if (spans.isEmpty) return withText(transform(text), newSpans: const []);

    final buffer = StringBuffer();
    final newSpans = <StyleSpan>[];
    var cursor = 0;

    void emit(int start, int end, {bool italic = false, bool bold = false}) {
      if (end <= start) return;
      final transformed = transform(text.substring(start, end));
      final spanStart = buffer.length;
      buffer.write(transformed);
      if (italic || bold) {
        newSpans.add(
          StyleSpan(spanStart, buffer.length, italic: italic, bold: bold),
        );
      }
    }

    final sorted = [...spans]..sort((a, b) => a.start.compareTo(b.start));
    for (final span in sorted) {
      final start = span.start.clamp(cursor, text.length);
      final end = span.end.clamp(start, text.length);
      emit(cursor, start);
      emit(start, end, italic: span.italic, bold: span.bold);
      cursor = end;
    }
    emit(cursor, text.length);

    return withText(buffer.toString(), newSpans: newSpans);
  }

  /// Joins [other] onto this block with [separator], merging span lists.
  /// The merged block keeps this block's metadata (it represents the
  /// paragraph being accumulated).
  RawBlock join(RawBlock other, String separator) {
    final offset = text.length + separator.length;
    return withText(
      '$text$separator${other.text}',
      newSpans: [...spans, ...other.spans.map((s) => s.shift(offset))],
    );
  }

  /// True if the character range [start, end) overlaps an italic span.
  bool rangeItalic(int start, int end) =>
      spans.any((s) => s.italic && s.start < end && s.end > start);

  bool rangeBold(int start, int end) =>
      spans.any((s) => s.bold && s.start < end && s.end > start);

  @override
  String toString() =>
      'RawBlock(${kind.name}${pageIndex != null ? ' p$pageIndex' : ''}: "'
      '${text.length > 40 ? '${text.substring(0, 40)}…' : text}")';
}
