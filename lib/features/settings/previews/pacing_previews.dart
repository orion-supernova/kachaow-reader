import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/ka_style.dart';
import '../../../core/theme/ka_pigments.dart';
import '../../../engine/pacing.dart';
import '../../../ingestion/enrichment/orp_calculator.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/token.dart';
import '../../reader/orp_word_painter.dart';
import 'mode_previews.dart';
import 'preview_clock.dart';
import 'preview_paint.dart';

/// What a pacing preview points at.
enum PacingFocus { all, punctuation, tricky, common }

/// Why a word stays longer (or shorter) than the base beat.
enum PaceKind { plain, punctuation, long, name, common }

/// The main reason the engine stretches or shrinks [t].
PaceKind paceKindOf(Token t) {
  if (t.isSentenceEnd || t.isClauseEnd) return PaceKind.punctuation;
  if (t.isProperNoun || t.isNumber) return PaceKind.name;
  if (lengthMultiplier(t.text) > 1) return PaceKind.long;
  if (t.isFrequent) return PaceKind.common;
  return PaceKind.plain;
}

/// The hue each pacing reason wears, in every preview and legend.
Color paceKindColor(PaceKind k, Color accent) => switch (k) {
  PaceKind.punctuation => accent,
  PaceKind.long => KaPigments.blue,
  PaceKind.name => KaPigments.sea,
  PaceKind.common => KaPigments.ochre,
  PaceKind.plain => accent,
};

bool _inFocus(PaceKind k, PacingFocus f) => switch (f) {
  PacingFocus.all => k != PaceKind.plain,
  PacingFocus.punctuation => k == PaceKind.punctuation,
  PacingFocus.tricky => k == PaceKind.long || k == PaceKind.name,
  PacingFocus.common => k == PaceKind.common,
};

/// The pacing knobs at work: the flashed word on top, and beneath it a
/// tape of the sentence where every word's bar is as long as the word
/// stays on screen. Pauses after punctuation, long words and names show
/// up as longer, coloured bars; common words as shorter ones. The tape
/// runs at the target speed and redraws as the knobs move.
class PacingTapePreview extends StatefulWidget {
  const PacingTapePreview({
    super.key,
    required this.settings,
    this.focus = PacingFocus.all,
    this.pacing = true,
    this.showLegend = true,
  });

  final AppSettings settings;
  final PacingFocus focus;

  /// Off: every word the same length (for the demo's comparison).
  final bool pacing;
  final bool showLegend;

  @override
  State<PacingTapePreview> createState() => _PacingTapePreviewState();
}

class _PacingTapePreviewState extends State<PacingTapePreview> {
  List<TextPainter> _labels = const [];
  Object? _labelsKey;

  @override
  void dispose() {
    for (final l in _labels) {
      l.dispose();
    }
    super.dispose();
  }

