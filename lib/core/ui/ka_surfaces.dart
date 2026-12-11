import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_icons.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_fields.dart';
import 'ka_ink.dart';
import 'ka_marks.dart';
import 'ka_paper.dart';
import 'ka_pressable.dart';

/// Frosted glass: a backdrop blur under a translucent tint of the canvas
/// and a rim that catches the light — brighter along the top edge, fading
/// to a hairline at the bottom — so the pane reads as a material with a
/// thickness, not a flat cut-out. For chrome that floats over content (the
/// tab bar, the reader's bars, toolbars over scrolling lists). See
/// [KaGlassRecipe] for the standard blur / opacity pairs.
class KaGlass extends StatelessWidget {
  const KaGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.tint,
    this.opacity = 0.78,
    this.blur = 24,
    this.border = true,
    this.shadow = false,
  });

  /// Glass made to a [recipe].
  KaGlass.recipe(
    KaGlassRecipe recipe, {
    super.key,
    required KaTheme ka,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.tint,
    this.border = true,
    this.shadow = false,
  }) : opacity = recipe.opacity(ka),
       blur = recipe.blur;

  final Widget child;
  final BorderRadius borderRadius;

  /// The glass colour; defaults to the theme's raised surface.
  final Color? tint;
  final double opacity;
  final double blur;
  final bool border;

  /// A soft lift shadow, for floating capsules.
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final base = tint ?? ka.surfaceRaised;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow ? KaShadows.of(ka, KaElevation.floating) : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: CustomPaint(
            foregroundPainter: border
                ? _GlassRimPainter(radius: borderRadius, dark: dark)
                : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: base.withValues(alpha: opacity),
                borderRadius: borderRadius,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The glass pane's rim: a hairline stroked with a vertical gradient, lit
/// at the top edge (where light would catch a sheet of glass) and settling
/// into a plain hairline below.
class _GlassRimPainter extends CustomPainter {
  _GlassRimPainter({required this.radius, required this.dark});

  final BorderRadius radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const w = 0.8;
    final rect = (Offset.zero & size).deflate(w / 2);
    final rrect = radius.toRRect(rect);
    final top = dark
        ? Colors.white.withValues(alpha: 0.2)
        : Colors.white.withValues(alpha: 0.95);
    final rest = dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.07);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, rest, rest],
        stops: [0, math.min(1, 22 / size.height), 1],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_GlassRimPainter old) =>
      old.radius != radius || old.dark != dark;
}

/// A group of rows, set like a section of a printed page rather than an
/// "inset grouped" card: a small-caps [header] over a section rule, the
/// rows separated by hairlines, an italic [footer] note under them. No
/// rounded box, no grey fill: structure comes from rules and space.
class KaGroup extends StatelessWidget {
  const KaGroup({
    super.key,
    this.header,
    this.footer,
    required this.children,
    this.margin = const EdgeInsets.only(top: 30),
    this.dividerIndent = 0,
  });

  final String? header;
  final String? footer;
  final List<Widget> children;
  final EdgeInsets margin;

  /// Where separators start (align them with the row text, past an icon).
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(KaRule.hairline(indent: dividerIndent));
      }
    }
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.only(bottom: KaSpace.s),
              child: KaSmallCaps(header!, header: true, color: ka.inkMuted),
            ),
          KaRule.section(
            color: ka.ink.withValues(alpha: ka.isDark ? 0.5 : 0.7),
          ),
          ...rows,
          KaRule.hairline(),
          if (footer != null && footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: KaSpace.s),
              child: Text(footer!, style: ka.marginNote.copyWith(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

/// A row's leading glyph. Once a coloured rounded tile; in the Ink & Light
/// system a plain glyph in ink, its category colour kept as a small
/// pigment dot at its foot, so a list reads like a table of contents
/// rather than a phone's settings app.
class KaIconBadge extends StatelessWidget {
  const KaIconBadge({
    super.key,
    this.icon,
    this.mark,
    required this.color,
    this.size = 30,
  }) : assert(icon != null || mark != null);

  final IconData? icon;

  /// One of the app's own marks ([KaMark]) in place of [icon].
  final KaMarkKind? mark;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (mark case final m?)
            KaMark(m, size: size * 0.74, color: ka.ink)
          else
            Icon(icon, size: size * 0.7, color: ka.ink),
          Positioned(
            right: size * 0.02,
            bottom: size * 0.04,
            child: KaPivotDot(size: size * 0.2, color: color),
          ),
        ],
      ),
    );
  }
}

