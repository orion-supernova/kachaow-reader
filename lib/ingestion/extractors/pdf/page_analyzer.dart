import 'dart:math' as math;

import '../../cleanup/text_hygiene.dart';
import '../raw_block.dart';
import 'pdf_layout.dart';

/// Turns one page of positioned words into visual lines in reading order.
///
/// PDF text engines report text in content-stream order and group by
/// baseline, so two columns come out as one interleaved line ("left text
/// right text"). The analyzer works from word boxes instead:
///
///  1. **Filter** rotated words (spine text, sideways tables) and vertical
///     letter stacks — they are not part of the reading flow.
///  2. **Drop caps**: an initial at ≥ 1.8× the page's body size with body
///     text to its right is lifted out and re-emitted as its own line just
///     before the line it starts; lines wrapped beside it are re-aligned to
///     the column edge so they don't look indented.
///  3. **Rows**: words grouped by vertical overlap with a row's main word.
///     Raised small digits/symbols inside a row are footnote markers and
///     are dropped.
///  4. **Gutters**: x positions where many rows have a wide gap and few
///     rows have ink — an x-histogram of inter-word gaps against row
///     coverage, confirmed by line starts lining up just right of it.
///     Rows are split there into per-column segments.
///  5. **Reading order**: full-width lines (titles, abstracts, page
///     numbers) act as separators; between them each column is read top to
///     bottom, left column first.
///
/// Spacing is rebuilt from geometry: a gap above ~0.12 em is a space
/// (justified text can stretch spaces a lot, kerning splits are tiny), and
/// letter-spaced display type ("C H A P T E R") is re-joined using the gap
/// distribution inside the run.
class PdfPageAnalyzer {
  const PdfPageAnalyzer();

  static final RegExp _capText = RegExp(r'''^["“‘'«(]?\p{L}$''', unicode: true);
  static final RegExp _markerText = RegExp(r'^[\d*†‡§¶,]{1,3}$');
  static final RegExp _singleLetter = RegExp(r'^\p{L}$', unicode: true);
  static final RegExp _whitespace = RegExp(r'^\s*$');

