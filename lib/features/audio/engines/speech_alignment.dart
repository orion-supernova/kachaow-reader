import 'dart:math' as math;
import 'dart:typed_data';

import '../../../ingestion/tokenizer/abbreviations.dart';
import 'speech_text.dart';
import 'timed_playback.dart';

/// Audio-aware word timing for engines that report none (Piper, Kokoro,
/// Supertonic).
///
/// The naive estimate ([estimateWordMarks]) spreads the words over the whole
/// clip. Neural models pad their output with silence (Supertonic: ~0.3 s
/// before the voice and ~0.5 s after) and pause at commas and full stops, so
/// that estimate lights words while the voice is still silent and drifts
/// further off at every pause. Here the samples themselves are read:
///
///  1. The clip's energy envelope finds where speech actually starts and
///     ends, and the pauses inside it.
///  2. Leading and trailing padding is trimmed — conservatively: the cut is
///     made at -45 dB below the loudest frame (so a soft word ending, a
///     trailing "s" or a breath survives) and a little air is kept on each
///     side. The natural pause between sentences is put back afterwards by
///     context ([trailingPauseSeconds]), so the model's arbitrary padding
///     no longer decides the rhythm.
///  3. Words are laid over the voiced time only, then each pause is pinned
///     to the nearest word boundary — preferring a boundary after
///     punctuation — so the highlight holds through a pause and the next
///     word lights exactly when its sound begins.
class AlignedSpeech {
  const AlignedSpeech({
    required this.samples,
    required this.sampleRate,
    required this.marks,
    double? speechEnd,
  }) : _speechEnd = speechEnd;

  /// The (trimmed) audio to play.
  final Float32List samples;
  final int sampleRate;

  /// Word marks in the trimmed audio's timeline.
  final List<WordMark> marks;

  double get duration => sampleRate <= 0 ? 0 : samples.length / sampleRate;

  final double? _speechEnd;

  /// When the voice stops, in the trimmed timeline (the clip may hold
  /// some silence after it).
  double get speechEnd => _speechEnd ?? duration;

  /// This clip followed by [seconds] of silence (the pause before the next
  /// utterance). Marks are unchanged: they all sit before the silence.
  AlignedSpeech withTrailingSilence(double seconds) {
    final extra = (seconds * sampleRate).round();
    if (extra <= 0) return this;
    final out = Float32List(samples.length + extra)..setAll(0, samples);
    return AlignedSpeech(
      samples: out,
      sampleRate: sampleRate,
      marks: marks,
      speechEnd: speechEnd,
    );
  }
}

/// Envelope frame length.
const double _frameSec = 0.010;

/// A dip must last this long to count as a pause between words.
const double _minPauseSec = 0.09;

/// Silence kept before the voice and after it when trimming.
const double _keepLeadSec = 0.04;
const double _keepTailSec = 0.12;

/// Trimming threshold relative to the loudest frame: -45 dB. Far below any
/// syllable; only the model's padding (true near-silence) is cut.
const double _trimRelative = 0.0056;

/// Word/pause threshold relative to the loudest frame: -30 dB. Pauses
/// between words are read at this level (a breath isn't a word).

