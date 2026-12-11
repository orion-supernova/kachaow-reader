import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_app_mark.dart';
import '../../data/repositories/cover_paths.dart';
import '../library/cover_art.dart';
import '../library/cover_generator.dart';
import 'celebration.dart';
import 'celebration_art.dart';

/// Everything the share card shows, resolved up front (strings included)
/// so the card can be rendered off screen without an app around it.
@immutable
class ShareCardData {
  const ShareCardData({
    required this.kind,
    required this.eyebrow,
    required this.headline,
    required this.dateLabel,
    required this.stats,
    this.glyph,
    this.bookTitle,
    this.bookAuthor,
    this.coverPath,
  });

  final CelebrationKind kind;

  /// Shown in capitals. Pass it already capitalized for its language
  /// (`context.upper`): the card renders off screen with no locale, so it
  /// can only apply the language-neutral rules.
  final String eyebrow;
  final String headline;
  final String dateLabel;

  /// Up to three (number, caption) figures along the bottom.
  final List<(String, String)> stats;

  /// The mark in the emblem (the streak flame); a check when null.
  final IconData? glyph;
  final String? bookTitle;
  final String? bookAuthor;

  /// Stored cover path (resolved through [CoverPaths]).
  final String? coverPath;
}

/// The share card's logical size; rendered at 3× it is 1080×1350, the
/// 4:5 portrait that social feeds show uncropped.
const kShareCardSize = Size(360, 450);

/// A picture of the moment: the app mark, the book's cover inside a closed
/// goal ring (or the ring's check when no book is involved), the headline,
/// and the day's figures. Drawn in the reader's current identity.
class GoalShareCard extends StatelessWidget {
  const GoalShareCard({super.key, required this.data, this.cover});

  final ShareCardData data;

  /// The decoded cover art, if the book has any (else a generated jacket).
  final ui.Image? cover;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final hasBook = data.bookTitle != null;
    const tabular = [FontFeature.tabularFigures()];
    return SizedBox.fromSize(
      size: kShareCardSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ka.canvas,
          gradient: RadialGradient(
            center: const Alignment(0, -0.22),
            radius: 0.95,
            colors: [
              Color.alphaBlend(
                ka.accent.withValues(alpha: dark ? 0.16 : 0.09),
                ka.canvas,
              ),
              ka.canvas,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const KaAppMark(size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Ka-Chaow',
                    style: ka.ui(size: 13, weight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    data.dateLabel,
                    style: ka.ui(
                      size: 12,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Center(
                child: SizedBox.square(
                  dimension: 190,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: CelebrationEmblemPainter(
                            t: 1,
                            kind: hasBook
                                ? CelebrationKind.bookFinished
                                : data.kind,
                            accent: ka.accent,
                            track: ka.fill,
                            onAccent: Colors.white,
                            glyph: data.glyph,
                          ),
                        ),
                      ),
                      if (hasBook)
                        SizedBox(
                          width: 82,
                          height: 123,
                          child: BookCoverFrame(
                            radius: 4,
                            elevation: 1.4,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                GeneratedCover(
                                  title: data.bookTitle!,
                                  author: data.bookAuthor ?? '',
                                ),
                                if (cover != null)
                                  RawImage(image: cover, fit: BoxFit.cover),
                              ],
                            ),
                          ),
                        ),
                      if (hasBook)
                        // The badge on the ring: what was achieved.
                        Positioned(
                          right: 10,
                          top: 10,
                          child: _Badge(glyph: data.glyph),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                data.eyebrow.toUpperCase(),
                textAlign: TextAlign.center,
                style: ka
                    .ui(size: 11, weight: FontWeight.w700, color: ka.accent)
                    .copyWith(letterSpacing: 1.4),
              ),
              const SizedBox(height: 6),
              Text(
                data.headline,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.display(size: 30),
              ),
              if (hasBook) ...[
                const SizedBox(height: 4),
                Text(
                  data.bookTitle!,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka
                      .display(size: 14, weight: FontWeight.w400)
                      .copyWith(
                        color: ka.inkMuted,
                        fontStyle: FontStyle.italic,
                      ),
                ),
              ],
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.white.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    for (final (i, (value, caption)) in data.stats.indexed) ...[
                      if (i > 0)
                        Container(width: 1, height: 30, color: ka.hairline),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              value,
                              style: ka
                                  .ui(size: 22, weight: FontWeight.w700)
                                  .copyWith(fontFeatures: tabular, height: 1.1),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ka.ui(
                                size: 11,
                                weight: FontWeight.w600,
                                color: ka.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({this.glyph});

  final IconData? glyph;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ka.accent,
        border: Border.all(color: ka.canvas, width: 3),
      ),
      child: CustomPaint(
        painter: CelebrationEmblemPainter(
          t: 1,
          kind: CelebrationKind.dailyGoal,
          accent: ka.accent,
          track: Colors.transparent,
          onAccent: Colors.white,
          glyph: glyph,
          compact: true,
        ),
      ),
    );
  }
}

/// Decodes a book's cover art for the card, or null when there is none
/// (or it can't be read).
Future<ui.Image?> loadShareCover(String? storedPath) async {
  final path = CoverPaths.resolve(storedPath);
  if (path == null) return null;
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: 360,
    );
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// Renders [data] as a PNG, off screen, in [ka]'s identity, at
/// [pixelRatio] × [kShareCardSize].
Future<Uint8List> renderShareCard(
  ShareCardData data, {
  required KaTheme ka,
  required ui.FlutterView view,
  ui.Image? cover,
  double pixelRatio = 3,
}) async {
  final image = await renderWidgetOffscreen(
    Theme(
      data: buildThemeData(ka),
      child: GoalShareCard(data: data, cover: cover),
    ),
    size: kShareCardSize,
    view: view,
    pixelRatio: pixelRatio,
  );
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Lays out, paints and snapshots [child] in a private render tree, never
/// attached to the screen.
Future<ui.Image> renderWidgetOffscreen(
  Widget child, {
  required Size size,
  required ui.FlutterView view,
  double pixelRatio = 3,
}) async {
  final boundary = RenderRepaintBoundary();
  final renderView = RenderView(
    view: view,
    child: RenderPositionedBox(child: boundary),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(size),
      physicalConstraints: BoxConstraints.tight(size * pixelRatio),
      devicePixelRatio: pixelRatio,
    ),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final focus = FocusManager();
  final build = BuildOwner(focusManager: focus);
  try {
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: MediaQuery(
        data: MediaQueryData(size: size, devicePixelRatio: pixelRatio),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DefaultTextStyle(
            style: const TextStyle(),
            child: child,
          ),
        ),
      ),
    ).attachToRenderTree(build);
    build
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    return await boundary.toImage(pixelRatio: pixelRatio);
  } finally {
    focus.dispose();
  }
}

/// Hands the platform share sheet a PNG (and a line of text). A provider so
/// tests can capture the call.
typedef ShareImageFn =
    Future<void> Function(Uint8List png, String text, {Rect? origin});

final shareImageProvider = Provider<ShareImageFn>(
  (ref) =>
      (Uint8List png, String text, {Rect? origin}) async {
        final dir = await getTemporaryDirectory();
        final file = File(
          '${dir.path}/kachaow-${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await file.writeAsBytes(png, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'image/png')],
            text: text,
            sharePositionOrigin: origin,
          ),
        );
      },
);
