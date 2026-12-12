import 'package:flutter/animation.dart';

import '../ka_style.dart';
import 'aura_skin.dart';

/// Aura — light and glass.
///
/// The app as a pane of frosted glass with light moving behind it. The
/// book you are reading colours the room: its cover tone and a companion
/// hue pool as two soft fields of light (an aurora) behind page titles and
/// inside the "You left off here" stage. Surfaces are glass (a pale wash
/// with a bright edge along the top where the light catches it), never
/// boxes or rules. Navigation is a short floating row of round glass orbs;
/// the current one holds a glowing light that flows to the next as a
/// liquid drop. Type is light and airy (Fraunces at a thin weight, SOFT
/// up), motion unhurried and without overshoot.
///
/// Built for the dark themes first; in Atelier it becomes milk glass.
/// See `docs/app-styles.md` § Aura.
const KaStyleData auraStyle = KaStyleData(
  id: KaStyle.aura,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 22,
      card: 28,
      sheet: 36,
      popover: 26,
      chip: 12,
      capsuleControls: true,
    ),
    depth: KaDepthTokens(
      shadow: 0.8,
      grain: 0,
      vignette: false,
      lamplight: 1.25,
    ),
    lines: KaLineTokens(mode: KaLineMode.none, leaders: false),
    type: KaTypeTokens(
      displaySoft: 100,
      displayWonk: 0,
      displayWeightShift: -150,
      displayTracking: 0.6,
      labelVoice: KaLabelVoice.sentence,
      italicNotes: false,
    ),
    // Long eased glides that land without overshoot; nothing sinks under
    // the finger (the glow dims instead).
    motion: KaMotionTokens(
      tempo: 1.15,
      glide: Cubic(0.22, 1, 0.36, 1),
      press: 1,
    ),
  ),
  skin: AuraSkin(),
);
