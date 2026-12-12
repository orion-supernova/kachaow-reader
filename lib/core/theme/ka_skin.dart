import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ka_theme.dart';

/// The skin of an app style: the face of every shared component.
///
/// ## The contract
///
/// A shared component (`KaButton`, `KaSheet`, `KaNavBar`…) owns what must
/// never vary between styles: behaviour, state, keys, semantics (labels,
/// selected / toggled states, headers), hit targets (≥ the platform
/// minimum), haptics, text-scale clamping and reduce-motion. It gathers
/// what it shows into a *spec* and asks the active style's skin for a
/// face:
///
/// ```dart
/// final face = KaTheme.of(context).skin.button(context, KaButtonSpec(...));
/// ```
///
/// A skin returns a widget that only paints. It must:
///
///  * never add its own gesture detectors or semantics, except through the
///    wrappers a spec hands it (`KaNavBarSpec.tab`, `KaSegmentedSpec.segment`,
///    `KaChoiceWordsSpec.option`, `KaSectionHeaderSpec.action`), which carry
///    the semantics and the tap for it;
///  * take colour only from `KaTheme` (the palette is the theme's, not the
///    style's) and size type through the type scale (`ka.display()`,
///    `ka.ui()`, `ka.label()`), so text scaling keeps working;
///  * keep a spec's child, title and labels visible (it may restyle them,
///    never drop them) and grow with large text instead of clipping;
///  * animate only through `KaMotion.duration(context, …)` (reduce motion
///    turns it off) and never on the reading surface.
///
/// `test/style_contract_test.dart` checks every registered style against
/// this in every theme.
///
/// Extend [KaSkin] through `KaBaseSkin` (`styles/base_skin.dart`): the
/// token-driven baseline that draws every face from the style's tokens.
/// Override the faces that give your style its character.
abstract class KaSkin {
  const KaSkin();

  // ---- Navigation -----------------------------------------------------------

  /// The phone tab bar (sits flush with the bottom of the screen; it may
  /// float inside that space).
  Widget navBar(BuildContext context, KaNavBarSpec s);

  /// How much of the bottom edge the tab bar covers above the system
  /// inset (scrolling content pads by this plus the inset).
  double navBarExtent(BuildContext context);

  // ---- Page -------------------------------------------------------------------

