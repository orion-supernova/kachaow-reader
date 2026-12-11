import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../format/letter_case.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';

/// The typographic primitives of the Ink & Light system: rules, the pivot
/// dot, small capitals, marginalia and drop caps. Pages are built from
/// these and from space — not from rounded cards.

/// A printed rule. [KaRule.hairline] between rows, [KaRule.section] above a
/// section, [KaRule.double] under a masthead (two lines, the lower one
/// finer), and [KaRule.dotted] — a rule that ends in the pivot dot — to
/// close a passage or mark "you are here".
class KaRule extends StatelessWidget {
  const KaRule({
    super.key,
    this.weight = KaRules.hairline,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  }) : _double = false,
       _dot = false;

  /// The finest rule, between list rows.
  const KaRule.hairline({
    super.key,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  }) : weight = KaRules.hairline,
       _double = false,
       _dot = false;

  /// A section rule (1pt, ink-coloured by default).
  const KaRule.section({
    super.key,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  }) : weight = KaRules.rule,
       _double = false,
       _dot = false;

  /// A double rule: a heavy line over a hairline.
  const KaRule.double({
    super.key,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  }) : weight = KaRules.heavy,
       _double = true,
       _dot = false;

  /// A hairline that ends in the pivot dot.
  const KaRule.dotted({
    super.key,
    this.color,
    this.indent = 0,
    this.endIndent = 0,
  }) : weight = KaRules.hairline,
       _double = false,
       _dot = true;

  final double weight;
  final Color? color;
  final double indent;
  final double endIndent;
  final bool _double;
  final bool _dot;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final c =
        color ??
        (weight >= KaRules.rule ? ka.ink.withValues(alpha: 0.85) : ka.hairline);
    final height = _double
        ? weight + KaRules.doubleGap + KaRules.hairline
        : _dot
        ? KaRules.dot
        : weight;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: indent, end: endIndent),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _RulePainter(
              color: c,
              weight: weight,
              isDouble: _double,
              dot: _dot ? ka.accent : null,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
      ),
    );
  }
}

class _RulePainter extends CustomPainter {
  _RulePainter({
    required this.color,
    required this.weight,
    required this.isDouble,
    required this.dot,
    required this.rtl,
  });

  final Color color;
  final double weight;
  final bool isDouble;
  final Color? dot;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    if (dot != null) {
      final r = KaRules.dot / 2;
      final y = size.height / 2;
      final end = rtl ? r : size.width - r;
      canvas.drawRect(
        Rect.fromLTRB(
          rtl ? r * 2 + 3 : 0,
          y - weight / 2,
          rtl ? size.width : size.width - r * 2 - 3,
          y + weight / 2,
        ),
        p,
      );
      canvas.drawCircle(Offset(end, y), r, Paint()..color = dot!);
      return;
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, weight), p);
    if (isDouble) {
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          weight + KaRules.doubleGap,
          size.width,
          KaRules.hairline,
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_RulePainter old) =>
      old.color != color ||
      old.weight != weight ||
      old.isDouble != isDouble ||
      old.dot != dot ||
      old.rtl != rtl;
}

/// The pivot dot: the red letter your eye fixes on in Speed mode, and the
/// brand's one mark. It signs titles, marks the current tab and the end of
/// a progress line, and is the loading pulse. Use it sparingly: one or two
/// per screen keep it special.
class KaPivotDot extends StatelessWidget {
  const KaPivotDot({
    super.key,
    this.size = KaRules.dot,
    this.color,
    this.hollow = false,
  });

  final double size;
  final Color? color;

  /// A ring instead of a disc (an idle marker that fills when active).
  final bool hollow;

  @override
  Widget build(BuildContext context) {
    final c = color ?? KaTheme.of(context).accent;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: hollow ? null : c,
            border: hollow
                ? Border.all(color: c, width: math.max(1, size * 0.18))
                : null,
          ),
        ),
      ),
    );
  }
}

/// Progress as a line that ends in the pivot dot: a hairline track, an ink
/// line over the part read, and the dot where you are. The one way the app
/// shows how far through something you are (books, chapters, goals).
class KaDotProgress extends StatelessWidget {
  const KaDotProgress({
    super.key,
    required this.value,
    this.color,
    this.track,
    this.thickness = 1.4,
    this.dot = KaRules.progressDot,
    this.onArt = false,
  });

  /// 0 – 1.
  final double value;

  /// The line over the part read; ink by default.
  final Color? color;

  /// The track; the hairline colour by default.
  final Color? track;
  final double thickness;

  /// The dot's diameter.
  final double dot;

