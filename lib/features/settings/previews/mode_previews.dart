import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../engine/pacing.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/token.dart';
import '../../reader/orp_word_painter.dart';
import '../../reader/reader_chrome.dart' show ReaderSurface;
import 'page_turn_previews.dart';
import 'preview_clock.dart';
import 'preview_paint.dart';

/// Tiny looping pictures of the four ways to read — Read, Listen, Guided
/// and Ka-Chaow — drawn with the reader's own painters and the current
/// settings (speed, focus point, bionic, page theme, font).
class ModePreview extends StatelessWidget {
  const ModePreview({
    super.key,
    required this.surface,
    required this.settings,
    this.flashStyle,
    this.playing = true,
  });

  final ReaderSurface surface;
  final AppSettings settings;

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  /// For Ka-Chaow: word or sentence (defaults to the stored style).
  final KaChaowStyle? flashStyle;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    return switch (surface) {
      ReaderSurface.read => PageTurnPreview(
        style: s.pageTurnStyle,
        settings: s,
        pagePadding: 5,
        playing: playing,
      ),
      ReaderSurface.listen => FlowPreview(
        settings: s,
        listen: true,
        playing: playing,
      ),
      ReaderSurface.guided => FlowPreview(
        settings: s,
        listen: false,
        playing: playing,
      ),
      ReaderSurface.kaChaow =>
        (flashStyle ?? s.kaChaowStyle) == KaChaowStyle.sentence
            ? SentenceFlashPreview(settings: s, playing: playing)
            : RsvpPreview(settings: s, playing: playing),
    };
  }
}

// ---------------------------------------------------------------------------
// Timing
// ---------------------------------------------------------------------------

/// When each token of a looping stream starts, at a speed, with the
/// engine's own pacing — so a preview flashes words exactly as long as the
/// reader would.
class StreamSchedule {
  StreamSchedule(
    this.tokens, {
    required AppSettings settings,
    required double wpm,
    this.gapMs = 450,
    bool pacing = true,
  }) {
    final calc = PacingCalculator(settings);
    var at = 0.0;
    for (final t in tokens) {
      starts.add(at);
      at += pacing
          ? calc.durationMillis(t, wpm)
          : PacingCalculator.baseMillis(wpm);
    }
    starts.add(at);
    total = at + gapMs;
  }

  final List<Token> tokens;
  final double gapMs;

  /// Start of each token (ms), plus the end of the last.
  final List<double> starts = [];
  late final double total;

  /// The token showing [seconds] into the loop; -1 during the gap.
  int indexAt(double seconds) {
    final ms = (seconds * 1000) % total;
    if (ms >= starts.last) return -1;
    var lo = 0, hi = tokens.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= ms) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Where [seconds] sits inside its token, 0…1.
  double fractionAt(double seconds, int index) {
    if (index < 0) return 0;
    final ms = (seconds * 1000) % total;
    final a = starts[index], b = starts[index + 1];
    return ((ms - a) / (b - a)).clamp(0.0, 1.0);
  }
}

/// A value derived from a [PreviewTime] that only notifies when it
/// changes — so a word preview repaints when the word changes, not every
/// frame.
class DerivedFrame<T> extends ChangeNotifier {
  DerivedFrame(this.time, this.compute) {
    _value = compute(time);
    time.addListener(_update);
  }

  final PreviewTime time;
  final T Function(PreviewTime) compute;
  late T _value;

  T get value => _value;

  void _update() {
    final v = compute(time);
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }

  @override
  void dispose() {
    time.removeListener(_update);
    super.dispose();
  }
}

/// Builds a [DerivedFrame] for the lifetime of the widget.
class _Derived<T> extends StatefulWidget {
  const _Derived({
    required this.time,
    required this.compute,
    required this.builder,
    this.deps,
  });

  final PreviewTime time;
  final T Function(PreviewTime) compute;
  final Widget Function(BuildContext, DerivedFrame<T>) builder;

  /// Rebuild the derived value when these change.
  final Object? deps;

  @override
  State<_Derived<T>> createState() => _DerivedState<T>();
}

class _DerivedState<T> extends State<_Derived<T>> {
  late DerivedFrame<T> _frame = DerivedFrame<T>(widget.time, widget.compute);

  @override
  void didUpdateWidget(_Derived<T> old) {
    super.didUpdateWidget(old);
    if (old.deps != widget.deps || old.time != widget.time) {
      _frame.dispose();
      _frame = DerivedFrame<T>(widget.time, widget.compute);
    }
  }

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _frame);
}

// ---------------------------------------------------------------------------
// The reader's paper
// ---------------------------------------------------------------------------

