import 'package:flutter/animation.dart';

import '../ka_style.dart';
import 'lamplit_skin.dart';

/// Lamplit — the default style.
///
/// A reading nook at night: the book you are reading is the lamp. The
/// warmth and depth of the first Ka-Chaow (soft rounded surfaces, a red
/// call to action that glows, cards that sit on light and shadow) meets
/// the craft of Ink & Light (Fraunces display type, now with its SOFT
/// axis up for rounded terminals; book objects; the pivot dot; the
/// opening book). Structure is surfaces and space, never rules: groups
/// are cushions on the page and wells in a sheet, a section is parted
/// from the next by air. The tab bar is a floating dock with a red
/// ribbon bookmark standing out of it over the place you are.
///
/// See `docs/app-styles.md` § Lamplit.
const KaStyleData lamplitStyle = KaStyleData(
  id: KaStyle.lamplit,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 16,
      card: 22,
      sheet: 30,
      popover: 20,
      chip: 8,
      capsuleControls: true,
    ),
    depth: KaDepthTokens(shadow: 1, grain: 0.45, vignette: false, lamplight: 1),
    lines: KaLineTokens(mode: KaLineMode.soft, leaders: false),
    type: KaTypeTokens(
      displaySoft: 100,
      displayWonk: 0,
      displayTracking: 0.8,
      labelVoice: KaLabelVoice.sentence,
    ),
    motion: KaMotionTokens(glide: Cubic(0.3, 1.3, 0.4, 1), press: 0.96),
  ),
  skin: LamplitSkin(),
);