  List<TextPainter> _labelsFor(List<Token> tokens, PreviewLook look) {
    final key = (tokens, look);
    if (key == _labelsKey) return _labels;
    for (final l in _labels) {
      l.dispose();
    }
    _labelsKey = key;
    return _labels = [
      for (final t in tokens)
        TextPainter(
          text: TextSpan(text: t.text, style: look.text(12, height: 1)),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final s = widget.settings;
    final look = PreviewLook(s);
    final tokens = PreviewText.tokens(l10n.pv3PacingSample);
    final schedule = StreamSchedule(
      tokens,
      settings: s,
      wpm: s.targetWpm.toDouble(),
      pacing: widget.pacing,
      gapMs: 900,
    );
    final labels = _labelsFor(tokens, look);
    final calc = PacingCalculator(s);
    final mults = [
      for (final t in tokens) widget.pacing ? calc.multiplierFor(t) : 1.0,
    ];
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: PreviewLoop(
          stillAt: 2.0,
          builder: (context, time) => Column(
            children: [
              Expanded(
                child: RsvpWord(
                  time: time,
                  schedule: schedule,
                  settings: s,
                  look: look,
                ),
              ),
              SizedBox(
                height: 44,
                child: CustomPaint(
                  size: const Size(double.infinity, 44),
                  painter: _TapePainter(
                    time: time,
                    schedule: schedule,
                    mults: mults,
                    labels: labels,
                    look: look,
                    focus: widget.focus,
                    wpm: s.targetWpm.toDouble(),
                  ),
                ),
              ),
              if (widget.showLegend)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 9),
                  child: _Legend(look: look, focus: widget.focus, l10n: l10n),
                )
              else
                const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// The flashed word of a [StreamSchedule], repainting only when the word
/// changes.
class RsvpWord extends StatefulWidget {
  const RsvpWord({
    super.key,
    required this.time,
    required this.schedule,
    required this.settings,
    required this.look,
    this.maxSize = 26,
    this.axisFraction = 0.42,
  });

  final PreviewTime time;
  final StreamSchedule schedule;
  final AppSettings settings;
  final PreviewLook look;
  final double maxSize;
  final double axisFraction;

  @override
  State<RsvpWord> createState() => _RsvpWordState();
}

class _RsvpWordState extends State<RsvpWord> {
  late DerivedFrame<int> _frame = _make();

  DerivedFrame<int> _make() => DerivedFrame<int>(
    widget.time,
    (t) => widget.schedule.indexAt(t.playhead),
  );

  @override
  void didUpdateWidget(RsvpWord old) {
    super.didUpdateWidget(old);
    if (old.schedule != widget.schedule || old.time != widget.time) {
      _frame.dispose();
      _frame = _make();
    }
  }

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final s = widget.settings.copyWith(
          readingFontSize: math.min(widget.maxSize, c.maxHeight * 0.36),
          crosshairs: false,
        );
        return ListenableBuilder(
          listenable: _frame,
          builder: (context, _) => CustomPaint(
            size: Size(c.maxWidth, c.maxHeight),
            painter: OrpWordPainter(
              token: _frame.value < 0
                  ? null
                  : widget.schedule.tokens[_frame.value],
              settings: s,
              ka: widget.look.page,
              axisFraction: widget.axisFraction,
            ),
          ),
        );
      },
    );
  }
}

class _TapePainter extends CustomPainter {
  _TapePainter({
    required this.time,
    required this.schedule,
    required this.mults,
    required this.labels,
    required this.look,
    required this.focus,
    required this.wpm,
  }) : super(repaint: time);

  final PreviewTime time;
  final double wpm;
  final StreamSchedule schedule;
  final List<double> mults;
  final List<TextPainter> labels;
  final PreviewLook look;
  final PacingFocus focus;

  /// Width of one base beat on the tape.
  static const unit = 58.0;

  @override
  void paint(Canvas canvas, Size size) {
    final tokens = schedule.tokens;
    final n = tokens.length;
    // Slot edges in tape space: widths ∝ time on screen.
    final xs = <double>[0];
    for (final m in mults) {
      xs.add(xs.last + unit * m);
    }
    final base = PacingCalculator.baseMillis(wpm);
    final gapW = schedule.gapMs / base * unit;
    final period = xs.last + gapW;
    final ms = (time.playhead * 1000) % schedule.total;
    final head = ms / base * unit;
    final headX = size.width * 0.3;

    final barY = 27.0;
    const barH = 5.0;
    final neutral = look.ink.withValues(alpha: look.dark ? 0.2 : 0.13);
    final current = schedule.indexAt(time.playhead);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var rep = -1; rep <= 1; rep++) {
      final shift = headX - head + rep * period;
      if (shift + period < 0 || shift > size.width) continue;
      for (var i = 0; i < n; i++) {
        final x0 = shift + xs[i];
        final x1 = shift + xs[i + 1];
        if (x1 < -20 || x0 > size.width + 20) continue;
        final m = mults[i];
        final kind = paceKindOf(tokens[i]);
        final lit = _inFocus(kind, focus) && m != 1;
        final hue = paceKindColor(kind, look.accent);
        // The base beat, then the stretch in the reason's colour.
        final baseEnd = x0 + unit * math.min(1.0, m);
        final rBase = RRect.fromLTRBR(
          x0 + 1.5,
          barY,
          math.max(x0 + 3, baseEnd - (m > 1 ? 0 : 1.5)),
          barY + barH,
          const Radius.circular(2.5),
        );
        canvas.drawRRect(
          rBase,
          Paint()..color = m < 1 && lit ? hue.withValues(alpha: 0.75) : neutral,
        );
        if (m > 1) {
          final rx = RRect.fromLTRBR(
            baseEnd,
            barY,
            x1 - 1.5,
            barY + barH,
            const Radius.circular(2.5),
          );
          canvas.drawRRect(
            rx,
            Paint()..color = lit ? hue : neutral.withValues(alpha: 0.6),
          );
          if (lit && kind == PaceKind.punctuation) {
            // A pause mark: two short bars.
            final cx = (baseEnd + x1) / 2;
            final p = Paint()
              ..color = hue
              ..strokeWidth = 1.6
              ..strokeCap = StrokeCap.round;
            canvas.drawLine(
              Offset(cx - 2.2, barY + barH + 4),
              Offset(cx - 2.2, barY + barH + 9),
              p,
            );
            canvas.drawLine(
              Offset(cx + 2.2, barY + barH + 4),
              Offset(cx + 2.2, barY + barH + 9),
              p,
            );
          }
        }
        // The word above its bar.
        final label = labels[i];
        final alpha = i == current ? 1.0 : 0.42;
        canvas.saveLayer(
          Rect.fromLTWH(x0, 4, label.width + 2, label.height + 2),
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
        label.paint(canvas, Offset(x0 + 2, 7));
        canvas.restore();
      }
    }
    canvas.restore();

    // The playhead.
    final head2 = Paint()
      ..color = look.accent
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(headX, barY - 4),
      Offset(headX, barY + barH + 4),
      head2,
    );
    canvas.drawCircle(Offset(headX, barY - 5), 2.4, head2);
    // Fade the tape's ends into the paper.
    for (final (x, w, flip) in [
      (0.0, 22.0, false),
      (size.width - 22, 22.0, true),
    ]) {
      final r = Rect.fromLTWH(x, 0, w, size.height);
      canvas.drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
            colors: flip
                ? [look.paper.withValues(alpha: 0), look.paper]
                : [look.paper, look.paper.withValues(alpha: 0)],
          ).createShader(r),
      );
    }
  }

  @override
  bool shouldRepaint(_TapePainter old) =>
      old.schedule != schedule ||
      old.labels != labels ||
      old.look != look ||
      old.focus != focus;
}