  /// Behind a top-level page: the material and its ambient light. The
  /// library home asks for it too ([KaPageBackgroundSpec.home]), lit by
  /// the book you are reading.
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s);

  /// A page's large title (and intro).
  Widget pageTitle(BuildContext context, KaPageTitleSpec s);

  /// The backdrop of a page's slim top bar once the title scrolls away.
  Widget pageBar(BuildContext context, KaPageBarSpec s);

  /// A section's head on a page ("Jump back in", "Recently added").
  Widget sectionHeader(BuildContext context, KaSectionHeaderSpec s);

  // ---- Structure ----------------------------------------------------------------

  /// A rule between rows or sections.
  Widget rule(BuildContext context, KaRuleSpec s);

  /// A group of rows (settings, lists of facts).
  Widget group(BuildContext context, KaGroupSpec s);

  /// One row of a group.
  Widget listRow(BuildContext context, KaListRowSpec s);

  /// A row's leading glyph with its category colour.
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s);

  /// A block of related content (a stats section, a plan, the Pro card).
  Widget panel(BuildContext context, KaPanelSpec s);

  /// The stage of a page's main object (the "You left off here" spread,
  /// a book's title page), lit by [KaHeroPanelSpec.tone].
  Widget heroPanel(BuildContext context, KaHeroPanelSpec s);

  /// Figures side by side (streaks, totals).
  Widget figureRow(BuildContext context, KaFigureRowSpec s);

  /// A strip of chrome ruled off from the page: the reader's title line
  /// and action bar, pinned headers.
  Widget band(BuildContext context, KaBandSpec s);

  // ---- Controls -------------------------------------------------------------------

  /// A button's face (the component adds the press, target, semantics).
  Widget button(BuildContext context, KaButtonSpec s);

  /// How far a button sinks and dims while pressed. A face that moves
  /// only a part of itself (a block dropping onto its shadow, a glow
  /// dimming) returns no scale or fade here and reads
  /// [KaButtonSpec.pressed] instead.
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style);

  /// How a tab in the tab bar sinks and dims while pressed.
  KaPressFeel tabPress(KaTheme ka);

  /// An icon button's face (the visible part, centred in its target).
  Widget iconButton(BuildContext context, KaIconButtonSpec s);

  /// The close control's face.
  Widget closeButton(BuildContext context, KaCloseButtonSpec s);

  /// A segmented control: lay out [KaSegmentedSpec.segment]s.
  Widget segmented(BuildContext context, KaSegmentedSpec s);

  /// The toggle's face at position [KaSwitchSpec.t] (0 off … 1 on).
  Widget switchFace(BuildContext context, KaSwitchSpec s);

  /// Choices that wrap (more than a segmented control holds).
  Widget choiceWords(BuildContext context, KaChoiceWordsSpec s);

  /// A choice shown as a picture of itself.
  Widget choiceFrame(BuildContext context, KaChoiceFrameSpec s);

  /// A small status label ("New", "Finished").
  Widget tag(BuildContext context, KaTagSpec s);

  /// A short text action inside other chrome (a toast's Undo).
  Widget textAction(BuildContext context, KaTextActionSpec s);

  /// The search field around the component's input.
  Widget searchField(BuildContext context, KaSearchFieldSpec s);

  /// The decoration of every text field outside search.
  InputDecoration fieldDecoration(KaTheme ka, KaFieldSpec s);

  /// The typed text in such a field.
  TextStyle fieldText(KaTheme ka);

  // ---- Overlays ---------------------------------------------------------------------

  /// The sheet material around [KaSheetSpec.child].
  Widget sheet(BuildContext context, KaSheetSpec s);

  /// Where a sheet can be pulled from.
  Widget grabber(BuildContext context);

  /// A sheet's masthead.
  Widget sheetHeader(BuildContext context, KaSheetHeaderSpec s);

  /// The popover material (menus, anchored cards).
  Widget popover(BuildContext context, KaPopoverSpec s);

  /// One row of a popover menu.
  Widget menuRow(BuildContext context, KaMenuRowSpec s);

  /// Between menu rows ([section]: before destructive rows). Null = none.
  Widget? menuDivider(BuildContext context, {required bool section});

  /// A slip laid over content (toasts, notices, undo).
  Widget slip(BuildContext context, KaSlipSpec s);

  /// A centred dialog's card.
  Widget dialogCard(BuildContext context, KaDialogSpec s);

  // ---- Feedback ----------------------------------------------------------------------

  /// How far through something you are.
  Widget progress(BuildContext context, KaProgressSpec s);

  /// "Nothing here yet."
  Widget emptyState(BuildContext context, KaEmptyStateSpec s);
}

// ============================================================================
// Helpers every skin uses.
// ============================================================================

/// A title a skin sets (a page, a sheet, a section, an empty state, a
/// dialog): plain text announced as a heading. Skins set titles through
/// this so screen readers can jump between them in every style.
class KaHeading extends StatelessWidget {
  const KaHeading(
    this.text, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    ),
  );
}

/// Where a surface sits: on the page, or on something already lifted off
/// it (a sheet, a popover, a dialog). Skins read it to decide whether a
/// card lifts (on the page) or sinks into a well (inside a sheet), so a
/// group of rows never vanishes against the sheet it sits on.
enum KaLayer { page, raised }

/// Publishes the [KaLayer] of everything below it. The sheet, popover and
/// dialog materials put their content on [KaLayer.raised].
class KaLayerScope extends InheritedWidget {
  const KaLayerScope({super.key, required this.layer, required super.child});

  final KaLayer layer;

  static KaLayer of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KaLayerScope>()?.layer ??
      KaLayer.page;

  @override
  bool updateShouldNotify(KaLayerScope oldWidget) => oldWidget.layer != layer;
}

/// Publishes the [KaBandRole] of the band everything below it sits in, so
/// a control can tell its face where it is (the reader's action bar).
class KaBandScope extends InheritedWidget {
  const KaBandScope({super.key, required this.role, required super.child});

