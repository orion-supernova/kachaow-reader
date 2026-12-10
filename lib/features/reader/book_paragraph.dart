import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import 'annotations/annotation_painting.dart';
import 'book_typography.dart';
import 'hyphenation/book_hyphenator.dart';
import 'hyphenation/display_offsets.dart';
import 'reader_context.dart';

/// How a paragraph's structure is set on a book surface, shared by the
/// paged layout and the two scrolling surfaces so all three agree:
///
///  * a source line break (verse, an address) is a real line break, and a
///    verse line that wraps continues on a hanging indent, like printed
///    poetry;
///  * a block quotation is indented on both sides and set a touch smaller;
///  * a centred paragraph (or heading) is centred;
///  * a scene break is extra space with a small centred ornament;
///  * headings scale by level.

/// A paragraph's text ready to lay out: the span tree, and where each token
/// sits in the laid-out text.
class ComposedParagraph {
  const ComposedParagraph({
    required this.span,
    required this.charIndex,
    required this.placeholders,
    required this.hang,
    this.indent = 0,
  });

  /// Root span. Hanging indents are [WidgetSpan]s of width [hang] (one
  /// U+FFFC character each in the laid-out text).
  final TextSpan span;
  final TokenCharIndex charIndex;

  /// How many indent placeholders [span] holds — a [TextPainter] needs a
  /// dimension for each before layout.
  final int placeholders;
  final double hang;

  /// First-line indent: when > 0, the span opens with one placeholder this
  /// wide (counted in [placeholders]).
  final double indent;

  /// Placeholder dimensions for a [TextPainter] laying out [span], in span
  /// order: the first-line indent (if any), then the verse hangs.
  List<PlaceholderDimensions> get placeholderDimensions => [
    for (var i = 0; i < placeholders; i++)
      PlaceholderDimensions(
        size: Size(i == 0 && indent > 0 ? indent : hang, 0),
        alignment: PlaceholderAlignment.middle,
      ),
  ];
}

/// The token indices (within `[start, end)`) at which a verse line wraps
/// when set [width] wide with continuations indented by [hang].
///
/// Each source line is measured on its own: the first visual line gets the
/// full width, every continuation `width − hang`. The wraps found here are
/// then written into the paragraph as hard breaks followed by an indent, so
/// the final layout reproduces them exactly.
Set<int> verseWraps({
  required List<Token> tokens,
  required int start,
  required int end,
  required TextStyle style,
  required double width,
  required double hang,
  TextScaler scaler = TextScaler.noScaling,
}) {
  final wraps = <int>{};
  if (width <= 0 || end - start < 2) return wraps;
  // A safety pixel: the indent placeholder and the text after it must never
  // land a hair over the line and wrap a second time on their own.
  final continuation = math.max(40.0, width - hang - 1);
  var lineStart = start;
  while (lineStart < end) {
    var lineEnd = lineStart + 1;
    while (lineEnd < end && !tokens[lineEnd].breaksLineBefore) {
      lineEnd++;
    }
    var first = lineStart;
    var maxWidth = width;
    while (lineEnd - first > 1) {
      final starts = <int>[];
      final b = StringBuffer();
      for (var t = first; t < lineEnd; t++) {
        if (t > first) b.write(' ');
        starts.add(b.length);
        b.write(tokens[t].text);
      }
      final text = b.toString();
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: maxWidth);
      final lines = tp.computeLineMetrics().length;
      final boundary = tp.getLineBoundary(const TextPosition(offset: 0));
      tp.dispose();
      if (lines <= 1) break;
      var pos = boundary.end;
      while (pos < text.length && text.codeUnitAt(pos) == 0x20) {
        pos++;
      }
      var k = 0;
      while (k + 1 < starts.length && starts[k + 1] <= pos) {
        k++;
      }
      // A break inside one long word: wrap before the next word instead.
      if (starts[k] < pos) k++;
      if (k <= 0) k = 1;
      if (k >= starts.length) break;
      wraps.add(first + k);
      first += k;
      maxWidth = continuation;
    }
    lineStart = lineEnd;
  }
  return wraps;
}

