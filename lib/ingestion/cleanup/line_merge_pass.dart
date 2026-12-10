import 'dart:math' as math;

import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'layout_geometry.dart';

/// Reconstructs paragraphs from physical lines (PDF/OCR extraction,
/// hard-wrapped TXT).
///
/// **Coordinate sources** are judged against the line's own column (see
/// [LayoutGeometry]) and the body line pitch, combining the signals a
/// human reader uses:
///
///  * vertical gap beyond normal leading → new paragraph; a gap of more
///    than ~2 blank lines between sentences → also a scene break
///  * first-line indent (relative to the previous line, so block quotes
///    that are indented throughout stay whole, and hanging indents —
///    bibliographies — aren't split at every continuation line)
///  * a short last line ending a sentence
///  * font-size change, list markers, block-quote margins
///  * across a page or column break the paragraph *continues* unless the
///    last line ended short on a sentence end or the next line is
///    indented — a page boundary is not a paragraph boundary.
///
/// Before merging, three kinds of line groups are carved out:
///
///  * **verse** — three or more consecutive short lines that mostly don't
///    end sentences (dialogue is short too, but every line ends a
///    sentence): kept as one block per stanza with `\n` between lines
///  * **centred** lines (title pages, epigraphs, "THE END") → one centred
///    block per group
///  * **block quotes** — lines indented on both sides, or set smaller than
///    the body → quote-flagged paragraphs
///
/// **Plain text** keeps the classic rules (blank line, short line after a
/// sentence end, indentation, list markers, one-paragraph-per-line files)
/// plus stanza detection: a blank-line-separated group whose lines are all
/// well short of the wrap column is verse.
class LineMergePass implements CleanupPass {
  const LineMergePass();

