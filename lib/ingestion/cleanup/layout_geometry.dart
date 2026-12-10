import 'dart:math' as math;

import '../extractors/raw_block.dart';

/// The text box a line sits in: the left edge most lines start at and the
/// right edge full lines reach. Indentation, "short last line" and
/// centring are all judged against it.
class ColumnBox {
  const ColumnBox(this.left, this.right);

  final double left;
  final double right;

  double get width => right - left;
  double get center => (left + right) / 2;
}

/// Page-layout statistics recovered from coordinate-bearing line blocks
/// (PDF and OCR output), shared by the heading and paragraph passes.
///
/// The extractor emits lines in reading order, so lines of one column on
/// one page are contiguous and move *down* the page. A *run* is such a
/// stretch; a jump back up (next column) or a page change starts a new
/// one. Each run gets a [ColumnBox] from its own body lines — or, for runs
/// too short to measure (a chapter's last two lines, a title page), the
/// best-matching box measured elsewhere in the document, preferring pages
/// of the same parity since book margins alternate left/right.
class LayoutGeometry {
  LayoutGeometry._(
    this.blocks,
    this.bodySize,
    this.pitch,
    this._runOf,
    this._boxOfRun,
    this._pageBoxes,
  );

  final List<RawBlock> blocks;

  /// The dominant (body) font size, weighted by text length.
  final double bodySize;

  /// Median top-to-top distance between consecutive body lines.
  final double pitch;

  final List<int> _runOf; // block index → run id (-1 = no coordinates)
  final List<ColumnBox?> _boxOfRun;
  final Map<int, ColumnBox> _pageBoxes;

  /// Null when fewer than three line blocks carry coordinates and a font
  /// size — the passes then fall back to their plain-text behaviour.
  static LayoutGeometry? of(List<RawBlock> blocks) {
    var measurable = 0;
    final sizeWeight = <double, int>{};
    for (final b in blocks) {
      if (b.kind != BlockKind.line || !b.hasCoordinates) continue;
      final fs = b.fontSize;
      if (fs == null || fs <= 0) continue;
      measurable++;
      final key = (fs * 2).roundToDouble() / 2;
      sizeWeight[key] = (sizeWeight[key] ?? 0) + b.text.trim().length;
    }
    if (measurable < 3) return null;
    final bodySize = sizeWeight.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;

    bool isBody(RawBlock b) =>
        b.kind == BlockKind.line &&
        b.fontSize != null &&
        (b.fontSize! - bodySize).abs() <= math.max(0.6, bodySize * 0.06);

    // Runs.
    final runOf = List<int>.filled(blocks.length, -1);
    var run = -1;
    RawBlock? prev;
    final deltas = <double>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (!b.hasCoordinates || b.x == null) {
        prev = null;
        continue;
      }
      var newRun = prev == null || prev.pageIndex != b.pageIndex;
      if (!newRun) {
        final dy = b.y! - prev.y!;
        if (dy < -2) newRun = true; // moved up: next column
        final pl = prev.x!;
        final pr = pl + (prev.width ?? 0);
        final bl = b.x!;
        final br = bl + (b.width ?? 0);
        // Side by side on the same row with no horizontal overlap: a
        // different column (a short "it." above an indented line is not).
        if ((br < pl - 1 || bl > pr + 1) && dy < bodySize * 0.5) {
          newRun = true;
        }
        if (!newRun && isBody(prev) && isBody(b) && dy > 0.5) {
          deltas.add(dy);
        }
      }
      if (newRun) run++;
      runOf[i] = run;
      prev = b;
    }
    final runCount = run + 1;
    final pitch = deltas.isEmpty
        ? bodySize * 1.2
        : _percentile(deltas, 0.5).clamp(bodySize * 0.9, bodySize * 2.5);

    // Per-run boxes from body lines.
    final runLines = List.generate(runCount, (_) => <RawBlock>[]);
    final runPage = List<int>.filled(runCount, 0);
    for (var i = 0; i < blocks.length; i++) {
      if (runOf[i] < 0) continue;
      runPage[runOf[i]] = blocks[i].pageIndex ?? 0;
      if (isBody(blocks[i])) runLines[runOf[i]].add(blocks[i]);
    }
    final measured = List<ColumnBox?>.filled(runCount, null);
    final clusters = <_BoxCluster>[];
    for (var r = 0; r < runCount; r++) {
      final lines = runLines[r];
      if (lines.length < 3) continue;
      final box = _measure(lines);
      measured[r] = box;
      final parity = runPage[r] % 2;
      final match = clusters.where(
        (c) =>
            (c.left - box.left).abs() < 4 && (c.right - box.right).abs() < 4,
      );
      if (match.isEmpty) {
        clusters.add(_BoxCluster(box.left, box.right)..add(parity));
      } else {
        match.first.add(parity);
      }
    }