  final KaBandRole role;

  /// The role of the nearest band above [context]; null outside bands.
  static KaBandRole? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KaBandScope>()?.role;

  @override
  bool updateShouldNotify(KaBandScope oldWidget) => oldWidget.role != role;
}

// ============================================================================
// Specs. Plain data the components hand their skin.
// ============================================================================

/// A press's feel: the scale and opacity at the bottom of the press.
typedef KaPressFeel = ({double scale, double opacity});

/// One destination in the tab bar.
class KaNavItem {
  const KaNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

class KaNavBarSpec {
  const KaNavBarSpec({
    required this.items,
    required this.selectedIndex,
    required this.tab,
    required this.textScale,
  });

  final List<KaNavItem> items;
  final int selectedIndex;

  /// Wraps a tab's face in its target: semantics (a labelled, selectable
  /// button), the tap, haptics and the press. Every tab goes through it.
  final Widget Function(int index, Widget face) tab;

  /// The text scale tabs should use (already clamped).
  final TextScaler textScale;
}

class KaPageBackgroundSpec {
  const KaPageBackgroundSpec({
    required this.ambient,
    required this.scroll,
    this.home = false,
    this.cover = false,
  });

  /// The colour of the light (the accent, a book's cover).
  final Color ambient;

  /// How far the page has scrolled (the light drifts away with it).
  final ValueListenable<double> scroll;

  /// The library home: the light pools further down, behind the "You
  /// left off here" stage, and is the colour of the book on it.
  final bool home;

  /// [ambient] is a book cover's tone (the book you are reading), not the
  /// accent.
  final bool cover;
}

class KaPageTitleSpec {
  const KaPageTitleSpec({required this.title, this.intro, this.rule = false});

  final String title;
  final String? intro;

  /// The page asks for its masthead closed (a style may close it with
  /// space instead of a rule).
  final bool rule;
}

class KaPageBarSpec {
  const KaPageBarSpec({required this.compact});

  /// The large title has scrolled away.
  final bool compact;
}

class KaSectionHeaderSpec {
  const KaSectionHeaderSpec({
    required this.title,
    this.detail,
    this.actionLabel,
    required this.action,
  });

  final String title;
  final String? detail;
  final String? actionLabel;

  /// Wraps the action's face in its target and semantics; null when there
  /// is no action.
  final Widget Function(Widget face)? action;
}

/// The kinds of rule a feature asks for.
enum KaRuleKind { hairline, plain, section, double, dotted }

class KaRuleSpec {
  const KaRuleSpec({
    required this.kind,
    this.weight,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  });

  final KaRuleKind kind;
  final double? weight;
  final Color? color;
  final double indent;
  final double endIndent;
}

class KaGroupSpec {
  const KaGroupSpec({
    this.header,
    this.footer,
    required this.children,
    required this.margin,
    this.dividerIndent = 0,
  });

  final String? header;
  final String? footer;
  final List<Widget> children;
  final EdgeInsets margin;

