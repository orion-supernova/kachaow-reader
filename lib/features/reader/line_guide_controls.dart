import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import 'book_typography.dart';
import 'line_guide.dart';
import 'line_guide_menu.dart';
import 'page_readout.dart';
import 'reader_sheet_kit.dart';

/// Applies a settings change. [burst] marks one value of a slider drag
/// (the settings screen folds a drag into one undo step).
typedef SettingsUpdate =
    void Function(AppSettings Function(AppSettings) change, {bool burst});

/// The Line Guide's settings, shared by the reader's Themes & Settings
/// sheet and Settings › Pages: a live preview, the style as four drawn
/// tiles, colour swatches, the lines in the band, strength and
/// auto-advance up front; edges, padding, pace, page-turn placement,
/// gestures and the keyboard shortcuts behind "More options".
class LineGuideControls extends StatefulWidget {
  const LineGuideControls({
    super.key,
    required this.settings,
    required this.onChanged,
    this.initiallyExpanded = false,
  });

  final AppSettings settings;
  final SettingsUpdate onChanged;
  final bool initiallyExpanded;

  @override
  State<LineGuideControls> createState() => _LineGuideControlsState();
}

class _LineGuideControlsState extends State<LineGuideControls> {
  late bool _more = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final set = widget.onChanged;
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final grow = Duration(milliseconds: reduce ? 0 : 240);
    final colored =
        s.lineGuideStyle == LineGuideStyle.tint ||
        s.lineGuideStyle == LineGuideStyle.underline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        LineGuidePreview(settings: s),
        const SizedBox(height: 14),
        _Label(l10n.lg3Style),
        LineGuideStylePicker(
          value: s.lineGuideStyle,
          tint: s.lineGuideTint,
          onChanged: (v) => set((x) => x.copyWith(lineGuideStyle: v)),
        ),
        AnimatedSize(
          duration: grow,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !colored
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Row(
                    children: [
                      Expanded(child: _Label(l10n.lg3Color, inline: true)),
                      LineGuideTintSwatches(
                        value: s.lineGuideTint,
                        onChanged: (v) =>
                            set((x) => x.copyWith(lineGuideTint: v)),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: _Label(l10n.lg3Lines, inline: true)),
            SizedBox(
              width: 196,
              child: KaSegmented<int>(
                value: s.lineGuideLines,
                height: 34,
                options: [for (var n = 1; n <= 5; n++) (n, '$n')],
                onChanged: (v) => set((x) => x.copyWith(lineGuideLines: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _Label(l10n.lgmDimming),
        KaSegmented<LineGuideDimming>(
          value: s.lineGuideDimming,
          height: 34,
          options: lineGuideDimmingOptions(l10n),
          onChanged: (v) => set((x) => x.copyWith(lineGuideDimming: v)),
        ),
        // The dim style is all dimming; the others also have a tint, a
        // rule or a frost whose strength is its own.
        AnimatedSize(
          duration: grow,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: s.lineGuideStyle == LineGuideStyle.dim
              ? const SizedBox(width: double.infinity, height: 6)
              : ReaderSliderRow(
                  label: l10n.lg3Strength,
                  value: s.lineGuideDim,
                  min: 0.2,
                  max: 0.85,
                  divisions: 13,
                  valueLabel: '${(s.lineGuideDim * 100).round()}%',
                  onChanged: (v) => set(
                    (x) => x.copyWith(lineGuideDim: (v * 20).round() / 20),
                    burst: true,
                  ),
                ),
        ),
        const SizedBox(height: 4),
        ReaderSwitchRow(
          label: l10n.lg3AutoAdvance,
          description: l10n.lg3AutoAdvanceDesc,
          value: s.lineGuideAutoPace,
          onChanged: (v) => set((x) => x.copyWith(lineGuideAutoPace: v)),
        ),
        AnimatedSize(
          duration: grow,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !s.lineGuideAutoPace
              ? const SizedBox(width: double.infinity)
              : _PaceControl(settings: s, onChanged: set),
        ),
        const ReaderCardDivider(),
        _MoreRow(
          title: l10n.lg3More,
          subtitle: l10n.lg3MoreDesc,
          open: _more,
          onTap: () => setState(() => _more = !_more),
        ),
        AnimatedSize(
          duration: grow,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_more
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ReaderSwitchRow(
                      label: l10n.lg3SoftEdges,
                      description: l10n.lg3SoftEdgesDesc,
                      value: s.lineGuideSoftEdges,
                      onChanged: (v) =>
                          set((x) => x.copyWith(lineGuideSoftEdges: v)),
                    ),
                    ReaderSliderRow(
                      label: l10n.lg3Padding,
                      value: s.lineGuidePadding,
                      min: 0,
                      max: kLineGuideMaxPadding,
                      divisions: kLineGuideMaxPadding.round(),
                      valueLabel:
                          '${s.lineGuidePadding.round()} ${l10n.uiUnitPt}',
                      onChanged: (v) => set(
                        (x) => x.copyWith(lineGuidePadding: v.roundToDouble()),
                        burst: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Label(l10n.lg3NewPage),
                    KaSegmented<LineGuideNewPage>(
                      value: s.lineGuideNewPage,
                      options: [
                        (LineGuideNewPage.top, l10n.lg3NewPageTop),
                        (LineGuideNewPage.samePlace, l10n.lg3NewPageSame),
                      ],
                      onChanged: (v) =>
                          set((x) => x.copyWith(lineGuideNewPage: v)),
                    ),
                    const SizedBox(height: 6),
                    ReaderSwitchRow(
                      label: l10n.lg3TapToMove,
                      description: l10n.lg3TapToMoveDesc,
                      value: s.lineGuideTapToMove,
                      onChanged: (v) =>
                          set((x) => x.copyWith(lineGuideTapToMove: v)),
                    ),
                    const SizedBox(height: 8),
                    _Label(l10n.lg3Hints),
                    LineGuideHints(tapToMove: s.lineGuideTapToMove),
                    const SizedBox(height: 12),
                  ],
                ),
        ),
        if (!_more) const SizedBox(height: 2),
      ],
    );
  }
}

/// A small section label above (or beside) a control.
class _Label extends StatelessWidget {
  const _Label(this.text, {this.inline = false});

  final String text;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: inline ? 0 : 8),
      child: Text(text, style: ka.ui(size: 14, weight: FontWeight.w500)),
    );
  }
}

/// My pace / own speed, and the speed itself when it's the guide's own.
class _PaceControl extends StatelessWidget {
  const _PaceControl({required this.settings, required this.onChanged});

