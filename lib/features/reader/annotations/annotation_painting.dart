import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show Brightness;

import '../../../data/db/app_database.dart';
import '../../../models/highlight_color.dart';
import '../../../models/token.dart';
import '../hyphenation/display_offsets.dart';
import '../../../core/theme/ka_pigments.dart';

/// A half-open token range `[start, end)` — the coordinate system every
/// selection, highlight and bookmark in the reader speaks. Token indices
/// never move when fonts, sizes or page layouts change, so anything stored
/// as a [TokenRange] lands on the same words forever.
class TokenRange {
  const TokenRange(this.start, this.end) : assert(end > start);

  final int start;
  final int end; // exclusive

  int get length => end - start;

  bool contains(int token) => token >= start && token < end;

  bool overlaps(int otherStart, int otherEnd) =>
      start < otherEnd && end > otherStart;

  /// The smallest range covering both.
  TokenRange union(TokenRange o) =>
      TokenRange(math.min(start, o.start), math.max(end, o.end));

  @override
  bool operator ==(Object other) =>
      other is TokenRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'TokenRange($start, $end)';
}

/// A highlight as the painters need it — just geometry and ink.
class PaintedMark {
  const PaintedMark({
    required this.start,
    required this.end,
    required this.color,
    this.underline = false,
    this.hasNote = false,
  });

  factory PaintedMark.of(Highlight h) => PaintedMark(
    start: h.startToken,
    end: h.endToken,
    color: h.color,
    underline: h.underline,
    hasNote: (h.note?.trim().isNotEmpty ?? false),
  );

  final int start;
  final int end;
  final HighlightColor color;
  final bool underline;
  final bool hasNote;

  @override
  bool operator ==(Object other) =>
      other is PaintedMark &&
      other.start == start &&
      other.end == end &&
      other.color == color &&
      other.underline == underline &&
      other.hasNote == hasNote;

  @override
  int get hashCode => Object.hash(start, end, color, underline, hasNote);
}

/// Everything about the paper that decides how marks are inked.
class MarkStyle {
  const MarkStyle({required this.paper, required this.selection});

  /// Brightness of the reading surface (dark paper takes lighter washes).
  final Brightness paper;

  /// The live-selection wash.
  final Color selection;

  @override
  bool operator ==(Object other) =>
      other is MarkStyle &&
      other.paper == paper &&
      other.selection == selection;

  @override
  int get hashCode => Object.hash(paper, selection);
}

/// Where each token of one paragraph starts and ends in its text.
///
/// The plain paragraph text is the tokens joined by one separator character
/// each (a space, or `\n` at a verse line break) — exactly how
/// [ReaderContext.paragraphs] builds it. A laid-out verse paragraph may
/// carry extra characters (a hanging-indent placeholder after each wrapped
/// line, a first-line indent, soft hyphens where hyphenation may break a
/// word), so the composer hands over its own tables; either way character
/// offsets from a text layout map back to token indices through here.
///
/// [starts] and [ends] are *display* offsets — offsets in the text as laid
/// out. [offsets] maps those to and from the paragraph's source text (the
/// plain joined tokens) for anything that works on characters rather than
/// tokens, such as search matches.
class TokenCharIndex {
  TokenCharIndex(
    this.starts,
    this.firstToken,
    this.textLength, [
    List<int>? ends,
    this.offsets = DisplayOffsetMap.identity,
  ]) : ends = ends ?? _endsFromStarts(starts, textLength);

  factory TokenCharIndex.forTokens(List<Token> tokens, int start, int end) {
    final starts = <int>[];
    final ends = <int>[];
    var at = 0;
    for (var t = start; t < end; t++) {
      if (t > start) at += 1; // the joining space or newline
      starts.add(at);
      at += tokens[t].text.length;
      ends.add(at);
    }
    return TokenCharIndex(starts, start, at, ends);
  }

  static List<int> _endsFromStarts(List<int> starts, int textLength) => [
    for (var i = 0; i < starts.length; i++)
      i + 1 < starts.length ? starts[i + 1] - 1 : textLength,
  ];

  final List<int> starts;

  /// Display ↔ source offsets (identity unless the composer inserted
  /// characters).
  final DisplayOffsetMap offsets;

  /// Exclusive end of each token's own characters (separators excluded).
  final List<int> ends;
  final int firstToken;
  final int textLength;

  int get endToken => firstToken + starts.length;

