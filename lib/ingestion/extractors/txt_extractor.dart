import 'dart:math' as math;
import 'dart:typed_data';

import 'extractor.dart';
import 'raw_block.dart';
import 'text_decoding.dart';

export 'text_decoding.dart' show decodeTextBytes;

/// Plain text.
///
/// Plain text carries more structure than it seems: blank lines separate
/// paragraphs, a centred "* * *" separates scenes, "CHAPTER IV." on a line
/// of its own between blank lines is a heading, indented short lines are
/// verse, and an e-text from Project Gutenberg arrives wrapped in a licence
/// that is not part of the book. [PlainTextStructurer] recovers all of that
/// here, at the extractor, where the raw line layout is still visible.
///
/// Prose is still emitted as one [BlockKind.line] per physical line, so the
/// shared line-merge pass decides paragraph boundaries inside a blank-line
/// group (text in the wild is often hard-wrapped at ~70 columns). Blocks
/// whose layout *is* the meaning — headings, verse, centred title-page
/// lines — are emitted already finished, which the line passes leave alone.
class TxtExtractor implements Extractor {
  const TxtExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final structured = PlainTextStructurer.structure(decodeTextBytes(bytes));
    return ExtractionResult(
      blocks: structured.blocks,
      title: structured.title ?? titleFromFileName(fileName),
      author: structured.author,
      language: structured.language,
    );
  }
}

/// The outcome of [PlainTextStructurer.structure].
class StructuredText {
  const StructuredText(this.blocks, {this.title, this.author, this.language});

  final List<RawBlock> blocks;
  final String? title;
  final String? author;
  final String? language;
}

/// One run of non-blank lines between blank lines.
class _Group {
  _Group(this.blanksBefore, {this.pageBreakBefore = false});

  final int blanksBefore;
  final bool pageBreakBefore;
  final List<String> lines = [];
}

/// Recovers structure from plain text lines. Every step is a single pass
/// (or a constant number of passes) over the lines: linear time.
abstract final class PlainTextStructurer {
  static StructuredText structure(String text) {
    var lines = _splitLines(text);

    // Project Gutenberg wrapper: metadata header, licence footer.
    final gutenberg = _stripGutenberg(lines);
    lines = _blankIllustrations(gutenberg.lines);

    final groups = _group(lines);
    _dropFrontNoise(groups);

    final blocks = _emit(groups);
    return StructuredText(
      blocks,
      title: gutenberg.title,
      author: gutenberg.author,
      language: gutenberg.language,
    );
  }

  /// CRLF/CR/LF line endings; a form feed becomes a line of its own (a
  /// page break); leading tabs expand to four columns so indentation is
  /// comparable; trailing whitespace goes.
  static List<String> _splitLines(String text) {
    final out = <String>[];
    for (var line in text.split(RegExp(r'\r\n|\r|\n'))) {
      if (line.contains('\f')) {
        final parts = line.split('\f');
        for (var i = 0; i < parts.length; i++) {
          if (i > 0) out.add('\f');
          out.add(_expandTabs(parts[i]).trimRight());
        }
        continue;
      }
      line = _expandTabs(line).trimRight();
      out.add(line);
    }
    return out;
  }