/// One row of a [KaGroup], or any list: an editorial row with no card —
/// optional leading glyph, the title, an optional muted subtitle, and a
/// trailing widget (a value, a switch, or a fine arrow when [onTap]).
class KaListRow extends StatelessWidget {
  const KaListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.chevron,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  /// A muted trailing value (e.g. "250 wpm").
  final String? value;
  final VoidCallback? onTap;

  /// Show a disclosure arrow; defaults to true when [onTap] is set and no
  /// [trailing] is given.
  final bool? chevron;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final sub = subtitle;
    final showChevron = chevron ?? (onTap != null && trailing == null);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KaSpace.m - 1),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: KaSpace.l),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: ka.ui(
                      size: 16,
                      weight: FontWeight.w500,
                      color: destructive ? ka.accent : ka.ink,
                    ),
                  ),
                  if (sub != null && sub.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: KaSpace.xxs),
                      child: Text(
                        sub,
                        style: ka
                            .ui(size: 13, color: ka.inkMuted)
                            .copyWith(height: 1.35),
                      ),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: KaSpace.m),
              Text(
                value!,
                style: ka.serif(
                  size: 15,
                  color: ka.inkMuted,
                  style: FontStyle.italic,
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              trailing!,
            ],
            if (showChevron) ...[
              const SizedBox(width: KaSpace.s),
              Icon(context.icons.chevronRight, size: 14, color: ka.inkMuted),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: row,
    );
  }
}

/// A row set like an entry in a book's index: the [title] in serif, a
/// dotted leader running to the [folio] (a page, a percentage, a count)
/// at the trailing edge, and an optional italic [subtitle] under it. For
/// search results, contents and anything a reader scans down a column.
///
/// In a list with a position (a book's contents), give every row
/// [current]: the rows keep a narrow margin, and the current one hangs the
/// pivot dot there with [currentLabel] ("You're here") in small capitals
/// under its title. No tint, no rounded card. [depth] indents a nested
/// entry and sets it smaller and quieter; [trailing] sits after the folio
/// (a small action such as delete or a recap).
class KaIndexRow extends StatelessWidget {
  const KaIndexRow({
    super.key,
    required this.title,
    this.subtitle,
    this.folio,
    this.leading,
    this.onTap,
    this.semanticLabel,
    this.current,
    this.currentLabel,
    this.depth = 0,
    this.trailing,
    this.dense = false,
    this.titleMaxLines,
    this.titleStyle,
  });

  final String title;
  final String? subtitle;
  final String? folio;
  final Widget? leading;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Null: no position in this list. True: the entry being read.
  final bool? current;

  /// Shown under the current entry's title, in small capitals.
  final String? currentLabel;

  /// Nesting level (0 = a chapter, 1+ = headings inside it).
  final int depth;
  final Widget? trailing;

  /// Tighter vertical spacing, for long lists with fixed row heights.
  final bool dense;
  final int? titleMaxLines;

  /// In place of the serif (a passage quoted in the book's own face).
  final TextStyle? titleStyle;

