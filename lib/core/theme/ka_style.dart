import 'package:flutter/widgets.dart';

import '../format/letter_case.dart';

import '../../models/app_settings.dart' show KaStyle;
import 'ka_skin.dart';
import 'ka_theme.dart';

export '../../models/app_settings.dart' show KaStyle;

/// App styles: everything about the look that is not colour.
///
/// The app has two independent axes of appearance:
///
///  * the **theme** ([KaThemeId], `KaTheme`'s colour values): the palette —
///    canvas, ink, accent, the reading surface;
///  * the **style** ([KaStyle], [KaStyleData]): shape, depth, navigation,
///    surfaces, the type pairing and the motion personality.
///
/// Any style works in any theme. A style is two things:
///
///  1. [KaStyleTokens]: a small, closed set of values every shared
///     component and the type scale read (corner radii, how deep shadows
///     go, whether structure is drawn as rules, the label voice, tempo);
///  2. a [KaSkin]: the face of each shared component (the tab bar, sheets,
///     buttons, lists, panels…), built from a spec the component hands it.
///     Components keep behaviour, semantics, hit targets and keys; skins
///     only paint.
///
/// A new style is one file under `lib/core/theme/styles/` (its tokens and
/// [KaStyleData]) plus its skin, registered in `styles.dart`. Feature code
/// never names a style. See `docs/app-styles.md`.

/// How a label (an eyebrow, a section name, a tag) is voiced.
enum KaLabelVoice {
  /// True small capitals in the interface serif, tracked (Letterpress).
  smallCaps,

  /// Sentence case in the interface sans, a little heavier than body.
  sentence,

  /// All capitals in the interface sans, tracked (a poster voice).
  caps,
}

/// How structure between rows and sections is drawn.
enum KaLineMode {
  /// Printed rules: hairlines between rows, section and double rules.
  ruled,

  /// Soft separations: a faint divider that fades at its ends between
  /// rows; sections are parted by space and surfaces, not rules.
  soft,

  /// No lines at all: space and surfaces only.
  none,
}

/// Corner radii by the size of the thing. Radii never lerp.
@immutable
class KaShapeTokens {
  const KaShapeTokens({
    required this.control,
    required this.card,
    required this.sheet,
    required this.popover,
    required this.chip,
    required this.capsuleControls,
  });

  /// Buttons, search wells, fields, segmented tracks.
  final double control;

  /// Panels, groups, tiles, the hero.
  final double card;

  /// A sheet's top corners.
  final double sheet;

  /// Menus, dialogs, slips and toasts.
  final double popover;

  /// Tags and chips.
  final double chip;

  /// Buttons and tracks are capsules (radius = half their height).
  final bool capsuleControls;
}

/// Depth: how the interface uses light and shadow.
@immutable
class KaDepthTokens {
  const KaDepthTokens({
    required this.shadow,
    required this.grain,
    required this.vignette,
    required this.lamplight,
  });

  /// Multiplier on every `KaShadows` recipe except the book's (0 = flat).
  final double shadow;

  /// Multiplier on the theme's paper / ink grain (0 = none).
  final double grain;

  /// Pages darken a touch toward their edges.
  final bool vignette;

  /// Multiplier on the ambient light behind page titles and the hero.
  final double lamplight;
}

/// Lines: rules, dividers and leaders.
@immutable
class KaLineTokens {
  const KaLineTokens({required this.mode, required this.leaders});

  final KaLineMode mode;

  /// Dotted leaders between an index entry and its folio.
  final bool leaders;
}

/// How display type sets a variable face's optical-size axis (`opsz`):
/// cut at [scale] × the point size, kept within the face's range
/// ([min] – [max]).
@immutable
class KaOpticalSize {
  const KaOpticalSize({
    required this.scale,
    required this.min,
    required this.max,
  });

  /// Fraunces (9 – 144), cut a size and a half above the set size so
  /// titles get a printed headline's hairlines.
  static const fraunces = KaOpticalSize(scale: 1.5, min: 9, max: 144);

