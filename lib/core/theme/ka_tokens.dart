import 'package:flutter/material.dart';

import 'ka_style.dart';
import 'ka_theme.dart';

/// Ka-Chaow's design tokens beyond colour: spacing, radii, elevation,
/// motion and the type scale. Colour lives on [KaTheme] (it changes with
/// the identity); everything here is shared by all identities, so a screen
/// built from tokens restyles itself and never drifts from its neighbours.
///
/// Rules of thumb:
///  * Space on the 4pt grid, mostly multiples of 8. Phone gutters are
///    [KaSpace.gutter]; sections breathe [KaSpace.section] apart.
///  * Radii grow with the size of the thing: chips [KaRadius.sm], rows and
///    small cards [KaRadius.md], hero cards [KaRadius.lg], sheets
///    [KaRadius.sheet].
///  * Motion is calm: 150–420 ms, decelerating ([KaMotion.standard]); a
///    small spring ([KaMotion.pop]) only for things that appear under the
///    finger. Always go through [KaMotion.duration] so reduce-motion turns
///    movement off.
///  * Depth comes in four steps ([KaElevation]): flat paper, a resting
///    card, chrome floating over content, and overlays (sheets, menus).
///    Glass ([KaGlassRecipe]) is only for things that float over content.
///
/// The full spec, with the reasons behind it, is `docs/design-system.md`.
abstract final class KaSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;

  /// Phone page gutter (narrow phones step down to [l]).
  static const double gutter = 20;

  /// Vertical gap between home sections (a shelf and the next title).
  static const double section = 32;

  /// The gutter for a width: 16 on narrow phones, 20 on phones, 28 on
  /// tablets and desktop.
  static double gutterFor(double width) => width < 360
      ? l
      : width >= 700
      ? 28
      : gutter;
}

abstract final class KaRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 22;
  static const double xl = 28;
  static const double sheet = KaTheme.radiusSheet;
  static const double pill = 999;

  /// Book covers: printed jackets have barely-rounded corners.
  static const double cover = 6;

  /// Buttons and fields: square shoulders, softened by a hair — a printed
  /// block, not a capsule.
  static const double button = 3;
}

/// The editorial grid: asymmetric page margins (the inner, "binding"
/// side is wider, as in a printed book), a margin column for marginalia
/// on wide layouts, and the vertical rhythm of sections.
///
/// Use [inner] / [outer] instead of a symmetric gutter on top-level pages
/// built in the Ink & Light language (Home, Library, Book detail); lists
/// inside sheets keep [KaSpace.gutter].
abstract final class KaGrid {
  /// The inner (leading) page margin for a page [width].
  static double inner(double width) => width < 360
      ? 18
      : width >= 700
      ? 56
      : 26;

  /// The outer (trailing) page margin for a page [width].
  static double outer(double width) => width < 360
      ? 14
      : width >= 700
      ? 40
      : 18;

  /// Both margins as padding.
  static EdgeInsetsDirectional margins(
    double width, {
    double top = 0,
    double bottom = 0,
  }) => EdgeInsetsDirectional.fromSTEB(inner(width), top, outer(width), bottom);

  /// Space between a section's rule and the next section's.
  static const double section = 44;

  /// Space between a label (small caps) and what it labels.
  static const double label = 10;

  /// The width of the margin-note column on wide layouts.
  static const double marginColumn = 168;
}

/// Rules: hairlines and the heavier rules of a printed page. Rules carry
/// structure where other apps use cards (see `KaRule`).
abstract final class KaRules {
  /// The finest line: between list rows.
  static const double hairline = 0.6;

  /// A section rule.
  static const double rule = 1;

  /// A heavy rule (the top of a sheet's header, the spread's foot).
  static const double heavy = 2;

  /// The gap between the two lines of a double rule.
  static const double doubleGap = 2.5;

  /// The pivot dot's diameter beside text of ordinary size.
  static const double dot = 7;

  /// The dot that ends a progress line.
  static const double progressDot = 7;
}