  static final RegExp _terminalPunct = RegExp(r'[.!?…:][)"”’\x27»]*$');
  static final RegExp _sentenceEnd = RegExp(r'[.!?…][)"”’\x27»]*$');
  static final RegExp _listMarker = RegExp(
    r'^\s*([•◦‣⁃·]|\d{1,3}[.)]\s|[a-z][.)]\s|[-*–]\s)',
  );
  static final RegExp _indented = RegExp(r'^\s{3,}');
  static final RegExp _startsUpper = RegExp(
    r'''^["'“‘(«]*[\p{Lu}\p{N}]''',
    unicode: true,
  );
  static final RegExp _startsLower = RegExp(r'^\p{Ll}', unicode: true);
  static final RegExp _openEnding = RegExp(r'[,;\-–—]$');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final geometry = LayoutGeometry.of(blocks);
    if (geometry != null) return _mergeLayout(blocks, geometry, stats);
    return _mergePlain(blocks, stats);
  }

  // =====================================================================
  // Coordinate sources
  // =====================================================================

  List<RawBlock> _mergeLayout(
    List<RawBlock> blocks,
    LayoutGeometry g,
    CleanupStats stats,
  ) {
    final n = blocks.length;
    bool isLine(int i) =>
        blocks[i].kind == BlockKind.line &&
        blocks[i].hasCoordinates &&
        blocks[i].text.trim().isNotEmpty;

    // --- per-line features ------------------------------------------
    final centered = List<bool>.generate(n, (i) => isLine(i) && g.isCentered(i));
    final quoteLine = List<bool>.filled(n, false);
    for (var i = 0; i < n; i++) {
      if (!isLine(i)) continue;
      final box = g.boxOf(i);
      final fs = g.fontSizeOf(i);
      if (box == null || centered[i]) continue;
      final indent = g.indentOf(i);
      final rightMargin = box.right - g.right(i);
      final bothMargins =
          indent >= 1.5 * fs && indent < box.width * 0.3 && rightMargin >= 1.5 * fs;
      final smaller = fs <= g.bodySize * 0.92;
      quoteLine[i] = bothMargins || smaller;
    }
    // A quote needs company: one indented short line is just a short
    // indented line (the first line of a paragraph that is one line long).
    for (var i = 0; i < n; i++) {
      if (!quoteLine[i]) continue;
      final prev = i > 0 && quoteLine[i - 1] && g.sameRun(i - 1, i);
      final next = i + 1 < n && quoteLine[i + 1] && g.sameRun(i, i + 1);
      final smaller = g.fontSizeOf(i) <= g.bodySize * 0.92;
      if (!prev && !next && !smaller) quoteLine[i] = false;
    }

    // --- verse stretches ---------------------------------------------
    // group[i] = id of the verse/centred group line i belongs to.
    final group = List<int>.filled(n, -1);
    final groupCentered = <int, bool>{};
    final groupQuote = <int, bool>{};
    var groupId = 0;
    var lastVerseEnd = -2; // index just past the previous verse group
    var lastVerseIndent = 0.0;
    var i = 0;
    while (i < n) {
      if (!isLine(i) || _listMarker.hasMatch(blocks[i].text)) {
        i++;
        continue;
      }
      // The ragged last line of a prose paragraph is short too: it
      // belongs to the full line above it, not to a stanza.
      if (i > 0 &&
          isLine(i - 1) &&
          g.sameRun(i - 1, i) &&
          g.extraGap(i - 1, i) < 0.45 &&
          !g.isShort(i - 1) &&
          !centered[i - 1] &&
          !centered[i]) {
        i++;
        continue;
      }
      // Grow a stretch of short lines in one run with normal leading.
      var j = i;
      while (j < n &&
          isLine(j) &&
          !_listMarker.hasMatch(blocks[j].text) &&
          (g.isShort(j) || centered[j]) &&
          (j == i ||
              (g.sameRun(j - 1, j) &&
                  g.extraGap(j - 1, j) < 0.45 &&
                  (g.fontSizeOf(j) - g.fontSizeOf(j - 1)).abs() < 0.6))) {
        j++;
      }
      final length = j - i;
      if (length >= 2) {
        final lines = [for (var k = i; k < j; k++) blocks[k].text.trim()];
        final ending = lines.where(_sentenceEnd.hasMatch).length;
        final allCentered = [for (var k = i; k < j; k++) centered[k]]
            .every((c) => c);
        // A two-line stanza right after a verse stanza at the same indent
        // is verse too (the poem continues).
        final continuesPoem =
            lastVerseEnd == i &&
            g.sameRun(i - 1, i) &&
            (g.indentOf(i) - lastVerseIndent).abs() < 1.5;
        final isVerse =
            (length >= 3 || continuesPoem) && ending * 2 <= length;
        if (isVerse || allCentered) {
          for (var k = i; k < j; k++) {
            group[k] = groupId;
          }
          final centeredCount = [
            for (var k = i; k < j; k++) centered[k],
          ].where((c) => c).length;
          groupCentered[groupId] = centeredCount * 2 > length;
          final box = g.boxOf(i);
          final minIndent = [
            for (var k = i; k < j; k++) g.indentOf(k),
          ].reduce(math.min);
          groupQuote[groupId] =
              !groupCentered[groupId]! &&
              box != null &&
              minIndent >= 1.5 * g.fontSizeOf(i);
          if (isVerse) {
            lastVerseEnd = j;
            lastVerseIndent = minIndent;
          }
          groupId++;
          i = j;
          continue;
        }
      }
      i = math.max(j, i + 1);
    }

    // --- walk -----------------------------------------------------------
    final result = <RawBlock>[];
    RawBlock? current;
    int? lastIndex; // block index of the last line in [current]
    var currentGroup = -1;
    var currentQuote = false;
    var currentCentered = false;
    var pendingBreak = false;

    void flush() {
      final c = current;
      if (c != null && c.text.trim().isNotEmpty) {
        var block = c.withKind(BlockKind.paragraph);
        if (currentQuote || currentCentered) {
          block = block.withStructure(
            quote: currentQuote ? true : null,
            centered: currentCentered ? true : null,
          );
        }
        result.add(block);
      }
      current = null;
      lastIndex = null;
      currentGroup = -1;
      currentQuote = false;
      currentCentered = false;
    }

    for (var k = 0; k < n; k++) {
      final block = blocks[k];
      if (block.kind != BlockKind.line) {
        flush();
        result.add(block);
        continue;
      }
      final text = block.text.trim();
      if (text.isEmpty) {
        flush();
        continue;
      }
      final line = block.withText(text, newSpans: _trimSpans(block, text));
      if (!block.hasCoordinates) {
        // A stray coordinate-less line inside a PDF: its own paragraph.
        flush();
        current = line;
        lastIndex = k;
        continue;
      }

      final inGroup = group[k];
      if (current != null) {
        final prev = lastIndex!;
        bool boundary;
        String separator = ' ';
        if (inGroup >= 0 || currentGroup >= 0) {
          if (inGroup == currentGroup) {
            boundary = g.extraGap(prev, k) >= 0.45;
            // Hanging continuation of a long verse line.
            final cont =
                _startsLower.hasMatch(text) &&
                g.indentOf(k) > g.indentOf(prev) + 0.8 * g.fontSizeOf(k);
            separator = cont ? ' ' : '\n';
          } else {
            boundary = true;
          }
        } else {
          boundary = _isBoundary(blocks, g, quoteLine, prev, k);
        }
        if (block.breakBefore) boundary = true;
        if (boundary) {
          // Scene break: a wide gap between two sentences of body text.
          final gap = g.extraGap(prev, k);
          if (gap.isFinite &&
              gap >= 1.8 &&
              gap <= 6 &&
              _sentenceEnd.hasMatch(blocks[prev].text.trim()) &&
              _startsUpper.hasMatch(text) &&
              (g.fontSizeOf(k) - g.bodySize).abs() < 0.6 &&
              (g.fontSizeOf(prev) - g.bodySize).abs() < 0.6) {
            pendingBreak = true;
          }
          flush();
        } else {
          current = current!.join(line, separator);
          lastIndex = k;
          stats.linesMerged++;
          continue;
        }
      }
      current = pendingBreak ? line.withStructure(breakBefore: true) : line;
      pendingBreak = false;
      lastIndex = k;
      currentGroup = inGroup;
      if (inGroup >= 0) {
        currentQuote = groupQuote[inGroup] ?? false;
        currentCentered = groupCentered[inGroup] ?? false;
      } else {
        currentQuote = quoteLine[k];
        currentCentered = centered[k];
      }
    }
    flush();
    return result;
  }

  bool _isBoundary(
    List<RawBlock> blocks,
    LayoutGeometry g,
    List<bool> quoteLine,
    int a,
    int b,
  ) {
    final aText = blocks[a].text.trim();
    final bText = blocks[b].text.trim();
    if (_listMarker.hasMatch(bText)) return true;
    if (quoteLine[a] != quoteLine[b]) return true;
    if (g.isCentered(b) != g.isCentered(a)) return true;
    final fsA = g.fontSizeOf(a);
    final fsB = g.fontSizeOf(b);
    if ((fsA - fsB).abs() > math.max(0.6, 0.12 * math.max(fsA, fsB))) {
      return true;
    }
    // A sentence visibly running on — no sentence end above, a lower-case
    // start below — is one paragraph whatever the white space says: a
    // figure, a footnote block or a page turn sits in between.
    if (!_sentenceEnd.hasMatch(aText) &&
        !aText.endsWith(':') &&
        _startsLower.hasMatch(bText)) {
      return false;
    }
    final em = fsB;
    final boxA = g.boxOf(a);
    final aShort = g.isShort(a);
    final aEnds = _terminalPunct.hasMatch(aText);

    if (g.sameRun(a, b)) {
      if (g.extraGap(a, b) >= 0.45) return true;
      // First-line indent relative to the previous line.
      final step = g.indentOf(b) - g.indentOf(a);
      if (step >= 0.8 * em && (boxA == null || step < boxA.width * 0.4)) {
        // Hanging indent: the line after B stays at B's indent and A was
        // a full line — continuation lines of one entry, not a new one.
        final c = b + 1;
        final hanging =
            !aShort &&
            c < blocks.length &&
            blocks[c].kind == BlockKind.line &&
            g.sameRun(b, c) &&
            (g.indentOf(c) - g.indentOf(b)).abs() < 0.3 * em;
        if (!hanging) return true;
      }
      if (aShort) {
        if (aEnds) return true;
        final width = blocks[a].width ?? 0;
        if (boxA != null &&
            _startsUpper.hasMatch(bText) &&
            !_openEnding.hasMatch(aText) &&
            width < boxA.width * 0.6) {
          return true;
        }
      }
      return false;
    }

    // Page or column change: continue the paragraph unless it visibly
    // ended (short line on a sentence end) or the next one is indented.
    if (aShort && aEnds) return true;
    final boxB = g.boxOf(b);
    final indentB = g.indentOf(b);
    if (indentB >= 0.8 * em && (boxB == null || indentB < boxB.width * 0.3)) {
      return true;
    }
    return false;
  }

  // =====================================================================
  // Plain text
  // =====================================================================

  List<RawBlock> _mergePlain(List<RawBlock> blocks, CleanupStats stats) {
    final onePerLine = _isOneParagraphPerLine(blocks);
    final wrap = _wrapColumn(blocks);
    final stanza = onePerLine ? <int>{} : _plainStanzas(blocks, wrap);

    // Legacy width metric for the rare coordinate-less-but-measured case.
    final widths = <double>[
      for (final b in blocks)
        if (b.width != null) b.width!,
    ];
    final medianWidth = _median(widths);

    final result = <RawBlock>[];
    RawBlock? current;
    var currentStanza = false;
    var lastLineLength = 0;

    void flush() {
      final c = current;
      if (c != null && c.text.trim().isNotEmpty) {
        result.add(c.withKind(BlockKind.paragraph));
      }
      current = null;
      currentStanza = false;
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
      final line = block.withText(text, newSpans: _trimSpans(block, text));
      final inStanza = stanza.contains(i);
      if (current == null) {
        current = line;
        currentStanza = inStanza;
        lastLineLength = text.length;
        continue;
      }
      if (inStanza && currentStanza && !block.breakBefore) {
        current = current!.join(line, '\n');
        lastLineLength = text.length;
        stats.linesMerged++;
        continue;
      }
      if (onePerLine ||
          inStanza != currentStanza ||
          block.breakBefore ||
          _isPlainBoundary(current!, lastLineLength, block, medianWidth, wrap)) {
        flush();
        current = line;
        currentStanza = inStanza;
      } else {
        current = current!.join(line, ' ');
        stats.linesMerged++;
      }
      lastLineLength = text.length;
    }
    flush();
    return result;
  }

  bool _isPlainBoundary(
    RawBlock current,
    int lastLineLength,
    RawBlock next,
    double? medianWidth,
    int? wrap,
  ) {
    final nextRaw = next.text;
    if (_listMarker.hasMatch(nextRaw)) return true;
    if (_indented.hasMatch(nextRaw) && _terminalPunct.hasMatch(current.text)) {
      return true;
    }
    // Ragged-last-line signal: sentence just ended and this line is
    // clearly shorter than a full line of the layout.
    if (_terminalPunct.hasMatch(current.text)) {
      final width = current.width;
      if (width != null && medianWidth != null && medianWidth > 0) {
        if (width < medianWidth * 0.6) return true;
      } else if (next.text.trim().length > 10) {
        // No coordinates: compare character counts with the wrap column.
        final limit = wrap != null ? wrap * 0.6 : 45;
        if (lastLineLength < limit) return true;
      }
    }
    return false;
  }

  /// The hard-wrap column of a plain-text file: a high percentile of line
  /// lengths. Null when the file isn't hard-wrapped.
  int? _wrapColumn(List<RawBlock> blocks) {
    final lengths = <double>[
      for (final b in blocks)
        if (b.kind == BlockKind.line && b.text.trim().isNotEmpty)
          b.text.trimRight().length.toDouble(),
    ];
    if (lengths.length < 5) return null;
    final sorted = [...lengths]..sort();
    final p90 = sorted[((sorted.length - 1) * 0.9).round()];
    if (p90 < 40 || p90 > 110) return null;
    return p90.round();
  }

  /// Indices of lines in verse stanzas: a blank-line-separated group of
  /// two or more lines that all stop well short of the wrap column (the
  /// lines of a wrapped prose paragraph reach it, bar the last).
  Set<int> _plainStanzas(List<RawBlock> blocks, int? wrap) {
    final out = <int>{};
    if (wrap == null) return out;
    var start = 0;
    void consider(int from, int to) {
      final count = to - from;
      if (count < 2) return;
      final lens = [
        for (var k = from; k < to; k++) blocks[k].text.trimRight().length,
      ];
      final limit = count >= 3 ? wrap * 0.75 : wrap * 0.6;
      if (lens.every((l) => l < limit) &&
          ![for (var k = from; k < to; k++) blocks[k].text]
              .any(_listMarker.hasMatch)) {
        for (var k = from; k < to; k++) {
          out.add(k);
        }
      }
    }

    for (var i = 0; i <= blocks.length; i++) {
      final end =
          i == blocks.length ||
          blocks[i].kind != BlockKind.line ||
          blocks[i].text.trim().isEmpty;
      if (end) {
        consider(start, i);
        start = i + 1;
      }
    }
    return out;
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