  static String _expandTabs(String line) {
    if (!line.contains('\t')) return line;
    final buffer = StringBuffer();
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '\t') {
        final col = buffer.length;
        buffer.write(' ' * (4 - col % 4));
      } else {
        buffer.write(c);
      }
    }
    return buffer.toString();
  }

  // ---------------------------------------------------------------------
  // Project Gutenberg
  // ---------------------------------------------------------------------

  static final RegExp _pgStart = RegExp(
    r'^\s*\*{3}\s*START OF (?:THE |THIS )?PROJECT GUTENBERG',
    caseSensitive: false,
  );
  static final RegExp _pgOldSmallPrintEnd = RegExp(
    r'^\s*\*\s*END\s*\*\s*THE SMALL PRINT',
    caseSensitive: false,
  );
  static final RegExp _pgEnd = RegExp(
    r'^\s*(?:\*{3}\s*END OF (?:THE |THIS )?PROJECT GUTENBERG'
    r"|End of (?:the |this )?Project Gutenberg(?:'s)?\b"
    r'|\*{3}\s*START:? FULL LICEN[CS]E'
    r'|THE FULL PROJECT GUTENBERG LICEN[CS]E)',
    caseSensitive: false,
  );
  static final RegExp _pgField = RegExp(
    r'^(Title|Author|Language):\s*(.+)$',
    caseSensitive: false,
  );

  /// The Project Gutenberg wrapper removed from already-converted blocks
  /// (a Gutenberg MOBI/AZW3 carries the same header and licence as its
  /// TXT): everything up to the START marker (looked for near the top
  /// only) and from the END marker on.
  static List<RawBlock> stripGutenbergBlocks(List<RawBlock> blocks) {
    var start = -1;
    for (var i = 0; i < blocks.length && i < 120; i++) {
      if (_pgStart.hasMatch(blocks[i].text)) {
        start = i;
        break;
      }
    }
    if (start < 0) return blocks;
    var end = blocks.length;
    for (var i = start + 1; i < blocks.length; i++) {
      if (_pgEnd.hasMatch(blocks[i].text)) {
        end = i;
        break;
      }
    }
    final kept = blocks.sublist(start + 1, end);
    if (kept.isNotEmpty && kept.first.breakBefore) {
      kept[0] = kept.first.withStructure(breakBefore: false);
    }
    return kept;
  }

  static ({List<String> lines, String? title, String? author, String? language})
  _stripGutenberg(List<String> lines) {
    var start = -1;
    String? title;
    String? author;
    String? language;
    // The marker sits within the first few hundred lines; never scan the
    // whole book for it (a quoted marker deep inside is not a header).
    final scan = math.min(lines.length, 600);
    for (var i = 0; i < scan; i++) {
      final line = lines[i];
      if (_pgStart.hasMatch(line) || _pgOldSmallPrintEnd.hasMatch(line)) {
        start = i;
        break;
      }
    }
    if (start < 0) {
      return (lines: lines, title: null, author: null, language: null);
    }
    for (var i = 0; i < start; i++) {
      final m = _pgField.firstMatch(lines[i].trim());
      if (m == null) continue;
      final value = m.group(2)!.trim();
      switch (m.group(1)!.toLowerCase()) {
        case 'title':
          title ??= value;
        case 'author':
          author ??= value;
        case 'language':
          language ??= value;
      }
    }
    var end = lines.length;
    for (var i = start + 1; i < lines.length; i++) {
      if (_pgEnd.hasMatch(lines[i])) {
        end = i;
        break;
      }
    }
    return (
      lines: lines.sublist(start + 1, end),
      title: title,
      author: author,
      language: language,
    );
  }

  static final RegExp _producedBy = RegExp(
    r'^\s*(?:Produced by|E-?text prepared by|This e-?text was produced|'
    r'Transcribed from|Updated editions will replace|\[?Transcriber)',
    caseSensitive: false,
  );
  static final RegExp _illustrationStart = RegExp(
    r'^\s*\[(?:Illustration|Picture|Image|Frontispiece)\b',
    caseSensitive: false,
  );

  /// Gutenberg "[Illustration: caption]" placeholders — often spanning
  /// several lines, with nested brackets ("[Copyright 1894.]]") — become
  /// blank lines: a picture's caption is not the running text.
  static List<String> _blankIllustrations(List<String> lines) {
    for (var i = 0; i < lines.length; i++) {
      if (!_illustrationStart.hasMatch(lines[i])) continue;
      var depth = 0;
      var j = i;
      while (j < lines.length && j - i < 60) {
        final line = lines[j];
        for (var k = 0; k < line.length; k++) {
          final c = line.codeUnitAt(k);
          if (c == 0x5B) depth++;
          if (c == 0x5D) depth--;
        }
        if (depth <= 0) break;
        j++;
      }
      if (depth > 0) continue; // unbalanced: leave the text alone
      for (var k = i; k <= j; k++) {
        lines[k] = _removed;
      }
      i = j;
    }
    return lines;
  }

  /// A line that ends in a page reference: "Heading to Chapter I.   1",
  /// "Chapter IV ........ 23", "Frontispiece iv".
  static final RegExp _pageReference = RegExp(
    r'(?:\.{2,}\s*|\s{2,})(?:[ivxlcdm]{1,7}|\d{1,4})\.?$',
    caseSensitive: false,
  );

  /// Headers of a printed contents or illustrations list.
  static final RegExp _listHeader = RegExp(
    r'^(?:(?:TABLE OF )?CONTENTS|LIST OF (?:ILLUSTRATIONS|PLATES)|'
    r'ILLUSTRATIONS|PAGE|CHAP(?:TER|\.)?|İÇİNDEKİLER|INHALT|'
    r'TABLE DES MATIÈRES|ÍNDICE|INDICE|СОДЕРЖАНИЕ|ОГЛАВЛЕНИЕ|SPIS TREŚCI)\.?$',
    caseSensitive: false,
  );

  /// Stands in for lines removed as illustrations (see [_group]).
  static const String _removed = '\u0000';

  static bool _isPageReferenceLine(String line) {
    final t = line.trimRight();
    return t.trim().length <= 90 && _pageReference.hasMatch(t);
  }

  /// Volunteer credits ("Produced by …") at the very top, and printed
  /// contents/illustration lists (runs of lines ending in page numbers,
  /// meaningless in a reflowed book) with their "CONTENTS"/"PAGE" header.
  static void _dropFrontNoise(List<_Group> groups) {
    for (var i = 0; i < math.min(groups.length, 4); i++) {
      if (_producedBy.hasMatch(groups[i].lines.first)) groups[i].lines.clear();
    }
    var i = 0;
    while (i < groups.length) {
      var j = i;
      var lines = 0;
      while (j < groups.length &&
          groups[j].lines.isNotEmpty &&
          groups[j].lines.every(_isPageReferenceLine)) {
        lines += groups[j].lines.length;
        j++;
      }
      if (lines >= 3) {
        for (var k = i; k < j; k++) {
          groups[k].lines.clear();
        }
        // The list's own header line(s): "CONTENTS", "PAGE".
        for (var k = i - 1; k >= 0 && k >= i - 2; k--) {
          final g = groups[k];
          final t = g.lines.length == 1 ? g.lines.first.trim() : '';
          if (_listHeader.hasMatch(t)) {
            g.lines.clear();
          } else {
            break;
          }
        }
      }
      i = j > i ? j : i + 1;
    }
    groups.removeWhere((g) => g.lines.isEmpty);
  }

  // ---------------------------------------------------------------------
  // Grouping
  // ---------------------------------------------------------------------

  static List<_Group> _group(List<String> lines) {
    final groups = <_Group>[];
    var blanks = 0;
    var page = false;
    var removed = false;
    _Group? current;
    for (final line in lines) {
      if (line == '\f') {
        page = true;
        current = null;
        continue;
      }
      if (line == _removed) {
        // Where an illustration stood: a paragraph boundary, but its lines
        // must not read as a wide (scene-break) gap.
        removed = true;
        current = null;
        continue;
      }
      if (line.trim().isEmpty) {
        blanks++;
        current = null;
        continue;
      }
      if (current == null) {
        current = _Group(
          groups.isEmpty ? 0 : (removed && blanks > 1 ? 1 : blanks),
          pageBreakBefore: page && groups.isNotEmpty,
        );
        groups.add(current);
        blanks = 0;
        page = false;
        removed = false;
      }
      current.lines.add(line);
    }

    // Text saved one paragraph per line, without blank separators: each
    // line is its own group, so headings and breaks among them are seen.
    final lengths = [
      for (final l in lines)
        if (l.trim().isNotEmpty) l.trim().length,
    ]..sort();
    final median = lengths.isEmpty ? 0 : lengths[lengths.length ~/ 2];
    if (median > 120 && groups.any((g) => g.lines.length > 1)) {
      final split = <_Group>[];
      for (final g in groups) {
        for (var i = 0; i < g.lines.length; i++) {
          split.add(
            _Group(
              i == 0 ? g.blanksBefore : 1,
              pageBreakBefore: i == 0 && g.pageBreakBefore,
            )..lines.add(g.lines[i]),
          );
        }
      }
      return split;
    }
    return groups;
  }

  // ---------------------------------------------------------------------
  // Classification + emission
  // ---------------------------------------------------------------------

  static final RegExp _sceneBreak = RegExp(
    r'^\s*(?:(?:[*#~⁂•·∗✻✶✦❦❧§◆◇○●]|\*\s*\*)\s*)+$|^\s*(?:[-_=]\s*){3,}$',
  );

  static const String _chapterWords =
      'CHAPTER|Chapter|CHAP\\.|Chap\\.|STAVE|Stave|LETTER|Letter|SCENE|Scene|'
      'SECTION|Section|BÖLÜM|Bölüm|KAPITEL|Kapitel|CHAPITRE|Chapitre|'
      'CAPÍTULO|Capítulo|CAPITULO|Capitulo|CAPITOLO|Capitolo|ГЛАВА|Глава|'
      'ROZDZIAŁ|Rozdział|KAPITOLA|Kapitola|HOOFDSTUK|Hoofdstuk|KAPITTEL|'
      'Kapittel|LUKU|Luku';
  static const String _partWords =
      'BOOK|Book|PART|Part|VOLUME|Volume|VOL\\.|Vol\\.|ACT|Act|KISIM|Kısım|'
      'TEIL|Teil|BUCH|Buch|LIVRE|Livre|PARTIE|Partie|LIBRO|Libro|PARTE|'
      'Parte|ЧАСТЬ|Часть|КНИГА|Книга|CZĘŚĆ|Część';
  static const String _numberish =
      r'(?:[IVXLCDM]+|\d{1,4}|[A-Z][a-z]+(?:-[a-z]+)?|[A-ZÇĞİÖŞÜ]+)';
  static final RegExp _chapterLine = RegExp(
    '^(?:$_chapterWords)\\s+$_numberish\\b',
  );
  static final RegExp _partLine = RegExp('^(?:$_partWords)\\s+$_numberish\\b');
  static final RegExp _namedSection = RegExp(
    r'^(?:PROLOGUE|Prologue|EPILOGUE|Epilogue|PREFACE|Preface|FOREWORD|'
    r'Foreword|INTRODUCTION|Introduction|AFTERWORD|Afterword|CONCLUSION|'
    r'APPENDIX|Appendix|PROLOG|Prolog|EPILOG|Epilog|ÖNSÖZ|Önsöz|SONSÖZ|'
    r'Sonsöz|GİRİŞ|Giriş|ПРОЛОГ|Пролог|ЭПИЛОГ|Эпилог)\b[.:]?(?:\s*[:.—–-]\s*\S.*)?$',
  );
  static final RegExp _ordinalChapter = RegExp(
    r'^(?:\S+\s+(?:BÖLÜM|Bölüm|KISIM|Kısım)|\d{1,3}\.\s*(?:BÖLÜM|Bölüm))\.?$',
  );
  static final RegExp _bareNumber = RegExp(r'^(?:[IVXLC]{1,7}|\d{1,3})\.?$');
  static final RegExp _setextUnderline = RegExp(r'^\s*(=+|-+)\s*$');
  static final RegExp _terminal = RegExp(r'''[.!?…:;,]["'”’)]*$''');

  /// A short line that opens a chapter: "CHAPTER IV.", "Book One",
  /// "PROLOGUE", "Birinci Bölüm". Returns its relative depth (0 = part,
  /// 1 = chapter) or null.
  static int? _headingDepth(String rawLine) {
    final line = rawLine.trim();
    if (line.length > 70) return null;
    if (line.split(RegExp(r'\s+')).length > 9) return null;
    if (_partLine.hasMatch(line)) return 0;
    if (_chapterLine.hasMatch(line) ||
        _namedSection.hasMatch(line) ||
        _ordinalChapter.hasMatch(line)) {
      return 1;
    }
    return null;
  }

  static List<RawBlock> _emit(List<_Group> groups) {
    if (groups.isEmpty) return const [];

    // Layout statistics. The wrap width is the 90th percentile line length
    // of multi-line groups (the column the text was wrapped at); the base
    // indent is the most common indentation of body lines.
    final widths = <int>[];
    final indents = <int, int>{};
    for (final g in groups) {
      if (g.lines.length < 2) continue;
      for (final l in g.lines) {
        widths.add(l.length);
        final ind = _indent(l);
        indents[ind] = (indents[ind] ?? 0) + 1;
      }
    }
    if (indents.isEmpty) {
      for (final g in groups) {
        for (final l in g.lines) {
          final ind = _indent(l);
          indents[ind] = (indents[ind] ?? 0) + 1;
        }
      }
    }
    if (widths.isEmpty) {
      for (final g in groups) {
        widths.addAll(g.lines.map((l) => l.length));
      }
    }
    widths.sort();
    final wrap = widths[math.min(widths.length - 1, widths.length * 9 ~/ 10)];
    var baseIndent = 0;
    var baseCount = -1;
    indents.forEach((ind, count) {
      if (count > baseCount || (count == baseCount && ind < baseIndent)) {
        baseIndent = ind;
        baseCount = count;
      }
    });

    final hasParts = groups.any(
      (g) => g.lines.length <= 2 && _headingDepth(g.lines.first) == 0,
    );
    final bareNumberHeadings =
        groups
            .where(
              (g) =>
                  g.lines.length == 1 &&
                  _bareNumber.hasMatch(g.lines[0].trim()),
            )
            .length >=
        3;
    // Wide blank gaps are scene breaks only where they are the exception.
    final wideGaps = groups.where((g) => g.blanksBefore >= 3).length;
    final gapsMeanBreaks = wideGaps * 2 < groups.length;

    int levelFor(int depth) => hasParts ? depth + 1 : math.max(1, depth);

    final italics = _UnderscoreItalics.detect(groups);
    final out = <RawBlock>[];
    var pendingBreak = false;

    void add(RawBlock block) {
      if (out.isNotEmpty) out.add(RawBlock('', kind: BlockKind.line));
      if (pendingBreak && block.kind != BlockKind.heading) {
        block = block.withStructure(breakBefore: true);
      }
      pendingBreak = false;
      out.add(block);
    }

    RawBlock styled(String text, BlockKind kind) {
      final (t, spans) = italics.apply(text);
      return RawBlock(t, kind: kind, spans: spans);
    }

    for (var gi = 0; gi < groups.length; gi++) {
      final g = groups[gi];
      final lines = g.lines;
      if (g.pageBreakBefore ||
          (gapsMeanBreaks && g.blanksBefore >= 3 && out.isNotEmpty)) {
        // A page break or a wide gap: a section break, unless a heading
        // (which already marks the division) follows.
        pendingBreak = true;
      }

      // Scene break markers: "* * *", "#", "~", "⁂", a rule.
      if (lines.length == 1 && _sceneBreak.hasMatch(lines.first)) {
        if (out.isNotEmpty) pendingBreak = true;
        continue;
      }

      // Setext heading: "CHAPTER I" underlined with === or ---.
      if (lines.length == 2) {
        final u = _setextUnderline.firstMatch(lines[1]);
        final head = lines[0].trim();
        if (u != null &&
            u.group(1)!.length >= 3 &&
            u.group(1)!.length * 2 >= head.length &&
            head.length <= 90) {
          add(
            styled(
              head,
              BlockKind.heading,
            ).withStructure(level: u.group(1)![0] == '=' ? 1 : 2),
          );
          continue;
        }
      }

      final first = lines.first.trim();
      final depth =
          _headingDepth(first) ??
          (bareNumberHeadings &&
                  lines.length == 1 &&
                  _bareNumber.hasMatch(first)
              ? 1
              : null);

      if (depth != null &&
          (lines.length == 1 ||
              (lines.length == 2 &&
                  _headingDepth(lines[1]) == null &&
                  _isTitleLike(lines[1])))) {
        // A chapter heading group; a title on the next line, or alone in
        // the next group ("CHAPTER I." / "Down the Rabbit-Hole"), joins it.
        var text = lines.map((l) => l.trim()).join('\n');
        if (lines.length == 1 && gi + 2 < groups.length) {
          final next = groups[gi + 1];
          if (next.lines.length == 1 &&
              next.blanksBefore <= 2 &&
              _headingDepth(next.lines.first) == null &&
              !_sceneBreak.hasMatch(next.lines.first) &&
              _isTitleLike(next.lines.first)) {
            text = '$text\n${next.lines.first.trim()}';
            gi++;
          }
        }
        add(
          styled(text, BlockKind.heading).withStructure(
            level: levelFor(depth),
            centered: _isCentered(lines.first, wrap, baseIndent),
          ),
        );
        continue;
      }

      // "CHAPTER I" directly followed by its first paragraph.
      if (depth != null &&
          lines.length > 2 &&
          first.length <= 40 &&
          _headingDepth(lines[1]) == null) {
        add(
          styled(
            first,
            BlockKind.heading,
          ).withStructure(level: levelFor(depth)),
        );
        lines.removeAt(0);
      }

      // Centred lines: a title page, a dedication, an epigraph.
      if (wrap >= 40 && lines.every((l) => _isCentered(l, wrap, baseIndent))) {
        add(
          styled(
            lines.map((l) => l.trim()).join('\n'),
            BlockKind.paragraph,
          ).withStructure(centered: true),
        );
        continue;
      }

      final indented = lines.every((l) => _indent(l) >= baseIndent + 2);
      if (looksLikeVerse(
        lines.map((l) => l.trim()).toList(),
        wrapWidth: wrap,
        indented: indented || _indentsVary(lines),
      )) {
        add(
          styled(
            lines.map((l) => l.trim()).join('\n'),
            BlockKind.paragraph,
          ).withStructure(quote: indented && lines.length > 1),
        );
        continue;
      }

      // Prose: physical lines for the line-merge pass. A wholly indented
      // block in an unindented text is a block quotation.
      final quote =
          lines.length > 1 && lines.every((l) => _indent(l) >= baseIndent + 4);
      final firstLine = italics.apply(lines.first);
      add(
        RawBlock(
          firstLine.$1,
          kind: BlockKind.line,
          spans: firstLine.$2,
        ).withStructure(quote: quote),
      );
      for (var i = 1; i < lines.length; i++) {
        final (t, spans) = italics.apply(lines[i]);
        out.add(
          RawBlock(
            t,
            kind: BlockKind.line,
            spans: spans,
          ).withStructure(quote: quote),
        );
      }
    }
    return out;
  }

  static int _indent(String line) {
    var i = 0;
    while (i < line.length && line.codeUnitAt(i) == 0x20) {
      i++;
    }
    return i;
  }

  /// Verse often alternates indentation (indented even lines, a
  /// refrain); prose paragraphs indent at most their first line.
  static bool _indentsVary(List<String> lines) {
    if (lines.length < 3) return false;
    final distinct = lines.skip(1).map(_indent).toSet();
    return distinct.length >= 2;
  }

  /// Visually centred: indented well past the body, with the left margin
  /// roughly equal to the space left of the wrap column on the right.
  static bool _isCentered(String line, int wrap, int baseIndent) {
    final left = _indent(line);
    if (left < math.max(6, baseIndent + 4)) return false;
    final right = wrap - line.length;
    if (right < 0) return false;
    return (left - right).abs() <= math.max(6, wrap * 0.2);
  }

  /// A short, title-cased line without sentence punctuation:
  /// "Down the Rabbit-Hole", "THE BOY WHO LIVED".
  static bool _isTitleLike(String raw) {
    final line = raw.trim();
    if (line.isEmpty || line.length > 70) return false;
    final letters = line.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    if (letters.isEmpty) return false;
    if (letters == letters.toUpperCase() && letters.length >= 2) return true;
    if (_terminal.hasMatch(line)) return false;
    final words = line
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'^[^\p{L}]+', unicode: true), ''))
        .where((w) => w.length >= 4)
        .toList();
    if (words.isEmpty) return _startsUpper(line);
    final capped = words.where(_startsUpper).length;
    return capped * 10 >= words.length * 6;
  }
}

