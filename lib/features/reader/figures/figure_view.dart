import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_marks.dart';
import '../../../l10n/app_localizations.dart';
import '../book_typography.dart';
import '../paged/book_layout.dart';
import 'book_figures.dart';
import '../../../core/theme/ka_pigments.dart';
import '../../../core/theme/ka_tokens.dart';

/// The pictures that follow one paragraph on a scrolling surface (Read ·
/// Scroll and the guided view), set like a page sets them: the figure gap
/// above, the picture centred in the text column at [fitFigure]'s size
/// (never taller than most of the screen), its caption under it. A tap
/// opens the picture full screen.
class BookFigureBlocks extends StatelessWidget {
  const BookFigureBlocks({
    super.key,
    required this.figures,
    required this.indices,
    required this.typography,
    required this.margin,
  });

  final BookFigures figures;
  final List<int> indices;
  final BookTypography typography;
  final double margin;

  @override
  Widget build(BuildContext context) {
    if (indices.isEmpty) return const SizedBox.shrink();
    final screen = MediaQuery.sizeOf(context).height;
    final maxHeight = math.max(
      160.0,
      (screen - kBookHeaderBand - kBookFooterBand) * 0.86,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(40.0, constraints.maxWidth - margin * 2);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in indices)
                _FigureBlock(
                  figures: figures,
                  index: i,
                  typography: typography,
                  maxWidth: width,
                  maxHeight: maxHeight,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FigureBlock extends StatelessWidget {
  const _FigureBlock({
    required this.figures,
    required this.index,
    required this.typography,
    required this.maxWidth,
    required this.maxHeight,
  });

  final BookFigures figures;
  final int index;
  final BookTypography typography;
  final double maxWidth;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final figure = figures.all[index];
    final caption = figure.caption?.trim();
    final size = fitFigure(figure, maxWidth: maxWidth, maxHeight: maxHeight);
    return Padding(
      padding: EdgeInsets.only(top: figureGapFor(typography)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            image: true,
            button: true,
            label: figure.alt ?? caption ?? l10n.figureLabel,
            hint: l10n.figureOpenHint,
            onTap: () => openFigureViewer(context, figures, index),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Haptics.tap();
                openFigureViewer(context, figures, index);
              },
              child: SizedBox.fromSize(
                size: size,
                child: FigurePicture(figures: figures, index: index),
              ),
            ),
          ),
          if (caption != null && caption.isNotEmpty) ...[
            SizedBox(height: figureCaptionGapFor(typography)),
            ExcludeSemantics(
              child: Text(
                caption,
                textAlign: TextAlign.center,
                maxLines: kFigureCaptionMaxLines,
                overflow: TextOverflow.ellipsis,
                textScaler: typography.textScaler,
                style: figureCaptionStyle(typography.body),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Figure [index]'s picture, filling its box: decoded for the box's size
/// on first show (a faint plate until then), dimmed a touch on a dark
/// page so a white plate doesn't glare.
class FigurePicture extends StatelessWidget {
  const FigurePicture({super.key, required this.figures, required this.index});

  final BookFigures figures;
  final int index;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final dim = figureDimsOn(ka.readerCanvas);
    return LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: figures,
        builder: (context, _) {
          final image = figures.imageFor(
            index,
            targetWidth: constraints.maxWidth * dpr,
          );
          return ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: image == null
                ? ColoredBox(color: ka.inkFaint.withValues(alpha: 0.1))
                : RawImage(
                    image: image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    color: dim ? kFigureDarkModulate : null,
                    colorBlendMode: dim ? BlendMode.modulate : null,
                  ),
          );
        },
      ),
    );
  }
}

/// Shows figure [index] full screen, to pinch and pan around.
Future<void> openFigureViewer(
  BuildContext context,
  BookFigures figures,
  int index,
) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: KaMotion.settle,
      reverseTransitionDuration: KaMotion.brisk,
      pageBuilder: (context, animation, _) => FadeTransition(
        opacity: animation,
        child: FigureViewer(figures: figures, index: index),
      ),
    ),
  );
}

