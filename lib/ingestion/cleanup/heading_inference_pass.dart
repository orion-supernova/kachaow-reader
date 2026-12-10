import 'dart:math' as math;

import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'layout_geometry.dart';

/// The kind of wording a heading line matched.
enum HeadingPattern {
  /// "PART TWO", "Book III", "Volume 1".
  part,

  /// "Chapter 12", "CHAPTER XII.", "Chapter Twelve: The Return".
  chapter,

  /// "Prologue", "Epilogue", "Preface", "Introduction"…
  named,

  /// A roman numeral or bare number alone on its line: "XII", "12.".
  number,

  /// Section numbering: "1. Introduction", "1.2 Prior Work".
  decimal,
}

/// Promotes physical lines (PDF/OCR/TXT) to [BlockKind.heading] with a
/// level, from three kinds of evidence:
///
///  * **Size** — a line set noticeably larger than the body text. Sizes are
///    bucketed; the more distinct sizes are *repeated* above a bucket, the
///    deeper its level (a one-off giant title-page line doesn't push every
///    chapter heading down to level 3).
///  * **Weight** — a bold line at body size, standing alone.
///  * **Wording** — "Chapter 12", "CHAPTER XII", "Chapter Twelve", "PART
///    TWO", "Book III", "Prologue", a roman numeral alone, "1.2 Title".
///
/// False positives are worse than misses (a sentence shown as a heading
/// breaks the reading flow), so every rule also demands *isolation*:
/// white space above/below (coordinates), blank lines around (TXT), or a
/// page/column top. Running heads in the top/bottom band never qualify.
/// A run of chapter labels with no prose between them is a table of
/// contents, not a sequence of headings.
///
/// When the source declared headings itself (PDF bookmarks become heading
/// blocks in the extractor), those win: only lines in the same size
/// bucket as a declared heading are promoted, at its level.
class HeadingInferencePass implements CleanupPass {
  const HeadingInferencePass();

  static const String _numberWords =
      r'one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|'
      r'thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|'
      r'twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|'
      r'first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|'
      r'eleventh|twelfth|last|final';
  static const String _number =
      '(?:\\d{1,3}|[ivxlcdm]{1,7}|(?:$_numberWords)(?:[- ](?:$_numberWords))?)';