  /// Literata (7 – 72), cut at the size it is set.
  static const literata = KaOpticalSize(scale: 1, min: 7, max: 72);

  final double scale;
  final double min;
  final double max;

  /// The `opsz` value for type set at [size].
  double at(double size) => (size * scale).clamp(min, max);
}

/// The type pairing. Families must be bundled (pubspec `fonts:`).
@immutable
class KaTypeTokens {
  const KaTypeTokens({
    this.display = kDisplayFamily,
    this.displaySoft = 0,
    this.displayWonk = 1,
    this.displayWeightShift = 0,
    this.displayTracking = 1,
    this.displayOpsz = KaOpticalSize.fraunces,
    this.ui = kUiFamily,
    this.serif = kSerifFamily,
    this.labelVoice = KaLabelVoice.smallCaps,
    this.labelItalic = false,
    this.italicNotes = true,
  });

  /// Titles, book names, big numbers.
  final String display;

  /// Fraunces' SOFT axis, 0 – 100 (rounded, warmer terminals). Ignored
  /// for other display families.
  final double displaySoft;

  /// Fraunces' WONK axis, 0 or 1 (the leaning n, m, h at display sizes).
  final double displayWonk;

  /// Added to every display weight (−300 … +300), clamped to the face.
  final int displayWeightShift;

  /// Multiplier on display letter-spacing.
  final double displayTracking;

  /// The display face's optical size, for a [display] family with an
  /// `opsz` axis; null leaves the axis alone.
  final KaOpticalSize? displayOpsz;

  /// Interface sans: buttons, rows, dense controls.
  final String ui;

  /// Interface serif: hints, quotes, notes (not the reading font).
  final String serif;

  /// How labels are voiced.
  final KaLabelVoice labelVoice;

  /// Sentence-case labels ([KaLabelVoice.sentence]) are set in italic.
  final bool labelItalic;

  /// Asides (authors, footers) as italic serif; otherwise muted sans.
  final bool italicNotes;
}

/// The motion personality. Reduce motion always wins (see
/// `KaMotion.duration`).
@immutable
class KaMotionTokens {
  const KaMotionTokens({
    this.tempo = 1,
    this.glide = const Cubic(0.3, 1.25, 0.4, 1),
    this.press = 0.97,
  });

  /// Multiplier on every duration that goes through `KaMotion.duration`
  /// (0.8 = brisk, 1.2 = unhurried).
  final double tempo;

  /// The curve selection markers glide on (tab marker, segment thumb).
  final Curve glide;

  /// How far a block control sinks under the finger.
  final double press;
}

/// A style's values. Closed on purpose: a component that needs something
/// these don't say asks its skin instead.
@immutable
class KaStyleTokens {
  const KaStyleTokens({
    required this.shape,
    required this.depth,
    required this.lines,
    this.type = const KaTypeTokens(),
    this.motion = const KaMotionTokens(),
  });

  final KaShapeTokens shape;
  final KaDepthTokens depth;
  final KaLineTokens lines;
  final KaTypeTokens type;
  final KaMotionTokens motion;
}

/// One app style: its id, tokens and skin. Carried on `KaTheme` (so the
/// type scale and every component see it) and read with
/// [KaStyleData.of] or `KaTheme.of(context).style`.
@immutable
class KaStyleData {
  const KaStyleData({
    required this.id,
    required this.tokens,
    required this.skin,
  });

  final KaStyle id;
  final KaStyleTokens tokens;
  final KaSkin skin;

  static KaStyleData of(BuildContext context) => KaTheme.of(context).style;

  @override
  bool operator ==(Object other) => other is KaStyleData && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Label casing for the active style's voice.
extension KaLabelCase on BuildContext {
  /// [text] cased for the style's label voice: capitals (by the app
  /// language's rules, so Turkish keeps its dotted İ) for small capitals
  /// and caps, as written for sentence case.
  String labelCase(String text) =>
      switch (KaTheme.of(this).style.tokens.type.labelVoice) {
        KaLabelVoice.sentence => text,
        _ => upper(text),
      };
}
