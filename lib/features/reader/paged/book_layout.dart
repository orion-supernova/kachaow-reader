import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

import '../../../models/token.dart';
import '../book_paragraph.dart';
import '../figures/book_figures.dart';
import '../book_typography.dart';
import '../hyphenation/book_hyphenator.dart';
import '../hyphenation/display_offsets.dart';
import '../reader_context.dart';
import '../../../core/theme/ka_pigments.dart';

/// A heading inside a chapter that is deeper than the chapter's own level
/// — a sub-entry of the table of contents.
class BookSubheading {
  const BookSubheading({
    required this.title,
    required this.level,
    required this.paragraph,
    required this.startToken,
  });

  final String title;

  /// The heading's own level (deeper than its chapter's).
  final int level;
  final int paragraph;
  final int startToken;
}

/// A chapter of the book: a run of paragraphs opened by one or more heading
/// paragraphs (front matter before the first heading is its own chapter).
class BookChapter {
  const BookChapter({
    required this.index,
    required this.title,
    required this.firstParagraph,
    required this.endParagraph,
    required this.startToken,
    required this.endToken,
    this.level = 1,
    this.subheadings = const [],
  });

  final int index;

  /// The heading text, or null for untitled front matter.
  final String? title;
  final int firstParagraph;
  final int endParagraph; // exclusive
  final int startToken;
  final int endToken; // exclusive

  /// The heading level chapters split at (the shallowest in the book).
  final int level;

  /// Deeper headings inside the chapter, in reading order.
  final List<BookSubheading> subheadings;

  bool containsToken(int t) => t >= startToken && t < endToken;
}

/// Chapters longer than this many paragraphs are paginated in independent
/// slices, so a heading-less 5,000-paragraph TXT never has to be laid out in
/// one go before its first page can show. The cost is one short page at each
/// slice seam — roughly every hundred pages.
const int kMaxParagraphsPerSection = 160;

/// Heading text on one line (a heading with a source line break reads as
/// one title in a list).
String _oneLine(String text) => text.replaceAll('\n', ' ').trim();

/// Splits paragraphs into chapters. Pure, so the table of contents can be
/// built without laying anything out.
///
/// Chapters open only at runs of headings of the *shallowest* level the
/// book uses — a book of `h1` parts with `h2` chapters splits into parts —
/// and every heading of that opening run joins the title ("Chapter 1 · The
/// Boy Who Lived"). Deeper headings later in a chapter don't split it; they
/// become its [BookChapter.subheadings].
List<BookChapter> buildChapters(List<ParagraphSlice> paragraphs) {
  final chapters = <BookChapter>[];
  if (paragraphs.isEmpty) return chapters;
  var top = 7;
  for (final p in paragraphs) {
    if (p.isHeading) top = math.min(top, math.max(1, p.headingLevel));
  }
  if (top == 7) top = 1;
  bool opens(int i) =>
      paragraphs[i].isHeading && math.max(1, paragraphs[i].headingLevel) <= top;

  var start = 0;
  void close(int end) {
    String? title;
    var i = start;
    for (; i < end && paragraphs[i].isHeading; i++) {
      final t = _oneLine(paragraphs[i].text);
      if (t.isEmpty) continue;
      title = title == null ? t : '$title · $t';
    }
    // Front matter (no opening heading) keeps its headings as sub-entries.
    if (!opens(start)) {
      i = start;
      title = null;
    }
    final subs = <BookSubheading>[];
    for (var j = i; j < end; j++) {
      final p = paragraphs[j];
      if (!p.isHeading) continue;
      // Only the first of a run of sub-headings — the rest belong to it.
      if (j > i && paragraphs[j - 1].isHeading) continue;
      final t = _oneLine(p.text);
      if (t.isEmpty) continue;
      subs.add(
        BookSubheading(
          title: t,
          level: math.max(1, p.headingLevel),
          paragraph: j,
          startToken: p.startToken,
        ),
      );
    }
    chapters.add(
      BookChapter(
        index: chapters.length,
        title: title,
        firstParagraph: start,
        endParagraph: end,
        startToken: paragraphs[start].startToken,
        endToken: paragraphs[end - 1].endToken,
        level: top,
        subheadings: subs,
      ),
    );
  }

  for (var i = 1; i < paragraphs.length; i++) {
    final opensRun = opens(i) && !opens(i - 1);
    // A top-level heading right after deeper ones still opens a chapter
    // (the deeper heads just before it are the previous chapter's tail).
    if (opensRun) {
      close(i);
      start = i;
    }
  }
  close(paragraphs.length);
  return chapters;
}

