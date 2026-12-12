import 'package:flutter/animation.dart';

import '../ka_style.dart';
import 'cut_paper_skin.dart';

/// Cut Paper — layers of coloured paper, cut with scissors and stacked.
///
/// Depth is real offsets, never blur: every card is a sheet of stock with
/// a hard shadow a shade darker than the paper it lies on, groups are a
/// sheet on a little stack of two more set slightly askew, sheets rise as
/// a big card with a hand-cut top edge over a second, coloured sheet, and
/// the main buttons are cut tickets that drop onto their own shadow when
/// pressed. The tab bar is a pocket of index cards: each destination a
/// card of a different stock, the chosen one pulled up and straightened
/// with a red paper corner. Fraunces is set heavy and wonky, labels in
/// tracked capitals on little paper tags.
///
/// See `docs/app-styles.md` § Cut Paper.
const KaStyleData cutPaperStyle = KaStyleData(
  id: KaStyle.cutPaper,
  tokens: KaStyleTokens(
    shape: KaShapeTokens(
      control: 6,
      card: 6,
      sheet: 6,
      popover: 6,
      chip: 3,
      capsuleControls: false,
    ),
    // Shadows from the shared recipes stay (books keep theirs); the skin's
    // own surfaces use hard offset shadows instead. No lamplight: the
    // page's colour comes from cut paper behind the title.
    depth: KaDepthTokens(
      shadow: 0.6,
      grain: 0.9,
      vignette: false,
      lamplight: 0,
    ),
    lines: KaLineTokens(mode: KaLineMode.none, leaders: false),
    type: KaTypeTokens(
      displaySoft: 0,
      displayWonk: 1,
      displayWeightShift: 100,
      displayTracking: 0.7,
      labelVoice: KaLabelVoice.caps,
      italicNotes: false,
    ),
    // Brisk, with a small settle at the end: paper laid down, not a spring.
    motion: KaMotionTokens(
      tempo: 0.9,
      glide: Cubic(0.25, 1.18, 0.4, 1),
      press: 1,
    ),
  ),
  skin: CutPaperSkin(),
);