  /// Drawn on a cover: light line on a dark track, so it reads on any art.
  final bool onArt;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final line =
        color ?? (onArt ? Colors.white.withValues(alpha: 0.92) : ka.ink);
    final t =
        track ?? (onArt ? Colors.black.withValues(alpha: 0.38) : ka.hairline);
    return ExcludeSemantics(
      child: SizedBox(
        height: dot,
        width: double.infinity,
        child: CustomPaint(
          painter: _DotProgressPainter(
            value: value.clamp(0.0, 1.0),
            line: line,
            track: t,
            dotColor: ka.accent,
            thickness: thickness,
            dot: dot,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
        ),
      ),
    );
  }
}

class _DotProgressPainter extends CustomPainter {
  _DotProgressPainter({
    required this.value,
    required this.line,
    required this.track,
    required this.dotColor,
    required this.thickness,
    required this.dot,
    required this.rtl,
  });

  final double value;
  final Color line;
  final Color track;
  final Color dotColor;
  final double thickness;
  final double dot;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final r = dot / 2;
    final y = size.height / 2;
    final usable = math.max(0.0, size.width - dot);
    double x(double f) => rtl ? size.width - r - usable * f : r + usable * f;
    final half = thickness / 2;
    canvas.drawRect(
      Rect.fromLTRB(0, y - half * 0.6, size.width, y + half * 0.6),
      Paint()..color = track,
    );
    final at = x(value);
    canvas.drawRect(
      Rect.fromLTRB(
        math.min(x(0) - r, at),
        y - half,
        math.max(x(0) - r, at),
        y + half,
      ),
      Paint()..color = line,
    );
    canvas.drawCircle(Offset(at, y), r, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(_DotProgressPainter old) =>
      old.value != value ||
      old.line != line ||
      old.track != track ||
      old.dotColor != dotColor ||
      old.thickness != thickness ||
      old.dot != dot ||
      old.rtl != rtl;
}

/// Loading: the pivot dot breathing, a faint ring spreading from it like
/// ink in water. Under reduce motion the dot holds still.
class KaDotPulse extends StatefulWidget {
  const KaDotPulse({super.key, this.size = 9, this.color, this.semanticLabel});

  final double size;
  final Color? color;

  /// Announced to screen readers ("Loading").
  final String? semanticLabel;

  @override
  State<KaDotPulse> createState() => _KaDotPulseState();
}

class _KaDotPulseState extends State<KaDotPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KaMotion.reduced(context)) {
      _c.stop();
      _c.value = 0.3;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? KaTheme.of(context).accent;
    final s = widget.size;
    return Semantics(
      label: widget.semanticLabel,
      child: SizedBox.square(
        dimension: s * 3.2,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(
            painter: _PulsePainter(t: _c.value, color: c, size: s),
          ),
        ),
      ),
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter({required this.t, required this.color, required this.size});

  final double t;
  final Color color;
  final double size;

  @override
  void paint(Canvas canvas, Size box) {
    final center = box.center(Offset.zero);
    final ring = Curves.easeOutCubic.transform(t);
    canvas.drawCircle(
      center,
      size / 2 + ring * size * 1.1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color.withValues(alpha: (1 - ring) * 0.55),
    );
    final breathe = 0.82 + 0.18 * math.sin(t * math.pi * 2).abs();
    canvas.drawCircle(center, size / 2 * breathe, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PulsePainter old) =>
      old.t != t || old.color != color || old.size != size;
}

/// The motion signature: something arrives by the pivot dot expanding into
/// it. The child is revealed through a circle that grows from [origin]
/// (and its opacity follows), once, when first built. Under reduce motion
/// it simply appears.
class KaDotReveal extends StatefulWidget {
  const KaDotReveal({
    super.key,
    required this.child,
    this.origin = Alignment.center,
    this.delay = Duration.zero,
    this.duration = KaMotion.page,
  });

  final Widget child;
  final Alignment origin;
  final Duration delay;
  final Duration duration;

  @override
  State<KaDotReveal> createState() => _KaDotRevealState();
}

class _KaDotRevealState extends State<KaDotReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (KaMotion.reduced(context)) {
      _c.value = 1;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = KaMotion.emphasized.transform(_c.value);
        if (t >= 1) return child!;
        return ClipPath(
          clipper: _CircleReveal(t, widget.origin),
          child: Opacity(opacity: (t * 1.6).clamp(0.0, 1.0), child: child),
        );
      },
    );
  }
}

class _CircleReveal extends CustomClipper<Path> {
  _CircleReveal(this.t, this.origin);

  final double t;
  final Alignment origin;

  @override
  Path getClip(Size size) {
    final c = origin.alongSize(size);
    final far = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((p) => (p - c).distance).reduce(math.max);
    final r = KaRules.dot / 2 + (far - KaRules.dot / 2) * t;
    return Path()..addOval(Rect.fromCircle(center: c, radius: r));
  }

  @override
  bool shouldReclip(_CircleReveal old) => old.t != t || old.origin != origin;
}

/// A label in true small capitals ("YOU LEFT OFF HERE", section labels):
/// the system's label voice. Optionally led by the pivot dot.
class KaSmallCaps extends StatelessWidget {
  const KaSmallCaps(
    this.text, {
    super.key,
    this.color,
    this.size = 13,
    this.dot = false,
    this.maxLines = 2,
    this.textAlign,
    this.header = false,
  });

