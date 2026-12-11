import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/theme/ka_theme.dart';
import '../../../ingestion/enrichment/frequency_set.dart';
import '../../../ingestion/extractors/raw_block.dart';
import '../../../ingestion/tokenizer/tokenizer.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/token.dart';
import '../../reader/typography_controls.dart';

/// Shared drawing for the settings previews: the reader's look (page theme
/// paper and ink, reading font), sample text in the reader's language, and
/// little book pages recorded once and replayed every frame.

/// The reader's look under the current settings — what every preview
/// paints with, so a change to the page theme or font shows up at once.
@immutable
class PreviewLook {
  PreviewLook(this.settings) : page = previewKaTheme(settings);

  final AppSettings settings;

  /// The reader's tokens: [KaTheme.readerCanvas] is the paper,
  /// [KaTheme.readerInk] the ink.
  final KaTheme page;

  Color get paper => page.readerCanvas;
  Color get ink => page.readerInk;
  Color get accent => page.accent;
  bool get dark => page.brightness == Brightness.dark;

  /// The reading face at [size].
  TextStyle text(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w400,
    double height = 1.35,
  }) => readingTextStyle(
    settings.readingFont,
    size: size,
    color: color ?? ink,
    weight: weight,
    height: height,
  );

  /// What the drawings depend on (so caches know when to redraw).
  Object get key => (
    settings.themeId,
    settings.pageTheme,
    settings.readingFont,
    settings.bookJustify,
    settings.bookWeight,
  );

  @override
  bool operator ==(Object other) => other is PreviewLook && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// The stage a preview sits on: a soft recessed card in the app's chrome,
/// so a page drawn on it reads as a sheet of paper.
Color previewStageColor(KaTheme ka) => ka.brightness == Brightness.dark
    ? Color.alphaBlend(Colors.white.withValues(alpha: 0.045), ka.surface)
    : Color.alphaBlend(ka.ink.withValues(alpha: 0.045), ka.surface);

/// Sample prose for the previews, in the app's language.
class PreviewText {
  PreviewText(AppLocalizations l10n)
    : title = l10n.ty3SampleTitle,
      paragraphs = [
        l10n.ty3SampleText1,
        l10n.ty3SampleText2,
        l10n.pv3SampleText3,
      ],
      pacing = l10n.pv3PacingSample,
      words = l10n.pv3RsvpSample;

  /// A chapter title.
  final String title;

  /// Three short paragraphs.
  final List<String> paragraphs;

  /// A sentence with a name, a number, a long word and punctuation — the
  /// cases the pacing knobs act on.
  final String pacing;

  /// A short passage for the flashing-word previews.
  final String words;

  static final Map<String, List<Token>> _tokenCache = {};

  /// [text] as the reader's own tokens (with the pacing flags the engine
  /// uses), cached.
  static List<Token> tokens(String text) => _tokenCache.putIfAbsent(
    text,
    () => Tokenizer(FrequencySet(_common)).tokenize([RawBlock(text)]),
  );

  // A handful of very common words in both languages, so the
  // common-word speed-up has something to act on.
  static const _common = [
    'the', 'a', 'an', 'and', 'of', 'to', 'in', 'at', 'was', 'it', 'on', //
    'her', 'his', 'she', 'he', 'but', 'with', 'as', 'for', 'by',
    'bir', 've', 'bu', 'da', 'de', 'çok', 'ile', 'o', 'ama', 'gibi',
  ];
}

/// Little book pages, each recorded once as a [ui.Picture] for a size and
/// look and then replayed — so a turning page costs a picture draw a frame,
/// not a text layout. [image] rasterises a page for the curl shader.
class MiniPages {
  MiniPages({
    required this.size,
    required this.look,
    required this.text,
    required this.pixelRatio,
  });

  final Size size;
  final PreviewLook look;
  final PreviewText text;
  final double pixelRatio;

  /// Distinct pages to cycle through.
  static const variants = 3;

  final Map<int, ui.Picture> _pictures = {};
  final Map<int, ui.Image> _images = {};

  bool matches(Size s, PreviewLook l, double dpr) =>
      s == size && l == look && dpr == pixelRatio;

