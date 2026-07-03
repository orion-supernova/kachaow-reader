/// ORP (Optimal Recognition Point) and bionic-bold math, shared by the
/// enricher (which bakes defaults into tokens) and the renderers (which
/// recompute live when the user tunes the offsets).
library;

final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// The letter core of a token: [start, end) excluding attached
/// punctuation. Returns (0, 0) when the token has no letters.
(int, int) letterCore(String text) {
  final first = text.indexOf(_letterOrDigit);
  if (first < 0) return (0, 0);
  var last = text.length - 1;
  while (last > first && !_letterOrDigit.hasMatch(text[last])) {
    last--;
  }
  return (first, last + 1);
}

/// Index of the ORP pivot character. [offsetPct] is the fraction into the
/// word (0.35 = the classic "35% rule", slightly left of center).
int orpIndexFor(String text, {double offsetPct = 0.35}) {
  final (start, end) = letterCore(text);
  final coreLen = end - start;
  if (coreLen <= 0) return 0;
  final pivot = ((coreLen - 1) * offsetPct).round().clamp(0, coreLen - 1);
  return start + pivot;
}

/// Exclusive end index of the bionic-bold prefix. Function words (the
/// high-frequency set) get a slightly shorter fixation prefix, per the
/// bionic-reading alignment heuristic.
int bionicBoldEndFor(
  String text, {
  double intensity = 0.45,
  bool isFrequent = false,
}) {
  final (start, end) = letterCore(text);
  final coreLen = end - start;
  if (coreLen <= 0) return 0;
  if (coreLen <= 2) return start + 1;
  final factor = isFrequent ? intensity * 0.85 : intensity;
  final boldLetters = (coreLen * factor).ceil().clamp(1, coreLen - 1);
  return start + boldLetters;
}

/// Duration multiplier for a token's length class.
double lengthMultiplier(
  String text, {
  double longMul = 1.5,
  double mediumMul = 1.2,
}) {
  final (start, end) = letterCore(text);
  final len = end - start;
  if (len >= 12) return longMul;
  if (len >= 8) return mediumMul;
  return 1.0;
}
