import '../ingestion/enrichment/orp_calculator.dart';
import '../models/app_settings.dart';
import '../models/token.dart';

/// Computes per-token display durations from a token's flags plus the live
/// pacing settings. Kept pure so the engine can recompute instantly when
/// the user changes any weight mid-read.
class PacingCalculator {
  const PacingCalculator(this.settings);

  final AppSettings settings;

  /// Base duration for one word at [wpm], before linguistic multipliers.
  static double baseMillis(double wpm) => 60000.0 / wpm;

  /// The product of the four linguistic multipliers for [token].
  double multiplierFor(Token token) {
    var m = lengthMultiplier(
      token.text,
      longMul: settings.lengthMulLong,
      mediumMul: settings.lengthMulMedium,
    );
    if (token.isSentenceEnd) {
      m *= settings.punctEndMul;
    } else if (token.isClauseEnd) {
      m *= settings.punctClauseMul;
    }
    if (token.isFrequent) m *= settings.freqMul;
    if (token.isNumber || token.isProperNoun) m *= settings.complexityMul;
    return m;
  }

  /// Full display duration (ms) for [token] at an effective [wpm].
  double durationMillis(Token token, double wpm) =>
      baseMillis(wpm) * multiplierFor(token);
}
