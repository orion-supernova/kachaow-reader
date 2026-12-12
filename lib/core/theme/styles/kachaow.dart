import 'package:flutter/animation.dart';

import '../ka_style.dart';
import 'kachaow_skin.dart';

/// Ka-Chaow! — the app as a comic book; the name of the app made visible.
///
/// Every surface is a panel with a thick, slightly hand-inked outline on a
/// hard, unblurred shadow. Labels are lettered in capitals on yellowed
/// caption boxes that overlap the panels they name. Titles lean forward
/// in heavy Fraunces over a print-offset shadow in the accent. Light is
/// halftone dots in the book's colour, not glow. The tab bar is a comic
/// panel where the current tab speaks up as a speech bubble whose tail
/// breaks out of the frame; it pops out of a burst of dots. Block
/// buttons shove into their shadow. Brisk tempo, springs that overshoot.
///
/// See `docs/app-styles.md` § Ka-Chaow!.
const KaStyleData kachaowStyle = KaStyleData(
  id: KaStyle.kachaow,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 10,
      card: 10,
      sheet: 20,
      popover: 14,
      chip: 5,
      capsuleControls: false,
    ),
    depth: KaDepthTokens(
      shadow: 0.55,
      grain: 0.35,
      vignette: false,
      lamplight: 1,
    ),
    lines: KaLineTokens(mode: KaLineMode.ruled, leaders: false),
    type: KaTypeTokens(
      displaySoft: 50,
      displayWonk: 1,
      displayWeightShift: 250,
      displayTracking: 1.5,
      labelVoice: KaLabelVoice.caps,
      italicNotes: false,
    ),
    motion: KaMotionTokens(
      tempo: 0.75,
      glide: Cubic(0.34, 1.7, 0.5, 1),
      press: 0.94,
    ),
  ),
  skin: KachaowSkin(),
);
