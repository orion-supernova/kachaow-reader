import 'dart:math' as math;

import '../raw_block.dart';

/// One absolutely positioned run of text from a fixed-layout (pre-paginated)
/// page: a word, a line, or — in the worst exports — a single glyph.
class PositionedFragment {
  const PositionedFragment({
    required this.top,
    required this.left,
    required this.fontSizePx,
    required this.text,
    this.bold = false,
    this.italic = false,
  });

  final double top;
  final double left;
  final double fontSizePx;
  final String text;
  final bool bold;
  final bool italic;
}

class FragmentLayout {
  const FragmentLayout(this.blocks, {required this.fragmentary});
  final List<RawBlock> blocks;

  /// The page was positioned in pieces too small to trust the word spacing
  /// we inferred (per-glyph or per-syllable placement).
  final bool fragmentary;
}

/// Rebuilds reading order from positioned fragments: rows by vertical
/// position (fragments within ~half a line height share a row), left to
/// right within a row, rows into paragraphs where the line gap jumps or
/// the type size changes.
///
/// Fragments carry no width, so whether two neighbours on a row are one
/// word or two is estimated from the gap between them against an average
/// glyph width — good for word- and line-level positioning, a guess for
/// glyph-level positioning (which is then reported as [fragmentary]).
FragmentLayout layoutFragments(List<PositionedFragment> fragments) {
  if (fragments.isEmpty) return const FragmentLayout([], fragmentary: false);
  final sorted = [...fragments]
    ..sort((a, b) {
      final t = a.top.compareTo(b.top);
      return t != 0 ? t : a.left.compareTo(b.left);
    });

  // Rows.
  final rows = <List<PositionedFragment>>[];
  for (final f in sorted) {
    final row = rows.isEmpty ? null : rows.last;
    if (row != null &&
        (f.top - row.first.top).abs() <=
            math.max(f.fontSizePx, row.first.fontSizePx) * 0.5) {
      row.add(f);
    } else {
      rows.add([f]);
    }
  }

  final lines = <({double top, double size, String text})>[];
  var shortFragments = 0;
  for (final row in rows) {
    row.sort((a, b) => a.left.compareTo(b.left));
    final b = StringBuffer();
    PositionedFragment? prev;
    var size = 0.0;
    for (final f in row) {
      if (f.text.length <= 2) shortFragments++;
      size = math.max(size, f.fontSizePx);
      if (prev != null) {
        final estimatedEnd =
            prev.left + prev.text.length * prev.fontSizePx * 0.5;
        final gap = f.left - estimatedEnd;
        final joined =
            gap < prev.fontSizePx * 0.15 &&
            !prev.text.endsWith(' ') &&
            !f.text.startsWith(' ');
        if (!joined) b.write(' ');
      }
      b.write(f.text.trim());
      prev = f;
    }
    final text = b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty) {
      lines.add((top: row.first.top, size: size, text: text));
    }
  }
  if (lines.isEmpty) return const FragmentLayout([], fragmentary: false);

  final gaps = <double>[
    for (var i = 1; i < lines.length; i++) lines[i].top - lines[i - 1].top,
  ]..sort();
  // Lower median: with few lines, the paragraph gap must not be the norm.
  final medianGap = gaps.isEmpty ? 0.0 : gaps[(gaps.length - 1) ~/ 2];
  final sizes = [for (final l in lines) l.size]..sort();
  final medianSize = sizes[sizes.length ~/ 2];

  final blocks = <RawBlock>[];
  // Parts of the paragraph being built; joined once at flush so a long
  // page stays linear.
  final para = <String>[];
  var paraSize = lines.first.size;

  void flush() {
    final text = para.join().trim();
    para.clear();
    if (text.isEmpty) return;
    final heading = paraSize >= medianSize * 1.4 && text.length <= 80;
    blocks.add(
      RawBlock(
        text,
        kind: heading ? BlockKind.heading : BlockKind.paragraph,
        level: heading ? 1 : null,
      ),
    );
  }

  final startsLower = RegExp(r'^\p{Ll}', unicode: true);
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (i > 0) {
      final gap = line.top - lines[i - 1].top;
      final sizeJump =
          (line.size - paraSize).abs() > math.max(line.size, paraSize) * 0.2;
      if (sizeJump || (medianGap > 0 && gap > medianGap * 1.7)) {
        flush();
        paraSize = line.size;
      }
    }
    if (para.isEmpty) {
      para.add(line.text);
      paraSize = line.size;
    } else if (para.last.endsWith('-') && startsLower.hasMatch(line.text)) {
      // A word hyphenated across lines.
      para.last = para.last.substring(0, para.last.length - 1);
      para.add(line.text);
    } else {
      para
        ..add(' ')
        ..add(line.text);
    }
  }
  flush();

  final fragmentary =
      fragments.length >= 6 && shortFragments * 2 > fragments.length;
  return FragmentLayout(blocks, fragmentary: fragmentary);
}