/// Space between [slice] and the paragraph before it ([previous]) when
/// both sit on one page — and, so the two read as the same book, between
/// them on the scrolling surfaces too. Heading air by level, tighter
/// between the paragraphs of one block quotation, a scene break's band.
/// Zero before the book's first paragraph.
double bookGapAbove(
  ParagraphSlice slice,
  ParagraphSlice? previous,
  BookTypography t,
) {
  if (previous == null) return 0;
  final prevHeading = previous.isHeading;
  double gap;
  if (slice.isHeading) {
    gap = prevHeading
        ? t.paragraphGap * 0.5
        : slice.headingLevel >= 3
        ? t.headingGapAbove * 0.6
        : t.headingGapAbove;
  } else if (prevHeading) {
    gap = t.headingGapBelow;
  } else if (slice.isBlockquote && previous.isBlockquote) {
    gap = t.paragraphGap * 0.45;
  } else {
    gap = t.paragraphGap;
  }
  if (slice.sectionBreakBefore) gap = math.max(gap, t.sectionGapPx);
  return gap;
}

/// Space above a picture set below text (on a page and on the scrolling
/// surfaces alike).
double figureGapFor(BookTypography t) => math.max(t.paragraphGap, t.em * 0.9);

/// Space between a picture and its caption.
double figureCaptionGapFor(BookTypography t) => t.em * 0.5;

/// A pagination unit: a whole chapter, or a slice of a very long one.
class BookSection {
  const BookSection({
    required this.index,
    required this.chapter,
    required this.firstParagraph,
    required this.endParagraph,
    required this.startToken,
  });

  final int index;
  final int chapter;
  final int firstParagraph;
  final int endParagraph; // exclusive
  final int startToken;
}

List<BookSection> buildSections(
  List<BookChapter> chapters, {
  int maxParagraphs = kMaxParagraphsPerSection,
  required List<ParagraphSlice> paragraphs,
}) {
  final out = <BookSection>[];
  for (final c in chapters) {
    for (var p = c.firstParagraph; p < c.endParagraph; p += maxParagraphs) {
      out.add(
        BookSection(
          index: out.length,
          chapter: c.index,
          firstParagraph: p,
          endParagraph: math.min(p + maxParagraphs, c.endParagraph),
          startToken: paragraphs[p].startToken,
        ),
      );
    }
  }
  return out;
}

/// Everything that decides how text is measured. Two layouts with equal
/// typography and page size paginate identically.
class BookTypography {
  const BookTypography({
    required this.body,
    required this.heading,
    required this.textAlign,
    required this.textScaler,
    required this.paragraphGap,
    required this.headingGapAbove,
    required this.headingGapBelow,
    this.quote,
    this.quoteIndent,
    this.verseHang,
    this.sectionGap,
    this.ornament = KaPigments.ornament,
    this.headingLevels = const [],
    this.firstLineIndent = 0,
    this.hyphenate = false,
  });

  final TextStyle body;

  /// Level-1 heading style; deeper levels come from [headingLevels].
  final TextStyle heading;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final double paragraphGap;
  final double headingGapAbove;
  final double headingGapBelow;

  /// Block-quotation type (null = body, a touch smaller).
  final TextStyle? quote;

  /// Block-quotation indent on each side (null = 1.5 em).
  final double? quoteIndent;

  /// A wrapped verse line's continuation indent (null = 1.5 em).
  final double? verseHang;

  /// Space a scene break opens between paragraphs (null = 2.2 lines).
  final double? sectionGap;

  /// Scene-break ornament colour.
  final Color ornament;

  /// Heading styles for levels 1–6 (empty = derived from [heading]).
  final List<TextStyle> headingLevels;

  /// First-line indent of the body paragraphs that take one (see
  /// [bookParagraphIndents]), in logical pixels; 0 = none.
  final double firstLineIndent;

  /// Hyphenate body paragraphs (see [bookParagraphHyphenates]) in the
  /// book's detected language. Display-only: soft hyphens go into the
  /// laid-out text, never the tokens.
  final bool hyphenate;

  double get em => textScaler.scale(body.fontSize ?? 14);

  TextStyle headingFor(int level) {
    final l = level.clamp(1, 6);
    if (l - 1 < headingLevels.length) return headingLevels[l - 1];
    if (l == 1) return heading;
    final size = (body.fontSize ?? 14) * headingScale(l);
    return heading.copyWith(fontSize: size);
  }