  /// The margin a positioned list keeps for the dot.
  static const double margin = KaSpace.l + 2;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final here = current ?? false;
    final nested = depth > 0;
    final base =
        titleStyle ??
        ka.serif(size: nested ? 15 : 17, color: nested ? ka.inkMuted : ka.ink);
    final style = base.copyWith(
      height: 1.3,
      color: here ? ka.ink : base.color,
      fontWeight: here ? FontWeight.w600 : base.fontWeight,
    );
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? KaSpace.s : KaSpace.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (current != null)
            SizedBox(
              width: margin,
              child: here
                  ? const Padding(
                      padding: EdgeInsets.only(top: KaSpace.s),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: KaPivotDot(size: KaRules.dot),
                      ),
                    )
                  : null,
            ),
          if (nested) SizedBox(width: KaSpace.l * depth),
          if (leading != null) ...[leading!, const SizedBox(width: KaSpace.l)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _IndexLine(
                  title: Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: titleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: style,
                  ),
                  leader: folio == null ? null : const _Leader(),
                  folio: folio == null
                      ? null
                      : Text(
                          folio!,
                          style: ka.tabular(
                            ka.serif(
                              size: nested ? 13.5 : 15,
                              color: here ? ka.ink : ka.inkMuted,
                            ),
                          ),
                        ),
                ),
                if (here && currentLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: KaSpace.xxs),
                    child: KaSmallCaps(
                      currentLabel!,
                      size: 11.5,
                      color: ka.accent,
                      maxLines: 1,
                    ),
                  )
                else if (subtitle != null && subtitle!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: KaSpace.xxs),
                    child: Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ka.marginNote.copyWith(fontSize: 13.5),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: KaSpace.s),
            trailing!,
          ],
        ],
      ),
    );
    final labelled = semanticLabel == null
        ? row
        : Semantics(
            label: semanticLabel,
            excludeSemantics: trailing == null,
            button: onTap != null,
            selected: here ? true : null,
            child: row,
          );
    if (onTap == null) return labelled;
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: labelled,
    );
  }
}

/// An index line: the title takes the room it needs (up to all but the
/// folio and a short leader), the folio sits at the far edge and the
/// dotted leader fills what is left between them, all on the title's last
/// line.
class _IndexLine extends MultiChildRenderObjectWidget {
  _IndexLine({required Widget title, Widget? leader, Widget? folio})
    : super(children: [title, ?leader, ?folio]);

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderIndexLine(Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, _RenderIndexLine r) =>
      r.textDirection = Directionality.of(context);
}

class _IndexLineData extends ContainerBoxParentData<RenderBox> {}

class _RenderIndexLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _IndexLineData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _IndexLineData> {
  _RenderIndexLine(this._textDirection);

  /// The shortest leader worth drawing.
  static const double _minLeader = KaSpace.xxl;