  /// Where row separators start (past a leading glyph).
  final double dividerIndent;
}

class KaListRowSpec {
  const KaListRowSpec({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    required this.chevron,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final String? value;
  final bool chevron;
  final bool destructive;
}

class KaIconBadgeSpec {
  const KaIconBadgeSpec({
    this.icon,
    this.mark,
    required this.color,
    required this.size,
  });

  final IconData? icon;

  /// A drawn mark (`KaMark`) in place of [icon]: build it with this colour
  /// and size.
  final Widget Function(Color color, double size)? mark;
  final Color color;
  final double size;
}

class KaPanelSpec {
  const KaPanelSpec({
    required this.child,
    this.eyebrow,
    this.mark,
    this.selected,
    required this.padding,
    this.accent,
  });

  final Widget child;
  final String? eyebrow;
  final Widget? mark;

  /// Null: not a choice. True / false: chosen / not chosen.
  final bool? selected;
  final EdgeInsetsGeometry padding;
  final Color? accent;
}

class KaHeroPanelSpec {
  const KaHeroPanelSpec({
    required this.child,
    this.tone,
    this.eyebrow,
    this.eyebrowTone = KaTagTone.accent,
  });

  final Widget child;

  /// The colour of the object on stage (a cover's tone); null = accent.
  final Color? tone;

  /// What the stage is ("You left off here").
  final String? eyebrow;

  /// The eyebrow's colour role: the stage's flag ([KaTagTone.accent], the
  /// page's one saturated mark) or a quiet caption ([KaTagTone.neutral]).
  final KaTagTone eyebrowTone;
}

class KaFigureRowSpec {
  const KaFigureRowSpec({required this.figures, required this.padding});

  final List<Widget> figures;
  final EdgeInsetsGeometry padding;
}

/// Which edge of a band faces the page.
enum KaBandEdge { top, bottom }

/// What a band is for.
enum KaBandRole {
  /// A pinned header or footer over a scrolling list (the default).
  header,

  /// The reader's title strip over the page (the book's name, close).
  readerTitle,

  /// The reader's foot: the scrubber and the action bar under the page.
  readerFoot,
}

class KaBandSpec {
  const KaBandSpec({
    required this.child,
    required this.edge,
    this.role = KaBandRole.header,
    this.color,
    this.ruleColor,
    required this.padding,
  });

  final Widget child;
  final KaBandEdge edge;
  final KaBandRole role;
  final Color? color;
  final Color? ruleColor;
  final EdgeInsetsGeometry padding;
}

/// Button variants.
enum KaButtonStyle {
  /// The one main action on a screen.
  primary,

  /// A strong action that is not the screen's main one.
  ink,

  /// A secondary action with weight.
  tonal,

  /// A quiet action: the word (and its glyph) alone.
  plain,
}

class KaButtonSpec {
  const KaButtonSpec({
    required this.label,
    required this.style,
    this.leading,
    required this.large,
    required this.expand,
    required this.destructive,
    required this.enabled,
    this.pressed = 0,
  });

  final String label;
  final KaButtonStyle style;

  /// The glyph before the label, built for a colour and size.
  final Widget Function(Color color, double size)? leading;
  final bool large;
  final bool expand;
  final bool destructive;
  final bool enabled;

  /// How far into a press the button is: 0 at rest, 1 held down (eased;
  /// it springs back on release). A face can sink a part of itself onto
  /// its shadow or dim its glow by it.
  final double pressed;
}

class KaIconButtonSpec {
  const KaIconButtonSpec({
    required this.glyph,
    required this.size,
    required this.iconSize,
    this.color,
    this.background,
    required this.filled,
    required this.selected,
    required this.enabled,
    required this.target,
    this.band,
  });

  /// The glyph, built for a colour and size.
  final Widget Function(Color color, double size) glyph;

  /// The visible size (a ring, a disc).
  final double size;
  final double iconSize;
  final Color? color;

  /// A solid disc behind the glyph (over a photo or cover).
  final Color? background;

  /// A control floating over art: give it a visible edge or disc.
  final bool filled;

  /// A toggle that is on.
  final bool selected;
  final bool enabled;

  /// The square hit target the face is centred in.
  final double target;

  /// The band the button sits in ([KaBandRole.readerFoot]: the reader's
  /// action bar); null when it is not in one.
  final KaBandRole? band;
}

class KaCloseButtonSpec {
  const KaCloseButtonSpec({
    required this.mark,
    this.word,
    required this.size,
    this.color,
  });

  /// The close mark, built for a colour and size.
  final Widget Function(Color color, double size) mark;
  final String? word;
  final double size;
  final Color? color;
}

class KaSegmentedSpec {
  const KaSegmentedSpec({
    required this.labels,
    required this.index,
    required this.height,
    required this.target,
    required this.segment,
    required this.enabled,
  });

  final List<String> labels;
  final int index;
  final double height;

  /// The minimum hit height.
  final double target;

  /// Wraps segment [i]'s face in its target and semantics.
  final Widget Function(int i, Widget face) segment;
  final bool enabled;
}

class KaSwitchSpec {
  const KaSwitchSpec({
    required this.t,
    required this.held,
    required this.enabled,
  });

  /// Position, 0 (off) … 1 (on), may overshoot a little on a spring.
  final double t;

  /// A finger is on it.
  final bool held;
  final bool enabled;
}

class KaChoiceWordsSpec {
  const KaChoiceWordsSpec({
    required this.labels,
    required this.index,
    required this.option,
    required this.target,
  });

  final List<String> labels;

  /// The chosen one (−1: none).
  final int index;

  /// Wraps option [i]'s face in its target and semantics.
  final Widget Function(int i, Widget face) option;
  final double target;
}

class KaChoiceFrameSpec {
  const KaChoiceFrameSpec({
    required this.child,
    required this.selected,
    this.label,
    this.badge,
    required this.padding,
  });

  final Widget child;
  final bool selected;
  final String? label;
  final Widget? badge;
  final EdgeInsetsGeometry padding;
}

/// How a tag is coloured.
enum KaTagTone { accent, neutral, onArt, onArtQuiet }

class KaTagSpec {
  const KaTagSpec({required this.label, required this.tone, this.icon});

  final String label;
  final KaTagTone tone;
  final IconData? icon;
}

class KaTextActionSpec {
  const KaTextActionSpec({required this.label, this.color});

  final String label;
  final Color? color;
}

class KaSearchFieldSpec {
  const KaSearchFieldSpec({
    required this.input,
    required this.trailing,
    required this.active,
    required this.large,
    required this.minHeight,
  });

  /// The text input, built with the skin's text and hint styles.
  final Widget Function(TextStyle text, TextStyle hint) input;

  /// The clear control (or the caller's own), already built.
  final Widget trailing;

  /// Focused or holding text.
  final bool active;
  final bool large;
  final double minHeight;
}

class KaFieldSpec {
  const KaFieldSpec({
    this.hint,
    this.hintMaxLines,
    this.prefixText,
    this.suffix,
    this.errorText,
    this.counterText,
  });

  final String? hint;
  final int? hintMaxLines;
  final String? prefixText;
  final Widget? suffix;
  final String? errorText;
  final String? counterText;
}

class KaSheetSpec {
  const KaSheetSpec({required this.child, this.color, required this.floating});

  /// The sheet's content, its grabber already on top when it has one.
  final Widget child;

  /// The material's colour (a page-themed reader sheet passes its own).
  final Color? color;

  /// A panel that floats (a wide window, a dialog, a popover's material)
  /// rather than rising from the bottom edge.
  final bool floating;
}

class KaSheetHeaderSpec {
  const KaSheetHeaderSpec({
    required this.title,
    this.eyebrow,
    this.close,
    this.trailing,
    required this.rule,
    required this.padding,
  });

  final String title;
  final String? eyebrow;

  /// The close control, already built.
  final Widget? close;
  final Widget? trailing;
  final bool rule;
  final EdgeInsets padding;
}

class KaPopoverSpec {
  const KaPopoverSpec({required this.child, required this.padding});

  final Widget child;
  final EdgeInsetsGeometry padding;
}

class KaMenuRowSpec {
  const KaMenuRowSpec({
    required this.label,
    this.icon,
    this.trailing,
    required this.selected,
    required this.destructive,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;
  final bool selected;
  final bool destructive;
}

class KaSlipSpec {
  const KaSlipSpec({required this.child, required this.padding, this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
}

class KaDialogSpec {
  const KaDialogSpec({
    required this.title,
    required this.body,
    required this.actions,
    this.icon,
  });

  final String title;
  final Widget body;

  /// The actions, already laid out (side by side or stacked).
  final Widget actions;
  final IconData? icon;
}

class KaProgressSpec {
  const KaProgressSpec({
    required this.value,
    this.color,
    this.track,
    required this.thickness,
    required this.dot,
    required this.onArt,
  });

  /// 0 – 1.
  final double value;
  final Color? color;
  final Color? track;
  final double thickness;

  /// The marker's diameter where one is drawn.
  final double dot;

  /// Drawn over a cover.
  final bool onArt;
}

class KaEmptyStateSpec {
  const KaEmptyStateSpec({
    required this.title,
    this.message,
    this.icon,
    this.art,
    this.action,
    required this.compact,
  });

  final String title;
  final String? message;
  final IconData? icon;
  final Widget? art;
  final Widget? action;
  final bool compact;
}