bool _startsUpper(String s) {
  final m = RegExp(r'\p{L}', unicode: true).firstMatch(s);
  if (m == null) return false;
  final c = m.group(0)!;
  return c.toUpperCase() == c && c.toLowerCase() != c;
}

/// Is a run of lines verse (or an address, a letter's sign-off: lines
/// whose breaks the author meant)?
///
/// Hard-wrapped prose fills its lines to the wrap column, its lines
/// mostly start mid-sentence in lowercase, and they end wherever a word
/// happened to cross the column. Verse lines stop short of the column, or
/// — long-lined verse like Poe's — start with a capital and end on
/// punctuation almost every time; free verse is recognised by its varying
/// indentation instead ([indented]).
bool looksLikeVerse(
  List<String> lines, {
  required int wrapWidth,
  bool indented = false,
}) {
  final n = lines.length;
  if (n < 2 || n > 80) return false;
  final limit = math.max(wrapWidth, 72) * 0.75;
  var upper = 0;
  var punctuated = 0;
  var longest = 0;
  for (final line in lines) {
    if (line.isEmpty) return false;
    longest = math.max(longest, line.length);
    if (_startsUpper(line)) upper++;
    if (_lineEndPunctuation.hasMatch(line)) punctuated++;
  }
  if (longest <= limit) {
    if (indented && n >= 3) return true;
    if (upper * 10 >= n * 7) return true;
  }
  // Long verse lines: capitalised starts and end-stopped lines together.
  return n >= 3 &&
      longest <= 100 &&
      upper * 10 >= n * 8 &&
      punctuated * 10 >= n * 6;
}

