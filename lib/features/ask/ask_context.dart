import 'dart:math' as math;

import '../../models/token.dart';
import '../reader/paged/book_layout.dart';
import '../reader/reader_context.dart';
import '../recaps/recap_cache.dart';
import '../recaps/recap_ranges.dart';
import 'ask_models.dart';

/// Spoiler-safe context for Ask: what the model may know about the book.
///
/// The one rule: nothing past the reader's position, ever. The context is
/// the current chapter up to the position (its end kept when it is long),
/// then earlier chapters, most recent first, as recaps where the recaps
/// feature has written them and as their closing pages where not, until
/// the model's window is full. Chapters that no longer fit are named only.
///
/// Every span read here ends at or before the position, and every recap
/// used was written from a span that does. The reader's "reached" mark
/// (recaps) is deliberately not used: after jumping back, Ask still knows
/// only up to where the reader is now.

/// A recap of part of the book, written earlier by the recaps feature.
class AskSummary {
  const AskSummary(this.span, this.text);

  final TokenSpan span;
  final String text;
}

/// One block of the context.
class AskContextSection {
  const AskContextSection({
    required this.span,
    required this.text,
    required this.summary,
    this.title,
  });

  final TokenSpan span;
  final String text;

  /// A recap rather than the book's own words.
  final bool summary;
  final String? title;
}

/// What the model gets to know.
class AskContext {
  const AskContext({
    required this.position,
    this.earlier = const [],
    this.earlierTitles = const [],
    this.chapterTitle,
    this.chapterSummary,
    this.current = '',
    this.currentSpan = const TokenSpan(0, 0),
    this.currentClipped = false,
    this.idealChars = 0,
  });

  /// The reader's position (exclusive): nothing at or past it is included.
  final int position;

  /// Earlier chapters, in reading order.
  final List<AskContextSection> earlier;

  /// Earlier chapters that didn't fit, by title, in reading order.
  final List<String> earlierTitles;
  final String? chapterTitle;

  /// A recap of the current chapter's opening, when [current] had to drop it.
  final String? chapterSummary;

  /// The current chapter's text up to the position.
  final String current;
  final TokenSpan currentSpan;

  /// True when the chapter's opening was left out to fit.
  final bool currentClipped;

  /// About how many characters everything worth including would take (for
  /// choosing a model with a bigger window).
  final int idealChars;

  bool get isEmpty => current.trim().isEmpty && earlier.isEmpty;

  /// The furthest token any included text reaches (exclusive).
  int get reachedEnd =>
      [currentSpan.end, for (final s in earlier) s.span.end].fold(0, math.max);

  /// The context as the model reads it.
  String render() {
    final b = StringBuffer();
    if (earlierTitles.isNotEmpty) {
      b.writeln('EARLIER CHAPTERS, NOT INCLUDED HERE:');
      for (final t in earlierTitles) {
        b.writeln('- $t');
      }
      b.writeln();
    }
    for (final s in earlier) {
      final name = s.title == null ? 'An earlier part' : '"${s.title}"';
      b.writeln(
        s.summary
            ? 'EARLIER CHAPTER $name, IN SUMMARY:'
            : 'EARLIER CHAPTER $name, ITS LAST PAGES:',
      );
      b.writeln(s.text.trim());
      b.writeln();
    }
    if (chapterSummary != null) {
      b.writeln('THE START OF THE CURRENT CHAPTER, IN SUMMARY:');
      b.writeln(chapterSummary!.trim());
      b.writeln();
    }
    if (current.trim().isNotEmpty) {
      final name = chapterTitle == null ? '' : ' "$chapterTitle"';
      b.writeln(
        currentClipped
            ? 'THE CURRENT CHAPTER$name, ITS MOST RECENT PAGES UP TO WHERE THE READER IS NOW:'
            : 'THE CURRENT CHAPTER$name, UP TO WHERE THE READER IS NOW:',
      );
      b.writeln(current.trim());
      b.writeln();
    }
    b.write("[THE READER'S POSITION. NOTHING AFTER THIS POINT IS KNOWN.]");
    return b.toString();
  }
}

/// Characters of context that fit [kind]'s window of [contextTokens],
/// leaving room for the instructions, the conversation, the question and
/// the answer (same cautious ~2.6 characters a token as recaps).
int askContextBudget(AskEngineKind kind, int contextTokens) => switch (kind) {
  AskEngineKind.onDevice => maxChunkChars(
    contextTokens > 0 ? contextTokens : 4096,
    reserveTokens: 1500,
  ),
  AskEngineKind.privateCloud => maxChunkChars(
    contextTokens > 0 ? contextTokens : 32768,
    reserveTokens: 3500,
  ),
  // Bounded by the server's limit, and kept well under it.
  AskEngineKind.cloud => 120000,
};