  TextDirection _textDirection;
  set textDirection(TextDirection v) {
    if (v == _textDirection) return;
    _textDirection = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _IndexLineData) {
      child.parentData = _IndexLineData();
    }
  }

  List<RenderBox> get _kids => getChildrenAsList();

  @override
  double computeMinIntrinsicWidth(double height) =>
      _kids.first.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) {
    final k = _kids;
    var w = k.first.getMaxIntrinsicWidth(height);
    if (k.length == 3) w += _minLeader + k[2].getMaxIntrinsicWidth(height);
    return w;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _kids.fold(0, (h, c) => math.max(h, c.getMinIntrinsicHeight(width)));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _kids.fold(0, (h, c) => math.max(h, c.getMaxIntrinsicHeight(width)));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final k = _kids;
    final maxW = constraints.maxWidth;
    final title = k.first;
    final folio = k.length == 3 ? k[2] : null;
    final leader = k.length == 3 ? k[1] : null;
    Size measure(RenderBox c, BoxConstraints bc) {
      if (dry) return c.getDryLayout(bc);
      c.layout(bc, parentUsesSize: true);
      return c.size;
    }

    final folioSize = folio == null
        ? Size.zero
        : measure(folio, BoxConstraints(maxWidth: maxW));
    final reserve = folio == null ? 0.0 : folioSize.width + _minLeader;
    final titleSize = measure(
      title,
      BoxConstraints(maxWidth: math.max(0, maxW - reserve)),
    );
    final h = math.max(titleSize.height, folioSize.height);
    final w = maxW.isFinite ? maxW : titleSize.width + reserve;
    if (leader != null) {
      final lw = math.max(0.0, w - titleSize.width - folioSize.width);
      final leaderSize = measure(leader, BoxConstraints.tightFor(width: lw));
      if (!dry) {
        final rtl = _textDirection == TextDirection.rtl;
        double x(double left, double width) => rtl ? w - left - width : left;
        (title.parentData! as _IndexLineData).offset = Offset(
          x(0, titleSize.width),
          h - titleSize.height,
        );
        (leader.parentData! as _IndexLineData).offset = Offset(
          x(titleSize.width, lw),
          h - leaderSize.height,
        );
        (folio!.parentData! as _IndexLineData).offset = Offset(
          x(w - folioSize.width, folioSize.width),
          h - folioSize.height,
        );
      }
    } else if (!dry) {
      (title.parentData! as _IndexLineData).offset = Offset(
        _textDirection == TextDirection.rtl ? w - titleSize.width : 0,
        0,
      );
    }
    return constraints.constrain(Size(w, h));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// The dotted leader between an index entry and its folio.
class _Leader extends StatelessWidget {
  const _Leader();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KaSpace.s, 0, KaSpace.s, 5),
        child: SizedBox(
          height: 2,
          child: CustomPaint(painter: _LeaderPainter(ka.inkFaint)),
        ),
      ),
    );
  }
}

class _LeaderPainter extends CustomPainter {
  _LeaderPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var x = 1.0; x < size.width; x += 5) {
      canvas.drawCircle(Offset(x, size.height / 2), 0.8, p);
    }
  }

  @override
  bool shouldRepaint(_LeaderPainter old) => old.color != color;
}

/// Opens a modal sheet in the app's style: a sheet of paper (or ink) with
/// a deckled top edge, the grain of the page and a ruled tear-line where a
/// grabber would be, sized to its content, the page dimmed behind it.
///
/// Every sheet and panel in the app goes through this (the reader's
/// panels too, via `showReaderPanel`); build its top with
/// [KaSheetHeader].
Future<T?> showKaSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollControlled = true,
  double maxHeightFraction = 0.9,
  Color? barrierColor,
  Color? color,
  bool useSafeArea = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool grabber = true,
}) {
  final ka = KaTheme.of(context);
  final reduce = KaMotion.reduced(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    // Sheets rise on the emphasized curve (quick start, long glide) and
    // drop away faster than they came; under reduce motion they appear.
    sheetAnimationStyle: reduce
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: KaMotion.page,
            reverseDuration: KaMotion.base,
            curve: KaMotion.emphasized,
            reverseCurve: KaMotion.exit,
          ),
    barrierColor: barrierColor ?? ka.scrim,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
    ),
    builder: (context) =>
        KaSheet(color: color, grabber: grabber, child: builder(context)),
  );
}

/// The sheet material on its own: paper (or ink) with a deckled top edge,
/// grain, and the ruled tear-line. [showKaSheet] wraps every sheet in it;
/// use it directly only for a panel that floats (a wide-window popover).
class KaSheet extends StatelessWidget {
  const KaSheet({
    super.key,
    required this.child,
    this.color,
    this.deckle = true,
    this.grabber = true,
  });

  final Widget child;

  /// The paper; the raised surface by default (a page-themed reader sheet
  /// passes its own).
  final Color? color;

  /// The torn top edge (off for a floating panel: it has a ruled top).
  final bool deckle;
  final bool grabber;

