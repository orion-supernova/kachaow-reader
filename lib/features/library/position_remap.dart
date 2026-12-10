/// Carries reading positions from one tokenization of a book to another,
/// for "Replace" on a duplicate import: the new file (or the same file run
/// through a newer cleanup pipeline) may tokenize a little differently, so
/// token indices can't simply be reused.
///
/// Each old position is anchored on the short run of words that starts
/// there and found again in the new text — the occurrence nearest to where
/// the same *proportion* of the book would land wins, so a phrase repeated
/// across chapters maps to the right chapter. A position whose words can't
/// be found (the passage was edited away) falls back to that proportional
/// spot: the reader is never sent to the start of the book, and no bookmark
/// or highlight is ever dropped.
///
/// Pure Dart on plain strings, so it can run on a background isolate.
class PositionRemapper {
  PositionRemapper(List<String> oldWords, List<String> newWords)
    : _old = [for (final w in oldWords) _norm(w)],
      _new = [for (final w in newWords) _norm(w)],
      identical = _sameText(oldWords, newWords);

  final List<String> _old;
  final List<String> _new;

  /// True when both texts are word-for-word the same: every index maps to
  /// itself.
  final bool identical;

  /// Words matched around a position.
  static const _window = 8;

  /// Index of each normalised word in the new text, built on first use.
  late final Map<String, List<int>> _index = () {
    final map = <String, List<int>>{};
    for (var i = 0; i < _new.length; i++) {
      final w = _new[i];
      if (w.isEmpty) continue;
      (map[w] ??= <int>[]).add(i);
    }
    return map;
  }();

  int get oldLength => _old.length;
  int get newLength => _new.length;

  /// Where [oldIndex] lands in the new text, by proportion alone.
  int proportional(int oldIndex) {
    if (_new.isEmpty) return 0;
    if (_old.length < 2) return 0;
    final ratio = oldIndex.clamp(0, _old.length - 1) / (_old.length - 1);
    return (ratio * (_new.length - 1)).round().clamp(0, _new.length - 1);
  }

  /// The new index for [oldIndex], and whether it was matched on the
  /// text itself (true) or only placed proportionally (false).
  (int, bool) map(int oldIndex) {
    if (_new.isEmpty) return (0, false);
    if (identical) return (oldIndex.clamp(0, _new.length - 1), true);
    if (_old.isEmpty) return (0, false);
    final i = oldIndex.clamp(0, _old.length - 1);
    final estimate = proportional(i);

    // The run of words starting at the position (shifted back near the
    // end so the window keeps its full length); failing that — an edit
    // just after the position — the run of words ending there.
    final forward = (i + _window > _old.length ? _old.length - _window : i)
        .clamp(0, _old.length - 1);
    final backward = (i - _window + 1).clamp(0, _old.length - 1);
    for (final start in [forward, if (backward != forward) backward]) {
      final at = _find(start, i - start, estimate);
      if (at != null) return (at.clamp(0, _new.length - 1), true);
    }
    return (estimate, false);
  }