  TextStyle get quoteStyle =>
      quote ?? body.copyWith(fontSize: (body.fontSize ?? 14) * kQuoteScale);
  double get quoteInsetPx => quoteIndent ?? em * kQuoteIndentEm;
  double get verseHangPx => verseHang ?? em * kVerseHangEm;
  double get sectionGapPx => sectionGap ?? em * (body.height ?? 1.4) * 2.2;

  @override
  bool operator ==(Object other) =>
      other is BookTypography &&
      other.body == body &&
      other.heading == heading &&
      other.textAlign == textAlign &&
      other.textScaler == textScaler &&
      other.paragraphGap == paragraphGap &&
      other.headingGapAbove == headingGapAbove &&
      other.headingGapBelow == headingGapBelow &&
      other.quote == quote &&
      other.quoteIndent == quoteIndent &&
      other.verseHang == verseHang &&
      other.sectionGap == sectionGap &&
      other.ornament == ornament &&
      other.firstLineIndent == firstLineIndent &&
      other.hyphenate == hyphenate &&
      _sameStyles(other.headingLevels, headingLevels);

  static bool _sameStyles(List<TextStyle> a, List<TextStyle> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    body,
    heading,
    textAlign,
    textScaler,
    paragraphGap,
    headingGapAbove,
    headingGapBelow,
    quote,
    quoteIndent,
    verseHang,
    sectionGap,
    ornament,
    Object.hashAll(headingLevels),
    firstLineIndent,
    hyphenate,
  );
}

/// One visual line on a page, in page-content coordinates.
class PageLine {
  const PageLine({
    required this.top,
    required this.height,
    required this.startToken,
    required this.endToken,
  });

  final double top;
  final double height;
  final int startToken;
  final int endToken; // exclusive

  double get bottom => top + height;
  int get wordCount => math.max(1, endToken - startToken);
}

/// A vertical strip of one paragraph placed on a page: lines
/// [sourceTop, sourceTop + height) of the paragraph's layout, drawn at [top].
class PageSlot {
  const PageSlot({
    required this.paragraph,
    required this.top,
    required this.sourceTop,
    required this.height,
    required this.startToken,
    required this.endToken,
  });

  final int paragraph;
  final double top;
  final double sourceTop;
  final double height;
  final int startToken;
  final int endToken; // exclusive
}

/// An illustration placed on a page, in page-content coordinates.
class PageFigure {
  const PageFigure({
    required this.figure,
    required this.rect,
    required this.token,
    this.captionTop,
  });

  /// Index into the layout's [BookFigures.all].
  final int figure;

  /// The picture's box.
  final Rect rect;

  /// The first token after the figure (the end of the paragraph it
  /// follows): a page holding only pictures sits at this token.
  final int token;

  /// Top of the caption under the picture; null when none is drawn.
  final double? captionTop;
}

class BookPage {
  const BookPage({
    required this.section,
    required this.chapter,
    required this.indexInSection,
    required this.slots,
    required this.lines,
    this.ornaments = const [],
    this.figures = const [],
  });

  final int section;
  final int chapter;
  final int indexInSection;
  final List<PageSlot> slots;
  final List<PageLine> lines;

  /// Vertical centres (page-content coordinates) of scene-break ornaments.
  final List<double> ornaments;

  /// Illustrations on the page. They hold no tokens: a page of pictures
  /// alone spans the empty range at the token after them.
  final List<PageFigure> figures;

  int get startToken => slots.isNotEmpty
      ? slots.first.startToken
      : figures.isNotEmpty
      ? figures.first.token
      : 0;
  int get endToken => slots.isNotEmpty
      ? slots.last.endToken
      : figures.isNotEmpty
      ? figures.last.token
      : 0;
  bool containsToken(int t) => t >= startToken && t < endToken;

  int get wordCount => endToken - startToken;
}

/// Addresses a page as (section, page-in-section).
class PageRef {
  const PageRef(this.section, this.page);
  final int section;
  final int page;

  @override
  bool operator ==(Object other) =>
      other is PageRef && other.section == section && other.page == page;

  @override
  int get hashCode => Object.hash(section, page);

  @override
  String toString() => 'PageRef($section:$page)';
}

/// Two facing pages. [left] is null on the book's first spread (page 1 is
/// a right-hand page) and [right] is null when the book ends on a left page.
@immutable
class Spread {
  const Spread(this.left, this.right);

  final PageRef? left;
  final PageRef? right;

  /// The first page shown — the spread's anchor.
  PageRef? get first => left ?? right;

  List<PageRef> get pages => [?left, ?right];

  @override
  bool operator ==(Object other) =>
      other is Spread && other.left == left && other.right == right;

  @override
  int get hashCode => Object.hash(left, right);