/// Builds the span tree for tokens `[start, end)`: tokens joined by a space,
/// a `\n` at a source line break, and `\n` + a [hang]-wide indent at each of
/// [wraps]. [styleOf] may vary a token's style (the guided view lights the
/// word being read); separators take the style of the token after them.
/// An [indent] > 0 opens the paragraph with a first-line indent of that
/// width (one U+FFFC placeholder, like the verse hangs).
///
/// With a [hyphenator], words get soft hyphens (U+00AD) at their permitted
/// breaks — display-only characters, like the placeholders. Every inserted
/// character is recorded in the index's [TokenCharIndex.offsets], so token
/// ranges (highlights, selection, the reading cursor) and character ranges
/// (search matches) still land on exactly the right glyphs.
ComposedParagraph composeParagraph({
  required List<Token> tokens,
  required int start,
  required int end,
  required TextStyle style,
  TextStyle Function(int token)? styleOf,
  Set<int> wraps = const {},
  double hang = 0,
  double indent = 0,
  BookHyphenator? hyphenator,
}) {
  final children = <InlineSpan>[];
  final starts = <int>[];
  final ends = <int>[];
  final inserted = <int>[];
  var at = 0;
  var placeholders = 0;
  final run = StringBuffer();
  TextStyle? runStyle;

  if (indent > 0) {
    children.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: SizedBox(width: indent, height: 0),
      ),
    );
    inserted.add(at);
    at += 1; // U+FFFC
    placeholders++;
  }

  void flush() {
    if (run.isEmpty) return;
    children.add(TextSpan(text: run.toString(), style: runStyle));
    run.clear();
  }

  void write(String text, TextStyle s) {
    if (!identical(s, runStyle) && s != runStyle) {
      flush();
      runStyle = s;
    }
    run.write(text);
    at += text.length;
  }

  for (var t = start; t < end; t++) {
    final s = styleOf?.call(t) ?? style;
    if (t > start) {
      if (wraps.contains(t)) {
        write('\n', s);
        flush();
        children.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SizedBox(width: hang, height: 0),
          ),
        );
        inserted.add(at);
        at += 1; // U+FFFC
        placeholders++;
      } else {
        write(ReaderContext.separatorBefore(tokens[t]), s);
      }
    }
    starts.add(at);
    // The paragraph's last word is never broken: a last line holding only
    // the tail of a word ("…büyük-" / "tü.") reads as a mistake.
    final hyphenated = t == end - 1 ? null : hyphenator?.hyphenate(tokens[t]);
    if (hyphenated != null) {
      for (final i in hyphenated.inserted) {
        inserted.add(at + i);
      }
      write(hyphenated.text, s);
    } else {
      write(tokens[t].text, s);
    }
    ends.add(at);
  }
  flush();
  return ComposedParagraph(
    span: TextSpan(style: style, children: children),
    charIndex: TokenCharIndex(
      starts,
      start,
      at,
      ends,
      inserted.isEmpty ? DisplayOffsetMap.identity : DisplayOffsetMap(inserted),
    ),
    placeholders: placeholders,
    hang: hang,
    indent: indent,
  );
}

// ---- Section-break ornament --------------------------------------------

/// Paints a scene-break ornament — three small dots, centred on [center] —
/// drawn rather than typeset so it looks the same in every reading font.
void paintSectionOrnament(
  Canvas canvas,
  Offset center, {
  required Color color,
  required double em,
}) {
  final paint = Paint()
    ..color = color
    ..isAntiAlias = true;
  final r = math.max(1.3, em * 0.1);
  final gap = em * 1.1;
  for (final dx in [-gap, 0.0, gap]) {
    canvas.drawCircle(center.translate(dx, 0), r, paint);
  }
}

/// The ornament as a widget, for the scrolling surfaces.
class SectionOrnament extends StatelessWidget {
  const SectionOrnament({
    super.key,
    required this.color,
    required this.em,
    required this.height,
  });

  final Color color;
  final double em;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _OrnamentPainter(color: color, em: em),
    ),
  );
}