  final AppSettings settings;
  final SettingsUpdate onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final s = settings;
    final own = s.lineGuidePaceWpm > 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSegmented<bool>(
            value: own,
            options: [
              (false, '${l10n.lg3PaceMine} · ${s.targetWpm}'),
              (true, l10n.lg3PaceOwn),
            ],
            onChanged: (v) => onChanged(
              (x) => x.copyWith(
                lineGuidePaceWpm: v
                    ? (x.targetWpm.clamp(kLineGuideMinWpm, kLineGuideMaxWpm) ~/
                              10) *
                          10
                    : 0,
              ),
            ),
          ),
          if (own)
            ReaderSliderRow(
              label: l10n.lg3Speed,
              value: s.lineGuidePaceWpm.toDouble(),
              min: kLineGuideMinWpm.toDouble(),
              max: kLineGuideMaxWpm.toDouble(),
              divisions: (kLineGuideMaxWpm - kLineGuideMinWpm) ~/ 10,
              valueLabel: l10n.lg3Wpm(s.lineGuidePaceWpm),
              leading: Icon(context.icons.minus, size: 14),
              trailing: Icon(context.icons.add, size: 14),
              onChanged: (v) => onChanged(
                (x) => x.copyWith(lineGuidePaceWpm: v.round()),
                burst: true,
              ),
            ),
        ],
      ),
    );
  }
}