final RegExp _lineEndPunctuation = RegExp(
  '[.,;:!?\u2014\u2013-][\u201D\u2019\u00BB)"\']*\$',
);

/// Gutenberg-style `_italic_` markup → italic spans. Enabled per document
/// only when underscores are used as balanced emphasis markers, so
/// snake_case identifiers and lone underscores are untouched.
class _UnderscoreItalics {
  _UnderscoreItalics(this.enabled);

  final bool enabled;
  bool _open = false;

  static bool _isWord(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c >= 0xC0;

  static final RegExp _opener = RegExp(r'(?:^|[\s(\[“"‘—])_(?=[^\s_])');

  static final RegExp _pair = RegExp(
    r'(?:^|[\s(\[“"‘—])_[^\s_][^_]*?_(?=$|[\s.,;:!?)\]”"’—])',
  );

  /// Enabled by one complete `_pair_` on a line, or several openers
  /// (emphasis that wraps across lines).
  static _UnderscoreItalics detect(List<_Group> groups) {
    var markers = 0;
    for (final g in groups) {
      for (final l in g.lines) {
        if (!l.contains('_')) continue;
        if (_pair.hasMatch(l)) return _UnderscoreItalics(true);
        markers += _opener.allMatches(l).length;
        if (markers >= 2) return _UnderscoreItalics(true);
      }
    }
    return _UnderscoreItalics(false);
  }

  /// Strips emphasis underscores from [line], returning the text and its
  /// italic spans. State carries across consecutive lines (emphasis can
  /// wrap).
  (String, List<StyleSpan>) apply(String line) {
    if (!enabled || !line.contains('_')) {
      return (
        line,
        _open && line.isNotEmpty
            ? [StyleSpan(0, line.length, italic: true)]
            : [],
      );
    }
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];
    var spanStart = _open ? 0 : -1;
    for (var i = 0; i < line.length; i++) {
      final c = line.codeUnitAt(i);
      if (c == 0x5F) {
        final prev = i > 0 ? line.codeUnitAt(i - 1) : 0x20;
        final next = i + 1 < line.length ? line.codeUnitAt(i + 1) : 0x20;
        if (!_open && !_isWord(prev) && next != 0x20 && next != 0x5F) {
          _open = true;
          spanStart = buffer.length;
          continue;
        }
        if (_open && prev != 0x20 && !_isWord(next)) {
          _open = false;
          if (buffer.length > spanStart) {
            spans.add(StyleSpan(spanStart, buffer.length, italic: true));
          }
          spanStart = -1;
          continue;
        }
      }
      buffer.writeCharCode(c);
    }
    if (_open && spanStart >= 0 && buffer.length > spanStart) {
      spans.add(StyleSpan(spanStart, buffer.length, italic: true));
    }
    return (buffer.toString(), spans);
  }
}

String titleFromFileName(String fileName) {
  var name = fileName;
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  if (slash >= 0) name = name.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  // "book.fb2.zip" → "book".
  if (name.toLowerCase().endsWith('.fb2')) {
    name = name.substring(0, name.length - 4);
  }
  return name.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
}