/// The recaps in [entries] (a [RecapCache.entries] map) that may be used at
/// [position]: chapter recaps and chunk summaries whose span ends at or
/// before it. One per span, preferring [language].
List<AskSummary> askSummariesFrom(
  Map<String, String> entries, {
  required int position,
  String? language,
}) {
  final bySpan = <TokenSpan, ({String text, bool preferred})>{};
  entries.forEach((key, text) {
    final k = RecapCache.parseKey(key);
    if (k == null || text.trim().isEmpty) return;
    if (k.kind != 'chapter' && k.kind != 'chunk') return;
    if (k.span.isEmpty || k.span.end > position) return; // never ahead
    final preferred = language != null && k.language == language;
    final have = bySpan[k.span];
    if (have == null || (preferred && !have.preferred)) {
      bySpan[k.span] = (text: text.trim(), preferred: preferred);
    }
  });
  final out = [for (final e in bySpan.entries) AskSummary(e.key, e.value.text)]
    ..sort((a, b) => a.span.start.compareTo(b.span.start));
  return out;
}

final _matterTitle = RegExp(
  r'^\s*(?:\d+[.)]?\s*)?(?:acknowledg(?:e)?ments?|thanks|copyright|dedication|'
  r'contents|table of contents|about the authors?|also by|praise for|'
  r'epigraph|title page|colophon|credits|'
  r'teşekkür(?:ler)?|tesekkur(?:ler)?|içindekiler|icindekiler|ithaf|künye|'
  r'yazar hakkinda|yazarin diğer kitaplari|telif hakki)(?![\p{L}\p{N}])',
  unicode: true,
);

/// Whether a chapter titled [title] is front or back matter (thanks,
/// copyright, contents…): not part of the story, so Ask leaves it out.
bool isBookMatterTitle(String? title) {
  if (title == null) return false;
  // Turkish dotted/dotless i folded to a plain i before lower-casing.
  final t = title
      .replaceAll('İ', 'i')
      .replaceAll('I', 'i')
      .replaceAll('ı', 'i')
      .toLowerCase()
      .replaceAll('i̇', 'i')
      .trim();
  return _matterTitle.hasMatch(t);
}

/// Builds the context for a reader at [position] (exclusive), within
/// [budgetChars].
AskContext buildAskContext({
  required List<Token> tokens,
  required List<ParagraphSlice> paragraphs,
  required List<BookChapter> chapters,
  required int position,
  required int budgetChars,
  List<AskSummary> summaries = const [],
}) {
  final pos = position.clamp(0, tokens.length);
  if (pos == 0 || paragraphs.isEmpty || budgetChars <= 0) {
    return AskContext(position: pos);
  }
  // Recaps written for spans past the position never come in, whoever
  // passes them.
  final usable = [
    for (final s in summaries)
      if (!s.span.isEmpty && s.span.end <= pos) s,
  ];

  // The chapter the last read word belongs to.
  final all = chapters.isEmpty
      ? [
          BookChapter(
            index: 0,
            title: null,
            firstParagraph: 0,
            endParagraph: paragraphs.length,
            startToken: 0,
            endToken: tokens.length,
          ),
        ]
      : chapters;
  var ci = 0;
  for (var i = 0; i < all.length; i++) {
    if (all[i].startToken < pos) ci = i;
  }
  final chapter = all[ci];
  final curSpan = TokenSpan(math.min(chapter.startToken, pos), pos);
  final hasEarlier = ci > 0;

  // In the acknowledgements or the like, the story so far is all earlier.
  final curIsMatter = isBookMatterTitle(chapter.title) && hasEarlier;
  final curBudget = curIsMatter
      ? 0
      : hasEarlier
      ? (budgetChars * 0.62).floor()
      : budgetChars;
  final tail = curIsMatter
      ? (text: '', span: TokenSpan(pos, pos), clipped: false)
      : _tailText(tokens, paragraphs, curSpan, curBudget);
  var remaining = budgetChars - tail.text.length;
  var ideal = _approxChars(tokens, curSpan);

  // The clipped opening of this chapter, in brief, when recaps have it.
  String? chapterSummary;
  if (tail.clipped) {
    final opening = _summaryWithin(
      usable,
      TokenSpan(curSpan.start, tail.span.start),
    );
    if (opening != null && opening.length + 60 < remaining) {
      chapterSummary = opening;
      remaining -= opening.length + 60;
    }
  }

  // Earlier chapters, most recent first, until the budget runs out.
  final earlier = <AskContextSection>[];
  final titles = <String>[];
  var full = false;
  // Without a recap, a chapter comes as its last pages: worth it for the
  // chapters just before this one, not for every chapter in a small window.
  var rawLeft = budgetChars < 20000 ? 2 : 12;
  for (var i = ci - 1; i >= 0; i--) {
    final ch = all[i];
    final span = TokenSpan(ch.startToken, math.min(ch.endToken, pos));
    if (span.isEmpty || isBookMatterTitle(ch.title)) continue;
    final summary = _summaryWithin(usable, span, whole: true);
    final chars = _approxChars(tokens, span);
    ideal += summary?.length ?? math.min(chars, 6000);
    if (full || remaining < 200) {
      full = true;
      if (ch.title != null) titles.insert(0, ch.title!);
      continue;
    }
    if (summary != null) {
      final text = _clip(summary, remaining - 60);
      earlier.insert(
        0,
        AskContextSection(
          span: span,
          text: text,
          summary: true,
          title: ch.title,
        ),
      );
      remaining -= text.length + 60;
    } else if (rawLeft-- <= 0) {
      if (ch.title != null) titles.insert(0, ch.title!);
    } else {
      // No recap: the chapter's last pages, which lead into what follows.
      final cap = math.max(600, (budgetChars * 0.18).floor());
      final raw = _tailText(
        tokens,
        paragraphs,
        span,
        math.min(cap, remaining - 60),
      );
      if (raw.text.trim().isEmpty) {
        if (ch.title != null) titles.insert(0, ch.title!);
        continue;
      }
      earlier.insert(
        0,
        AskContextSection(
          span: raw.span,
          text: raw.text,
          summary: false,
          title: ch.title,
        ),
      );
      remaining -= raw.text.length + 60;
    }
  }

  return AskContext(
    position: pos,
    earlier: earlier,
    earlierTitles: titles,
    chapterTitle: chapter.title,
    chapterSummary: chapterSummary,
    current: tail.text,
    currentSpan: tail.span,
    currentClipped: tail.clipped,
    idealChars: ideal + (chapter.title?.length ?? 0) + 200,
  );
}

