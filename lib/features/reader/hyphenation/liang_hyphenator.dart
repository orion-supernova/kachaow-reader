import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipDecoder;

import 'hyphenation_patterns.dart';

/// Frank Liang's hyphenation algorithm (as in TeX) over one language's
/// pattern set.
///
/// A pattern such as `1ba` or `.ex5er` is a letter string with an
/// inter-letter priority between each pair; for a word, every pattern that
/// occurs in `.word.` contributes its priorities and the highest wins at
/// each gap. An odd priority is a permitted break. Exceptions (`as-so-ciate`)
/// override the patterns for whole words.
class LiangHyphenator {
  LiangHyphenator._(
    this.language,
    this._patterns,
    this._exceptions,
    this._maxPattern, {
    required this.leftMin,
    required this.rightMin,
  });

  /// Parses [patterns] (space separated, TeX syntax) and [exceptions]
  /// (space separated, hyphens marking breaks).
  factory LiangHyphenator.fromText(
    String language,
    String patterns, {
    String exceptions = '',
    int leftMin = 2,
    int rightMin = 3,
  }) {
    final map = <String, Uint8List>{};
    var maxLen = 0;
    for (final p in patterns.split(_space)) {
      if (p.isEmpty) continue;
      final letters = StringBuffer();
      final levels = <int>[0];
      for (final unit in p.codeUnits) {
        if (unit >= 0x30 && unit <= 0x39) {
          levels[levels.length - 1] = unit - 0x30;
        } else {
          letters.writeCharCode(unit);
          levels.add(0);
        }
      }
      final key = letters.toString();
      map[key] = Uint8List.fromList(levels);
      if (key.length > maxLen) maxLen = key.length;
    }
    final ex = <String, List<int>>{};
    for (final e in exceptions.split(_space)) {
      if (e.isEmpty) continue;
      final word = StringBuffer();
      final breaks = <int>[];
      for (final unit in e.codeUnits) {
        if (unit == 0x2D) {
          breaks.add(word.length);
        } else {
          word.writeCharCode(unit);
        }
      }
      ex[word.toString()] = breaks;
    }
    return LiangHyphenator._(
      language,
      map,
      ex,
      maxLen,
      leftMin: leftMin,
      rightMin: rightMin,
    );
  }

  static final RegExp _space = RegExp(r'\s+');

  /// BCP-47 primary tag of the pattern set ('en', 'tr', …).
  final String language;
  final Map<String, Uint8List> _patterns;
  final Map<String, List<int>> _exceptions;
  final int _maxPattern;

  /// Fewest letters left before / carried after a break.
  final int leftMin;
  final int rightMin;

  /// Languages with bundled patterns.
  static Iterable<String> get bundledLanguages => kHyphenationPatternData.keys;

  static final Map<String, LiangHyphenator> _bundled = {};

  /// The bundled hyphenator for [language] (a primary tag, e.g. 'en'), or
  /// null when none is bundled. Inflated on first use, then shared.
  static LiangHyphenator? bundled(String language) {
    final tag = language.toLowerCase().split(RegExp('[-_]')).first;
    final hit = _bundled[tag];
    if (hit != null) return hit;
    final data = kHyphenationPatternData[tag];
    if (data == null) return null;
    final (left, right, packed) = data;
    final text = utf8.decode(
      const GZipDecoder().decodeBytes(base64.decode(packed)),
    );
    final nl = text.indexOf('\n');
    return _bundled[tag] = LiangHyphenator.fromText(
      tag,
      nl < 0 ? text : text.substring(0, nl),
      exceptions: nl < 0 ? '' : text.substring(nl + 1),
      leftMin: left,
      rightMin: right,
    );
  }

  /// Number of patterns loaded (diagnostics, tests).
  int get patternCount => _patterns.length;

  /// Break positions in [word] — already lower-cased the way the patterns
  /// expect — as indices `i` meaning "a hyphen may go before `word[i]`",
  /// ascending. Respects [leftMin] / [rightMin] (or the given overrides).
  List<int> breaks(String word, {int? leftMin, int? rightMin}) {
    final left = leftMin ?? this.leftMin;
    final right = rightMin ?? this.rightMin;
    final n = word.length;
    if (n < left + right) return const [];
    final exception = _exceptions[word];
    if (exception != null) {
      return [
        for (final b in exception)
          if (b >= left && b <= n - right) b,
      ];
    }
    final w = '.$word.';
    final points = Uint8List(w.length + 1);
    for (var i = 0; i < w.length; i++) {
      final limit = i + _maxPattern < w.length ? i + _maxPattern : w.length;
      for (var j = i + 1; j <= limit; j++) {
        final levels = _patterns[w.substring(i, j)];
        if (levels == null) continue;
        for (var k = 0; k < levels.length; k++) {
          if (levels[k] > points[i + k]) points[i + k] = levels[k];
        }
      }
    }
    // points[p + 1] is the priority of the gap before word[p] (the leading
    // dot shifts everything by one).
    return [
      for (var p = left; p <= n - right; p++)
        if (points[p + 1].isOdd) p,
    ];
  }
}