  @override
  String toString() => 'Spread($left | $right)';
}

/// The spread that shows 0-based global page [page]: page 0 (folio 1)
/// opens spread 0 alone on the right; after that 1|2 is spread 1, 3|4
/// spread 2, and so on.
int spreadIndexOf(int page) => (page + 1) ~/ 2;

/// 0-based global pages of spread [spread]: (left, right). The left page
/// is null for spread 0.
(int?, int) spreadPages(int spread) =>
    (spread == 0 ? null : spread * 2 - 1, spread * 2);

/// One line box of a laid-out paragraph: its stacked top, height, and the
/// first character it shows.
class LineBox {
  const LineBox(this.top, this.height, this.firstChar);
  final double top;
  final double height;
  final int firstChar;
}

/// A paragraph laid out at the page width, plus where each token starts in
/// its text so layout positions map back to the token stream.
///
/// The painter's coordinates are the paragraph's own; it is drawn [dx] in
/// from the text block's left edge (block quotations are indented).
class LaidOutParagraph {
  LaidOutParagraph(
    this.painter,
    this.tokenCharStarts,
    this.firstToken, {
    List<int>? tokenCharEnds,
    this.dx = 0,
    this.offsets = DisplayOffsetMap.identity,
  }) : tokenCharEnds =
           tokenCharEnds ??
           [
             for (var i = 0; i < tokenCharStarts.length; i++)
               i + 1 < tokenCharStarts.length
                   ? tokenCharStarts[i + 1] - 1
                   : painter.plainText.length,
           ];

  final TextPainter painter;
  final List<int> tokenCharStarts;

  /// Exclusive end of each token's own characters.
  final List<int> tokenCharEnds;
  final int firstToken;

  /// Horizontal offset of the painter inside the text block.
  final double dx;

  /// Display ↔ source offsets of the painter's text (indent and verse
  /// placeholders, soft hyphens). Token tables above are display offsets.
  final DisplayOffsetMap offsets;

  List<LineBox>? _lines;

  /// Line boxes, stacked from 0.
  List<LineBox> get lines => _lines ??= _computeLines();

  List<LineBox> _computeLines() {
    final metrics = painter.computeLineMetrics();
    final text = painter.plainText;
    final out = <LineBox>[];
    var top = 0.0;
    for (final m in metrics) {
      final mid = Offset(painter.width / 2, top + m.height / 2);
      final pos = painter.getPositionForOffset(mid);
      final range = painter.getLineBoundary(pos);
      // A verse continuation opens with its indent placeholder: the line's
      // first *word* is what follows it.
      var first = range.start;
      while (first < text.length &&
          (text.codeUnitAt(first) == 0xFFFC ||
              text.codeUnitAt(first) == 0x0A)) {
        first++;
      }
      out.add(LineBox(top, m.height, first));
      top += m.height;
    }
    return out;
  }

  /// The token that contains [charOffset] (a separator belongs to the token
  /// before it).
  int tokenAtChar(int charOffset) {
    var lo = 0, hi = tokenCharStarts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (tokenCharStarts[mid] <= charOffset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return firstToken + lo;
  }

  /// The character range of token [token] (absolute index) in the text.
  TextRange charRangeOf(int token) {
    final i = (token - firstToken).clamp(0, tokenCharStarts.length - 1);
    final start = tokenCharStarts[i];
    return TextRange(start: start, end: math.max(start, tokenCharEnds[i]));
  }

  double get height => painter.height;

  void dispose() => painter.dispose();
}

/// Lays a book out into pages.
///
/// Pagination is per [BookSection] and lazy: [ensureSection] lays out one
/// section on demand (the reader asks for the current one first), and
/// [paginateNextPending] lets the host fill in the rest a section per idle
/// frame. Paragraph layouts are cached in a bounded LRU so a long book never
/// holds every [TextPainter] at once — evicted paragraphs are simply laid
/// out again when their page is painted.
class BookLayout {
  BookLayout({
    required this.tokens,
    required this.paragraphs,
    required this.chapters,
    required this.typography,
    required this.pageSize,
    this.cacheSize = 240,
    BookFigures? figures,
  }) : figures = figures ?? BookFigures.empty,
       sections = buildSections(chapters, paragraphs: paragraphs) {
    _sectionPages = List<List<BookPage>?>.filled(sections.length, null);
  }

  final List<Token> tokens;
  final List<ParagraphSlice> paragraphs;
  final List<BookChapter> chapters;
  final List<BookSection> sections;
  final BookTypography typography;

  /// The book's illustrations (none for most books).
  final BookFigures figures;