  /// How far the deckle reaches into the sheet.
  static const double deckleDepth = 3;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = color ?? ka.surfaceRaised;
    final body = KaPaper(
      color: paper,
      vignette: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (grabber) const KaGrabber() else const SizedBox(height: KaSpace.m),
          Flexible(child: child),
        ],
      ),
    );
    if (!deckle) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(KaRadius.xs),
        child: body,
      );
    }
    return CustomPaint(
      painter: _DeckleShadowPainter(dark: ka.isDark),
      child: ClipPath(clipper: const _DeckleClipper(), child: body),
    );
  }
}

/// A torn (deckled) top edge: an uneven line a few points deep, the same
/// for every sheet (a fixed seed), with square shoulders.
class _DeckleClipper extends CustomClipper<Path> {
  const _DeckleClipper();

  static List<double>? _profile;

  /// The edge's offsets for each 3pt step, made once.
  static List<double> get profile => _profile ??= () {
    var seed = 20261212;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    final out = <double>[];
    var v = 0.5;
    for (var i = 0; i < 600; i++) {
      // A wandering walk, pulled back toward the middle: fibres, not teeth.
      v = (v * 0.6 + next() * 0.4).clamp(0.0, 1.0);
      out.add(v);
    }
    return out;
  }();

  @override
  Path getClip(Size size) {
    const step = 3.0;
    final p = profile;
    final path = Path()..moveTo(0, size.height);
    path.lineTo(0, KaSheet.deckleDepth * p[0]);
    var i = 1;
    for (var x = step; x < size.width; x += step, i++) {
      path.lineTo(x, KaSheet.deckleDepth * p[i % p.length]);
    }
    path
      ..lineTo(size.width, KaSheet.deckleDepth * p[i % p.length])
      ..lineTo(size.width, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_DeckleClipper oldClipper) => false;
}

/// A soft shadow along the sheet's top edge, so the paper lifts off the
/// dimmed page.
class _DeckleShadowPainter extends CustomPainter {
  _DeckleShadowPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, KaSheet.deckleDepth, size.width, 24);
    canvas.drawRect(
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  @override
  bool shouldRepaint(_DeckleShadowPainter old) => old.dark != dark;
}

/// Where a sheet's grabber would be: a short ruled tear-line (two fine
/// rules), centred — it says "this sheet can be pulled away" without a
/// pill.
class KaGrabber extends StatelessWidget {
  const KaGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final c = ka.inkFaint.withValues(alpha: 0.75);
    return ExcludeSemantics(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.only(top: KaSpace.m + 2, bottom: KaSpace.s),
          child: SizedBox(
            width: 34,
            child: Column(
              children: [
                Container(height: 1, color: c),
                const SizedBox(height: 2.5),
                Container(height: 1, color: c),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet's masthead: an optional small-caps [eyebrow], the [title] in the
/// display face, the close mark ([KaCloseButton]) on the trailing side, and
/// a rule under it all. Every sheet starts with this.
class KaSheetHeader extends StatelessWidget {
  const KaSheetHeader({
    super.key,
    required this.title,
    this.onClose,
    this.closeTooltip,
    this.trailing,
    this.eyebrow,
    this.rule = true,
    this.padding = const EdgeInsets.fromLTRB(KaSpace.xxl, 0, KaSpace.s, 0),
  });

  final String title;
  final VoidCallback? onClose;
  final String? closeTooltip;
  final Widget? trailing;

  /// A small-caps line over the title (the book's name, a section).
  final String? eyebrow;

  /// Draw the rule under the masthead.
  final bool rule;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (eyebrow != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: KaSpace.xs),
                        child: KaSmallCaps(eyebrow!, size: 12, maxLines: 1),
                      ),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: ka
                            .display(size: 23, weight: FontWeight.w500)
                            .copyWith(height: 1.15),
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
              if (onClose != null)
                KaCloseButton(onPressed: onClose, tooltip: closeTooltip),
            ],
          ),
        ),
        if (rule)
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding.left,
              KaSpace.m,
              padding.left,
              KaSpace.xs,
            ),
            child: const KaRule.section(),
          ),
      ],
    );
  }
}