  AnalyzedPage analyze(PdfPageInput page) {
    var rotated = 0;
    final words = <PdfWord>[];
    for (final w in page.words) {
      final t = w.text.trim();
      if (t.isEmpty || _whitespace.hasMatch(t)) continue;
      if (w.rotated) {
        rotated++;
        continue;
      }
      // Off-page junk (clipped text outside the media box).
      if (w.right < 0 || w.left > page.width + 1) continue;
      if (w.bottom < 0 || w.top > page.height + 1) continue;
      if (w.height <= 0) continue;
      words.add(t == w.text ? w : w.copyWith(text: t));
    }
    if (words.isEmpty) {
      return AnalyzedPage(
        pageIndex: page.pageIndex,
        width: page.width,
        height: page.height,
        lines: const [],
        rotatedWordsSkipped: rotated,
      );
    }

    final bodySize = _bodySize(words);

    // --- drop caps -----------------------------------------------------
    final caps = <_DropCap>[];
    for (final w in words) {
      if (!_capText.hasMatch(w.text)) continue;
      if (w.fontSize < bodySize * 1.8 || w.height < bodySize * 1.5) continue;
      double? anchorTop;
      for (final o in words) {
        if (identical(o, w)) continue;
        if ((o.fontSize - bodySize).abs() > bodySize * 0.25) continue;
        if (o.left < w.right - bodySize * 0.5) continue;
        if (o.left > w.right + bodySize * 3) continue;
        if (o.top < w.top - bodySize || o.bottom > w.bottom + bodySize * 0.6) {
          continue;
        }
        if (anchorTop == null || o.top < anchorTop) anchorTop = o.top;
      }
      if (anchorTop != null) caps.add(_DropCap(w, anchorTop));
    }
    final capWords = {for (final c in caps) c.word};
    final flowWords = [
      for (final w in words)
        if (!capWords.contains(w)) w,
    ];

    // --- rows ------------------------------------------------------------
    final rows = _rows(flowWords);
    // Footnote markers: raised small digits/symbols inside a row, or
    // raised so far they formed a row of their own next to their host.
    final markers = <(PdfWord, _Row)>[];
    for (final row in rows) {
      for (final m in row.dropSuperscripts()) {
        markers.add((m, row));
      }
    }
    for (final row in rows) {
      if (row.words.isEmpty ||
          !row.words.every((w) => _markerText.hasMatch(w.text))) {
        continue;
      }
      for (final m in [...row.words]) {
        for (final host in rows) {
          if (identical(host, row) || host.words.isEmpty) continue;
          if (m.fontSize > host.mainSize * 0.8) continue;
          if (m.bottom < host.top - host.mainSize * 0.2 ||
              m.bottom > host.bottom - host.mainSize * 0.15) {
            continue;
          }
          final attached = host.words.any(
            (w) => (m.left - w.right).abs() <= host.mainSize * 0.6,
          );
          if (!attached) continue;
          row.words.remove(m);
          markers.add((m, host));
          break;
        }
      }
    }
    rows.removeWhere((r) => r.words.isEmpty);
    // Where a marker sat between a word and punctuation ("it³."), the two
    // close up again once the marker is gone.
    final glue = <PdfWord>{};
    for (final (m, host) in markers) {
      PdfWord? before;
      PdfWord? after;
      for (final w in host.words) {
        if (w.right <= m.left + 0.5) before = w;
        if (after == null && w.left >= m.right - 0.5) after = w;
      }
      if (before != null &&
          after != null &&
          after.left - m.right <= host.mainSize * 0.12) {
        glue.add(before);
      }
    }
    final superscripts = markers.length;

    // --- gutters & segments ---------------------------------------------
    final gutters = _gutters(rows, page.width, bodySize);
    final lines = <LayoutLine>[];
    for (final row in rows) {
      for (final seg in row.split(gutters)) {
        lines.add(_lineFrom(seg, gutters, glue));
      }
    }
    _dropVerticalStacks(lines);

    // Re-align lines wrapped beside a drop cap and emit the cap itself.
    for (final cap in caps) {
      final c = cap.word;
      for (final l in lines) {
        if (l.top < cap.anchorTop - 1 || l.top > c.bottom + bodySize * 0.2) {
          continue;
        }
        if (l.left < c.right - 1 || l.left > c.right + bodySize * 3) continue;
        l.left = c.left;
      }
      lines.add(
        LayoutLine(
          text: c.text,
          spans: [
            if (c.bold || c.italic)
              StyleSpan(0, c.text.length, bold: c.bold, italic: c.italic),
          ],
          left: c.left,
          // Just above its anchor line so it sorts immediately before it.
          top: cap.anchorTop - 0.01,
          right: c.right,
          bottom: c.bottom,
          fontSize: c.fontSize,
          column: _columnOf(c.left, c.right, gutters),
          isDropCap: true,
        ),
      );
    }

    final ordered = _readingOrder(lines, gutters.length + 1);
    final text = ordered.map((l) => l.text).join(' ');
    final charCount = text.replaceAll(RegExp(r'\s'), '').length;
    return AnalyzedPage(
      pageIndex: page.pageIndex,
      width: page.width,
      height: page.height,
      lines: ordered,
      columnCount: gutters.length + 1,
      superscriptsDropped: superscripts,
      rotatedWordsSkipped: rotated,
      charCount: charCount,
      garbageRatio: TextHygiene.garbageRatio(text),
    );
  }