/// Shadow recipes. Dark identities need deeper, wider shadows to read at
/// all; light ones stay barely there.
abstract final class KaShadows {
  /// The style's shadow depth ([KaDepthTokens.shadow]).
  static double _depth(KaTheme ka) => ka.style.tokens.depth.shadow;

  /// A resting card (shelf tiles, the continue-reading hero).
  static List<BoxShadow> card(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(
        alpha: ((ka.isDark ? 0.34 : 0.07) * _depth(ka)).clamp(0.0, 1.0),
      ),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
  ];

  /// Chrome that floats over content (tab bar, mini-player, glass buttons).
  static List<BoxShadow> float(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(
        alpha: ((ka.isDark ? 0.42 : 0.12) * _depth(ka)).clamp(0.0, 1.0),
      ),
      blurRadius: 28,
      offset: const Offset(0, 8),
    ),
  ];

  /// A soft resting lift for a surface laid on the page (a card, a tile):
  /// a tight contact shadow and a wide, faint one, warm rather than grey.
  static List<BoxShadow> soft(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(
        alpha: ((ka.isDark ? 0.28 : 0.05) * _depth(ka)).clamp(0.0, 1.0),
      ),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: const Color(0xFF3B2A17).withValues(
        alpha: ((ka.isDark ? 0.0 : 0.07) * _depth(ka)).clamp(0.0, 1.0),
      ),
      blurRadius: 22,
      offset: const Offset(0, 8),
    ),
    if (ka.isDark)
      BoxShadow(
        color: Colors.black.withValues(
          alpha: (0.3 * _depth(ka)).clamp(0.0, 1.0),
        ),
        blurRadius: 24,
        offset: const Offset(0, 10),
      ),
  ];

  /// A coloured glow under an accent element (the primary action).
  static List<BoxShadow> glow(Color color, {double strength = 1}) => [
    BoxShadow(
      color: color.withValues(alpha: 0.32 * strength),
      blurRadius: 22,
      offset: const Offset(0, 8),
    ),
  ];

  /// The shadow for an [elevation] step.
  static List<BoxShadow>? of(KaTheme ka, KaElevation elevation) =>
      switch (elevation) {
        KaElevation.flat => null,
        KaElevation.raised => card(ka),
        KaElevation.floating => float(ka),
        KaElevation.overlay => [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: ((ka.isDark ? 0.5 : 0.16) * _depth(ka)).clamp(0.0, 1.0),
            ),
            blurRadius: 40,
            offset: const Offset(0, 16),
          ),
        ],
      };

  /// A printed book's shadow: a tight contact shadow at the foot plus a
  /// long soft one, so a cover sits *on* the page rather than hovering.
  static List<BoxShadow> book(KaTheme ka, {double lift = 1}) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: (ka.isDark ? 0.5 : 0.18) * lift),
      blurRadius: 4,
      offset: Offset(0, 2 * lift),
    ),
    BoxShadow(
      color: Colors.black.withValues(alpha: (ka.isDark ? 0.45 : 0.16) * lift),
      blurRadius: 30 * lift,
      offset: Offset(0, 16 * lift),
    ),
  ];
}

/// The four depths of the interface. Each step up is rarer than the one
/// below: most of a screen is [flat].
enum KaElevation {
  /// Paper: the canvas and things printed on it.
  flat,

  /// Resting cards and tiles.
  raised,

  /// Chrome that floats over content (tab bar, mini-player, reader chrome).
  floating,

  /// Sheets, menus and dialogs above everything.
  overlay,
}

/// How a piece of glass is made: blur of what's behind, how much of the
/// tint shows, and whether the rim catches light. Floating chrome uses
/// [chrome]; larger panels that hold controls use [panel].
class KaGlassRecipe {
  const KaGlassRecipe({
    required this.blur,
    required this.lightOpacity,
    required this.darkOpacity,
  });

  final double blur;
  final double lightOpacity;
  final double darkOpacity;

  double opacity(KaTheme ka) => ka.isDark ? darkOpacity : lightOpacity;

  /// Round buttons and capsules over content: thin and bright.
  static const chrome = KaGlassRecipe(
    blur: 18,
    lightOpacity: 0.74,
    darkOpacity: 0.62,
  );