    final boxes = List<ColumnBox?>.filled(runCount, null);
    for (var r = 0; r < runCount; r++) {
      if (measured[r] != null) {
        boxes[r] = measured[r];
        continue;
      }
      // Extent of whatever the run holds.
      var minX = double.infinity;
      var maxR = -double.infinity;
      for (var i = 0; i < blocks.length; i++) {
        if (runOf[i] != r) continue;
        minX = math.min(minX, blocks[i].x!);
        maxR = math.max(maxR, blocks[i].x! + (blocks[i].width ?? 0));
      }
      if (minX == double.infinity) continue;
      _BoxCluster? best;
      var bestScore = -1.0;
      for (final c in clusters) {
        final overlap = math.min(c.right, maxR) - math.max(c.left, minX);
        if (overlap <= 0) continue;
        // Must contain the run (with a little slack) to be its column.
        if (minX < c.left - bodySize * 2 || maxR > c.right + bodySize * 2) {
          continue;
        }
        final parity = runPage[r] % 2;
        final score = c.count + (parity == 0 ? c.even : c.odd) * 2.0;
        if (score > bestScore) {
          bestScore = score;
          best = c;
        }
      }
      boxes[r] = best != null
          ? ColumnBox(best.left, best.right)
          : ColumnBox(minX, maxR);
    }

    // The page's whole text block (all its columns), for lines that span
    // columns — a title over two columns is centred on the page.
    final pageBoxes = <int, ColumnBox>{};
    for (var r = 0; r < runCount; r++) {
      final box = boxes[r];
      if (box == null) continue;
      final page = runPage[r];
      final cur = pageBoxes[page];
      pageBoxes[page] = cur == null
          ? box
          : ColumnBox(math.min(cur.left, box.left), math.max(cur.right, box.right));
    }

    return LayoutGeometry._(blocks, bodySize, pitch, runOf, boxes, pageBoxes);
  }

  static ColumnBox _measure(List<RawBlock> lines) {
    // Left: the most common start (first-line indents are the minority);
    // ties resolve to the leftmost.
    final starts = <int, int>{};
    for (final l in lines) {
      final k = l.x!.round();
      starts[k] = (starts[k] ?? 0) + 1;
    }
    final maxCount = starts.values.reduce(math.max);
    final left = starts.entries
        .where((e) => e.value == maxCount)
        .map((e) => e.key)
        .reduce(math.min)
        .toDouble();
    // Right: a high percentile of line ends — most lines are full.
    final rights = [for (final l in lines) l.x! + (l.width ?? 0)];
    final right = _percentile(rights, 0.85);
    return ColumnBox(math.min(left, right - 1), right);
  }

  static double _percentile(List<double> values, double p) {
    final sorted = [...values]..sort();
    final idx = ((sorted.length - 1) * p).round();
    return sorted[idx.clamp(0, sorted.length - 1)];
  }

  int runOf(int i) => _runOf[i];

  bool sameRun(int a, int b) =>
      _runOf[a] >= 0 && _runOf[a] == _runOf[b];

  ColumnBox? boxOf(int i) => _runOf[i] < 0 ? null : _boxOfRun[_runOf[i]];

  double fontSizeOf(int i) => blocks[i].fontSize ?? bodySize;

  /// Expected top-to-top distance for a line of [i]'s size.
  double pitchFor(int i) => pitch * (fontSizeOf(i) / bodySize);

  double right(int i) => blocks[i].x! + (blocks[i].width ?? 0);

  /// Distance from the column's left edge (0 for a flush line).
  double indentOf(int i) {
    final box = boxOf(i);
    if (box == null || blocks[i].x == null) return 0;
    return blocks[i].x! - box.left;
  }

  /// The line stops clearly before the column's right edge — the ragged
  /// last line of a paragraph, a verse line, a heading.
  bool isShort(int i) {
    final box = boxOf(i);
    if (box == null || blocks[i].x == null) return false;
    final fs = fontSizeOf(i);
    return right(i) < box.right - math.max(1.5 * fs, 0.07 * box.width);
  }

  /// Visually centred in its column with real margins on both sides.
  bool isCentered(int i) {
    var box = boxOf(i);
    final b = blocks[i];
    if (box == null || b.x == null || b.width == null) return false;
    final fs = fontSizeOf(i);
    // A line sticking out of its column spans columns: judge it against
    // the page's whole text block.
    if (b.x! < box.left - fs || right(i) > box.right + fs) {
      box = _pageBoxes[b.pageIndex] ?? box;
    }
    final center = b.x! + b.width! / 2;
    final leftMargin = b.x! - box.left;
    final rightMargin = box.right - right(i);
    if (b.width! > box.width * 0.85) return false;
    if (leftMargin < math.max(box.width * 0.06, 1.5 * fs)) return false;
    if (rightMargin < math.max(box.width * 0.06, 1.5 * fs)) return false;
    return (center - box.center).abs() <= math.max(box.width * 0.03, fs * 0.8);
  }

  /// Vertical white space between the bottom of line [a] and the top of
  /// line [b] beyond normal leading, in multiples of the body size.
  /// Infinite when they are not in the same run (page/column change).
  double extraGap(int a, int b) {
    if (!sameRun(a, b)) return double.infinity;
    final dy = blocks[b].y! - blocks[a].y!;
    return (dy - pitchFor(a)) / bodySize;
  }
}

class _BoxCluster {
  _BoxCluster(this.left, this.right);

  final double left;
  final double right;
  int even = 0;
  int odd = 0;

  int get count => even + odd;

  void add(int parity) => parity == 0 ? even++ : odd++;
}