  /// Character-weighted mode of word font sizes (0.5 pt buckets).
  static double _bodySize(List<PdfWord> words) {
    final weight = <double, int>{};
    for (final w in words) {
      final k = (w.fontSize * 2).roundToDouble() / 2;
      weight[k] = (weight[k] ?? 0) + w.text.length;
    }
    return weight.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  List<_Row> _rows(List<PdfWord> words) {
    final sorted = [...words]..sort((a, b) => a.centerY.compareTo(b.centerY));
    final rows = <_Row>[];
    for (final w in sorted) {
      _Row? best;
      var bestRatio = 0.0;
      // Only recent rows can overlap a word further down the page.
      for (var r = rows.length - 1; r >= 0; r--) {
        final row = rows[r];
        if (row.bottom < w.top - w.height * 2) break;
        final ov = math.min(row.bottom, w.bottom) - math.max(row.top, w.top);
        if (ov <= 0) continue;
        final ratio = ov / math.min(row.bottom - row.top, w.height);
        if (ratio >= 0.5 && ratio > bestRatio) {
          bestRatio = ratio;
          best = row;
        }
      }
      if (best != null) {
        best.add(w);
      } else {
        rows.add(_Row(w));
      }
    }
    for (final r in rows) {
      r.words.sort((a, b) => a.left.compareTo(b.left));
    }
    rows.sort((a, b) => a.top.compareTo(b.top));
    return rows;
  }

  /// Column gutters as x positions (sorted).
  List<double> _gutters(List<_Row> rows, double pageWidth, double bodySize) {
    if (rows.length < 4) return const [];
    final bins = pageWidth.ceil() + 1;
    final gapCount = List<int>.filled(bins, 0);
    final spanCount = List<int>.filled(bins, 0);
    final inkCount = List<int>.filled(bins, 0);
    for (final row in rows) {
      final ws = row.words;
      if (ws.isEmpty) continue;
      final em = row.mainSize;
      final l = ws.first.left.floor().clamp(0, bins - 1);
      final r = ws.last.right.ceil().clamp(0, bins - 1);
      for (var x = l; x <= r; x++) {
        spanCount[x]++;
      }
      for (final w in ws) {
        final a = w.left.ceil().clamp(0, bins - 1);
        final b = w.right.floor().clamp(0, bins - 1);
        for (var x = a; x <= b; x++) {
          inkCount[x]++;
        }
      }
      for (var i = 0; i + 1 < ws.length; i++) {
        final gap = ws[i + 1].left - ws[i].right;
        if (gap < em * 0.9) continue;
        final a = ws[i].right.ceil().clamp(0, bins - 1);
        final b = ws[i + 1].left.floor().clamp(0, bins - 1);
        for (var x = a; x <= b; x++) {
          gapCount[x]++;
        }
      }
    }

    final gutters = <double>[];
    var x = 0;
    while (x < bins) {
      final strong =
          gapCount[x] >= 3 &&
          gapCount[x] >= spanCount[x] * 0.6 &&
          inkCount[x] <= math.max(1, spanCount[x] * 0.1);
      if (!strong) {
        x++;
        continue;
      }
      var end = x;
      while (end + 1 < bins &&
          gapCount[end + 1] >= 3 &&
          gapCount[end + 1] >= spanCount[end + 1] * 0.6 &&
          inkCount[end + 1] <= math.max(1, spanCount[end + 1] * 0.1)) {
        end++;
      }
      final center = (x + end) / 2;
      // Line starts must line up just right of the gutter — the
      // x-histogram of line starts that defines a real column edge.
      if (_alignedStartsAfter(rows, end.toDouble(), bodySize)) {
        gutters.add(center);
      }
      x = end + 1;
    }
    return gutters;
  }

  bool _alignedStartsAfter(List<_Row> rows, double edge, double bodySize) {
    final starts = <int, int>{};
    for (final row in rows) {
      for (final w in row.words) {
        if (w.left >= edge - 0.5 && w.left <= edge + bodySize * 4) {
          final k = w.left.round();
          starts[k] = (starts[k] ?? 0) + 1;
          break;
        }
      }
    }
    if (starts.isEmpty) return false;
    // Allow a point of jitter around the modal start.
    final keys = starts.keys.toList()..sort();
    var best = 0;
    for (final k in keys) {
      final n = (starts[k - 1] ?? 0) + starts[k]! + (starts[k + 1] ?? 0);
      best = math.max(best, n);
    }
    return best >= 3;
  }

  static int _columnOf(double left, double right, List<double> gutters) {
    var col = 0;
    for (final g in gutters) {
      if (left < g && right > g) return -1; // spans the gutter
      if (left >= g) col++;
    }
    return col;
  }

  LayoutLine _lineFrom(
    List<PdfWord> seg,
    List<double> gutters,
    Set<PdfWord> glue,
  ) {
    final size = _bodySize(seg);
    final buf = StringBuffer();
    final spans = <StyleSpan>[];

    // Letter-spaced runs: ≥ 3 consecutive single letters.
    final joinWithNext = List<bool?>.filled(seg.length, null);
    var i = 0;
    while (i < seg.length) {
      var j = i;
      while (j < seg.length && _singleLetter.hasMatch(seg[j].text)) {
        j++;
      }
      final run = j - i;
      final allCaps = seg
          .sublist(i, j)
          .every((w) => w.text.toUpperCase() == w.text);
      if (run >= 4 || (run >= 3 && allCaps)) {
        final gaps = [
          for (var k = i; k < j - 1; k++) seg[k + 1].left - seg[k].right,
        ];
        final base = gaps.reduce(math.min);
        for (var k = i; k < j - 1; k++) {
          final gap = gaps[k - i];
          joinWithNext[k] = gap < base * 1.6 + size * 0.05;
        }
      }
      i = math.max(j, i + 1);
    }

    for (var k = 0; k < seg.length; k++) {
      final w = seg[k];
      if (k > 0) {
        final prev = seg[k - 1];
        final gap = w.left - prev.right;
        final em = math.max(prev.fontSize, w.fontSize);
        final join =
            joinWithNext[k - 1] ?? (gap <= em * 0.12 || glue.contains(prev));
        if (!join) buf.write(' ');
      }
      final start = buf.length;
      buf.write(w.text);
      if (w.bold || w.italic) {
        // Extend the previous span when the style continues.
        if (spans.isNotEmpty &&
            spans.last.bold == w.bold &&
            spans.last.italic == w.italic &&
            spans.last.end >= start - 1) {
          final last = spans.removeLast();
          spans.add(
            StyleSpan(last.start, buf.length, bold: w.bold, italic: w.italic),
          );
        } else {
          spans.add(
            StyleSpan(start, buf.length, bold: w.bold, italic: w.italic),
          );
        }
      }
    }

    // Main-size words define the vertical box (superscripts don't).
    final main = seg.where((w) => (w.fontSize - size).abs() <= size * 0.15);
    final top = main.map((w) => w.top).reduce(math.min);
    final bottom = main.map((w) => w.bottom).reduce(math.max);
    final left = seg.first.left;
    final right = seg.last.right;
    return LayoutLine(
      text: TextHygiene.composeSpacingAccents(buf.toString()),
      spans: spans,
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      fontSize: size,
      column: _columnOf(left, right, gutters),
      leadInitial: _leadInitial(seg),
    );
  }

  /// Size and gap of a lone capital opening the line ("A long…"), for the
  /// drop-cap pass to tell a raised initial from the word "A".
  static LeadInitial? _leadInitial(List<PdfWord> seg) {
    if (seg.length < 2 || !_capText.hasMatch(seg.first.text)) return null;
    final rest = seg.sublist(1);
    final restSize = _bodySize(rest);
    if (restSize <= 0) return null;
    final gap = seg[1].left - seg[0].right;
    final gaps = [
      for (var k = 2; k < seg.length; k++) seg[k].left - seg[k - 1].right,
    ]..sort();
    final typical = gaps.isEmpty ? restSize * 0.3 : gaps[gaps.length ~/ 2];
    return LeadInitial(
      scale: seg.first.fontSize / restSize,
      wideGap: gap > math.max(typical * 2.5, restSize * 0.8),
    );
  }

  /// Letters stacked one per line at the same x (vertical spine or margin
  /// text set without rotation) aren't prose; drop stacks of four or more.
  void _dropVerticalStacks(List<LayoutLine> lines) {
    final singles = [
      for (final l in lines)
        if (l.text.length <= 2 && !l.isDropCap) l,
    ]..sort((a, b) => a.top.compareTo(b.top));
    final drop = <LayoutLine>{};
    for (var i = 0; i < singles.length; i++) {
      final stack = <LayoutLine>[singles[i]];
      for (var j = i + 1; j < singles.length; j++) {
        final last = stack.last;
        if ((singles[j].left - last.left).abs() > 2) continue;
        if (singles[j].top - last.bottom > last.fontSize * 0.8) break;
        stack.add(singles[j]);
      }
      if (stack.length >= 4) drop.addAll(stack);
    }
    if (drop.isNotEmpty) lines.removeWhere(drop.contains);
  }

  /// Full-width lines separate bands; inside a band, columns are read
  /// left to right, each top to bottom.
  List<LayoutLine> _readingOrder(List<LayoutLine> lines, int columns) {
    int byPosition(LayoutLine a, LayoutLine b) {
      final dy = a.top - b.top;
      // Same row (within a fraction of a line): left to right.
      if (dy.abs() < math.min(a.fontSize, b.fontSize) * 0.3 &&
          !a.isDropCap &&
          !b.isDropCap) {
        return a.left.compareTo(b.left);
      }
      return dy < 0 ? -1 : (dy > 0 ? 1 : a.left.compareTo(b.left));
    }

    final sorted = [...lines]..sort(byPosition);
    if (columns <= 1) return sorted;

    final out = <LayoutLine>[];
    final pending = List.generate(columns, (_) => <LayoutLine>[]);
    void flush() {
      for (final col in pending) {
        out.addAll(col);
        col.clear();
      }
    }

    for (final l in sorted) {
      if (l.column < 0) {
        flush();
        out.add(l);
      } else {
        pending[l.column.clamp(0, columns - 1)].add(l);
      }
    }
    flush();
    return out;
  }
}

class _DropCap {
  _DropCap(this.word, this.anchorTop);

