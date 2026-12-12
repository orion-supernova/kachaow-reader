import '../ka_style.dart';
import 'letterpress_skin.dart';

/// Letterpress — the printed page (the "Ink & Light" language, kept as a
/// style for readers who love it).
///
/// Structure drawn with rules (hairlines, section and double rules), true
/// small capitals for every label, italic serif marginalia, square
/// shoulders, torn-paper sheets, the running-foot tab bar of words with
/// the red pivot dot gliding over the chosen one, and full paper grain.
///
/// See `docs/app-styles.md` § Letterpress.
const KaStyleData letterpressStyle = KaStyleData(
  id: KaStyle.letterpress,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 3,
      card: 0,
      sheet: 0,
      popover: 6,
      chip: 2,
      capsuleControls: false,
    ),
    depth: KaDepthTokens(shadow: 1, grain: 1, vignette: true, lamplight: 1),
    lines: KaLineTokens(mode: KaLineMode.ruled, leaders: true),
    type: KaTypeTokens(labelVoice: KaLabelVoice.smallCaps),
  ),
  skin: LetterpressSkin(),
);