  static final RegExp _chapterRe = RegExp(
    '^(?:chapter|chap\\.|kapitel|chapitre|cap[ií]tulo|capitolo|b[öo]l[üu]m|'
    'hoofdstuk|глава)\\s+$_number\\b[.:]?(?:\\s*[-–—:.]?\\s*(.{1,80}))?\$',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _turkishChapterRe = RegExp(
    r'^\d{1,3}\.?\s+b[öo]l[üu]m\b.{0,80}$',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _partRe = RegExp(
    '^(?:part|book|volume|vol\\.|k[ıi]s[ıi]m|cilt|livre|teil|buch|parte|'
    'libro)\\s+(?:the\\s+)?$_number\\b[.:]?(?:\\s*[-–—:.]?\\s*(.{1,80}))?\$',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _namedRe = RegExp(
    r'^(?:prologue|prolog|epilogue|epilog|preface|foreword|introduction|'
    r'afterword|interlude|acknowledge?ments|appendix(?:\s+[a-z0-9]{1,3})?|'
    r'dedication|postscript|önsöz|giriş|sonsöz|son söz|ek)\b[.:]?'
    r'(?:\s*[-–—:]\s*(.{1,80}))?$',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _romanAlone = RegExp(r'^[IVXLCDM]{1,7}\.?$');
  static final RegExp _numberAlone = RegExp(r'^\d{1,3}\.?$');
  static final RegExp _decimalRe = RegExp(
    r'^(\d{1,2}(?:\.\d{1,2}){0,4})\.?\s+(\p{Lu}.{0,80})$',
    unicode: true,
  );

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _startsLower = RegExp(
    r'''^["'“‘(«]*\p{Ll}''',
    unicode: true,
  );
  static final RegExp _badEnding = RegExp(r'[,;\-–]$');
  static final RegExp _sentenceEnd = RegExp(r'[.!?…]["”’)]*$');
  static final RegExp _lower = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _listMarker = RegExp(r'^\s*([•◦‣⁃·]|[-*]\s)');

  /// Which pattern [text] matches, if any.
  static HeadingPattern? patternOf(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 100) return null;
    // "Chapter 12: The Return" carries a title; "Chapter 12 was where it
    // all went wrong." is a sentence that starts with the words.
    bool titleOk(RegExpMatch m) {
      final rest = m.groupCount >= 1 ? m.group(1) : null;
      if (rest == null || rest.trim().isEmpty) return true;
      if (_startsLower.hasMatch(rest.trim())) return false;
      return !(_sentenceEnd.hasMatch(rest) && rest.split(_spaces).length > 5);
    }

    final part = _partRe.firstMatch(t);
    if (part != null && titleOk(part)) return HeadingPattern.part;
    final chapter = _chapterRe.firstMatch(t);
    if ((chapter != null && titleOk(chapter)) ||
        _turkishChapterRe.hasMatch(t)) {
      return HeadingPattern.chapter;
    }
    final named = _namedRe.firstMatch(t);
    if (named != null && titleOk(named)) return HeadingPattern.named;
    if (_romanAlone.hasMatch(t) || _numberAlone.hasMatch(t)) {
      return HeadingPattern.number;
    }
    final d = _decimalRe.firstMatch(t);
    if (d != null) {
      final title = d.group(2)!;
      // "1. Buy milk." is a list item; titles don't end in a period and
      // stay short.
      if (_sentenceEnd.hasMatch(title)) return null;
      if (title.split(_spaces).length > 10) return null;
      return HeadingPattern.decimal;
    }
    return null;
  }

  static int _decimalDepth(String text) {
    final d = _decimalRe.firstMatch(text.trim());
    if (d == null) return 1;
    return '.'.allMatches(d.group(1)!).length + 1;
  }

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final lineMode = blocks.any((b) => b.kind == BlockKind.line);
    final geometry = lineMode ? LayoutGeometry.of(blocks) : null;
    final candidates = !lineMode
        ? _paragraphCandidates(blocks)
        : geometry != null
        ? _layoutCandidates(blocks, geometry)
        : _textCandidates(blocks);
    if (candidates.isEmpty) return blocks;

    // A bare numeral ("I.", "7") with no size evidence is a heading only
    // when the book numbers its chapters that way — i.e. it recurs.
    final bareNumbers = [
      for (final e in candidates.entries)
        if (e.value.pattern == HeadingPattern.number && e.value.size == null)
          e.key,
    ];
    if (bareNumbers.length < 2) {
      for (final k in bareNumbers) {
        candidates.remove(k);
      }
    }

    _dropTableOfContents(blocks, candidates);
    _attachTitlesToLabels(blocks, candidates, geometry);
    if (candidates.isEmpty) return blocks;
    _assignLevels(blocks, candidates, geometry);

    // Emit: candidates become heading blocks; continuation lines of a
    // multi-line heading are folded into their first line.
    final result = <RawBlock>[];
    for (var i = 0; i < blocks.length; i++) {
      final c = candidates[i];
      if (c == null) {
        result.add(blocks[i]);
        continue;
      }
      if (c.continuationOf != null) continue;
      final parts = <String>[blocks[i].text.trim()];
      for (var j = i + 1; j < blocks.length; j++) {
        final cj = candidates[j];
        if (cj?.continuationOf == i) {
          parts.add(blocks[j].text.trim());
        } else if (blocks[j].text.trim().isNotEmpty || cj != null) {
          break;
        }
      }
      // Label + title read as two lines ("Chapter XII" / "The Return");
      // a long title wrapped over two lines reads as one.
      final buf = StringBuffer(parts.first);
      for (var p = 1; p < parts.length; p++) {
        final labelBreak = p == 1 && c.pattern != null && c.labelOnly;
        buf.write(labelBreak ? '\n' : ' ');
        buf.write(parts[p]);
      }
      result.add(
        blocks[i]
            .withText(buf.toString(), newSpans: const [])
            .withStructure(
              kind: BlockKind.heading,
              level: c.level,
              centered: c.centered,
            ),
      );
      stats.headingsInferred++;
    }
    return result;
  }

  // ---------------------------------------------------------------------
  // Candidate selection
  // ---------------------------------------------------------------------

  bool _passesTextGuard(String t) {
    if (t.isEmpty || t.length > 120) return false;
    if (!_letter.hasMatch(t) && !_numberAlone.hasMatch(t)) return false;
    if (t.split(_spaces).length > 14) return false;
    if (_badEnding.hasMatch(t)) return false;
    if (_startsLower.hasMatch(t)) return false;
    if (_listMarker.hasMatch(t)) return false;
    return true;
  }

  Map<int, _Candidate> _layoutCandidates(
    List<RawBlock> blocks,
    LayoutGeometry g,
  ) {
    final out = <int, _Candidate>{};
    final declared = <double, int>{}; // size bucket → declared level
    var declaredCount = 0;
    for (final b in blocks) {
      if (b.kind == BlockKind.heading && b.fontSize != null) {
        declaredCount++;
        declared.putIfAbsent(_bucket(b.fontSize!), () => b.level ?? 1);
      }
    }
    final outlineMode = declaredCount >= 2;

    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (b.kind != BlockKind.line || !b.hasCoordinates) continue;
      final t = b.text.trim();
      if (!_passesTextGuard(t)) continue;
      final fs = g.fontSizeOf(i);
      final ratio = fs / g.bodySize;
      final pattern = patternOf(t);

      // Running heads/feet live in the outer bands at (near) body size.
      final h = b.pageHeight;
      if (h != null && h > 0 && ratio < 1.1) {
        if (b.y! < h * 0.07 || b.y! > h * 0.93) continue;
      }

      final above = _isolatedAbove(blocks, g, i);
      final below = _isolatedBelow(blocks, g, i);
      final centered = g.isCentered(i);
      final words = t.split(_spaces).length;

      if (outlineMode) {
        final level = declared[_bucket(fs)];
        if (level != null && ratio >= 1.1 && (above || below)) {
          out[i] = _Candidate(level: level, centered: centered);
        }
        continue;
      }

      _Candidate? c;
      if (ratio >= 1.18 && (above || below)) {
        // A long sentence ending in a period at a large size is a pull
        // quote or lead paragraph, not a heading.
        if (!(_sentenceEnd.hasMatch(t) && words > 6 && pattern == null)) {
          c = _Candidate(size: fs, pattern: pattern, centered: centered);
        }
      } else if (ratio >= 0.95 &&
          _allBold(b) &&
          above &&
          below &&
          words <= 10 &&
          (!_sentenceEnd.hasMatch(t) || pattern != null)) {
        c = _Candidate(bold: true, pattern: pattern, centered: centered);
      } else if (pattern != null &&
          above &&
          (below || centered || ratio >= 1.05)) {
        c = _Candidate(pattern: pattern, centered: centered);
      }
      if (c != null) {
        c.labelOnly = pattern != null && _isLabelOnly(t);
        out[i] = c;
      }
    }

    // Multi-line headings: a candidate directly followed (normal leading)
    // by a line of the same size is its wrapped second line.
    final keys = out.keys.toList()..sort();
    for (final i in keys) {
      final c = out[i];
      if (c == null || c.continuationOf != null || c.size == null) continue;
      var last = i;
      for (var j = i + 1; j < blocks.length && j <= i + 3; j++) {
        final b = blocks[j];
        if (b.kind != BlockKind.line || !g.sameRun(last, j)) break;
        if ((g.fontSizeOf(j) - c.size!).abs() > 0.6) break;
        if (g.extraGap(last, j) > 0.5) break;
        if (out[j]?.pattern != null) break;
        if (b.text.trim().split(_spaces).length > 14) break;
        out[j] = _Candidate(continuationOf: i);
        last = j;
      }
    }
    return out;
  }

  bool _allBold(RawBlock b) {
    final t = b.text;
    final start = t.length - t.trimLeft().length;
    final end = t.trimRight().length;
    if (end <= start) return false;
    var covered = 0;
    for (final s in b.spans.where((s) => s.bold)) {
      covered += math.max(0, math.min(s.end, end) - math.max(s.start, start));
    }
    return covered >= (end - start) * 0.9;
  }

  bool _isolatedAbove(List<RawBlock> blocks, LayoutGeometry g, int i) {
    if (i == 0) return true;
    final prev = blocks[i - 1];
    if (prev.kind != BlockKind.line || !prev.hasCoordinates) return true;
    if (!g.sameRun(i - 1, i)) return true;
    return g.extraGap(i - 1, i) >= 0.5;
  }

  bool _isolatedBelow(List<RawBlock> blocks, LayoutGeometry g, int i) {
    if (i == blocks.length - 1) return true;
    final next = blocks[i + 1];
    if (next.kind != BlockKind.line || !next.hasCoordinates) return true;
    if (!g.sameRun(i, i + 1)) return true;
    return g.extraGap(i, i + 1) >= 0.5;
  }

  /// Paragraph sources without real heading markup (KindleGen MOBI 6,
  /// converted AZW3): each paragraph is already isolated, so the evidence
  /// is wording, or a short centred line set in bold or capitals — the
  /// way those books style "Chapter 3" / "THE RETURN". Blocks that already
  /// carry a heading level are left alone.
  Map<int, _Candidate> _paragraphCandidates(List<RawBlock> blocks) {
    final out = <int, _Candidate>{};
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (b.kind != BlockKind.paragraph || b.level != null || b.quote) {
        continue;
      }
      if (b.text.contains('\n')) continue; // verse, addresses
      final t = b.text.trim();
      if (!_passesTextGuard(t)) continue;
      final words = t.split(_spaces).length;
      final pattern = patternOf(t);
      final styled = b.centered || _allBold(b);
      if (pattern != null) {
        // A bare number needs styling to be told from a stray numeral.
        if (pattern == HeadingPattern.number && !styled) continue;
        if (pattern == HeadingPattern.decimal && !styled) continue;
        out[i] = _Candidate(pattern: pattern, centered: b.centered)
          ..labelOnly = _isLabelOnly(t);
        continue;
      }
      final allCaps = !_lower.hasMatch(t);
      if (b.centered &&
          (_allBold(b) || allCaps) &&
          words <= 8 &&
          !_sentenceEnd.hasMatch(t)) {
        out[i] = _Candidate(bold: true, centered: true);
      }
    }
    return out;
  }