/// A picture on its own, black around it: pinch (or double-tap) to zoom,
/// drag to look around, the caption underneath. Under a [Scaffold], so
/// its text is never drawn in the unstyled fallback.
class FigureViewer extends StatefulWidget {
  const FigureViewer({super.key, required this.figures, required this.index});

  final BookFigures figures;
  final int index;

  @override
  State<FigureViewer> createState() => _FigureViewerState();
}

class _FigureViewerState extends State<FigureViewer>
    with SingleTickerProviderStateMixin {
  late final Future<Uint8List?> _bytes = widget.figures.bytesOf(widget.index);
  final TransformationController _zoom = TransformationController();
  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: KaMotion.settle,
  );
  Animation<Matrix4>? _zoomTween;
  TapDownDetails? _doubleTapAt;

  @override
  void initState() {
    super.initState();
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _zoom.value = t.value;
    });
  }

  @override
  void dispose() {
    _zoomAnim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  /// Double-tap: zoom in 2.5× around the tap, or back out.
  void _toggleZoom() {
    final at = _doubleTapAt?.localPosition;
    final zoomedIn = _zoom.value.getMaxScaleOnAxis() > 1.01;
    final Matrix4 target;
    if (zoomedIn || at == null) {
      target = Matrix4.identity();
    } else {
      const scale = 2.5;
      target = Matrix4.identity()
        ..translateByDouble(-at.dx * (scale - 1), -at.dy * (scale - 1), 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }
    _zoomTween = Matrix4Tween(
      begin: _zoom.value,
      end: target,
    ).animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic));
    _zoomAnim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final figure = widget.figures.all[widget.index];
    final caption = figure.caption?.trim();
    final media = MediaQuery.of(context);
    final ka = KaTheme.of(context);
    // Decode for the screen with room to zoom, never above the original.
    final decodeWidth = math.min(
      figure.width,
      (media.size.width * media.devicePixelRatio * 2.5).round(),
    );
    final preview = widget.figures.imageFor(
      widget.index,
      targetWidth: media.size.width * media.devicePixelRatio,
    );

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onDoubleTapDown: (d) => _doubleTapAt = d,
                  onDoubleTap: _toggleZoom,
                  child: InteractiveViewer(
                    transformationController: _zoom,
                    minScale: 1,
                    maxScale: 6,
                    child: Center(
                      child: Semantics(
                        image: true,
                        label: figure.alt ?? caption ?? l10n.figureLabel,
                        child: AspectRatio(
                          aspectRatio: figure.aspect,
                          child: FutureBuilder<Uint8List?>(
                            future: _bytes,
                            builder: (context, snap) {
                              final bytes = snap.data;
                              final fallback = preview == null
                                  ? const SizedBox.expand()
                                  : RawImage(
                                      image: preview,
                                      fit: BoxFit.contain,
                                    );
                              if (bytes == null) return fallback;
                              return Image.memory(
                                bytes,
                                fit: BoxFit.contain,
                                cacheWidth: decodeWidth,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                                frameBuilder: (context, child, frame, sync) =>
                                    frame == null && !sync ? fallback : child,
                                errorBuilder: (context, _, _) => fallback,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (caption != null && caption.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [KaPigments.captionShade, Colors.transparent],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
                          child: Text(
                            caption,
                            textAlign: TextAlign.center,
                            maxLines: 8,
                            overflow: TextOverflow.ellipsis,
                            style: ka
                                .ui(size: 14)
                                .copyWith(
                                  color: Colors.white.withValues(alpha: 0.86),
                                  fontStyle: FontStyle.italic,
                                  height: 1.35,
                                  decoration: TextDecoration.none,
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.all(KaSpace.s),
                    child: IconButton(
                      onPressed: _close,
                      tooltip: l10n.figureClose,
                      color: Colors.white,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.45),
                      ),
                      icon: const KaMark.close(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
