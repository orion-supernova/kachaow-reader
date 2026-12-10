import 'paged/book_layout.dart';
import 'reader_context.dart';

/// Case-folds [text] one UTF-16 unit at a time, so offsets in the folded
/// string are offsets in the original — `String.toLowerCase` can change the
/// length ('İ' → 'i̇'), which would shift every highlight after it.
///
/// Folding is deliberately loose for search: every dotted/dotless i
/// variant matches every other, so "istanbul" finds "İstanbul" and
/// "ISIK" finds "ışık". A newline folds to a space, so a phrase finds its
/// words across a verse line break.
String foldForSearch(String text) {
  final out = StringBuffer();
  for (final unit in text.codeUnits) {
    switch (unit) {
      case 0x0130 || 0x0131 || 0x0049: // İ ı I
        out.writeCharCode(0x69); // i
      case 0x0A: // a verse line break matches a typed space
        out.writeCharCode(0x20);
      default:
        final c = String.fromCharCode(unit);
        final lower = c.toLowerCase();
        out.write(lower.length == 1 ? lower : c);
    }
  }
  return out.toString();
}

/// Whether [unit] is the one-character separator between two tokens of a
/// paragraph's text: a space, or the newline of a verse line break.
bool isTokenSeparator(int unit) => unit == 0x20 || unit == 0x0A;

/// One search result.
class SearchHit {
  const SearchHit({
    required this.token,
    required this.paragraph,
    required this.chapter,
    required this.snippet,
    required this.matchStart,
    required this.matchLength,
  });

  /// The token the match starts in — where a jump lands.
  final int token;
  final int paragraph;
  final int chapter;

  /// A window of text around the match.
  final String snippet;

  /// The match's position inside [snippet].
  final int matchStart;
  final int matchLength;
}

/// Finds [query] in the book, in reading order, up to [limit] hits.
///
/// Paragraph text is tokens joined by one whitespace character each — a
/// space, or `\n` at a verse line break (see [ReaderContext.paragraphs]) —
/// and tokens never contain whitespace, so a match's token is the
/// paragraph's first token plus the separators before it.
List<SearchHit> searchBook(
  List<ParagraphSlice> paragraphs,
  List<BookChapter> chapters,
  String query, {
  int limit = 300,
  int context = 42,
}) {
  final q = foldForSearch(query.trim());
  if (q.length < 2) return const [];
  final hits = <SearchHit>[];
  var chapter = 0;
  for (var p = 0; p < paragraphs.length && hits.length < limit; p++) {
    while (chapter + 1 < chapters.length &&
        chapters[chapter + 1].firstParagraph <= p) {
      chapter++;
    }
    final text = paragraphs[p].text;
    final folded = foldForSearch(text);
    var from = 0;
    var separators = 0;
    var counted = 0;
    while (hits.length < limit) {
      final i = folded.indexOf(q, from);
      if (i < 0) break;
      for (; counted < i; counted++) {
        if (isTokenSeparator(text.codeUnitAt(counted))) separators++;
      }
      final start = (i - context).clamp(0, text.length);
      final end = (i + q.length + context).clamp(0, text.length);
      final lead = start > 0 ? '…' : '';
      final tail = end < text.length ? '…' : '';
      hits.add(
        SearchHit(
          token: paragraphs[p].startToken + separators,
          paragraph: p,
          chapter: chapter,
          // One line in the results list: a verse break reads as a space
          // (same length, so the match offsets still hold).
          snippet:
              '$lead${text.substring(start, end).replaceAll('\n', ' ')}'
              '$tail',
          matchStart: lead.length + (i - start),
          matchLength: q.length,
        ),
      );
      from = i + q.length;
    }
  }
  return hits;
}