class _Legend extends StatelessWidget {
  const _Legend({required this.look, required this.focus, required this.l10n});

  final PreviewLook look;
  final PacingFocus focus;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final items = [
      (PaceKind.punctuation, l10n.pv3LegendPause),
      (PaceKind.long, l10n.pv3LegendLong),
      (PaceKind.name, l10n.pv3LegendName),
      (PaceKind.common, l10n.pv3LegendCommon),
    ];
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, (k, label)) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Opacity(
              opacity: _inFocus(k, focus) ? 1 : 0.4,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 4,
                    decoration: BoxDecoration(
                      color: paceKindColor(k, look.accent),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: look.ink.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Focus point
// ---------------------------------------------------------------------------

/// Words of different lengths taking turns on the focus line, each pinned
/// on its pivot letter — so the position slider's effect is plain.
class FocusPointPreview extends StatelessWidget {
  const FocusPointPreview({
    super.key,
    required this.settings,
    this.maxSize = 30,
    this.playing = true,
  });

  final AppSettings settings;
  final double maxSize;

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  static const _hold = 1.2;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final look = PreviewLook(settings);
    final tokens = PreviewText.tokens(l10n.pv3FocusWords);
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: PreviewLoop(
          stillAt: 0.5,
          playing: playing,
          builder: (context, time) => LayoutBuilder(
            builder: (context, c) {
              final s = settings.copyWith(
                readingFontSize: math.min(maxSize, c.maxHeight * 0.3),
                crosshairs: true,
              );
              return _FocusWord(
                time: time,
                tokens: tokens,
                settings: s,
                look: look,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FocusWord extends StatefulWidget {
  const _FocusWord({
    required this.time,
    required this.tokens,
    required this.settings,
    required this.look,
  });

  final PreviewTime time;
  final List<Token> tokens;
  final AppSettings settings;
  final PreviewLook look;

  @override
  State<_FocusWord> createState() => _FocusWordState();
}

class _FocusWordState extends State<_FocusWord> {
  late final DerivedFrame<int> _frame = DerivedFrame<int>(
    widget.time,
    (t) =>
        (t.playhead / FocusPointPreview._hold).floor() % widget.tokens.length,
  );

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _frame,
    builder: (context, _) => CustomPaint(
      size: Size.infinite,
      painter: OrpWordPainter(
        token: widget.tokens[_frame.value],
        settings: widget.settings,
        ka: widget.look.page,
        axisFraction: 0.5,
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Bionic reading
// ---------------------------------------------------------------------------

/// The same line with bionic reading off and on, side by side, at the
/// chosen strength.
class BionicPreview extends StatelessWidget {
  const BionicPreview({super.key, required this.settings, this.fontSize = 14});

  final AppSettings settings;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final look = PreviewLook(settings);
    final tokens = PreviewText.tokens(l10n.pv3BionicSample);
    Widget half(String label, bool on) => Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.labelCase(label),
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: on ? look.accent : look.ink.withValues(alpha: 0.45),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ClipRect(
                child: Text.rich(
                  TextSpan(
                    children: [
                      for (final t in tokens)
                        ...bionicSpans(t, look, on, fontSize),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            half(l10n.off, false),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(vertical: 12),
              color: look.ink.withValues(alpha: 0.1),
            ),
            half(l10n.pv3On, true),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> bionicSpans(
    Token t,
    PreviewLook look,
    bool on,
    double size,
  ) {
    final light = look.text(size, height: 1.45);
    if (!on) return [TextSpan(text: '${t.text} ', style: light)];
    final end = bionicBoldEndFor(
      t.text,
      intensity: settings.bionicIntensity,
      isFrequent: t.isFrequent,
    ).clamp(0, t.text.length);
    return [
      TextSpan(
        text: t.text.substring(0, end),
        style: look.text(size, weight: FontWeight.w700, height: 1.45),
      ),
      TextSpan(text: '${t.text.substring(end)} ', style: light),
    ];
  }
}
