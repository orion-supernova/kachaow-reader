import '../timed_playback.dart';

/// Character-level timing as ElevenLabs returns it (`alignment`): one entry
/// per character of the request text, with start/end in seconds.
class CharAlignment {
  const CharAlignment({
    required this.characters,
    required this.starts,
    required this.ends,
  });

  final List<String> characters;
  final List<double> starts;
  final List<double> ends;

  static const empty = CharAlignment(characters: [], starts: [], ends: []);

  bool get isEmpty => characters.isEmpty;
  int get length => characters.length;

  /// Parses `{characters, character_start_times_seconds,
  /// character_end_times_seconds}`; tolerant of missing/short arrays.
  factory CharAlignment.fromJson(Object? json) {
    if (json is! Map) return empty;
    List<T> list<T>(Object? v, T Function(Object?) f) =>
        v is List ? [for (final e in v) f(e)] : <T>[];
    final chars = list(json['characters'], (e) => '${e ?? ''}');
    final starts = list(
      json['character_start_times_seconds'],
      (e) => (e as num?)?.toDouble() ?? 0,
    );
    final ends = list(
      json['character_end_times_seconds'],
      (e) => (e as num?)?.toDouble() ?? 0,
    );
    final n = [
      chars.length,
      starts.length,
      ends.length,
    ].reduce((a, b) => a < b ? a : b);
    return CharAlignment(
      characters: chars.sublist(0, n),
      starts: starts.sublist(0, n),
      ends: ends.sublist(0, n),
    );
  }

  Map<String, Object?> toJson() => {
    'characters': characters,
    'character_start_times_seconds': starts,
    'character_end_times_seconds': ends,
  };

  CharAlignment shifted(double seconds) => CharAlignment(
    characters: characters,
    starts: [for (final s in starts) s + seconds],
    ends: [for (final e in ends) e + seconds],
  );

  CharAlignment operator +(CharAlignment other) => CharAlignment(
    characters: [...characters, ...other.characters],
    starts: [...starts, ...other.starts],
    ends: [...ends, ...other.ends],
  );
}

/// Joins streamed alignment chunks into one timeline.
///
/// Depending on the endpoint/model, a chunk's times are either absolute
/// (from the start of the utterance) or relative to the chunk. A chunk that
/// starts before the previous one ended is treated as relative and shifted
/// by the audio already received ([audioSecondsBefore]).
class AlignmentAccumulator {
  CharAlignment _all = CharAlignment.empty;

  CharAlignment get alignment => _all;

  void add(CharAlignment chunk, {required double audioSecondsBefore}) {
    if (chunk.isEmpty) return;
    var c = chunk;
    if (_all.length > 0) {
      final lastEnd = _all.ends.last;
      if (c.starts.first + 1e-3 < lastEnd) {
        c = c.shifted(audioSecondsBefore);
      }
    }
    _all = _all + c;
  }
}

/// Maps character [alignment] onto [text] and returns one [WordMark] per
/// whitespace-separated word, in order, with monotonic times.
///
/// The aligned characters normally equal the request text one-to-one, but
/// the mapping is tolerant: characters are matched greedily (skipping ones
/// the service inserted or dropped), and words with no matched character
/// get an interpolated time. With [partial] set (alignment still
/// streaming), only words whose first character has been aligned are
/// returned.
List<WordMark> wordMarksFromAlignment(
  String text,
  CharAlignment alignment, {
  bool partial = false,
}) {
  final words = RegExp(r'\S+').allMatches(text).toList();
  if (words.isEmpty) return const [];

  // textIndex -> start time, for every text char matched in the alignment.
  final times = List<double?>.filled(text.length, null);
  var j = 0;
  var coverage = 0; // text chars [0, coverage) are accounted for
  for (var i = 0; i < text.length && j < alignment.length; i++) {
    final ch = text[i];
    // Look a few characters ahead for this char (tolerates insertions).
    var found = -1;
    for (var k = j; k < alignment.length && k < j + 4; k++) {
      if (_same(alignment.characters[k], ch)) {
        found = k;
        break;
      }
    }
    if (found >= 0) {
      times[i] = alignment.starts[found];
      j = found + 1;
      coverage = i + 1;
    } else if (ch.trim().isEmpty) {
      coverage = i + 1; // whitespace dropped by the service is fine
    }
  }
  if (!partial && j >= alignment.length) coverage = text.length;
  final fullyAligned = j >= alignment.length && !partial;

  final marks = <WordMark>[];
  double? lastAt;
  for (var w = 0; w < words.length; w++) {
    final word = words[w];
    if (partial && word.start >= coverage) break;
    double? at;
    for (var i = word.start; i < word.end; i++) {
      if (times[i] != null) {
        at = times[i];
        break;
      }
    }
    if (at == null) {
      if (partial && !fullyAligned && word.end > coverage) break;
      // Interpolate: just after the previous word (or 0).
      at = lastAt ?? 0;
    }
    if (lastAt != null && at < lastAt) at = lastAt;
    marks.add(WordMark(start: word.start, end: word.end, at: at));
    lastAt = at;
  }
  return marks;
}

bool _same(String a, String b) {
  if (a == b) return true;
  if (a.toLowerCase() == b.toLowerCase()) return true;
  // Typographic quotes/dashes are sometimes normalised.
  const groups = ['\'’‘`', '"“”„', '-–—'];
  for (final g in groups) {
    if (g.contains(a) && g.contains(b) && a.isNotEmpty && b.isNotEmpty) {
      return true;
    }
  }
  return false;
}
