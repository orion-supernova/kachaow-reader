import 'dart:math' as math;

import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Reconstructs paragraphs from physical lines (PDF extraction,
/// hard-wrapped TXT). Consecutive [BlockKind.line] blocks merge unless a
/// boundary signal separates them:
///
///  * blank line between them
///  * vertical gap > 1.6× the median line height (coordinate sources)
///  * current line ends with terminal punctuation AND is short relative
///    to the median line width (a paragraph's ragged last line)
///  * next line is indented relative to the body of the page
///  * next line starts with a list/bullet marker
///  * page change without sentence continuation
///  * every newline, in plain text written one paragraph per line
class LineMergePass implements CleanupPass {
  const LineMergePass();

  static final RegExp _terminalPunct = RegExp(r'[.!?…][)"”’\x27]*$');
  static final RegExp _listMarker = RegExp(
    r'^\s*([•◦‣⁃•·]|\d{1,3}[.)]\s|[a-z][.)]\s|[-*]\s)',
  );
  static final RegExp _indented = RegExp(r'^\s{3,}');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    // Median metrics from coordinate-bearing lines (PDF only).
    final gaps = <double>[];
    final widths = <double>[];
    for (var i = 0; i + 1 < blocks.length; i++) {
      final a = blocks[i];
      final b = blocks[i + 1];
      if (a.hasCoordinates && b.hasCoordinates && a.pageIndex == b.pageIndex) {
        final gap = (b.y! - a.y!).abs();
        if (gap > 0.5) gaps.add(gap);
      }
      if (a.width != null) widths.add(a.width!);
    }
    final medianGap = _median(gaps);
    final medianWidth = _median(widths);
    final onePerLine = _isOneParagraphPerLine(blocks);

    final result = <RawBlock>[];
    RawBlock? current;

    void flush() {
      if (current != null && current!.text.trim().isNotEmpty) {
        result.add(current!.withKind(BlockKind.paragraph));
      }
      current = null;
    }

    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      if (block.kind != BlockKind.line) {
        flush();
        result.add(block);
        continue;
      }
      final text = block.text.trim();
      if (text.isEmpty) {
        // Blank line: hard paragraph boundary.
        flush();
        continue;
      }
      if (current == null) {
        current = block.withText(text, newSpans: _trimSpans(block, text));
        continue;
      }

      if (onePerLine || _isBoundary(current!, block, medianGap, medianWidth)) {
        flush();
        current = block.withText(text, newSpans: _trimSpans(block, text));
      } else {
        current = current!.join(
          block.withText(text, newSpans: _trimSpans(block, text)),
          ' ',
        );
        stats.linesMerged++;
      }
    }
    flush();
    return result;
  }

  bool _isBoundary(
    RawBlock current,
    RawBlock next,
    double? medianGap,
    double? medianWidth,
  ) {
    final nextRaw = next.text;
    if (_listMarker.hasMatch(nextRaw)) return true;
    if (_indented.hasMatch(nextRaw) && _terminalPunct.hasMatch(current.text)) {
      return true;
    }

    // Vertical-gap signal (same page).
    if (current.hasCoordinates &&
        next.hasCoordinates &&
        current.pageIndex == next.pageIndex &&
        medianGap != null &&
        medianGap > 0) {
      final gap = (next.y! - current.y!).abs();
      if (gap > medianGap * 1.6) return true;
    }

    // Ragged-last-line signal: sentence just ended and this line is
    // clearly shorter than a full line of the layout.
    if (_terminalPunct.hasMatch(current.text)) {
      final width = current.width;
      if (width != null && medianWidth != null && medianWidth > 0) {
        if (width < medianWidth * 0.6) return true;
      } else if (current.text.length < 45 && next.text.length > 10) {
        // No coordinates (hard-wrapped TXT): use character length.
        return true;
      }
      // Page break right after a finished sentence: treat as boundary.
      if (current.hasCoordinates &&
          next.hasCoordinates &&
          current.pageIndex != next.pageIndex) {
        return true;
      }
    }
    return false;
  }

  /// Plain text saved with one paragraph per line (no hard wrapping, no
  /// blank separators): lines far longer than any wrap column and never a
  /// blank line between them. There, every newline is a paragraph break —
  /// the ragged-last-line heuristic can't fire on such long lines, so
  /// without this the whole file would merge into one paragraph.
  bool _isOneParagraphPerLine(List<RawBlock> blocks) {
    final lengths = <double>[];
    var pendingBlank = false;
    for (final block in blocks) {
      if (block.kind != BlockKind.line) continue;
      if (block.hasCoordinates) return false; // layout source (PDF)
      final length = block.text.trim().length;
      if (length == 0) {
        // Only blanks *between* lines count; leading/trailing ones
        // (e.g. a final newline) say nothing about the layout.
        if (lengths.isNotEmpty) pendingBlank = true;
        continue;
      }
      if (pendingBlank) return false;
      lengths.add(length.toDouble());
    }
    if (lengths.length < 2) return false;
    return _median(lengths)! > 120;
  }

  List<StyleSpan> _trimSpans(RawBlock block, String trimmed) {
    final offset = block.text.indexOf(trimmed.isEmpty ? '' : trimmed[0]);
    if (offset <= 0) return block.spans;
    return [
      for (final s in block.spans)
        StyleSpan(
          (s.start - offset).clamp(0, trimmed.length),
          (s.end - offset).clamp(0, trimmed.length),
          italic: s.italic,
          bold: s.bold,
        ),
    ];
  }

  double? _median(List<double> values) {
    if (values.isEmpty) return null;
    final sorted = [...values]..sort();
    return sorted[math.min(sorted.length - 1, sorted.length ~/ 2)];
  }
}