class _OrnamentPainter extends CustomPainter {
  _OrnamentPainter({required this.color, required this.em});

  final Color color;
  final double em;

  @override
  void paint(Canvas canvas, Size size) => paintSectionOrnament(
    canvas,
    size.center(Offset.zero),
    color: color,
    em: em,
  );

  @override
  bool shouldRepaint(_OrnamentPainter old) =>
      old.color != color || old.em != em;
}

// ---- Scrolling surfaces --------------------------------------------------

/// The resolved look of one paragraph on a scrolling surface.
class BookParagraphLook {
  const BookParagraphLook({
    required this.style,
    required this.align,
    required this.inset,
  });

  final TextStyle style;
  final TextAlign align;

  /// Horizontal indent on each side (block quotations).
  final double inset;
}

/// The style, alignment and indent of [slice] on the book surfaces.
BookParagraphLook bookParagraphLook(
  ParagraphSlice slice,
  AppSettings s, {
  required Color color,
  required TextScaler scaler,
}) {
  final style = slice.isHeading
      ? bookHeadingStyle(s, color: color, level: slice.headingLevel)
      : slice.isBlockquote
      ? bookQuoteStyle(s, color: color)
      : bookBodyStyle(s, color: color);
  final align = slice.isCentered
      ? TextAlign.center
      : slice.isHeading || slice.hasLineBreaks
      ? TextAlign.start
      : bookTextAlign(s);
  final inset = slice.isBlockquote && !slice.isHeading
      ? scaler.scale(bookFontSizeOf(s)) * kQuoteIndentEm
      : 0.0;
  return BookParagraphLook(style: style, align: align, inset: inset);
}