  final PdfWord word;
  final double anchorTop;
}

class _Row {
  _Row(PdfWord first)
    : top = first.top,
      bottom = first.bottom,
      mainSize = first.fontSize,
      words = [first];

  /// Vertical band of the row's largest word (not the union, so rows
  /// don't chain into each other through superscripts).
  double top;
  double bottom;
  double mainSize;
  final List<PdfWord> words;

  void add(PdfWord w) {
    words.add(w);
    if (w.fontSize > mainSize * 1.05) {
      mainSize = w.fontSize;
      top = w.top;
      bottom = w.bottom;
    }
  }

  /// Removes raised, small digits/symbols glued to the text — inline
  /// footnote markers — and returns them.
  List<PdfWord> dropSuperscripts() {
    if (words.length < 2) return const [];
    final removed = <PdfWord>[];
    for (var i = words.length - 1; i >= 1; i--) {
      final w = words[i];
      if (!PdfPageAnalyzer._markerText.hasMatch(w.text)) continue;
      if (w.fontSize > mainSize * 0.8) continue;
      if (w.bottom > bottom - mainSize * 0.15) continue; // not raised
      final prev = words[i - 1];
      if (w.left - prev.right > mainSize * 0.6) continue; // not attached
      words.removeAt(i);
      removed.add(w);
    }
    return removed;
  }

  /// Splits the row at gaps that contain a gutter or are very wide.
  List<List<PdfWord>> split(List<double> gutters) {
    final out = <List<PdfWord>>[];
    var current = <PdfWord>[words.first];
    for (var i = 1; i < words.length; i++) {
      final a = words[i - 1];
      final b = words[i];
      final gap = b.left - a.right;
      final atGutter = gutters.any((g) => a.right <= g && b.left >= g);
      if (atGutter || gap > mainSize * 4) {
        out.add(current);
        current = <PdfWord>[];
      }
      current.add(b);
    }
    out.add(current);
    return out;
  }
}
