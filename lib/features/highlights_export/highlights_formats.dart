import '../../core/format/letter_case.dart';
import '../../data/db/app_database.dart';
import '../../models/token.dart';
import '../reader/annotations/notes_export.dart';
import '../reader/paged/book_layout.dart';

/// The book a set of highlights belongs to, as the exports describe it.
class ExportBook {
  const ExportBook({
    required this.title,
    this.author = '',
    this.source,
    this.language,
  });

  final String title;
  final String author;

  /// Where the book came from, when known (an article's web address).
  final String? source;
  final String? language;
}

/// One highlight ready to export: the passage as text plus everything the
/// formats print beside it. Built once by [collectExportHighlights], so the
/// formatters never touch tokens.
class ExportHighlight {
  const ExportHighlight({
    required this.id,
    required this.text,
    required this.startToken,
    required this.color,
    required this.createdAt,
    required this.updatedAt,
    this.note,
    this.chapter,
    this.underline = false,
  });

  final int id;
  final String text;
  final int startToken;
  final HighlightColor color;
  final bool underline;
  final String? note;

  /// The chapter title it falls under; null when the book has none.
  final String? chapter;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasNote => note != null && note!.trim().isNotEmpty;
}

/// [highlights] in reading order, with their passages and chapters.
List<ExportHighlight> collectExportHighlights({
  required List<Token> tokens,
  required List<BookChapter> chapters,
  required List<Highlight> highlights,
}) {
  final sorted = [...highlights]
    ..sort((a, b) => a.startToken.compareTo(b.startToken));
  return [
    for (final h in sorted)
      ExportHighlight(
        id: h.id,
        text: passageText(tokens, h.startToken, h.endToken),
        startToken: h.startToken,
        color: h.color,
        underline: h.underline,
        note: h.note?.trim(),
        chapter: switch (chapterIndexFor(chapters, h.startToken)) {
          final c? => chapters[c].title,
          null => null,
        },
        createdAt: h.createdAt,
        updatedAt: h.updatedAt,
      ),
  ];
}

/// Localised words the plain-text and Obsidian exports print.
class HighlightsExportLabels {
  const HighlightsExportLabels({
    required this.colorName,
    required this.underline,
    required this.untitledChapter,
    required this.notePrefix,
    required this.byAuthor,
  });

  final String Function(HighlightColor) colorName;
  final String underline;
  final String untitledChapter;

  /// "Note" in "Note: …".
  final String notePrefix;

  /// "by %s".
  final String Function(String author) byAuthor;
}

// ---- CSV -----------------------------------------------------------------

/// The CSV columns, in order. The first seven follow the layout Readwise's
/// own CSV import reads (Highlight, Title, Author, URL, Note, Location,
/// Date), so the file can go straight there too; Chapter and Color follow.
const List<String> kHighlightsCsvHeader = [
  'Highlight',
  'Title',
  'Author',
  'URL',
  'Note',
  'Location',
  'Date',
  'Chapter',
  'Color',
];

/// The byte-order mark Excel needs to read a CSV as UTF-8 (otherwise
/// Turkish letters turn to mojibake). Numbers, Sheets and LibreOffice
/// ignore it.
const String kUtf8Bom = '﻿';

/// One CSV field per RFC 4180: quoted when it holds a comma, quote, CR or
/// LF, with inner quotes doubled. Leading `=`, `+`, `-`, `@` would run as a
/// formula in a spreadsheet; such a field gets a leading apostrophe.
String csvField(String value) {
  var v = value;
  if (v.isNotEmpty && '=+-@'.contains(v[0]) && !_numeric.hasMatch(v)) {
    v = "'$v";
  }
  final needsQuotes =
      v.contains(',') ||
      v.contains('"') ||
      v.contains('\n') ||
      v.contains('\r') ||
      v.startsWith(' ') ||
      v.endsWith(' ');
  return needsQuotes ? '"${v.replaceAll('"', '""')}"' : v;
}

final RegExp _numeric = RegExp(r'^-?\d+(\.\d+)?$');

/// [highlights] as a CSV document: header row, one row per highlight,
/// CRLF line endings, prefixed with [kUtf8Bom] when [bom] is true.
String buildHighlightsCsv({
  required ExportBook book,
  required List<ExportHighlight> highlights,
  required String Function(HighlightColor) colorName,
  bool bom = true,
}) {
  String row(List<String> fields) => fields.map(csvField).join(',');
  final lines = <String>[row(kHighlightsCsvHeader)];
  for (final h in highlights) {
    lines.add(
      row([
        h.text,
        book.title,
        book.author.trim(),
        book.source ?? '',
        h.note ?? '',
        '${h.startToken + 1}',
        _isoUtc(h.createdAt),
        h.chapter ?? '',
        colorName(h.color),
      ]),
    );
  }
  return '${bom ? kUtf8Bom : ''}${lines.join('\r\n')}\r\n';
}