  /// Finds the old run starting at [start] in the new text and returns
  /// where its word at [offset] lands — the occurrence nearest [estimate]
  /// when the run repeats — or null when it isn't there.
  int? _find(int start, int offset, int estimate) {
    final end = (start + _window).clamp(0, _old.length);
    if (offset < 0 || offset >= end - start) return null;
    final run = _old.sublist(start, end);

    // Anchor on the rarest word in the run: fewest candidates to verify.
    var anchorAt = -1;
    List<int>? candidates;
    for (var k = 0; k < run.length; k++) {
      if (run[k].isEmpty) continue;
      final hits = _index[run[k]];
      if (hits == null) return null; // a word is gone
      if (candidates == null || hits.length < candidates.length) {
        candidates = hits;
        anchorAt = k;
      }
    }
    if (candidates == null) return null;

    int? best;
    for (final hit in candidates) {
      final runStart = hit - anchorAt;
      if (runStart < 0 || runStart + run.length > _new.length) continue;
      var ok = true;
      for (var k = 0; k < run.length; k++) {
        if (run[k] != _new[runStart + k]) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;
      final at = runStart + offset;
      if (best == null || (at - estimate).abs() < (best - estimate).abs()) {
        best = at;
      }
    }
    return best;
  }

  /// Maps a highlight's [start, end) range. The end is anchored on its last
  /// word; if the two ends don't make a sane range (an edit fell inside
  /// the passage), the old length is kept from the mapped start.
  (int, int) mapRange(int start, int end) {
    if (_new.isEmpty) return (0, 0);
    final length = (end - start).clamp(1, 1 << 30);
    final (s, _) = map(start);
    final (last, _) = map(end - 1);
    final e = last + 1;
    if (e > s && e - s <= length * 2 + _window) {
      return (s, e.clamp(s + 1, _new.length));
    }
    return (s, (s + length).clamp(s + 1, _new.length));
  }

  /// Lowercased, with leading/trailing punctuation dropped, so a re-run of
  /// the cleanup that only changed quotes or dashes still matches.
  static String _norm(String word) {
    final w = word.toLowerCase();
    var a = 0, b = w.length;
    while (a < b && !_isWordChar(w.codeUnitAt(a))) {
      a++;
    }
    while (b > a && !_isWordChar(w.codeUnitAt(b - 1))) {
      b--;
    }
    return a == 0 && b == w.length ? w : w.substring(a, b);
  }

  static bool _isWordChar(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0xC0 &&
          !(c >= 0x2000 && c <= 0x206F) && // general punctuation: “ ” — …
          !(c >= 0x3000 && c <= 0x303F)); // CJK punctuation

  static bool _sameText(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Where a replaced book's saved positions go: the reading cursor, each
/// bookmark and each highlight, already mapped into the new text.
class ReplacementPlan {
  const ReplacementPlan({
    required this.currentToken,
    required this.bookmarks,
    required this.highlights,
    required this.exact,
  });

  final int currentToken;
  final List<(int id, int tokenIndex)> bookmarks;
  final List<(int id, int start, int end)> highlights;

  /// True when every position was found on the text itself; false when at
  /// least one had to fall back to its proportional spot.
  final bool exact;
}

/// Maps a book's saved positions from [oldWords] onto [newWords]. When the
/// old token cache is unreadable ([oldWords] empty), everything is placed
/// proportionally using [oldTokenCount] — the reader keeps their progress
/// ratio rather than being sent back to the start.
ReplacementPlan planReplacement({
  required List<String> oldWords,
  required int oldTokenCount,
  required List<String> newWords,
  required int currentToken,
  List<(int id, int tokenIndex)> bookmarks = const [],
  List<(int id, int start, int end)> highlights = const [],
}) {
  final last = newWords.isEmpty ? 0 : newWords.length - 1;
  if (oldWords.isEmpty) {
    int ratio(int i) => oldTokenCount < 2
        ? 0
        : (i.clamp(0, oldTokenCount - 1) / (oldTokenCount - 1) * last)
              .round()
              .clamp(0, last);
    return ReplacementPlan(
      currentToken: ratio(currentToken),
      bookmarks: [for (final (id, i) in bookmarks) (id, ratio(i))],
      highlights: [
        for (final (id, s, e) in highlights)
          (
            id,
            ratio(s),
            (ratio(s) + (e - s).clamp(1, 1 << 30)).clamp(
              ratio(s) + 1,
              newWords.isEmpty ? 1 : newWords.length,
            ),
          ),
      ],
      exact: false,
    );
  }

  final remap = PositionRemapper(oldWords, newWords);
  var exact = true;
  int at(int i) {
    final (n, found) = remap.map(i);
    if (!found) exact = false;
    return n;
  }

  final cursor = at(currentToken);
  final marks = [for (final (id, i) in bookmarks) (id, at(i))];
  final spans = <(int, int, int)>[];
  for (final (id, s, e) in highlights) {
    final (_, startFound) = remap.map(s);
    final (_, endFound) = remap.map(e - 1);
    if (!startFound || !endFound) exact = false;
    final (ns, ne) = remap.mapRange(s, e);
    spans.add((id, ns, ne));
  }
  return ReplacementPlan(
    currentToken: cursor,
    bookmarks: marks,
    highlights: spans,
    exact: exact,
  );
}