/// "More options": a disclosure row.
class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.title,
    required this.subtitle,
    required this.open,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      expanded: open,
      button: true,
      child: KaPressable(
        onTap: onTap,
        pressedScale: 1,
        pressedOpacity: 0.6,
        hoverColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: ka.ui(size: 15, weight: FontWeight.w500),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle,
                          style: ka.ui(size: 12.5, color: ka.inkMuted),
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    context.icons.chevronRight,
                    size: 16,
                    color: ka.inkFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Preview
// ---------------------------------------------------------------------------

/// A live sample: a short paragraph set in the reader's own type with the
/// guide drawn exactly as configured, snapped to the paragraph's real
/// lines. With auto-advance on it walks down the sample at the configured
/// pace (and starts over); a tap above or below the band moves it, a tap
/// on it pauses or resumes.
class LineGuidePreview extends StatefulWidget {
  const LineGuidePreview({super.key, required this.settings, this.lines = 4});

  final AppSettings settings;

  /// Lines of sample text shown.
  final int lines;

  @override
  State<LineGuidePreview> createState() => _LineGuidePreviewState();
}

class _LineGuidePreviewState extends State<LineGuidePreview> {
  int _line = 1;
  bool _paused = false;
  Timer? _timer;

  /// The sample's line boxes (top, height, words) at the last layout.
  List<_SampleLine> _lines = const [];

  static const double _padH = 22;
  static const double _padTop = 18;

  @override
  void didUpdateWidget(LineGuidePreview old) {
    super.didUpdateWidget(old);
    final a = old.settings, b = widget.settings;
    if (a.lineGuideAutoPace != b.lineGuideAutoPace ||
        a.lineGuideWpm != b.lineGuideWpm ||
        a.lineGuideLines != b.lineGuideLines) {
      _paused = false;
      _arm();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _painter?.dispose();
    super.dispose();
  }

  TextPainter? _painter;

  int get _n => widget.settings.lineGuideLines;

  /// Band starts on the n-line grid, like the reader's.
  int _aligned(int line) {
    if (_lines.isEmpty) return 0;
    final last = math.max(0, _lines.length - _n);
    return (line.clamp(0, last) ~/ _n) * _n;
  }

  void _arm() {
    _timer?.cancel();
    if (!widget.settings.lineGuideAutoPace || _paused || _lines.isEmpty) {
      return;
    }
    final start = _aligned(_line);
    var words = 0;
    for (var i = start; i < math.min(_lines.length, start + _n); i++) {
      words += _lines[i].words;
    }
    _timer = Timer(
      lineGuideDwell(words: words, wpm: widget.settings.lineGuideWpm),
      () {
        if (!mounted) return;
        setState(() {
          final next = _aligned(_line) + _n;
          _line = next >= _lines.length ? 0 : next;
        });
        _arm();
      },
    );
  }

  void _onTap(TapUpDetails d, Rect band) {
    final y = d.localPosition.dy;
    Haptics.tick();
    if (y < band.top) {
      setState(() => _line = math.max(0, _aligned(_line) - _n));
    } else if (y > band.bottom) {
      setState(() {
        final next = _aligned(_line) + _n;
        _line = next >= _lines.length ? 0 : next;
      });
    } else if (widget.settings.lineGuideAutoPace) {
      setState(() => _paused = !_paused);
    }
    _arm();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = widget.settings;
    final dark = ka.brightness == Brightness.dark;
    final style = bookBodyStyle(
      s.copyWith(bookFontSize: s.bookFontSize.clamp(15.0, 21.0)),
      color: ka.readerInk,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: l10n.lg3PreviewLabel,
          hint: l10n.lg3PreviewHint,
          image: true,
          child: LayoutBuilder(
            builder: (context, c) {
              _painter?.dispose();
              final painter = _painter = TextPainter(
                text: TextSpan(text: l10n.uiPagePreviewText, style: style),
                textDirection: Directionality.of(context),
                textAlign: bookTextAlign(s),
                maxLines: widget.lines,
              )..layout(maxWidth: math.max(40, c.maxWidth - _padH * 2));
              _lines = _sampleLines(painter, l10n.uiPagePreviewText);
              if (_timer == null && s.lineGuideAutoPace && !_paused) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _timer == null) _arm();
                });
              }
              final start = _aligned(_line);
              final band = _lines.isEmpty
                  ? Rect.zero
                  : Rect.fromLTRB(
                      0,
                      _padTop + _lines[start].top - s.lineGuidePadding,
                      c.maxWidth,
                      _padTop +
                          _lines[math.min(_lines.length, start + _n) - 1]
                              .bottom +
                          s.lineGuidePadding,
                    );
              final height =
                  _padTop * 2 +
                  (_lines.isEmpty ? painter.height : _lines.last.bottom);
              return Container(
                height: height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: ka.readerCanvas,
                  borderRadius: BorderRadius.circular(KaTheme.radiusGroup + 2),
                  border: Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.black.withValues(alpha: 0.06),
                    width: 0.6,
                  ),
                  boxShadow: dark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 14,
                            offset: const Offset(0, 1.5),
                          ),
                        ],
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _onTap(d, band),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _SamplePainter(painter, _padH, _padTop),
                      ),
                      if (_lines.isNotEmpty)
                        LineGuideVeil(
                          bandTop: band.top,
                          bandHeight: band.height,
                          look: LineGuideLook.of(s, ka),
                          left: _padH,
                          textLeft: _padH,
                          textRight: c.maxWidth - _padH,
                          playing: s.lineGuideAutoPace && !_paused,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.lg3PreviewHint,
          textAlign: TextAlign.center,
          style: ka.ui(size: 11.5, color: ka.inkFaint),
        ),
      ],
    );
  }

  static List<_SampleLine> _sampleLines(TextPainter p, String text) {
    final out = <_SampleLine>[];
    for (final m in p.computeLineMetrics()) {
      final top = m.baseline - m.ascent;
      final height = m.ascent + m.descent;
      final mid = top + height / 2;
      final start = p.getPositionForOffset(Offset(0, mid)).offset;
      final end = p.getPositionForOffset(Offset(p.width, mid)).offset;
      final words = text
          .substring(start.clamp(0, text.length), end.clamp(0, text.length))
          .split(' ')
          .where((w) => w.isNotEmpty)
          .length;
      // A line box as tall as the line's slot (line height included).
      final slot = m.height;
      out.add(
        _SampleLine(
          m.baseline - m.ascent - (slot - height) / 2,
          slot,
          math.max(1, words),
        ),
      );
    }
    return out;
  }
}

