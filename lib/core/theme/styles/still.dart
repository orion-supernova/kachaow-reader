import 'package:flutter/animation.dart';

import '../ka_style.dart';
import '../ka_theme.dart';
import 'still_skin.dart';

/// Still — almost nothing but the words.
///
/// For readers who want the app to disappear around the book. One serif
/// (Literata) sets everything: titles, rows, buttons, labels. There are
/// no cards, no rules and no outlines; structure is type, space and a
/// whisper of tone. The only saturated mark left is the still point: a
/// single red dot over the place you are (the tab you are on, the choice
/// you made, the head of a progress line). Controls are smooth, soft
/// stones of tone (a solid ink stone for the one main action); sheets
/// rise as square sheets of the page's own paper; reader chrome is words
/// on the page with a mist where they meet the text. Everything moves by
/// fading, a little slower than the other styles, and nothing slides.
///
/// See `docs/app-styles.md` § Still.
const KaStyleData stillStyle = KaStyleData(
  id: KaStyle.still,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 14,
      card: 0,
      sheet: 0,
      popover: 14,
      chip: 4,
      capsuleControls: false,
    ),
    depth: KaDepthTokens(shadow: 0.3, grain: 0, vignette: false, lamplight: 0),
    lines: KaLineTokens(mode: KaLineMode.none, leaders: false),
    type: KaTypeTokens(
      display: kSerifFamily,
      displayWeightShift: -100,
      displayTracking: 0.5,
      // Literata's optical size follows the point size (titles cut fine).
      displayOpsz: KaOpticalSize.literata,
      ui: kSerifFamily,
      serif: kSerifFamily,
      labelVoice: KaLabelVoice.sentence,
      labelItalic: true,
      italicNotes: true,
    ),
    motion: KaMotionTokens(
      tempo: 1.2,
      // No overshoot anywhere: things ease in and settle.
      glide: Cubic(0.4, 0, 0.2, 1),
      press: 1,
    ),
  ),
  skin: StillSkin(),
);