  /// The tab bar and control cards: denser, so labels stay crisp over
  /// busy covers.
  static const panel = KaGlassRecipe(
    blur: 26,
    lightOpacity: 0.82,
    darkOpacity: 0.74,
  );

  /// Bars that span the screen edge to edge (the compact title bar).
  static const bar = KaGlassRecipe(
    blur: 24,
    lightOpacity: 0.82,
    darkOpacity: 0.8,
  );
}

/// Durations and curves. [duration] returns zero under reduce motion.
abstract final class KaMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration quick = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 340);
  static const Duration page = Duration(milliseconds: 420);

  /// Things settling into place.
  static const Curve standard = Curves.easeOutCubic;

  /// Bigger moves (sheets, the player expanding): quick start, long glide.
  static const Curve emphasized = Cubic(0.2, 0, 0, 1);

  /// Leaving.
  static const Curve exit = Curves.easeInCubic;

  /// A small spring for things popping in under the finger.
  static const Curve pop = Curves.easeOutBack;

  /// A softer spring than [pop]: overshoots by a hair, for selection
  /// indicators gliding between places (tab pill, segment thumb).
  static const Curve glide = Cubic(0.3, 1.25, 0.4, 1);

  /// Reader chrome arriving (a touch slower than it leaves: it should feel
  /// summoned, then get out of the way).
  static const Duration chromeIn = Duration(milliseconds: 280);
  static const Duration chromeOut = Duration(milliseconds: 200);

  /// Ambient colour drifting (a cover's glow changing with the book).
  static const Duration ambient = Duration(milliseconds: 900);

  // The fine steps between the main ones, for small things that must not
  // all move at the same speed. Pick by role, not by number.

  /// A press landing under the finger (a book sinking into its shelf).
  static const Duration press = Duration(milliseconds: 110);

  /// The smallest settling: a list fading up once laid out, a nudge of
  /// the page to keep the read line in view.
  static const Duration nudge = Duration(milliseconds: 140);

  /// A brief fade in place: a menu over a selection, a sentence's lines.
  static const Duration fade = Duration(milliseconds: 150);

  /// A quick swap or follow: a glyph trading places, the Line Guide's band
  /// following its lines, a picture closing.
  static const Duration brisk = Duration(milliseconds: 180);

  /// A page region swapping (a spread's caption, a scroll's position).
  static const Duration swift = Duration(milliseconds: 200);

  /// A value settling: the lamp dimming, a wheel snapping to a number, a
  /// dialog or picture arriving, a press releasing.
  static const Duration settle = Duration(milliseconds: 220);

  /// A level easing in (the Line Guide's dimming, the page scrolling to a
  /// new place).
  static const Duration ease = Duration(milliseconds: 260);

  /// A beat before something follows (a panel opening, then scrolling to
  /// it).
  static const Duration beat = Duration(milliseconds: 300);

  /// A larger arrival: a celebration's page, a pulled page springing back.
  static const Duration arrive = Duration(milliseconds: 320);

  /// A toast dropping in.
  static const Duration toastIn = Duration(milliseconds: 380);

  /// A one-off flourish (a goal's emblem drawing itself).
  static const Duration flourish = Duration(milliseconds: 1100);

  /// How long a quick task may take before its progress card shows.
  static const Duration progressGrace = Duration(milliseconds: 250);

  /// One word's turn in a flashed sequence (the paywall hero, onboarding's
  /// Speed demo): long enough to read it whole.
  static const Duration flashWord = Duration(milliseconds: 1100);

  /// The library grid's one-time staggered entrance, end to end.
  static const Duration gridEntrance = Duration(milliseconds: 640);

  /// How long a demo holds a state before it moves on.
  static const Duration dwell = Duration(milliseconds: 500);

  /// A line or a bar drawing itself (a demo's progress, a goal ring).
  static const Duration draw = Duration(milliseconds: 650);

  /// One step of an onboarding demo (a word flashing, a page turning).
  static const Duration demo = Duration(milliseconds: 700);

  /// A pause long enough to notice: a cursor's blink, the wait before a
  /// slow start shows a note.
  static const Duration linger = Duration(milliseconds: 900);

  /// A slow loop: one breath of a demo that repeats.
  static const Duration breath = Duration(milliseconds: 1800);

  /// How long a brief notice stays (a toast naming a new reading layout).
  static const Duration noticeBrief = Duration(milliseconds: 2200);

  /// How long a one-time hint stays before it leaves on its own.
  static const Duration hintHold = Duration(milliseconds: 4200);

  /// The delay between neighbours in a staggered entrance.
  static const Duration staggerStep = Duration(milliseconds: 45);

  /// Most a stagger may add up to, so long lists don't trickle in.
  static const Duration staggerMax = Duration(milliseconds: 360);

  /// The stagger delay of item [index].
  static Duration stagger(int index) {
    final ms = staggerStep.inMilliseconds * index;
    return Duration(milliseconds: ms.clamp(0, staggerMax.inMilliseconds));
  }

  /// Whether the user asked the system to reduce motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d] at the style's tempo ([KaMotionTokens.tempo]), or zero under
  /// reduce motion.
  static Duration duration(BuildContext context, Duration d) {
    if (reduced(context)) return Duration.zero;
    final tempo =
        Theme.of(context).extension<KaTheme>()?.style.tokens.motion.tempo ?? 1;
    return tempo == 1 ? d : d * tempo;
  }
}