class _SampleLine {
  const _SampleLine(this.top, this.height, this.words);
  final double top;
  final double height;
  final int words;
  double get bottom => top + height;
}

class _SamplePainter extends CustomPainter {
  _SamplePainter(this.text, this.dx, this.dy);

  final TextPainter text;
  final double dx;
  final double dy;

  @override
  void paint(Canvas canvas, Size size) => text.paint(canvas, Offset(dx, dy));

  @override
  bool shouldRepaint(_SamplePainter old) => true;
}

// ---------------------------------------------------------------------------
// Style tiles and swatches
// ---------------------------------------------------------------------------

/// The four styles as tiles, each a tiny drawing of a page in that style.
class LineGuideStylePicker extends StatelessWidget {
  const LineGuideStylePicker({
    super.key,
    required this.value,
    required this.tint,
    required this.onChanged,
  });

  final LineGuideStyle value;
  final LineGuideTint tint;
  final ValueChanged<LineGuideStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final labels = {
      LineGuideStyle.dim: l10n.lg3StyleDim,
      LineGuideStyle.tint: l10n.lg3StyleTint,
      LineGuideStyle.underline: l10n.lg3StyleUnderline,
      LineGuideStyle.window: l10n.lg3StyleWindow,
    };
    return Semantics(
      label: l10n.lg3Style,
      container: true,
      child: Row(
        children: [
          for (final (i, style) in LineGuideStyle.values.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _Tile(
                selected: value == style,
                label: labels[style]!,
                onTap: () => onChanged(style),
                child: SizedBox(
                  width: 46,
                  height: 34,
                  child: CustomPaint(
                    painter: _StyleGlyphPainter(
                      style: style,
                      tint: lineGuideTintColor(
                        tint,
                        dark: ka.brightness == Brightness.dark,
                      ),
                      ka: ka,
                      selected: value == style,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A selectable tile: a soft card holding a drawing over its label; the
/// chosen one lifts with an accent ring.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return KaPressable(
      onTap: selected
          ? null
          : () {
              Haptics.tick();
              onTap();
            },
      haptic: false,
      selected: selected,
      semanticLabel: label,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(KaTheme.radiusCard),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        height: 76,
        decoration: BoxDecoration(
          color: selected
              ? (dark ? Colors.white.withValues(alpha: 0.1) : ka.surfaceRaised)
              : readerCardColor(ka),
          borderRadius: BorderRadius.circular(KaTheme.radiusCard),
          border: Border.all(
            color: selected ? ka.accent : Colors.transparent,
            width: 1.6,
          ),
          boxShadow: selected && !dark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(child: child),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(
                  size: 12,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five text lines with the middle one marked the way [style] marks it.
class _StyleGlyphPainter extends CustomPainter {
  _StyleGlyphPainter({
    required this.style,
    required this.tint,
    required this.ka,
    required this.selected,
  });

  final LineGuideStyle style;
  final Color tint;
  final KaTheme ka;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = ka.brightness == Brightness.dark;
    final ink = ka.ink;
    const rows = 5, mid = 2;
    final gap = size.height / rows;
    final widths = [1.0, 0.86, 0.94, 0.8, 0.9];
    for (var i = 0; i < rows; i++) {
      final focus = i == mid;
      var alpha = selected ? 0.55 : 0.42;
      if (!focus) {
        alpha *= switch (style) {
          LineGuideStyle.dim => 0.28,
          LineGuideStyle.window => 0.34,
          _ => 1.0,
        };
      }
      final y = gap * i + gap / 2;
      final w = size.width * widths[i];
      final paint = Paint()..color = ink.withValues(alpha: alpha);
      if (style == LineGuideStyle.window && !focus) {
        paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.1);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, y - 1.4, w, 2.8),
          const Radius.circular(1.4),
        ),
        paint,
      );
    }
    final bandRect = Rect.fromLTWH(
      -4,
      gap * mid - 0.5,
      size.width + 8,
      gap + 1,
    );
    switch (style) {
      case LineGuideStyle.dim:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-8, gap * mid + 1.5, 2, gap - 3),
            const Radius.circular(1),
          ),
          Paint()..color = ka.accent,
        );
      case LineGuideStyle.tint:
        canvas.drawRRect(
          RRect.fromRectAndRadius(bandRect, const Radius.circular(3)),
          Paint()
            ..color = tint.withValues(alpha: dark ? 0.38 : 0.45)
            ..blendMode = dark ? BlendMode.screen : BlendMode.multiply,
        );
      case LineGuideStyle.underline:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, gap * mid + gap - 1.2, size.width * 0.94, 2),
            const Radius.circular(1),
          ),
          Paint()..color = tint,
        );
      case LineGuideStyle.window:
        canvas.drawRRect(
          RRect.fromRectAndRadius(bandRect, const Radius.circular(3.5)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = ink.withValues(alpha: 0.4),
        );
    }
  }

  @override
  bool shouldRepaint(_StyleGlyphPainter old) =>
      old.style != style ||
      old.tint != tint ||
      old.ka != ka ||
      old.selected != selected;
}

/// Five colour dots; the chosen one wears a ring.
class LineGuideTintSwatches extends StatelessWidget {
  const LineGuideTintSwatches({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final LineGuideTint value;
  final ValueChanged<LineGuideTint> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    final names = {
      LineGuideTint.yellow: l10n.lg3TintYellow,
      LineGuideTint.blue: l10n.lg3TintBlue,
      LineGuideTint.green: l10n.lg3TintGreen,
      LineGuideTint.rose: l10n.lg3TintRose,
      LineGuideTint.neutral: l10n.lg3TintNeutral,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final t in LineGuideTint.values)
          KaPressable(
            onTap: () {
              Haptics.tick();
              onChanged(t);
            },
            haptic: false,
            selected: t == value,
            semanticLabel: names[t],
            tooltip: names[t],
            pressedScale: 0.88,
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              width: 40,
              height: 44,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  width: 30,
                  height: 30,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: t == value ? ka.ink : Colors.transparent,
                      width: 1.6,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: lineGuideTintColor(t, dark: dark),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Hints
// ---------------------------------------------------------------------------

/// The keyboard and gesture shortcuts, as keycaps and plain words.
class LineGuideHints extends StatelessWidget {
  const LineGuideHints({super.key, this.tapToMove = true});

  final bool tapToMove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HintRow(
          keys: [
            RotatedBox(
              quarterTurns: 2,
              child: Icon(context.icons.chevronDown, size: 13),
            ),
            Icon(context.icons.chevronDown, size: 13),
          ],
          text: l10n.lg3HintKeys,
        ),
        _HintRow(keys: [Text(l10n.lg3KeySpace)], text: l10n.lg3HintSpace),
        if (tapToMove)
          _HintRow(icon: context.icons.focusCrosshair, text: l10n.lg3HintTap),
        _HintRow(icon: context.icons.sort, text: l10n.lg3HintHold),
      ],
    );
  }
}

class _HintRow extends StatelessWidget {
  const _HintRow({required this.text, this.keys = const [], this.icon});

  final List<Widget> keys;
  final IconData? icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final k in keys) ...[
                    Container(
                      constraints: const BoxConstraints(minWidth: 24),
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      margin: const EdgeInsets.only(right: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.08)
                            : ka.surfaceRaised,
                        borderRadius: BorderRadius.circular(6),
                        border: Border(
                          bottom: BorderSide(
                            color: ka.ink.withValues(alpha: dark ? 0.25 : 0.16),
                            width: 1.5,
                          ),
                        ),
                      ),
                      child: IconTheme.merge(
                        data: IconThemeData(color: ka.ink),
                        child: DefaultTextStyle.merge(
                          style: ka.ui(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: ka.ink,
                          ),
                          child: k,
                        ),
                      ),
                    ),
                  ],
                  if (icon case final i?)
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: Icon(i, size: 18, color: ka.inkMuted),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Text(text, style: ka.ui(size: 13, color: ka.inkMuted)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom-bar readout
// ---------------------------------------------------------------------------

/// Pages / time left / percentage, with a picture of the bottom bar as it
/// would read.
class PageReadoutControl extends StatelessWidget {
  const PageReadoutControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final PageReadout value;
  final ValueChanged<PageReadout> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BottomBarPreview(
          readout: value,
          onTap: () => onChanged(nextReadout(value)),
        ),
        const SizedBox(height: 12),
        KaSegmented<PageReadout>(
          value: value,
          options: [
            (PageReadout.pages, l10n.lg3ReadoutPages),
            (PageReadout.time, l10n.lg3ReadoutTime),
            (PageReadout.percent, l10n.lg3ReadoutPercent),
          ],
          onChanged: onChanged,
        ),
      ],
    );
  }
}