  /// TXT: wording plus blank lines around it (or the file's start/end).
  Map<int, _Candidate> _textCandidates(List<RawBlock> blocks) {
    final out = <int, _Candidate>{};
    bool blank(int i) =>
        i < 0 ||
        i >= blocks.length ||
        blocks[i].kind != BlockKind.line ||
        blocks[i].text.trim().isEmpty;
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (b.kind != BlockKind.line) continue;
      final t = b.text.trim();
      if (!_passesTextGuard(t)) continue;
      final pattern = patternOf(t);
      if (pattern == null) continue;
      final strong =
          pattern == HeadingPattern.chapter || pattern == HeadingPattern.part;
      final isolated = blank(i - 1) && blank(i + 1);
      // A full "Chapter 12" line is unmistakable even in a file without
      // blank lines; numbers and section titles need the white space.
      if (isolated || (strong && _isLabelOnly(t))) {
        out[i] = _Candidate(pattern: pattern)..labelOnly = _isLabelOnly(t);
      }
    }
    return out;
  }

  /// True when the line is just the label ("CHAPTER XII", "Part Two"),
  /// with no title text after the number.
  bool _isLabelOnly(String t) {
    for (final re in [_chapterRe, _partRe, _namedRe]) {
      final m = re.firstMatch(t.trim());
      if (m != null) return m.groupCount < 1 || (m.group(1) ?? '').isEmpty;
    }
    return _romanAlone.hasMatch(t.trim()) || _numberAlone.hasMatch(t.trim());
  }

  /// A cluster of chapter labels with no prose between them is a table
  /// of contents: un-promote the whole cluster.
  void _dropTableOfContents(
    List<RawBlock> blocks,
    Map<int, _Candidate> candidates,
  ) {
    final keys = candidates.keys.toList()..sort();
    var group = <int>[];
    var proseFollows = false;
    void close() {
      final labels = group
          .where((k) => candidates[k]?.pattern != null)
          .map((k) => candidates[k]!.pattern)
          .toList();
      final chapters = labels
          .where(
            (p) => p == HeadingPattern.chapter || p == HeadingPattern.number,
          )
          .length;
      if (chapters >= 2 || labels.length >= 4) {
        // The last entry keeps its status when prose follows it: that's
        // the real first chapter after the contents list.
        final keepLast = proseFollows;
        for (final k in keepLast ? group.take(group.length - 1) : group) {
          candidates.remove(k);
        }
      }
      group = [];
    }

    int? last;
    for (final k in keys) {
      if (last != null) {
        // Anything substantial between two candidates ends the cluster.
        var prose = false;
        for (var j = last + 1; j < k; j++) {
          if (blocks[j].text.trim().split(_spaces).length >= 4) {
            prose = true;
            break;
          }
        }
        if (prose) {
          proseFollows = true;
          close();
        }
      }
      group.add(k);
      last = k;
    }
    proseFollows = last != null &&
        blocks
            .skip(last + 1)
            .any((b) => b.text.trim().split(_spaces).length >= 4);
    close();
  }

  /// "CHAPTER XII" followed (after white space) by a short title-like line
  /// — larger, bold, centred, or all capitals — takes it as its title.
  void _attachTitlesToLabels(
    List<RawBlock> blocks,
    Map<int, _Candidate> candidates,
    LayoutGeometry? g,
  ) {
    final keys = candidates.keys.toList()..sort();
    for (final i in keys) {
      final c = candidates[i];
      if (c == null || c.continuationOf != null || !c.labelOnly) continue;
      // Next non-blank line.
      var j = i + 1;
      while (j < blocks.length &&
          blocks[j].kind == BlockKind.line &&
          blocks[j].text.trim().isEmpty) {
        j++;
      }
      if (j >= blocks.length || j - i > 3) continue;
      final b = blocks[j];
      if (b.kind == BlockKind.heading || b.level != null) continue;
      final existing = candidates[j];
      if (existing != null) {
        // Already a heading line of its own: fold it in unless it is
        // another label, or set at a different size ("PART ONE" over a
        // smaller chapter heading is two levels, not one title).
        if (existing.labelOnly || existing.continuationOf != null) continue;
        if (g != null &&
            (g.fontSizeOf(i) - g.fontSizeOf(j)).abs() > 0.6) {
          continue;
        }
        candidates[j] = _Candidate(continuationOf: i);
        continue;
      }
      final t = b.text.trim();
      if (!_passesTextGuard(t)) continue;
      if (t.split(_spaces).length > 10 || _sentenceEnd.hasMatch(t)) {
        continue;
      }
      final allCaps = !_lower.hasMatch(t);
      bool titleLike;
      if (g != null) {
        final ratio = g.fontSizeOf(j) / g.bodySize;
        final below = _isolatedBelow(blocks, g, j);
        titleLike =
            below && (ratio >= 1.1 || _allBold(b) || g.isCentered(j) || allCaps);
      } else if (b.kind != BlockKind.line) {
        // Paragraph sources: every block stands alone already.
        titleLike = allCaps || b.centered || _allBold(b);
      } else {
        final blankAfter =
            j + 1 >= blocks.length || blocks[j + 1].text.trim().isEmpty;
        titleLike = blankAfter && allCaps;
      }
      if (titleLike) candidates[j] = _Candidate(continuationOf: i);
    }
  }

  // ---------------------------------------------------------------------
  // Levels
  // ---------------------------------------------------------------------

  static double _bucket(double size) => (size * 2).roundToDouble() / 2;

  void _assignLevels(
    List<RawBlock> blocks,
    Map<int, _Candidate> candidates,
    LayoutGeometry? g,
  ) {
    final heads = candidates.values.where((c) => c.continuationOf == null);
    final hasParts = heads.any((c) => c.pattern == HeadingPattern.part);

    // Size buckets and how often each occurs.
    final counts = <double, int>{};
    for (final c in heads) {
      if (c.size != null) {
        final k = _bucket(c.size!);
        counts[k] = (counts[k] ?? 0) + 1;
      }
    }
    final repeated = counts.entries
        .where((e) => e.value >= 2)
        .map((e) => e.key)
        .toList();
    int sizeLevel(double size) {
      final k = _bucket(size);
      return 1 + repeated.where((r) => r > k).length;
    }

    // Pattern-only headings sit at the level their pattern has elsewhere
    // in the document (a sized "Chapter 3" sets it for an unsized one).
    final patternLevelFromSize = <HeadingPattern, int>{};
    for (final c in heads) {
      if (c.size != null && c.pattern != null) {
        patternLevelFromSize.putIfAbsent(c.pattern!, () => sizeLevel(c.size!));
      }
    }

    for (final c in heads) {
      if (c.level != null) continue; // declared (outline mode)
      if (c.size != null) {
        c.level = sizeLevel(c.size!);
      } else if (c.pattern != null &&
          patternLevelFromSize.containsKey(c.pattern)) {
        c.level = patternLevelFromSize[c.pattern];
      } else if (c.bold) {
        // Below any sized or worded headings ("PART ONE" over a bold
        // centred chapter title).
        final below = repeated.isNotEmpty ||
            heads.any((h) => h.pattern == HeadingPattern.part);
        c.level = math.min(6, repeated.length + (below ? 2 : 1));
      } else {
        c.level = switch (c.pattern!) {
          HeadingPattern.part => 1,
          HeadingPattern.chapter ||
          HeadingPattern.named ||
          HeadingPattern.number => hasParts ? 2 : 1,
          HeadingPattern.decimal => 0, // set below
        };
        if (c.pattern == HeadingPattern.decimal) {
          final i = candidates.entries.firstWhere((e) => e.value == c).key;
          c.level = math.min(6, _decimalDepth(blocks[i].text) + (hasParts ? 1 : 0));
        }
      }
      c.level = c.level!.clamp(1, 6);
    }
  }
}

class _Candidate {
  _Candidate({
    this.size,
    this.pattern,
    this.bold = false,
    this.centered = false,
    this.continuationOf,
    this.level,
  });

  /// Font size, when the line qualified by size.
  final double? size;
  final HeadingPattern? pattern;
  final bool bold;
  final bool centered;

  /// Index of the heading line this one continues.
  final int? continuationOf;
  int? level;

  /// The line is only a label ("CHAPTER XII") — a title may follow.
  bool labelOnly = false;
}