/// The type scale, on top of the two app faces: Fraunces ([KaTheme.display])
/// for editorial titles, Hanken Grotesk ([KaTheme.ui]) for everything else.
/// Sizes follow the iOS text styles so Dynamic Type feels native.
extension KaTypeScale on KaTheme {
  bool get isDark => brightness == Brightness.dark;

  /// Screen titles ("Library", "Good evening").
  TextStyle get largeTitle =>
      display(size: 34).copyWith(height: 1.08, letterSpacing: -0.4);

  /// The biggest words in the app: a book on its own stage (the home
  /// hero, an onboarding headline).
  TextStyle get displayHero =>
      display(size: 30).copyWith(height: 1.06, letterSpacing: -0.5);

  /// Hero titles (a book on the continue-reading card, the paywall).
  TextStyle get title1 =>
      display(size: 26).copyWith(height: 1.12, letterSpacing: -0.2);

  /// Section titles ("Continue listening", "Recently added").
  TextStyle get title2 =>
      ui(size: 20, weight: FontWeight.w700).copyWith(letterSpacing: -0.2);

  /// Card titles, sheet titles.
  TextStyle get headline => ui(size: 17, weight: FontWeight.w600);

  /// Sub-section titles inside a card ("Milestones", "Last 7 days").
  TextStyle get title3 => ui(size: 17, weight: FontWeight.w700);

  TextStyle get body => ui(size: 16).copyWith(height: 1.4);

  TextStyle get callout => ui(size: 15, color: inkMuted).copyWith(height: 1.35);

  TextStyle get subhead => ui(size: 14, weight: FontWeight.w500);

  TextStyle get footnote => ui(size: 13, color: inkMuted);

  TextStyle get caption =>
      ui(size: 12, weight: FontWeight.w500, color: inkMuted);

  /// Small all-caps label over a title ("CONTINUE READING").
  TextStyle eyebrow([Color? color]) => ui(
    size: 11.5,
    weight: FontWeight.w700,
    color: color ?? accent,
  ).copyWith(letterSpacing: 1.2);

  /// Numbers that tick (times, percentages) without jittering.
  TextStyle tabular(TextStyle s) =>
      s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// A big figure (a streak, minutes today, words per minute): heavy UI
  /// face, tabular, tightly set.
  TextStyle numeral(double size, {Color? color}) => tabular(
    ui(size: size, weight: FontWeight.w700, color: color),
  ).copyWith(height: 1.0, letterSpacing: -size * 0.025);

  /// The largest display type: a book's title on its own spread, a big
  /// figure set as typography rather than data.
  TextStyle get displayXL => displayXLAt(44);

