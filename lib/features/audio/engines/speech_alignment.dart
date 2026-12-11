import 'dart:math' as math;
import 'dart:typed_data';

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
///  2. Leading and trailing silence are trimmed (keeping a few ms so the
///     voice doesn't click in) — less dead air between sentences too.
///  3. Words are laid over the voiced time only, then each pause is pinned
///     to the nearest word boundary — preferring a boundary after
///     punctuation — so the highlight holds through a pause and the next
///     word lights exactly when its sound begins.
class AlignedSpeech {
  const AlignedSpeech({
    required this.samples,
    required this.sampleRate,
    required this.marks,
  });

  /// The (trimmed) audio to play.
  final Float32List samples;
  final int sampleRate;

  /// Word marks in the trimmed audio's timeline.
  final List<WordMark> marks;

  double get duration => sampleRate <= 0 ? 0 : samples.length / sampleRate;
}

/// Envelope frame length.
const double _frameSec = 0.010;

/// A dip must last this long to count as a pause between words.
const double _minPauseSec = 0.09;

/// Silence kept before the voice and after it when trimming.
const double _keepLeadSec = 0.03;
const double _keepTailSec = 0.06;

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
  // Relative threshold (~-30 dB below the loudest frame), floored so a
  // quiet clip's noise doesn't count as speech.
  final threshold = math.max(peak * 0.03, 2e-4);
  bool voiced(int f) => rms[f] >= threshold;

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

  // Trim, keeping a little air on each side.
  final keepLead = (sampleRate * _keepLeadSec).round();
  final keepTail = (sampleRate * _keepTailSec).round();
  final cutStart = math.max(0, first * frame - keepLead);
  final cutEnd = math.min(samples.length, (last + 1) * frame + keepTail);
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