/// Aligns [text]'s words to [samples] (mono, [-1, 1], at [sampleRate]).
/// Never throws: degenerate input falls back to the proportional estimate
/// over the untrimmed clip.
AlignedSpeech alignSpeech(String text, Float32List samples, int sampleRate) {
  final words = RegExp(r'\S+').allMatches(text).toList();
  if (samples.isEmpty || sampleRate <= 0 || words.isEmpty) {
    return AlignedSpeech(
      samples: samples,
      sampleRate: sampleRate,
      marks: estimateWordMarks(
        text,
        sampleRate <= 0 ? 0 : samples.length / sampleRate,
      ),
    );
  }

  final frame = math.max(1, (sampleRate * _frameSec).round());
  final frameCount = (samples.length / frame).ceil();
  final rms = Float64List(frameCount);
  var peak = 0.0;
  for (var f = 0; f < frameCount; f++) {
    final from = f * frame;
    final to = math.min(samples.length, from + frame);
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      final s = samples[i];
      sum += s * s;
    }
    final v = math.sqrt(sum / math.max(1, to - from));
    rms[f] = v;
    if (v > peak) peak = v;
  }
  if (peak < 1e-4) {
    // Silence (or near enough): nothing to align against.
    return AlignedSpeech(
      samples: samples,
      sampleRate: sampleRate,
      marks: estimateWordMarks(text, samples.length / sampleRate),
    );
  }
  // Relative thresholds, floored so a quiet clip's noise doesn't count as
  // speech.
  final threshold = math.max(peak * 0.03, 2e-4);
  bool voiced(int f) => rms[f] >= threshold;
  final trimThreshold = math.max(peak * _trimRelative, 1e-4);
  bool audible(int f) => rms[f] >= trimThreshold;

  var first = 0;
  while (first < frameCount && !voiced(first)) {
    first++;
  }
  var last = frameCount - 1;
  while (last > first && !voiced(last)) {
    last--;
  }
  if (first >= frameCount) {
    return AlignedSpeech(
      samples: samples,
      sampleRate: sampleRate,
      marks: estimateWordMarks(text, samples.length / sampleRate),
    );
  }

  // Trim at the much lower audibility threshold, keeping a little air on
  // each side: nothing the ear can hear is ever cut.
  var audibleFirst = 0;
  while (audibleFirst < first && !audible(audibleFirst)) {
    audibleFirst++;
  }
  var audibleLast = frameCount - 1;
  while (audibleLast > last && !audible(audibleLast)) {
    audibleLast--;
  }
  final keepLead = (sampleRate * _keepLeadSec).round();
  final keepTail = (sampleRate * _keepTailSec).round();
  final cutStart = math.max(0, audibleFirst * frame - keepLead);
  final cutEnd = math.min(samples.length, (audibleLast + 1) * frame + keepTail);
  final trimmed = Float32List.sublistView(samples, cutStart, cutEnd);
  final offset = cutStart / sampleRate; // seconds removed at the front

  // Pauses strictly inside the voiced span, as [start, end) in seconds of
  // the ORIGINAL clip.
  final minPauseFrames = (_minPauseSec / _frameSec).ceil();
  final pauses = <({double start, double end})>[];
  var run = 0;
  for (var f = first; f <= last; f++) {
    if (!voiced(f)) {
      run++;
    } else {
      if (run >= minPauseFrames) {
        pauses.add((start: (f - run) * _frameSec, end: f * _frameSec));
      }
      run = 0;
    }
  }

  final speechStart = first * _frameSec;
  final speechEnd = (last + 1) * _frameSec;
  final marks = _layWords(
    text: text,
    words: words,
    speechStart: speechStart,
    speechEnd: speechEnd,
    pauses: pauses,
  );

  final total = trimmed.length / sampleRate;
  return AlignedSpeech(
    samples: trimmed,
    sampleRate: sampleRate,
    speechEnd: (((audibleLast + 1) * frame) / sampleRate - offset)
        .clamp(0.0, total)
        .toDouble(),
    marks: [
      for (final m in marks)
        WordMark(
          start: m.start,
          end: m.end,
          at: (m.at - offset).clamp(0.0, total).toDouble(),
        ),
    ],
  );
}

/// How strongly a word's trailing punctuation predicts a pause after it.
double _pauseAffinity(String word) {
  if (RegExp(r'[.!?…]["»”’)\]]*$').hasMatch(word)) return 1.0;
  if (RegExp(r'[;:—–]["»”’)\]]*$').hasMatch(word)) return 0.85;
  if (RegExp(r'[,]["»”’)\]]*$').hasMatch(word)) return 0.7;
  return 0.0;
}