  /// [displayXL] set at [size] (a smaller spread at large text).
  TextStyle displayXLAt(double size) => display(
    size: size,
    weight: FontWeight.w500,
  ).copyWith(height: 1.0, letterSpacing: -size * 0.027);

  /// A display figure (a streak, a percentage on a spread): Fraunces at
  /// its finest optical size, light, so a number reads like a folio.
  TextStyle displayNumeral(double size, {Color? color}) => display(
    size: size,
    weight: FontWeight.w400,
  ).copyWith(height: 0.95, letterSpacing: -size * 0.03, color: color);

  /// True small capitals (Literata's `smcp` + `c2sc`), tracked: the label
  /// voice of the Ink & Light system ("YOU LEFT OFF HERE", section labels,
  /// tab names). Pass mixed-case text; the font draws the capitals, so
  /// Turkish dotted İ stays correct.
  TextStyle smallCaps({
    double size = 13,
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontFamily: kSerifFamily,
    fontSize: size,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    fontFeatures: const [
      FontFeature('smcp'),
      FontFeature('c2sc'),
      FontFeature.liningFigures(),
    ],
    letterSpacing: size * 0.09,
    height: 1.2,
    color: color ?? inkMuted,
  );

  /// The label voice of the active style ([KaTypeTokens.labelVoice]):
  /// eyebrows, section names, tags, the unit under a figure. Pair it with
  /// `context.labelCase(text)`, which capitalises for the voices that
  /// need it (Turkish dotted İ included). Prefer the `KaSmallCaps` widget,
  /// which does both.
  TextStyle label({double size = 13, Color? color, FontWeight? weight}) =>
      switch (style.tokens.type.labelVoice) {
        KaLabelVoice.smallCaps => smallCaps(
          size: size,
          color: color,
          weight: weight ?? FontWeight.w600,
        ),
        KaLabelVoice.sentence =>
          ui(
            size: size + 1,
            weight: weight ?? FontWeight.w600,
            color: color ?? inkMuted,
          ).copyWith(
            letterSpacing: 0.1,
            height: 1.25,
            fontStyle: style.tokens.type.labelItalic ? FontStyle.italic : null,
          ),
        KaLabelVoice.caps => ui(
          size: size - 1,
          weight: weight ?? FontWeight.w700,
          color: color ?? inkMuted,
        ).copyWith(letterSpacing: size * 0.1, height: 1.25),
      };

  /// Marginalia: secondary information set like a note in a book's margin
  /// (italic interface serif, muted), or muted sans in styles that don't
  /// set notes in italic ([KaTypeTokens.italicNotes]).
  TextStyle get marginNote => style.tokens.type.italicNotes
      ? TextStyle(
          fontFamily: style.tokens.type.serif,
          fontSize: 14,
          fontStyle: FontStyle.italic,
          height: 1.4,
          color: inkMuted,
        )
      : ui(size: 14, color: inkMuted).copyWith(height: 1.4);

  /// A smaller margin note (footers, captions under figures).
  TextStyle get marginNoteSmall => marginNote.copyWith(fontSize: 13);

  /// The fine print: terms under a price, legal lines.
  TextStyle get finePrint => marginNote.copyWith(
    fontSize: 12,
    height: 1.3,
    fontStyle: FontStyle.normal,
  );

  /// Serif text in the interface: hints, short literary lines, quotes.
  TextStyle serif({
    double size = 16,
    Color? color,
    FontStyle style = FontStyle.normal,
  }) => TextStyle(
    fontFamily: this.style.tokens.type.serif,
    fontSize: size,
    fontStyle: style,
    height: 1.4,
    color: color ?? ink,
  );

  /// The wash behind a pressed / selected row.
  Color get pressWash => ink.withValues(alpha: isDark ? 0.08 : 0.05);

  /// A translucent accent for selected backgrounds.
  Color get accentSoft => accent.withValues(alpha: isDark ? 0.2 : 0.11);

  /// The dim behind sheets and dialogs.
  Color get scrim => Colors.black.withValues(alpha: isDark ? 0.5 : 0.22);
}