/// About how long the text of [span] is, without building it.
int _approxChars(List<Token> tokens, TokenSpan span) {
  var n = 0;
  final end = math.min(span.end, tokens.length);
  for (var i = span.start; i < end; i++) {
    n += tokens[i].text.length + 1;
  }
  return n;
}

String _clip(String text, int maxChars) {
  if (maxChars <= 0) return '';
  if (text.length <= maxChars) return text;
  final cut = text.lastIndexOf(' ', maxChars - 1);
  return '${text.substring(0, cut > maxChars ~/ 2 ? cut : maxChars - 1)}…';
}

/// The recap text for [span]: a chapter recap of exactly it (with
/// [whole]), else the chunk summaries inside it joined in order. Null when
/// there's nothing.
String? _summaryWithin(
  List<AskSummary> summaries,
  TokenSpan span, {
  bool whole = false,
}) {
  if (span.isEmpty) return null;
  if (whole) {
    for (final s in summaries) {
      if (s.span == span) return s.text;
    }
  }
  final parts = <AskSummary>[];
  var lastEnd = -1;
  for (final s in summaries) {
    if (s.span.start < span.start || s.span.end > span.end) continue;
    if (s.span == span && !whole) continue;
    if (s.span.start < lastEnd) continue; // overlapping: keep the first
    parts.add(s);
    lastEnd = s.span.end;
  }
  if (parts.isEmpty) return null;
  return parts.map((p) => p.text).join('\n\n');
}

/// The end of [span] that fits in [maxChars]: whole chunks (paragraphs,
/// else sentences) taken back from the end.
({String text, TokenSpan span, bool clipped}) _tailText(
  List<Token> tokens,
  List<ParagraphSlice> paragraphs,
  TokenSpan span,
  int maxChars,
) {
  if (span.isEmpty || maxChars < 40) {
    return (text: '', span: TokenSpan(span.end, span.end), clipped: true);
  }
  final chunks = chunkSpan(
    tokens,
    paragraphs,
    span,
    maxChars: math.min(maxChars, 600),
  );
  final kept = <RecapChunk>[];
  var size = 0;
  for (final c in chunks.reversed) {
    final add = c.text.length + (kept.isEmpty ? 0 : 2);
    if (size + add > maxChars) break;
    kept.insert(0, c);
    size += add;
  }
  if (kept.isEmpty) {
    return (text: '', span: TokenSpan(span.end, span.end), clipped: true);
  }
  return (
    text: kept.map((c) => c.text).join('\n\n'),
    span: TokenSpan(kept.first.span.start, span.end),
    clipped: kept.first.span.start > span.start,
  );
}