List<WordMark> _layWords({
  required String text,
  required List<RegExpMatch> words,
  required double speechStart,
  required double speechEnd,
  required List<({double start, double end})> pauses,
}) {
  final n = words.length;
  // Weights: characters + 1, as in the plain estimate.
  final weight = [for (final w in words) (w.end - w.start) + 1.0];
  final totalWeight = weight.fold<double>(0, (a, b) => a + b);

  // Voiced time (pauses removed) and where each pause sits in it.
  var pausedTotal = 0.0;
  final pauseAtVoiced = <double>[];
  for (final p in pauses) {
    pauseAtVoiced.add(p.start - speechStart - pausedTotal);
    pausedTotal += p.end - p.start;
  }
  final voicedTotal = math.max(1e-3, speechEnd - speechStart - pausedTotal);

  // Boundary b (1..n-1) sits between word b-1 and word b; its proportional
  // position in voiced time:
  final boundaryVoiced = List<double>.filled(n + 1, 0);
  var acc = 0.0;
  for (var i = 0; i < n; i++) {
    boundaryVoiced[i] = voicedTotal * acc / totalWeight;
    acc += weight[i];
  }
  boundaryVoiced[n] = voicedTotal;

  // Pin each pause to one boundary (monotonic, each boundary at most once).
  // Score = distance in voiced time, discounted for punctuation.
  final pinned = <int, int>{}; // boundary -> pause index
  var minBoundary = 1;
  for (var p = 0; p < pauseAtVoiced.length; p++) {
    final at = pauseAtVoiced[p];
    var best = -1;
    var bestScore = double.infinity;
    for (var b = minBoundary; b < n; b++) {
      final distance = (boundaryVoiced[b] - at).abs();
      final affinity = _pauseAffinity(
        text.substring(words[b - 1].start, words[b - 1].end),
      );
      // Punctuation lets a pause reach further (up to ~60% of the voiced
      // time scale per unit affinity) to find its boundary.
      final score = distance / (1 + 3 * affinity);
      if (score < bestScore) {
        bestScore = score;
        best = b;
      }
      if (boundaryVoiced[b] > at + voicedTotal * 0.5) break;
    }
    // Reject a pin that would be wildly off (a breath mid-word, not a gap).
    if (best > 0 && bestScore <= math.max(0.35, voicedTotal * 0.25)) {
      pinned[best] = p;
      minBoundary = best + 1;
    }
  }

  // Anchors in REAL time: speech start, each pinned boundary = its pause's
  // end, speech end. Between anchors, words share the voiced time by weight
  // (unpinned pauses are folded into the span they fall in).
  final anchorsB = <int>[0];
  final anchorsT = <double>[speechStart];
  final anchorsEndOfPrev = <double>[speechStart];
  final keys = pinned.keys.toList()..sort();
  for (final b in keys) {
    final pause = pauses[pinned[b]!];
    anchorsB.add(b);
    anchorsT.add(pause.end); // the next word starts when sound resumes
    anchorsEndOfPrev.add(pause.start); // the span before ends at the pause
  }
  anchorsB.add(n);
  anchorsT.add(speechEnd);
  anchorsEndOfPrev.add(speechEnd);

  final at = List<double>.filled(n, speechStart);
  for (var a = 0; a < anchorsB.length - 1; a++) {
    final fromB = anchorsB[a];
    final toB = anchorsB[a + 1];
    final spanStart = anchorsT[a];
    final spanEnd = math.max(spanStart, anchorsEndOfPrev[a + 1]);
    var spanWeight = 0.0;
    for (var i = fromB; i < toB; i++) {
      spanWeight += weight[i];
    }
    var w = 0.0;
    for (var i = fromB; i < toB; i++) {
      at[i] = spanStart + (spanEnd - spanStart) * w / spanWeight;
      w += weight[i];
    }
  }

  return [
    for (var i = 0; i < n; i++)
      WordMark(start: words[i].start, end: words[i].end, at: at[i]),
  ];
}

/// The pause to leave after an utterance, by what follows it and how it
/// ends, at synthesis [speed]. Human narrators breathe between sentences,
/// a little longer after a question or an exclamation, longer still at a
/// paragraph and most at a new chapter; at a faster pace the pauses shrink,
/// but less than the words do (pauses carry the structure).
double trailingPauseSeconds(
  String text, {
  required bool paragraphEnd,
  required bool sectionEnd,
  required bool isHeading,
  double speed = 1,
}) {
  final trimmed = text.trimRight().replaceAll(RegExp(r'[\s"»”’)\]]+$'), '');
  double base;
  if (isHeading) {
    base = 1.1;
  } else if (sectionEnd) {
    base = 1.2;
  } else if (paragraphEnd) {
    base = 0.7;
  } else if (trimmed.endsWith('…') || trimmed.endsWith('...')) {
    base = 0.5;
  } else if (trimmed.endsWith('?') || trimmed.endsWith('!')) {
    base = 0.42;
  } else if (RegExp(r'[.]$').hasMatch(trimmed)) {
    base = 0.32;
  } else {
    // A line or clause break (verse, a list item without a full stop).
    base = 0.22;
  }
  final s = speed.clamp(0.5, 3.0);
  return base / math.pow(s, 0.7);
}

/// Re-expresses [aligned] (aligned against [text]'s spoken form) in the
/// offsets of the text as written: each spoken word's mark goes to the
/// source word it reads. A source word spoken as several words ("vb." →
/// "ve benzeri") lights once, at its first; one that wasn't spoken (a
/// footnote mark) gets no mark and the highlight steps over it.
AlignedSpeech mapToSource(AlignedSpeech aligned, SpeechText text) {
  final marks = <WordMark>[];
  var lastSource = -1;
  final n = math.min(aligned.marks.length, text.spokenWordCount);
  for (var i = 0; i < n; i++) {
    final source = text.sourceWordOf(i);
    if (source == lastSource) continue;
    lastSource = source;
    final range = text.sourceWords[source];
    marks.add(
      WordMark(start: range.start, end: range.end, at: aligned.marks[i].at),
    );
  }
  return AlignedSpeech(
    samples: aligned.samples,
    sampleRate: aligned.sampleRate,
    marks: marks,
    speechEnd: aligned.speechEnd,
  );
}

/// Whether [word] (as written) closes a sentence: ., !, ?, or an ellipsis,
/// optionally followed by closing quotes — but not an abbreviation's dot.
bool endsSentence(String word) {
  final w = word.replaceAll(RegExp(r'["»”’)\]]+$'), '');
  if (w.endsWith('...') || RegExp(r'[!?…]$').hasMatch(w)) return true;
  if (!w.endsWith('.')) return false;
  return !isAbbreviation(w.substring(0, w.length - 1));
}