/// How much narrower a hyphenated paragraph is set than its measure, so
/// the hyphen a line break draws stays (mostly) inside the text block.
///
/// The text engine fits a line to the full width *before* it adds the
/// hyphen at a soft-hyphen break, so a justified line ending in "hy-"
/// carries its hyphen entirely past the right edge. Setting hyphenated
/// paragraphs half a hyphen narrower lets that hyphen hang only half its
/// width into the margin — the optical margin alignment fine typesetting
/// uses for hyphens anyway — while unbroken lines lose barely 2–4 px.
double hyphenMarginFor(TextStyle style, TextScaler scaler) {
  final key = (style, scaler);
  final hit = _hyphenMargins[key];
  if (hit != null) return hit;
  final tp = TextPainter(
    text: TextSpan(text: '-', style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  final w = tp.width / 2;
  tp.dispose();
  if (_hyphenMargins.length > 64) _hyphenMargins.clear();
  return _hyphenMargins[key] = w;
}

final Map<(TextStyle, TextScaler), double> _hyphenMargins = {};

/// Whether [slice] may be hyphenated at all: running body text and block
/// quotations. Headings, centred lines and verse (whose line breaks are
/// the poet's) never are.
bool bookParagraphHyphenates(ParagraphSlice slice) =>
    !slice.isHeading && !slice.isCentered && !slice.hasLineBreaks;

/// The hyphenator for [slice] under [s], or null when it is set unbroken
/// (setting off, paragraph excluded, language unknown).
BookHyphenator? bookHyphenatorFor(
  ParagraphSlice slice,
  List<Token> tokens,
  AppSettings s,
) => bookHyphenates(s) && bookParagraphHyphenates(slice)
    ? BookHyphenator.forTokens(tokens)
    : null;

/// Vertical margins of a scrolling surface's paragraph tile. Consecutive
/// block-quote paragraphs sit closer together; headings get air above by
/// level. Shared by the scroll and guided views so their layouts (and so
/// their scroll offsets) stay pixel-identical.
EdgeInsets bookTileMargin(
  ParagraphSlice slice, {
  ParagraphSlice? previous,
  ParagraphSlice? next,
  required double em,
  double base = 6.0,
}) {
  var top = base, bottom = base;
  if (slice.isBlockquote && previous?.isBlockquote == true) top = 0;
  if (slice.isBlockquote && next?.isBlockquote == true) bottom = 0;
  if (slice.isHeading && previous != null && !previous.isHeading) {
    top += switch (slice.headingLevel) {
      <= 1 => em * 1.0,
      2 => em * 0.6,
      _ => em * 0.3,
    };
  }
  return EdgeInsets.only(top: top, bottom: bottom);
}

/// Height of the band a scene-break ornament occupies above a paragraph on
/// the scrolling surfaces.
double bookOrnamentBand(AppSettings s, TextScaler scaler) =>
    bookLineExtent(s, scaler) * 1.6;

/// A paragraph's text widget for the scrolling surfaces, with its structure
/// applied: quote indents around it, verse set with hanging indents, centred
/// or level-sized as the source asks.
///
/// [decorate] wraps the bare text widget (before the quote indent) — the
/// scroll view stacks its highlight painters there, in the text's own
/// coordinates — and receives the token ↔ character map of the text as
/// laid out. [styleOf] varies single tokens' colour (guided view).
class BookParagraphText extends StatelessWidget {
  const BookParagraphText({
    super.key,
    required this.slice,
    required this.tokens,
    required this.settings,
    required this.color,
    this.textKey,
    this.styleOf,
    this.decorate,
  });

  final ParagraphSlice slice;
  final List<Token> tokens;
  final AppSettings settings;
  final Color color;
  final Key? textKey;
  final TextStyle Function(TextStyle base, int token)? styleOf;
  final Widget Function(Widget text, TokenCharIndex index)? decorate;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final look = bookParagraphLook(
      slice,
      settings,
      color: color,
      scaler: scaler,
    );
    final style = look.style;
    final styleOf = this.styleOf;
    TextStyle Function(int)? perToken;
    if (styleOf != null) perToken = (t) => styleOf(style, t);

    final indent = bookFirstLineIndent(slice, tokens, settings, scaler);
    final hyphenator = bookHyphenatorFor(slice, tokens, settings);
    final hyphenHang = hyphenator == null
        ? 0.0
        : hyphenMarginFor(style, scaler);

    Widget build(double? width) {
      final verse = slice.hasLineBreaks && width != null;
      final hang = scaler.scale(bookFontSizeOf(settings)) * kVerseHangEm;
      final Widget text;
      final TokenCharIndex index;
      if (!verse && perToken == null && indent == 0 && hyphenator == null) {
        text = Text(
          slice.text,
          key: textKey,
          style: style,
          textAlign: look.align,
        );
        index = TokenCharIndex.forTokens(
          tokens,
          slice.startToken,
          slice.endToken,
        );
      } else {
        final composed = composeParagraph(
          tokens: tokens,
          start: slice.startToken,
          end: slice.endToken,
          style: style,
          styleOf: perToken,
          hang: hang,
          indent: indent,
          hyphenator: hyphenator,
          wraps: verse
              ? verseWraps(
                  tokens: tokens,
                  start: slice.startToken,
                  end: slice.endToken,
                  style: style,
                  width: width,
                  hang: hang,
                  scaler: scaler,
                )
              : const {},
        );
        text = Text.rich(composed.span, key: textKey, textAlign: look.align);
        index = composed.charIndex;
      }
      if (hyphenHang > 0) {
        return Padding(
          padding: EdgeInsets.only(right: hyphenHang),
          child: decorate?.call(text, index) ?? text,
        );
      }
      return decorate?.call(text, index) ?? text;
    }

    final Widget body = slice.hasLineBreaks
        ? LayoutBuilder(builder: (_, c) => build(c.maxWidth))
        : build(null);
    if (look.inset <= 0) return body;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: look.inset),
      child: body,
    );
  }
}

/// The scene-break ornament band shown above [slice], if it opens a new
/// section — the same on both scrolling surfaces.
Widget? bookOrnamentAbove(
  ParagraphSlice slice,
  AppSettings s,
  KaTheme ka,
  TextScaler scaler,
) {
  if (!slice.sectionBreakBefore) return null;
  return SectionOrnament(
    color: ka.inkFaint,
    em: scaler.scale(bookFontSizeOf(s)),
    height: bookOrnamentBand(s, scaler),
  );
}