/// A preview's reading surface: the page theme's paper, filling the stage.
class PreviewPaper extends StatelessWidget {
  const PreviewPaper({super.key, required this.look, required this.child});

  final PreviewLook look;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: look.paper, child: child);
}

// ---------------------------------------------------------------------------
// Ka-Chaow · Word
// ---------------------------------------------------------------------------

/// Words flashing one at a time on the focus line at the reader's speed,
/// the pivot letter in red — painted by the reader's [OrpWordPainter].
class RsvpPreview extends StatelessWidget {
  const RsvpPreview({
    super.key,
    required this.settings,
    this.wpm,
    this.text,
    this.pacing = true,
    this.maxWordSize = 30,
    this.showSpeed = false,
    this.crosshairs,
    this.playing = true,
  });

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  final AppSettings settings;

  /// Speed; defaults to the target speed.
  final double? wpm;

  /// What to flash; defaults to the sample passage.
  final String? text;

  /// Apply the pacing pauses (off = every word the same length).
  final bool pacing;

  final double maxWordSize;

  /// Print the speed in a corner.
  final bool showSpeed;

  /// Overrides the crosshairs setting.
  final bool? crosshairs;

  @override
  Widget build(BuildContext context) {
    final look = PreviewLook(settings);
    final l10n = AppLocalizations.of(context)!;
    final tokens = PreviewText.tokens(text ?? l10n.pv3RsvpSample);
    final speed = wpm ?? settings.targetWpm.toDouble();
    final schedule = StreamSchedule(
      tokens,
      settings: settings,
      wpm: speed,
      pacing: pacing,
    );
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: PreviewLoop(
          stillAt: _restAt(schedule),
          playing: playing,
          builder: (context, time) => _Derived<int>(
            time: time,
            deps: (schedule.total, settings, text),
            compute: (t) => schedule.indexAt(t.playhead),
            builder: (context, frame) => LayoutBuilder(
              builder: (context, c) {
                final size = math.min(maxWordSize, c.maxHeight * 0.3);
                final s = settings.copyWith(
                  readingFontSize: size,
                  crosshairs: crosshairs,
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ListenableBuilder(
                      listenable: frame,
                      builder: (context, _) => CustomPaint(
                        painter: OrpWordPainter(
                          token: frame.value < 0
                              ? null
                              : tokens[frame.value],
                          settings: s,
                          ka: look.page,
                          axisFraction: 0.42,
                        ),
                      ),
                    ),
                    if (showSpeed)
                      Positioned(
                        left: 12,
                        top: 9,
                        child: Text(
                          '${speed.round()} ${l10n.wpm}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: look.ink.withValues(alpha: 0.45),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a resting word preview stops: midway through the first word with
/// some body to it (a pivot letter worth showing), not on "a" or "the".
double _restAt(StreamSchedule schedule) {
  final tokens = schedule.tokens;
  for (var i = 0; i < tokens.length; i++) {
    final letters = tokens[i].text.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    if (letters.length >= 5) {
      return (schedule.starts[i] + schedule.starts[i + 1]) / 2000;
    }
  }
  return 1.0;
}

// ---------------------------------------------------------------------------
// Ka-Chaow · Sentence
// ---------------------------------------------------------------------------

/// A whole sentence at a time, the word under the pace lit, as the
/// sentence flash does it.
class SentenceFlashPreview extends StatelessWidget {
  const SentenceFlashPreview({
    super.key,
    required this.settings,
    this.playing = true,
  });

  final AppSettings settings;

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final look = PreviewLook(settings);
    final l10n = AppLocalizations.of(context)!;
    final tokens = PreviewText.tokens(l10n.pv3RsvpSample);
    final schedule = StreamSchedule(
      tokens,
      settings: settings,
      wpm: settings.targetWpm.toDouble(),
    );
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: PreviewLoop(
          stillAt: 1.6,
          playing: playing,
          builder: (context, time) => _Derived<int>(
            time: time,
            deps: (schedule.total, settings),
            compute: (t) => schedule.indexAt(t.playhead),
            builder: (context, frame) => LayoutBuilder(
              builder: (context, c) => ListenableBuilder(
                listenable: frame,
                builder: (context, _) {
                  final i = frame.value;
                  if (i < 0) return const SizedBox.expand();
                  final sentence = tokens[i].sentenceIndex;
                  final fs = (c.maxHeight * 0.13).clamp(10.0, 17.0);
                  final base = look.text(
                    fs,
                    color: look.ink.withValues(alpha: 0.38),
                    height: 1.4,
                  );
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            for (final (j, t) in tokens.indexed)
                              if (t.sentenceIndex == sentence)
                                TextSpan(
                                  text: '${t.text} ',
                                  style: j == i
                                      ? base.copyWith(color: look.accent)
                                      : j < i
                                      ? base.copyWith(color: look.ink)
                                      : base,
                                ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.fade,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Guided / Listen
// ---------------------------------------------------------------------------

/// A paragraph with the pace travelling through it. Guided: a soft
/// highlight glides from word to word (or sentence to sentence). Listen:
/// each word lights up as it is spoken, over a little waveform.
class FlowPreview extends StatelessWidget {
  const FlowPreview({
    super.key,
    required this.settings,
    required this.listen,
    this.fontSize,
    this.playing = true,
  });

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  final AppSettings settings;
  final bool listen;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final look = PreviewLook(settings);
    final l10n = AppLocalizations.of(context)!;
    final text = '${l10n.ty3SampleText1} ${l10n.ty3SampleText2}';
    final tokens = PreviewText.tokens(text);
    // Speech runs at a speaking pace; Guided follows the reading speed.
    final wpm = listen
        ? settings.targetWpm.clamp(140, 220).toDouble()
        : settings.targetWpm.toDouble();
    final schedule = StreamSchedule(
      tokens,
      settings: settings,
      wpm: wpm,
      gapMs: 900,
    );
    return ExcludeSemantics(
      child: PreviewPaper(
        look: look,
        child: PreviewLoop(
          stillAt: 2.2,
          playing: playing,
          builder: (context, time) => LayoutBuilder(
            builder: (context, c) => CustomPaint(
              size: Size(c.maxWidth, c.maxHeight),
              painter: _FlowPainter(
                time: time,
                layout: _FlowLayout.of(
                  text,
                  tokens,
                  look,
                  c.maxWidth,
                  fontSize ?? (c.maxWidth * 0.062).clamp(9.0, 14.0),
                  waveRoom: listen,
                ),
                schedule: schedule,
                look: look,
                listen: listen,
                sentences:
                    !listen &&
                    settings.bookGranularity == HighlightGranularity.sentence,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The laid-out paragraph and each token's boxes, cached per width/look.
class _FlowLayout {
  _FlowLayout._(this.painter, this.boxes, this.padding, this.waveRoom);

  final TextPainter painter;

  /// Each token's line boxes (a word never wraps, so one box per token).
  final List<Rect> boxes;
  final EdgeInsets padding;
  final bool waveRoom;

  static final Map<Object, _FlowLayout> _cache = {};

  static _FlowLayout of(
    String text,
    List<Token> tokens,
    PreviewLook look,
    double width,
    double fontSize, {
    required bool waveRoom,
  }) {
    final key = (text, look, width, fontSize, waveRoom);
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 24) {
      for (final l in _cache.values) {
        l.painter.dispose();
      }
      _cache.clear();
    }
    final pad = EdgeInsets.fromLTRB(
      width * 0.08,
      fontSize * 0.9,
      width * 0.08,
      0,
    );
    final tp = TextPainter(
      text: TextSpan(text: text, style: look.text(fontSize, height: 1.5)),
      textDirection: TextDirection.ltr,
      textAlign: look.settings.bookJustify ? TextAlign.justify : TextAlign.left,
    )..layout(maxWidth: width - pad.horizontal);
    final boxes = <Rect>[];
    var from = 0;
    for (final t in tokens) {
      final at = text.indexOf(t.text, from);
      if (at < 0) {
        boxes.add(boxes.isEmpty ? Rect.zero : boxes.last);
        continue;
      }
      from = at + t.text.length;
      final b = tp.getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: from),
      );
      boxes.add(
        b.isEmpty
            ? Rect.zero
            : b.map((e) => e.toRect()).reduce((a, c) => a.expandToInclude(c)),
      );
    }
    return _cache[key] = _FlowLayout._(tp, boxes, pad, waveRoom);
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.time,
    required this.layout,
    required this.schedule,
    required this.look,
    required this.listen,
    required this.sentences,
  }) : super(repaint: time);

  final PreviewTime time;
  final _FlowLayout layout;
  final StreamSchedule schedule;
  final PreviewLook look;
  final bool listen;
  final bool sentences;

  @override
  void paint(Canvas canvas, Size size) {
    final i = schedule.indexAt(time.playhead);
    final f = schedule.fractionAt(time.playhead, i);
    final tokens = schedule.tokens;
    final boxes = layout.boxes;
    final pad = layout.padding;
    final waveH = listen ? 26.0 : 0.0;
    final viewH = size.height - waveH;

    // Keep the current line about a third of the way down.
    final focus = i < 0 ? boxes.first : boxes[i];
    final maxScroll = math.max(
      0.0,
      layout.painter.height + pad.top + 8 - viewH,
    );
    final scroll = (focus.top + pad.top - viewH * 0.32).clamp(0.0, maxScroll);

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, viewH));
    canvas.translate(pad.left, pad.top - scroll);

    if (i >= 0 && !listen) {
      // The guide: a soft pill gliding from the last word to this one.
      Rect target;
      if (sentences) {
        final s = tokens[i].sentenceIndex;
        final rects = [
          for (final (j, t) in tokens.indexed)
            if (t.sentenceIndex == s) boxes[j],
        ];
        _paintLines(canvas, rects);
      } else {
        target = boxes[i];
        final prev = i > 0 ? boxes[i - 1] : target;
        final k = Curves.easeOutCubic.transform((f * 2.2).clamp(0.0, 1.0));
        final sameLine = (prev.top - target.top).abs() < 2;
        final r = sameLine ? Rect.lerp(prev, target, k)! : target;
        _paintPill(canvas, r);
      }
    }

    if (listen) {
      // Spoken words in full ink, the one being said in the accent, the
      // rest waiting in a soft grey.
      canvas.saveLayer(null, Paint());
      layout.painter.paint(canvas, Offset.zero);
      final fade = Paint()
        ..blendMode = BlendMode.srcATop
        ..color = look.paper.withValues(alpha: 0.6);
      for (var j = math.max(0, i + 1); j < boxes.length; j++) {
        canvas.drawRect(boxes[j].inflate(1.5), fade);
      }
      if (i < 0) {
        canvas.drawRect(Offset.zero & layout.painter.size, fade);
      } else {
        canvas.drawRect(
          boxes[i].inflate(1),
          Paint()
            ..blendMode = BlendMode.srcATop
            ..color = look.accent,
        );
      }
      canvas.restore();
    } else {
      layout.painter.paint(canvas, Offset.zero);
    }
    canvas.restore();

    // Soft fades where the text runs out of the window.
    for (final (top, h) in [(0.0, 12.0), (viewH - 10, 10.0)]) {
      final r = Rect.fromLTWH(0, top, size.width, h);
      canvas.drawRect(
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: top == 0
                ? [look.paper, look.paper.withValues(alpha: 0)]
                : [look.paper.withValues(alpha: 0), look.paper],
          ).createShader(r),
      );
    }

    if (listen) _paintWave(canvas, size, i, f);
  }

  void _paintPill(Canvas canvas, Rect r) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(r.inflate(2.2), const Radius.circular(4)),
      Paint()..color = look.accent.withValues(alpha: look.dark ? 0.3 : 0.18),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(r.left, r.bottom + 1.2, r.width, 1.6),
        const Radius.circular(1),
      ),
      Paint()..color = look.accent,
    );
  }

  void _paintLines(Canvas canvas, List<Rect> rects) {
    // Merge a sentence's word boxes into one band per line.
    final lines = <Rect>[];
    for (final r in rects) {
      if (lines.isNotEmpty && (lines.last.top - r.top).abs() < 2) {
        lines[lines.length - 1] = lines.last.expandToInclude(r);
      } else {
        lines.add(r);
      }
    }
    final p = Paint()
      ..color = look.accent.withValues(alpha: look.dark ? 0.26 : 0.15);
    for (final l in lines) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(l.inflate(2), const Radius.circular(4)),
        p,
      );
    }
  }

  void _paintWave(Canvas canvas, Size size, int i, double f) {
    const bars = 23;
    const barW = 2.4;
    const gap = 2.6;
    final width = bars * barW + (bars - 1) * gap;
    final cx = size.width / 2;
    final base = size.height - 13;
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, base),
        width: width + 24,
        height: 20,
      ),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      pill,
      Paint()..color = look.ink.withValues(alpha: look.dark ? 0.1 : 0.06),
    );
    // Loud mid-word, quiet between words and in the pause at the end.
    final speaking = i < 0 ? 0.0 : math.sin(math.pi * f).clamp(0.25, 1.0);
    final t = time.playhead;
    final paint = Paint()
      ..color = look.accent
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barW;
    for (var b = 0; b < bars; b++) {
      final x = cx - width / 2 + b * (barW + gap) + barW / 2;
      final env = math.sin(math.pi * (b + 0.5) / bars);
      final wobble =
          0.55 +
          0.45 * math.sin(t * 9.0 + b * 1.7) * math.cos(t * 5.3 + b * 0.6);
      final h = 2 + 11 * env * wobble.abs() * speaking;
      canvas.drawLine(
        Offset(x, base - h / 2),
        Offset(x, base + h / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.layout != layout ||
      old.schedule != schedule ||
      old.look != look ||
      old.listen != listen ||
      old.sentences != sentences;
}
