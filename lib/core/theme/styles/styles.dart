import '../ka_style.dart';
import 'cut_paper.dart';
import 'lamplit.dart';
import 'letterpress.dart';

/// The registry of app styles: [KaStyle] → its [KaStyleData].
///
/// To add a style: write `styles/<name>.dart` (a `const KaStyleData`) and
/// its skin, then replace its `null` below with it. Nothing else in the
/// app changes: the picker lists every style that resolves here, and
/// feature code never names a style.
abstract final class KaStyles {
  /// The default, and what an unbuilt style resolves to.
  static const KaStyleData fallback = lamplitStyle;

  /// The style's data, or null while it is only a brief.
  static KaStyleData? implementation(KaStyle id) => switch (id) {
    KaStyle.lamplit => lamplitStyle,
    KaStyle.letterpress => letterpressStyle,
    // Briefed in docs/app-styles.md; each lands as its own style file.
    KaStyle.cutPaper => cutPaperStyle,
    KaStyle.aura => null,
    KaStyle.kachaow => null,
    KaStyle.still => null,
  };

  /// The style [id] as the app will wear it.
  static KaStyleData of(KaStyle id) => implementation(id) ?? fallback;

  /// The styles a reader can choose, in picker order.
  static List<KaStyle> get available => [
    for (final s in KaStyle.values)
      if (implementation(s) != null) s,
  ];
}