  ui.Picture picture(int page) => _pictures.putIfAbsent(page % variants, () {
    final r = ui.PictureRecorder();
    paintMiniPage(Canvas(r), Offset.zero & size, look, text, page % variants);
    return r.endRecording();
  });

  ui.Image image(int page) => _images.putIfAbsent(page % variants, () {
    final r = ui.PictureRecorder();
    final c = Canvas(r)..scale(pixelRatio);
    c.drawPicture(picture(page));
    final p = r.endRecording();
    final img = p.toImageSync(
      math.max(1, (size.width * pixelRatio).ceil()),
      math.max(1, (size.height * pixelRatio).ceil()),
    );
    p.dispose();
    return img;
  });

  void dispose() {
    for (final p in _pictures.values) {
      p.dispose();
    }
    for (final i in _images.values) {
      i.dispose();
    }
    _pictures.clear();
    _images.clear();
  }
}

/// The body size on a mini page [width] wide. Big pages keep a printed
/// page's proportions; small ones (a picker tile) set their text larger
/// than true scale — fewer words a line, but real, legible words rather
/// than a grey texture.
double miniPageFontSize(double width) =>
    math.max(6.0, width * 0.066).clamp(4.0, 9.0);

/// One small book page: paper, a running head or chapter title, justified
/// paragraphs in the reading font, and a folio.
void paintMiniPage(
  Canvas canvas,
  Rect r,
  PreviewLook look,
  PreviewText text,
  int variant,
) {
  canvas.drawRect(r, Paint()..color = look.paper);
  if (r.width < 56) {
    _paintGreekedPage(canvas, r, look, variant);
    return;
  }
  final margin = r.width * 0.11;
  final fs = miniPageFontSize(r.width);
  final body = look.text(fs, height: 1.42);
  final inner = r.deflate(margin);
  var y = inner.top + fs * 0.2;

  canvas.save();
  canvas.clipRect(Rect.fromLTRB(r.left, r.top, r.right, r.bottom - margin));
  if (variant == 0) {
    // A chapter opening: a sink, then the title.
    y += r.height * 0.08;
    final tp = TextPainter(
      text: TextSpan(
        text: text.title,
        style: look.text(
          _titleSize(text.title, look, fs * 1.7, inner.width),
          weight: FontWeight.w700,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: inner.width);
    tp.paint(canvas, Offset(inner.left, y));
    y += tp.height + fs * 1.1;
    tp.dispose();
  }
  final paras = [
    for (var i = 0; i < 3; i++)
      text.paragraphs[(variant + i) % text.paragraphs.length],
  ];
  for (final (i, p) in paras.indexed) {
    if (y > inner.bottom) break;
    // First-line indent, as printed books do (never after the title).
    final indent = i == 0 && variant == 0 ? '' : '\u2003';
    final tp = TextPainter(
      text: TextSpan(text: '$indent$p', style: body),
      textDirection: TextDirection.ltr,
      textAlign: look.settings.bookJustify ? TextAlign.justify : TextAlign.left,
    );
    tp.layout(maxWidth: inner.width);
    // Whole lines only: a paragraph running past the foot of the page
    // stops at its last line that fits, as a printed page does.
    var fits = 0.0;
    for (final m in tp.computeLineMetrics()) {
      if (y + fits + m.height > inner.bottom + 0.5) break;
      fits += m.height;
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(r.left, y, r.right, y + fits));
    tp.paint(canvas, Offset(inner.left, y));
    canvas.restore();
    y += tp.height + fs * 0.35;
    tp.dispose();
  }
  canvas.restore();

  // Folio.
  final folio = TextPainter(
    text: TextSpan(
      text: '${12 + variant}',
      style: look.text(fs * 0.85, color: look.ink.withValues(alpha: 0.45)),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  folio.paint(
    canvas,
    Offset(
      r.center.dx - folio.width / 2,
      r.bottom - margin * 0.55 - folio.height / 2,
    ),
  );
  folio.dispose();
}

/// The chapter title's size on a small page: [size], or smaller so its
/// longest word fits the measure — a title never breaks mid-word.
double _titleSize(String title, PreviewLook look, double size, double width) {
  final longest = title
      .split(RegExp(r'\s+'))
      .fold('', (a, w) => w.length > a.length ? w : a);
  if (longest.isEmpty) return size;
  final tp = TextPainter(
    text: TextSpan(
      text: longest,
      style: look.text(size, weight: FontWeight.w700, height: 1.1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w <= width ? size : size * width / w * 0.98;
}

/// A page too small for legible type: its lines drawn as soft bars, the
/// way a thumbnail reads.
void _paintGreekedPage(Canvas canvas, Rect r, PreviewLook look, int variant) {
  final margin = math.max(3.0, r.width * 0.13);
  final inner = r.deflate(margin);
  final line = math.max(1.4, r.height * 0.035);
  final gap = line * 1.9;
  final ink = Paint()..color = look.ink.withValues(alpha: 0.42);
  final strong = Paint()..color = look.ink.withValues(alpha: 0.75);
  var y = inner.top;
  if (variant == 0) {
    y += r.height * 0.06;
    canvas.drawRRect(
      RRect.fromLTRBR(
        inner.left,
        y,
        inner.left + inner.width * 0.62,
        y + line * 1.6,
        Radius.circular(line),
      ),
      strong,
    );
    y += line * 1.6 + gap * 1.2;
  }
  var i = variant * 3;
  while (y + line < inner.bottom - gap) {
    final paraEnd = i % 6 == 5;
    final indent = i % 6 == 0 ? inner.width * 0.14 : 0.0;
    final w = paraEnd ? inner.width * (0.35 + 0.1 * (i % 3)) : inner.width;
    canvas.drawRRect(
      RRect.fromLTRBR(
        inner.left + indent,
        y,
        inner.left + w,
        y + line,
        Radius.circular(line / 2),
      ),
      ink,
    );
    y += gap;
    i++;
  }
}

/// A sheet of paper's shadow on the stage.
void paintPageShadow(
  Canvas canvas,
  Rect r, {
  required bool dark,
  double lift = 1,
}) {
  final rr = RRect.fromRectAndRadius(r, const Radius.circular(2.5));
  canvas.drawRRect(
    rr.shift(Offset(0, 1.5 * lift)),
    Paint()
      ..color = Colors.black.withValues(alpha: (dark ? 0.35 : 0.13) * lift)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * lift),
  );
  if (dark) {
    // On a dark stage a dark page needs an edge to read as paper.
    canvas.drawRRect(
      rr.inflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.12),
    );
  }
}

/// Smooth 0→1 over [a, b] (clamped), eased.
double phase(
  double t,
  double a,
  double b, [
  Curve curve = Curves.easeInOutCubic,
]) {
  if (t <= a) return 0;
  if (t >= b) return 1;
  return curve.transform((t - a) / (b - a));
}

/// A long column of the sample paragraphs for the scroll preview, recorded
/// once; returns the picture and its height (one seamless period).
(ui.Picture, double) recordTextStrip(
  double width,
  PreviewLook look,
  PreviewText text,
) {
  final r = ui.PictureRecorder();
  final canvas = Canvas(r);
  if (width < 56) {
    // Thumbnail size: three greeked pages stacked make one period.
    final h = width / 0.7;
    for (var v = 0; v < 3; v++) {
      _paintGreekedPage(
        canvas,
        Rect.fromLTWH(0, v * h * 0.8, width, h * 0.8),
        look,
        v,
      );
    }
    return (r.endRecording(), h * 2.4);
  }
  final margin = width * 0.11;
  final fs = miniPageFontSize(width);
  final body = look.text(fs, height: 1.42);
  var y = fs * 0.6;
  for (final (i, p) in text.paragraphs.indexed) {
    if (i == 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: text.title,
          style: look.text(fs * 1.35, weight: FontWeight.w700, height: 1.1),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - margin * 2);
      tp.paint(canvas, Offset(margin, y));
      y += tp.height + fs * 0.8;
      tp.dispose();
    }
    final tp = TextPainter(
      text: TextSpan(text: '${i == 0 ? '' : ' '}$p', style: body),
      textDirection: TextDirection.ltr,
      textAlign: look.settings.bookJustify ? TextAlign.justify : TextAlign.left,
    )..layout(maxWidth: width - margin * 2);
    tp.paint(canvas, Offset(margin, y));
    y += tp.height + fs * 0.5;
    tp.dispose();
  }
  y += fs * 1.2;
  return (r.endRecording(), y);
}