/// Several sentences spoken as one utterance get the model's own short
/// breath between them (~0.15 s for Supertonic). This widens each gap after
/// a sentence end to the pause a narrator would leave
/// ([trailingPauseSeconds]): silence is spliced in at the quietest point of
/// the gap (with short fades, so nothing clicks) and the later word marks
/// move with it. [text] is what the marks' offsets refer to.
AlignedSpeech withSentencePauses(
  AlignedSpeech a,
  String text, {
  double speed = 1,
}) {
  final marks = a.marks;
  final sr = a.sampleRate;
  if (marks.length < 2 || sr <= 0 || a.samples.isEmpty) return a;
  final frame = math.max(1, (sr * _frameSec).round());
  final frames = (a.samples.length / frame).ceil();
  final rms = Float64List(frames);
  var peak = 0.0;
  for (var f = 0; f < frames; f++) {
    final from = f * frame;
    final to = math.min(a.samples.length, from + frame);
    var sum = 0.0;
    for (var i = from; i < to; i++) {
      sum += a.samples[i] * a.samples[i];
    }
    rms[f] = math.sqrt(sum / math.max(1, to - from));
    peak = math.max(peak, rms[f]);
  }
  if (peak < 1e-4) return a;
  final quiet = peak * 0.03;

  // (sample index, samples of silence to insert), ascending.
  final inserts = <(int, int)>[];
  for (var i = 1; i < marks.length; i++) {
    final prev = marks[i - 1];
    if (prev.end > text.length) continue;
    final word = text.substring(prev.start, prev.end);
    if (!endsSentence(word)) continue;
    // As the tokenizer has it: a sentence ends where the next one opens
    // (not before a lowercase word: "vb. konulara").
    final next = marks[i].end <= text.length
        ? text.substring(marks[i].start, marks[i].end)
        : '';
    final opener = RegExp(r'\p{L}', unicode: true).firstMatch(next);
    if (opener != null && opener.group(0) != opener.group(0)!.toUpperCase()) {
      continue;
    }
    final target = trailingPauseSeconds(
      word,
      paragraphEnd: false,
      sectionEnd: false,
      isHeading: false,
      speed: speed,
    );
    final endF = math.min(frames, (marks[i].at / _frameSec).floor());
    final startF = math.max(
      ((prev.at) / _frameSec).ceil(),
      endF - (0.45 / _frameSec).round(),
    );
    if (endF - startF < 1) continue;
    var best = startF;
    for (var f = startF; f < endF; f++) {
      if (rms[f] < rms[best]) best = f;
    }
    // The gap the model already left there.
    var lo = best, hi = best;
    if (rms[best] < quiet) {
      while (lo > 0 && rms[lo - 1] < quiet) {
        lo--;
      }
      while (hi + 1 < frames && rms[hi + 1] < quiet) {
        hi++;
      }
    }
    final existing = rms[best] < quiet ? (hi - lo + 1) * _frameSec : 0.0;
    final extra = target - existing;
    if (extra < 0.03) continue;
    final at = (best * frame + frame ~/ 2).clamp(0, a.samples.length);
    if (inserts.isNotEmpty && inserts.last.$1 >= at) continue;
    inserts.add((at, (extra * sr).round()));
  }
  if (inserts.isEmpty) return a;

  final added = inserts.fold<int>(0, (n, e) => n + e.$2);
  final out = Float32List(a.samples.length + added);
  final fade = math.max(1, (sr * 0.004).round());
  final fadeIns = <int>[];
  var src = 0, dst = 0;
  for (final (at, count) in inserts) {
    out.setRange(dst, dst + (at - src), a.samples, src);
    dst += at - src;
    // Fade out into the silence...
    final n = math.min(fade, at - src);
    for (var k = 1; k <= n; k++) {
      out[dst - k] *= (k - 1) / fade;
    }
    dst += count; // zeros
    src = at;
    fadeIns.add(dst);
  }
  out.setRange(dst, dst + (a.samples.length - src), a.samples, src);
  // ...and back in after it.
  for (final p in fadeIns) {
    for (var k = 0; k < fade && p + k < out.length; k++) {
      out[p + k] *= k / fade;
    }
  }

  double shift(double t) {
    final sample = (t * sr).round();
    var moved = 0;
    for (final (at, count) in inserts) {
      if (sample >= at) moved += count;
    }
    return t + moved / sr;
  }

  return AlignedSpeech(
    samples: out,
    sampleRate: sr,
    marks: [
      for (final m in marks)
        WordMark(start: m.start, end: m.end, at: shift(m.at)),
    ],
    speechEnd: shift(a.speechEnd),
  );
}