// ---- Plain text ----------------------------------------------------------

/// [highlights] as plain text that pastes cleanly into Apple Notes, Google
/// Keep, a message: the title and author on top, then per chapter its name
/// and each passage in curly quotes with the note under it. No Markdown
/// marks, so nothing shows up as stray asterisks or `>`.
String buildHighlightsPlainText({
  required ExportBook book,
  required List<ExportHighlight> highlights,
  required HighlightsExportLabels labels,
}) {
  final out = <String>[book.title];
  if (book.author.trim().isNotEmpty) {
    out.add(labels.byAuthor(book.author.trim()));
  }
  if (book.source case final s? when s.trim().isNotEmpty) out.add(s.trim());
  String? chapter;
  var first = true;
  for (final h in highlights) {
    final c = h.chapter ?? labels.untitledChapter;
    if (first || c != chapter) {
      chapter = c;
      out
        ..add('')
        ..add('')
        ..add(upperCaseFor(c, book.language));
      first = false;
    }
    out
      ..add('')
      ..add('“${h.text.replaceAll('\n\n', '\n')}”');
    if (h.hasNote) out.add('${labels.notePrefix}: ${h.note}');
  }
  return '${out.join('\n')}\n';
}

// ---- Obsidian ------------------------------------------------------------

/// A YAML double-quoted scalar: safe for any title (colons, quotes, `#`,
/// leading dashes) without guessing whether plain style would parse.
String yamlString(String s) {
  final escaped = s
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', '')
      .replaceAll('\t', r'\t');
  return '"$escaped"';
}

/// The tags every exported note carries.
const List<String> kObsidianTags = ['books', 'highlights', 'kachaow'];

/// The YAML front-matter block Obsidian (and Dataview) reads: title,
/// author, source, tags, export date and the highlight count.
String buildObsidianFrontMatter({
  required ExportBook book,
  required int highlightCount,
  required DateTime exportedAt,
}) {
  final lines = <String>[
    '---',
    'title: ${yamlString(book.title)}',
    if (book.author.trim().isNotEmpty)
      'author: ${yamlString(book.author.trim())}',
    if (book.source case final s? when s.trim().isNotEmpty)
      'source: ${yamlString(s.trim())}',
    if (book.language case final l? when l.trim().isNotEmpty)
      'language: ${yamlString(l.trim())}',
    'tags:',
    for (final t in kObsidianTags) '  - $t',
    'highlights: $highlightCount',
    'exported: ${_isoDate(exportedAt)}',
    '---',
  ];
  return lines.join('\n');
}

/// A full Obsidian note: [buildObsidianFrontMatter], then the same body as
/// the Markdown export (chapter headings, block-quoted passages, notes,
/// the ink as a caption).
String buildObsidianNote({
  required ExportBook book,
  required List<ExportHighlight> highlights,
  required HighlightsExportLabels labels,
  required DateTime exportedAt,
}) {
  final out = <String>[
    buildObsidianFrontMatter(
      book: book,
      highlightCount: highlights.length,
      exportedAt: exportedAt,
    ),
    '',
    '# ${book.title}',
  ];
  if (book.author.trim().isNotEmpty) out.add('_${book.author.trim()}_');
  String? chapter;
  var first = true;
  for (final h in highlights) {
    final c = h.chapter ?? labels.untitledChapter;
    if (first || c != chapter) {
      chapter = c;
      first = false;
      out
        ..add('')
        ..add('## $c');
    }
    out.add('');
    var firstPara = true;
    for (final para in h.text.split('\n\n')) {
      if (!firstPara) out.add('>');
      firstPara = false;
      out.add('> ${para.replaceAll('\n', '\n> ')}');
    }
    if (h.hasNote) {
      out
        ..add('')
        ..add(h.note!);
    }
    final ink = labels.colorName(h.color);
    out
      ..add('')
      ..add(h.underline ? '_$ink · ${labels.underline}_' : '_${ink}_');
  }
  return '${out.join('\n')}\n';
}

/// A file name for [title] that every file system and Obsidian accept:
/// no path separators or reserved characters (`\ / : * ? " < > |`, plus
/// `#`, `^`, `[`, `]` which Obsidian links trip on), no control
/// characters, no leading dots, trimmed to a sane length. Falls back to
/// [fallback] when nothing is left.
String safeFileName(String title, {String fallback = 'Highlights'}) {
  var s = title
      .replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]\x00-\x1F\x7F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  s = s.replaceFirst(RegExp(r'^\.+'), '').trim();
  if (s.length > 120) s = s.substring(0, 120).trim();
  s = s.replaceFirst(RegExp(r'[. ]+$'), '');
  return s.isEmpty ? fallback : s;
}

String _isoUtc(DateTime t) => t.toUtc().toIso8601String();

String _isoDate(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';
