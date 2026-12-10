import '../../../data/db/app_database.dart';
import '../../../models/token.dart';
import '../paged/book_layout.dart';

/// The words of `[start, end)` as plain text: tokens joined by spaces,
/// verse line breaks kept as [lineBreak], paragraphs separated by
/// [paragraphBreak].
String passageText(
  List<Token> tokens,
  int start,
  int end, {
  String paragraphBreak = '\n\n',
  String lineBreak = '\n',
}) {
  final b = StringBuffer();
  final to = end.clamp(0, tokens.length);
  for (var i = start.clamp(0, to); i < to; i++) {
    if (i > start) {
      b.write(
        tokens[i].paragraphIndex != tokens[i - 1].paragraphIndex
            ? paragraphBreak
            : tokens[i].breaksLineBefore
            ? lineBreak
            : ' ',
      );
    }
    b.write(tokens[i].text);
  }
  return b.toString();
}

/// What a shared passage reads like: the quote in curly quotes, then an
/// attribution line — `“…”\n— Title, Author`.
String shareText({
  required String quote,
  required String title,
  required String author,
}) {
  final by = author.trim().isEmpty ? title : '$title, ${author.trim()}';
  return '“$quote”\n— $by';
}

/// Localised words the Markdown export needs, so the builder stays pure.
class NotesExportLabels {
  const NotesExportLabels({
    required this.colorName,
    required this.underline,
    required this.untitledChapter,
  });

  final String Function(HighlightColor) colorName;
  final String underline;
  final String untitledChapter;
}

/// A book's highlights and notes as Markdown: a title/author header, one
/// `##` heading per chapter (in reading order), and per highlight the
/// passage as a block quote, the note as a paragraph, and the ink as an
/// italic caption.
String buildNotesMarkdown({
  required String title,
  required String author,
  required List<Token> tokens,
  required List<BookChapter> chapters,
  required List<Highlight> highlights,
  required NotesExportLabels labels,
}) {
  final out = <String>['# $title'];
  if (author.trim().isNotEmpty) out.add('_${author.trim()}_');
  final sorted = [...highlights]
    ..sort((a, b) => a.startToken.compareTo(b.startToken));
  int? chapter;
  for (final h in sorted) {
    final c = chapterIndexFor(chapters, h.startToken);
    if (c != chapter) {
      chapter = c;
      final heading = c == null ? null : chapters[c].title;
      out
        ..add('')
        ..add('## ${heading ?? labels.untitledChapter}');
    }
    out.add('');
    final quote = passageText(
      tokens,
      h.startToken,
      h.endToken,
      paragraphBreak: '\n\n',
    );
    for (final para in quote.split('\n\n')) {
      if (out.last.startsWith('>')) out.add('>');
      out.add('> $para');
    }
    final note = h.note?.trim();
    if (note != null && note.isNotEmpty) {
      out
        ..add('')
        ..add(note);
    }
    final ink = labels.colorName(h.color);
    out
      ..add('')
      ..add(h.underline ? '_$ink · ${labels.underline}_' : '_${ink}_');
  }
  return '${out.join('\n')}\n';
}

/// The chapter holding [token], or null when the book has none.
int? chapterIndexFor(List<BookChapter> chapters, int token) {
  if (chapters.isEmpty) return null;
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