  /// The text block's size (page minus margins, header and footer).
  final Size pageSize;
  final int cacheSize;

  late final List<List<BookPage>?> _sectionPages;
  final LinkedHashMap<int, LaidOutParagraph> _cache = LinkedHashMap();

  /// Caption layouts by figure index (null: the figure has no caption).
  final Map<int, TextPainter?> _captions = {};
  bool _disposed = false;

  bool get isEmpty => sections.isEmpty;

  /// Whether every section has been paginated (global page numbers known).
  bool get isComplete => _sectionPages.every((p) => p != null);

  int get paginatedSections => _sectionPages.where((p) => p != null).length;

  /// Pages of [section], laying it out now if needed.
  List<BookPage> ensureSection(int section) =>
      _sectionPages[section] ??= _paginate(sections[section]);

  List<BookPage>? pagesIfReady(int section) => _sectionPages[section];

  /// Paginates one not-yet-laid-out section, nearest to [near] first.
  /// Returns false when nothing was left to do.
  bool paginateNextPending({int near = 0}) {
    if (_disposed) return false;
    for (var d = 0; d < sections.length; d++) {
      for (final s in [near + d, near - d]) {
        if (s < 0 || s >= sections.length) continue;
        if (_sectionPages[s] == null) {
          ensureSection(s);
          return true;
        }
      }
    }
    return false;
  }

  BookPage page(PageRef ref) => ensureSection(ref.section)[ref.page];

