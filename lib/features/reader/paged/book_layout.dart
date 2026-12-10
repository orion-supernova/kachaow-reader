import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../models/token.dart';
import '../reader_context.dart';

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
  });

  final int index;

  /// The heading text, or null for untitled front matter.
  final String? title;
  final int firstParagraph;
  final int endParagraph; // exclusive
  final int startToken;
  final int endToken; // exclusive

  bool containsToken(int t) => t >= startToken && t < endToken;
}

/// Chapters longer than this many paragraphs are paginated in independent
/// slices, so a heading-less 5,000-paragraph TXT never has to be laid out in
/// one go before its first page can show. The cost is one short page at each
/// slice seam — roughly every hundred pages.
const int kMaxParagraphsPerSection = 160;

/// Splits paragraphs into chapters at heading runs. Pure, so the table of
/// contents can be built without laying anything out.
List<BookChapter> buildChapters(List<ParagraphSlice> paragraphs) {
  final chapters = <BookChapter>[];
  if (paragraphs.isEmpty) return chapters;
  var start = 0;
  void close(int end) {
    String? title;
    for (var i = start; i < end && paragraphs[i].isHeading; i++) {
      final t = paragraphs[i].text.trim();
      if (t.isEmpty) continue;
      title = title == null ? t : '$title · $t';
    }
    chapters.add(
      BookChapter(
        index: chapters.length,
        title: title,
        firstParagraph: start,
        endParagraph: end,
        startToken: paragraphs[start].startToken,
        endToken: paragraphs[end - 1].endToken,
      ),
    );
  }

  for (var i = 1; i < paragraphs.length; i++) {
    final opensRun = paragraphs[i].isHeading && !paragraphs[i - 1].isHeading;
    if (opensRun) {
      close(i);
      start = i;
    }
  }
  close(paragraphs.length);
  return chapters;
}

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
  });

  final TextStyle body;
  final TextStyle heading;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final double paragraphGap;
  final double headingGapAbove;
  final double headingGapBelow;

  @override
  bool operator ==(Object other) =>
      other is BookTypography &&
      other.body == body &&
      other.heading == heading &&
      other.textAlign == textAlign &&
      other.textScaler == textScaler &&
      other.paragraphGap == paragraphGap &&
      other.headingGapAbove == headingGapAbove &&
      other.headingGapBelow == headingGapBelow;

  @override
  int get hashCode => Object.hash(
    body,
    heading,
    textAlign,
    textScaler,
    paragraphGap,
    headingGapAbove,
    headingGapBelow,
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

class BookPage {
  const BookPage({
    required this.section,
    required this.chapter,
    required this.indexInSection,
    required this.slots,
    required this.lines,
  });

  final int section;
  final int chapter;
  final int indexInSection;
  final List<PageSlot> slots;
  final List<PageLine> lines;

  int get startToken => slots.isEmpty ? 0 : slots.first.startToken;
  int get endToken => slots.isEmpty ? 0 : slots.last.endToken;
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
class LaidOutParagraph {
  LaidOutParagraph(this.painter, this.tokenCharStarts, this.firstToken);

  final TextPainter painter;
  final List<int> tokenCharStarts;
  final int firstToken;

  List<LineBox>? _lines;

  /// Line boxes, stacked from 0.
  List<LineBox> get lines => _lines ??= _computeLines();

  List<LineBox> _computeLines() {
    final metrics = painter.computeLineMetrics();
    final out = <LineBox>[];
    var top = 0.0;
    for (final m in metrics) {
      final mid = Offset(painter.width / 2, top + m.height / 2);
      final pos = painter.getPositionForOffset(mid);
      final range = painter.getLineBoundary(pos);
      out.add(LineBox(top, m.height, range.start));
      top += m.height;
    }
    return out;
  }

  /// The token that contains (or, for an inter-word gap, follows)
  /// [charOffset].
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
    final end = i + 1 < tokenCharStarts.length
        ? tokenCharStarts[i + 1] - 1
        : painter.plainText.length;
    return TextRange(start: start, end: math.max(start, end));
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
  }) : sections = buildSections(chapters, paragraphs: paragraphs) {
    _sectionPages = List<List<BookPage>?>.filled(sections.length, null);
  }

  final List<Token> tokens;
  final List<ParagraphSlice> paragraphs;
  final List<BookChapter> chapters;
  final List<BookSection> sections;
  final BookTypography typography;

  /// The text block's size (page minus margins, header and footer).
  final Size pageSize;
  final int cacheSize;

  late final List<List<BookPage>?> _sectionPages;
  final LinkedHashMap<int, LaidOutParagraph> _cache = LinkedHashMap();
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
    final starts = <int>[];
    final buffer = StringBuffer();
    for (var t = slice.startToken; t < slice.endToken; t++) {
      if (buffer.isNotEmpty) buffer.write(' ');
      starts.add(buffer.length);
      buffer.write(tokens[t].text);
    }
    final painter = TextPainter(
      text: TextSpan(
        text: buffer.toString(),
        style: slice.isHeading ? typography.heading : typography.body,
      ),
      textAlign: slice.isHeading ? TextAlign.start : typography.textAlign,
      textDirection: TextDirection.ltr,
      textScaler: typography.textScaler,
    )..layout(maxWidth: pageSize.width);
    return LaidOutParagraph(painter, starts, slice.startToken);
  }

  double _gapBefore(int paragraph, bool pageTop) {
    if (pageTop) return 0;
    final slice = paragraphs[paragraph];
    final prevHeading = paragraph > 0 && paragraphs[paragraph - 1].isHeading;
    if (slice.isHeading) {
      return prevHeading
          ? typography.paragraphGap * 0.5
          : typography.headingGapAbove;
    }
    return prevHeading ? typography.headingGapBelow : typography.paragraphGap;
  }

  List<BookPage> _paginate(BookSection section) {
    final pages = <BookPage>[];
    final maxH = pageSize.height;
    var slots = <PageSlot>[];
    var lines = <PageLine>[];
    var y = 0.0;

    void flush() {
      if (slots.isEmpty) return;
      pages.add(
        BookPage(
          section: section.index,
          chapter: section.chapter,
          indexInSection: pages.length,
          slots: slots,
          lines: lines,
        ),
      );
      slots = <PageSlot>[];
      lines = <PageLine>[];
      y = 0;
    }

    for (var p = section.firstParagraph; p < section.endParagraph; p++) {
      final laid = paragraph(p);
      final boxes = laid.lines;
      if (boxes.isEmpty) continue;
      final slice = paragraphs[p];

      // Keep a heading with at least two lines of what follows it.
      if (slice.isHeading && slots.isNotEmpty) {
        var need = _gapBefore(p, false) + laid.height;
        final next = p + 1 < section.endParagraph ? p + 1 : null;
        if (next != null && !paragraphs[next].isHeading) {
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
        final gap = _gapBefore(p, slots.isEmpty);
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
        if (slots.isNotEmpty) {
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
  }
}