  final String text;
  final Color? color;
  final double size;

  /// Lead with the pivot dot (the one label on a screen that matters most).
  final bool dot;
  final int maxLines;
  final TextAlign? textAlign;

  /// Announce as a heading.
  final bool header;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final label = Text(
      // Capitals for the app language first (Turkish İ), then set as
      // small capitals by the font.
      context.upper(text),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: ka.smallCaps(size: size, color: color),
    );
    final Widget body = dot
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KaPivotDot(size: 6),
              const SizedBox(width: KaSpace.s),
              Flexible(child: label),
            ],
          )
        : label;
    return header ? Semantics(header: true, child: body) : body;
  }
}

/// Marginalia: a short secondary note set in italic serif, with a hairline
/// tick before it, the way a reader pencils a note beside the text. Use it
/// for facts that support the main line (pages left, "last opened in
/// March") — never for actions.
class KaMarginNote extends StatelessWidget {
  const KaMarginNote(
    this.text, {
    super.key,
    this.tick = true,
    this.textAlign,
    this.maxLines,
  });

  final String text;

  /// Lead with a short rule.
  final bool tick;
  final TextAlign? textAlign;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final note = Text(
      text,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: ka.marginNote,
    );
    if (!tick) return note;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 14,
            height: KaRules.hairline * 1.4,
            color: ka.inkFaint,
          ),
        ),
        const SizedBox(width: KaSpace.s),
        Flexible(child: note),
      ],
    );
  }
}

/// A paragraph opened with a drop cap: the first letter set large in the
/// display face over two or three lines, the rest flowing beside and under
/// it. For the opening of an editorial passage (an empty state's story, an
/// About text); never for interface labels.
///
/// It measures itself while laying out, so don't put it inside an
/// intrinsic-size parent (IntrinsicHeight, SliverFillRemaining without a
/// scroll body); give it a plain width instead.
class KaDropCap extends StatelessWidget {
  const KaDropCap({
    super.key,
    required this.text,
    this.style,
    this.lines = 2,
    this.capColor,
  });

  final String text;
  final TextStyle? style;

  /// How many lines the cap spans.
  final int lines;
  final Color? capColor;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final body = style ?? ka.serif(size: 16);
    final trimmed = text.trimLeft();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final first = String.fromCharCode(trimmed.runes.first);
    final rest = trimmed.substring(first.length);
    final scaler = MediaQuery.textScalerOf(context);
    final bodySize = scaler.scale(body.fontSize ?? 16);
    final lineH = bodySize * (body.height ?? 1.4);
    // A real drop cap: its capital runs from the cap height of the first
    // line down to the baseline of the last line it spans (capitals are
    // about 0.7 em tall in the display face).
    final capStyle = ka
        .display(
          size: ((lines - 1) * lineH) / 0.7 + bodySize,
          weight: FontWeight.w500,
        )
        .copyWith(height: 1, color: capColor ?? ka.accent);
    final dir = Directionality.of(context);
    return Semantics(
      label: trimmed,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, c) {
          final cap = TextPainter(
            text: TextSpan(text: first, style: capStyle),
            textDirection: dir,
            textScaler: TextScaler.noScaling,
          )..layout();
          // Tight to the letter, as in print: a hair of space, not a gap.
          final gap = (capStyle.fontSize ?? 40) * 0.06;
          final besideW = math.max(40.0, c.maxWidth - cap.width - gap);
          // Where the lines beside the cap end: the rest flows full width.
          final beside = TextPainter(
            text: TextSpan(text: rest, style: body),
            textDirection: dir,
            textScaler: scaler,
            maxLines: lines,
          )..layout(maxWidth: besideW);
          final cut = beside
              .getPositionForOffset(Offset(besideW, beside.height - 1))
              .offset
              .clamp(0, rest.length);
          var split = cut;
          // Break at a space so no word is cut between the two blocks.
          if (split < rest.length) {
            final space = rest.lastIndexOf(' ', split);
            if (space > 0) split = space;
          }
          final head = rest.substring(0, split);
          // Sit the capital on the baseline of the last line it spans.
          final metrics = beside.computeLineMetrics();
          final lastBaseline = metrics.isEmpty
              ? lineH
              : metrics[math.min(lines, metrics.length) - 1].baseline;
          final capBaseline = cap.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          final capTop = lastBaseline - capBaseline;
          final tail = rest.substring(split).trimLeft();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Transform.translate(
                    offset: Offset(0, capTop),
                    child: Text(
                      first,
                      textScaler: TextScaler.noScaling,
                      style: capStyle,
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(child: Text(head, style: body)),
                ],
              ),
              if (tail.isNotEmpty) Text(tail, style: body),
            ],
          );
        },
      ),
    );
  }
}