  int sectionForToken(int token) {
    var lo = 0, hi = sections.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (sections[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  int chapterForToken(int token) {
    var lo = 0, hi = chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (chapters[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The page showing [token].
  PageRef refForToken(int token) {
    if (sections.isEmpty) return const PageRef(0, 0);
    final s = sectionForToken(token.clamp(0, math.max(0, tokens.length - 1)));
    final pages = ensureSection(s);
    var lo = 0, hi = pages.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (pages[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return PageRef(s, lo);
  }

  PageRef? next(PageRef ref) {
    final pages = ensureSection(ref.section);
    if (ref.page + 1 < pages.length) return PageRef(ref.section, ref.page + 1);
    if (ref.section + 1 < sections.length) return PageRef(ref.section + 1, 0);
    return null;
  }

  PageRef? previous(PageRef ref) {
    if (ref.page > 0) return PageRef(ref.section, ref.page - 1);
    if (ref.section > 0) {
      final pages = ensureSection(ref.section - 1);
      return PageRef(ref.section - 1, pages.length - 1);
    }
    return null;
  }

  /// 0-based page number in the whole book, once the sections before it are
  /// paginated; null while unknown.
  int? globalPageIndex(PageRef ref) {
    var n = 0;
    for (var s = 0; s < ref.section; s++) {
      final pages = _sectionPages[s];
      if (pages == null) return null;
      n += pages.length;
    }
    return n + ref.page;
  }

  /// Total pages, once [isComplete].
  int? get totalPages {
    if (!isComplete) return null;
    var n = 0;
    for (final p in _sectionPages) {
      n += p!.length;
    }
    return n;
  }

  /// The page at global index [index] (needs the sections before it).
  PageRef? refForGlobalIndex(int index) {
    var n = 0;
    for (var s = 0; s < sections.length; s++) {
      final pages = _sectionPages[s];
      if (pages == null) return null;
      if (index < n + pages.length) return PageRef(s, index - n);
      n += pages.length;
    }
    return null;
  }

  /// Pages remaining in the chapter after [ref] (0 on its last page), when
  /// every section of that chapter is paginated.
  int? pagesLeftInChapter(PageRef ref) {
    final chapter = sections[ref.section].chapter;
    final here = _sectionPages[ref.section];
    if (here == null) return null;
    var left = here.length - 1 - ref.page;
    for (var s = ref.section + 1; s < sections.length; s++) {
      if (sections[s].chapter != chapter) break;
      final pages = _sectionPages[s];
      if (pages == null) return null;
      left += pages.length;
    }
    return left;
  }

  /// Lays out every section up to and including [section], so global page
  /// numbers through it are known.
  void ensureThrough(int section) {
    for (var s = 0; s <= section && s < sections.length; s++) {
      ensureSection(s);
    }
  }

  /// The page at global index [index], laying sections out as needed; null
  /// past the end of the book.
  PageRef? refAtGlobal(int index) {
    if (index < 0) return null;
    var n = 0;
    for (var s = 0; s < sections.length; s++) {
      final pages = ensureSection(s);
      if (index < n + pages.length) return PageRef(s, index - n);
      n += pages.length;
    }
    return null;
  }

  /// The two-page spread showing [ref].
  ///
  /// Spreads pair pages by their global number like a printed book: page 1
  /// is a right-hand page on its own, then 2|3, 4|5… — odd pages always on
  /// the right. That pairing needs the global number, so the sections
  /// before [ref] are laid out first (spreads only appear on big screens,
  /// where that is quick).
  Spread spreadOf(PageRef ref) {
    if (sections.isEmpty) return const Spread(null, null);
    ensureThrough(ref.section);
    final g = globalPageIndex(ref)!;
    final (left, right) = spreadPages(spreadIndexOf(g));
    return Spread(left == null ? null : refAtGlobal(left), refAtGlobal(right));
  }

  /// The spread after [s], or null on the last one.
  Spread? nextSpread(Spread s) {
    final last = s.right ?? s.left;
    if (last == null) return null;
    final n = next(last);
    return n == null ? null : spreadOf(n);
  }

  /// The spread before [s], or null on the first one.
  Spread? previousSpread(Spread s) {
    final first = s.left ?? s.right;
    if (first == null) return null;
    final p = previous(first);
    return p == null ? null : spreadOf(p);
  }

  /// 0-based global page of [token], only if its section (and every one
  /// before it) is already paginated — never lays anything out.
  int? pageOfTokenIfKnown(int token) {
    if (sections.isEmpty) return null;
    final s = sectionForToken(token);
    final pages = _sectionPages[s];
    if (pages == null) return null;
    var lo = 0, hi = pages.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (pages[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return globalPageIndex(PageRef(s, lo));
  }

  /// The first global page index of each chapter, when known.
  int? chapterStartPage(int chapter) {
    final s = sections.indexWhere((x) => x.chapter == chapter);
    if (s < 0) return null;
    return globalPageIndex(PageRef(s, 0));
  }

  // ---- Paragraph layout -------------------------------------------------

  /// The laid-out paragraph [index], from the cache or freshly measured.
  LaidOutParagraph paragraph(int index) {
    final hit = _cache.remove(index);
    if (hit != null) {
      _cache[index] = hit; // refresh LRU position
      return hit;
    }
    final laid = _layoutParagraph(index);
    _cache[index] = laid;
    while (_cache.length > cacheSize) {
      final oldest = _cache.keys.first;
      _cache.remove(oldest)!.dispose();
    }
    return laid;
  }

  LaidOutParagraph _layoutParagraph(int index) {
    final slice = paragraphs[index];
    final t = typography;
    final style = slice.isHeading
        ? t.headingFor(slice.headingLevel)
        : slice.isBlockquote
        ? t.quoteStyle
        : t.body;
    final inset = slice.isBlockquote && !slice.isHeading ? t.quoteInsetPx : 0.0;
    final width = math.max(40.0, pageSize.width - inset * 2);
    final align = slice.isCentered
        ? TextAlign.center
        : slice.isHeading || slice.hasLineBreaks
        ? TextAlign.start
        : t.textAlign;
    final hang = t.verseHangPx;
    final indent = t.firstLineIndent > 0 && bookParagraphIndents(slice, tokens)
        ? t.firstLineIndent
        : 0.0;
    final hyphenator = t.hyphenate && bookParagraphHyphenates(slice)
        ? BookHyphenator.forTokens(tokens)
        : null;
    // Hyphenated paragraphs are set half a hyphen narrower so a line-end
    // hyphen hangs only half into the margin (see [hyphenMarginFor]).
    final measure = hyphenator == null
        ? width
        : math.max(40.0, width - hyphenMarginFor(style, t.textScaler));
    final composed = composeParagraph(
      tokens: tokens,
      start: slice.startToken,
      end: slice.endToken,
      style: style,
      hang: hang,
      indent: indent,
      hyphenator: hyphenator,
      wraps: slice.hasLineBreaks
          ? verseWraps(
              tokens: tokens,
              start: slice.startToken,
              end: slice.endToken,
              style: style,
              width: width,
              hang: hang,
              scaler: t.textScaler,
            )
          : const {},
    );
    final painter = TextPainter(
      text: composed.span,
      textAlign: align,
      textDirection: TextDirection.ltr,
      textScaler: t.textScaler,
    );
    if (composed.placeholders > 0) {
      painter.setPlaceholderDimensions(composed.placeholderDimensions);
    }
    painter.layout(minWidth: measure, maxWidth: measure);
    return LaidOutParagraph(
      painter,
      composed.charIndex.starts,
      slice.startToken,
      tokenCharEnds: composed.charIndex.ends,
      dx: inset,
      offsets: composed.charIndex.offsets,
    );
  }

  /// Space above [paragraph]: none at the top of a page (but a scene break
  /// there keeps one plain line of air — never an ornament alone at the
  /// head of a page); a scene break's band elsewhere; heading air by
  /// level; tighter between the paragraphs of one block quotation.
  double _gapBefore(int paragraph, bool pageTop, {bool opensSection = false}) {
    final slice = paragraphs[paragraph];
    final t = typography;
    if (pageTop) {
      return slice.sectionBreakBefore && !opensSection
          ? t.em * (t.body.height ?? 1.4)
          : 0;
    }
    return bookGapAbove(
      slice,
      paragraph > 0 ? paragraphs[paragraph - 1] : null,
      t,
    );
  }

  /// Whether a scene-break ornament is drawn above [paragraph] when it is
  /// placed below other text on the page.
  bool _ornamentBefore(int paragraph, bool pageTop) =>
      !pageTop && paragraphs[paragraph].sectionBreakBefore;

  // ---- Figures ------------------------------------------------------------

  /// The caption of figure [index] laid out at the text width (at most
  /// [kFigureCaptionMaxLines] lines), or null.
  TextPainter? captionPainter(int index) => _captions.putIfAbsent(index, () {
    final text = figures.all[index].caption?.trim();
    if (text == null || text.isEmpty) return null;
    final painter = TextPainter(
      text: TextSpan(text: text, style: figureCaptionStyle(typography.body)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: typography.textScaler,
      maxLines: kFigureCaptionMaxLines,
      ellipsis: '…',
    )..layout(maxWidth: math.max(40.0, pageSize.width));
    return painter;
  });

  double get figureGap => figureGapFor(typography);
  double get captionGap => figureCaptionGapFor(typography);

  /// The picture box and caption height of figure [index] when it is
  /// placed alone at the head of a page: as large as [fitFigure] allows
  /// within the page. A caption that would squeeze the picture below a
  /// third of the page is left off rather than let the picture overflow.
  (Size, double) _figureBox(int index, double maxHeight) {
    final f = figures.all[index];
    final caption = captionPainter(index);
    var captionHeight = caption == null ? 0.0 : captionGap + caption.height;
    if (maxHeight - captionHeight < maxHeight * 0.34) captionHeight = 0;
    final size = fitFigure(
      f,
      maxWidth: pageSize.width,
      maxHeight: maxHeight - captionHeight,
    );
    return (size, captionHeight);
  }

  List<BookPage> _paginate(BookSection section) {
    final pages = <BookPage>[];
    final maxH = pageSize.height;
    var slots = <PageSlot>[];
    var lines = <PageLine>[];
    var ornaments = <double>[];
    var placed = <PageFigure>[];
    var y = 0.0;

    bool pageEmpty() => slots.isEmpty && placed.isEmpty;

    void flush() {
      if (pageEmpty()) return;
      pages.add(
        BookPage(
          section: section.index,
          chapter: section.chapter,
          indexInSection: pages.length,
          slots: slots,
          lines: lines,
          ornaments: ornaments,
          figures: placed,
        ),
      );
      slots = <PageSlot>[];
      lines = <PageLine>[];
      ornaments = <double>[];
      placed = <PageFigure>[];
      y = 0;
    }

    // The pictures after paragraph [p]. Each goes below the text if it
    // fits there — or, shrunk by no more than a quarter, if it isn't a
    // tall plate (those get a page of their own); under a lone heading by
    // up to half, so chapter art stays with its title. Otherwise it opens
    // the next page, scaled to fit it. A picture never overflows the page.
    void placeFigures(int p) {
      for (final index in figures.after(p)) {
        var (size, captionHeight) = _figureBox(index, maxH);
        if (!pageEmpty()) {
          final room = maxH - (y + figureGap) - captionHeight;
          if (size.height > room + 0.5) {
            final underHeading =
                slots.isNotEmpty &&
                slots.every((s) => paragraphs[s.paragraph].isHeading);
            final shrunk = room <= 0
                ? Size.zero
                : fitFigure(
                    figures.all[index],
                    maxWidth: pageSize.width,
                    maxHeight: room,
                  );
            final tall = size.height + captionHeight > maxH * 0.6;
            final floor = underHeading
                ? 0.5
                : tall
                ? double.infinity
                : 0.75;
            if (room > 0 &&
                shrunk.height >= size.height * floor &&
                shrunk.height >= typography.em * 3) {
              size = shrunk;
            } else {
              flush();
            }
          }
        }
        final top = pageEmpty() ? 0.0 : y + figureGap;
        final rect = Rect.fromLTWH(
          (pageSize.width - size.width) / 2,
          top,
          size.width,
          size.height,
        );
        placed.add(
          PageFigure(
            figure: index,
            rect: rect,
            token: paragraphs[p].endToken,
            captionTop: captionHeight > 0 ? rect.bottom + captionGap : null,
          ),
        );
        y = rect.bottom + captionHeight;
      }
    }

    for (var p = section.firstParagraph; p < section.endParagraph; p++) {
      final laid = paragraph(p);
      final boxes = laid.lines;
      if (boxes.isEmpty) {
        placeFigures(p);
        continue;
      }
      final slice = paragraphs[p];

      // Keep a heading with at least two lines of what follows it (or
      // with the picture that follows it).
      if (slice.isHeading && !pageEmpty()) {
        var need = _gapBefore(p, false) + laid.height;
        final next = p + 1 < section.endParagraph ? p + 1 : null;
        final art = figures.after(p);
        if (art.isNotEmpty) {
          final (size, _) = _figureBox(art.first, maxH);
          need += figureGap + size.height * 0.5;
        } else if (next != null && !paragraphs[next].isHeading) {
          final nb = paragraph(next).lines;
          need += typography.headingGapBelow;
          for (var i = 0; i < math.min(2, nb.length); i++) {
            need += nb[i].height;
          }
        }
        if (y + need > maxH) flush();
      }

      var line = 0;
      while (line < boxes.length) {
        // Only a paragraph's first line takes the space above it; the rest of
        // a split paragraph starts flush at the head of its new page.
        final gap = line == 0
            ? _gapBefore(
                p,
                pageEmpty(),
                opensSection: p == section.firstParagraph,
              )
            : 0.0;
        final top = y + gap;
        final srcTop = boxes[line].top;

        // How many of the remaining lines fit below `top`?
        var fit = 0;
        while (line + fit < boxes.length) {
          final b = boxes[line + fit];
          if (top + (b.top + b.height - srcTop) > maxH + 0.5) break;
          fit++;
        }

        final remaining = boxes.length - line;
        if (!pageEmpty()) {
          // Orphan control: never leave a paragraph's lone first line at
          // the foot of a page.
          if (line == 0 && fit == 1 && remaining > 1) fit = 0;
          // Widow control: never strand a paragraph's lone last line at the
          // head of the next page — pull one more line over with it.
          if (fit > 0 && remaining - fit == 1 && fit >= 3) fit--;
          if (fit == 0) {
            flush();
            continue;
          }
        } else if (fit == 0) {
          fit = 1; // a single line taller than the page — place it anyway
        }

        if (line == 0 && _ornamentBefore(p, pageEmpty())) {
          ornaments.add(y + gap / 2);
        }
        final last = boxes[line + fit - 1];
        final height = last.top + last.height - srcTop;
        final startTok = laid.tokenAtChar(boxes[line].firstChar);
        final endTok = line + fit < boxes.length
            ? laid.tokenAtChar(boxes[line + fit].firstChar)
            : slice.endToken;
        for (var i = line; i < line + fit; i++) {
          final b = boxes[i];
          final ls = laid.tokenAtChar(b.firstChar);
          final le = i + 1 < boxes.length
              ? laid.tokenAtChar(boxes[i + 1].firstChar)
              : slice.endToken;
          lines.add(
            PageLine(
              top: top + (b.top - srcTop),
              height: b.height,
              startToken: ls,
              endToken: math.max(le, ls + 1),
            ),
          );
        }
        slots.add(
          PageSlot(
            paragraph: p,
            top: top,
            sourceTop: srcTop,
            height: height,
            startToken: startTok,
            endToken: math.max(endTok, startTok + 1),
          ),
        );
        y = top + height;
        line += fit;
        if (line < boxes.length) flush();
      }
      placeFigures(p);
    }
    flush();
    if (pages.isEmpty) {
      // An all-empty section still needs a page to stand on.
      pages.add(
        BookPage(
          section: section.index,
          chapter: section.chapter,
          indexInSection: 0,
          slots: [
            PageSlot(
              paragraph: section.firstParagraph,
              top: 0,
              sourceTop: 0,
              height: 0,
              startToken: section.startToken,
              endToken: section.startToken + 1,
            ),
          ],
          lines: const [],
        ),
      );
    }
    return pages;
  }

  void dispose() {
    _disposed = true;
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
    for (final c in _captions.values) {
      c?.dispose();
    }
    _captions.clear();
  }
}