  /// The token containing [charOffset]; a separator belongs to the word
  /// before it.
  int tokenAtChar(int charOffset) {
    if (starts.isEmpty) return firstToken;
    var lo = 0, hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= charOffset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return firstToken + lo;
  }

  /// Character range `[start, end)` covering tokens `[from, to)` of this
  /// paragraph (clamped to it), without the trailing separator.
  TextSelection charSelection(int from, int to) {
    final a = (from - firstToken).clamp(0, starts.length - 1);
    final b = (to - firstToken).clamp(1, starts.length);
    final endChar = ends[b - 1];
    return TextSelection(
      baseOffset: starts[a],
      extentOffset: math.max(starts[a], endChar),
    );
  }
}

/// Collapses selection boxes into one rect per visual line. Justified or
/// mixed-run text yields several boxes per line; a highlighter stroke is
/// one continuous band.
List<Rect> mergeLineBoxes(Iterable<TextBox> boxes) {
  final out = <Rect>[];
  for (final b in boxes) {
    final r = b.toRect();
    if (r.width <= 0) continue;
    final i = out.indexWhere(
      (o) =>
          (o.center.dy - r.center.dy).abs() < math.min(o.height, r.height) / 2,
    );
    if (i < 0) {
      out.add(r);
    } else {
      out[i] = out[i].expandToInclude(r);
    }
  }
  out.sort((a, b) => a.top.compareTo(b.top));
  return out;
}

/// Washes for highlights and the live selection, painted UNDER the text.
/// [rectsFor] returns the per-line rects (in canvas coordinates) for a
/// token range, or an empty list when none of it is visible.
void paintMarkWashes(
  Canvas canvas, {
  required List<PaintedMark> marks,
  required TokenRange? selection,
  required MarkStyle style,
  required List<Rect> Function(int start, int end) rectsFor,
}) {
  for (final m in marks) {
    if (m.underline) continue;
    final paint = Paint()..color = highlightFill(m.color, style.paper);
    for (final r in rectsFor(m.start, m.end)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(r.left - 1.5, r.top - 1, r.right + 1.5, r.bottom + 1),
          const Radius.circular(3.5),
        ),
        paint,
      );
    }
  }
  final sel = selection;
  if (sel != null) {
    final paint = Paint()..color = style.selection;
    for (final r in rectsFor(sel.start, sel.end)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(r.left - 1, r.top - 1, r.right + 1, r.bottom + 1),
          const Radius.circular(2.5),
        ),
        paint,
      );
    }
  }
}

/// Underlines and note glyphs, painted OVER the text.
void paintMarkOverlays(
  Canvas canvas, {
  required List<PaintedMark> marks,
  required MarkStyle style,
  required List<Rect> Function(int start, int end) rectsFor,
}) {
  for (final m in marks) {
    if (!m.underline && !m.hasNote) continue;
    final rects = rectsFor(m.start, m.end);
    if (rects.isEmpty) continue;
    final stroke = highlightStroke(m.color, style.paper);
    if (m.underline) {
      final paint = Paint()
        ..color = stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final r in rects) {
        final y = r.bottom + 0.5;
        canvas.drawLine(Offset(r.left, y), Offset(r.right, y), paint);
      }
    }
    if (m.hasNote) paintNoteGlyph(canvas, rects.last, stroke);
  }
}

/// A tiny folded-corner note card riding on the end of a noted passage,
/// raised like a superscript so it never sits on the next word.
void paintNoteGlyph(Canvas canvas, Rect lastLine, Color color) {
  const w = 7.5, h = 8.5, fold = 2.6;
  final x = lastLine.right + 2.5;
  final y = lastLine.top - 2;
  final body = Path()
    ..moveTo(x, y)
    ..lineTo(x + w - fold, y)
    ..lineTo(x + w, y + fold)
    ..lineTo(x + w, y + h)
    ..lineTo(x, y + h)
    ..close();
  canvas.drawPath(body, Paint()..color = color);
  final ear = Path()
    ..moveTo(x + w - fold, y)
    ..lineTo(x + w - fold, y + fold)
    ..lineTo(x + w, y + fold)
    ..close();
  canvas.drawPath(
    ear,
    Paint()..color = KaPigments.white.withValues(alpha: 0.55),
  );
}

/// The marks among [highlights] (sorted by start) that touch `[from, to)`.
List<PaintedMark> marksIn(List<Highlight> highlights, int from, int to) => [
  for (final h in highlights)
    if (h.startToken < to && h.endToken > from) PaintedMark.of(h),
];
