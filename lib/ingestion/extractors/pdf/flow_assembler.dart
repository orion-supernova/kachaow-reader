import 'dart:math' as math;

import '../../cleanup/header_footer_pass.dart';
import '../../cleanup/heading_inference_pass.dart';
import '../raw_block.dart';
import 'pdf_layout.dart';

/// Counters the assembler reports into the import quality.
class AssemblyStats {
  int footnotesMoved = 0;
  int marginalNotesMoved = 0;
  int captionsMoved = 0;
  int pullQuotesDropped = 0;
  int outlineHeadings = 0;
}

/// Turns analyzed pages into the extractor's block stream: body lines in
/// reading order (for the shared cleanup passes), outline headings, and
/// *asides*.
///
/// **Asides** are text that sits beside the reading flow on paper and would
/// interrupt it if left in place — footnotes at the page bottom, marginal
/// notes, figure captions. Decision: they are *kept* (nothing the author
/// wrote is silently lost) but *moved*: each becomes a quote-flagged
/// paragraph emitted at the end of the current section — just before the
/// next chapter-opening line or outline heading, or at the end of the
/// book. A paragraph that runs across a page with footnotes therefore
/// stays one paragraph. Pull quotes (a large-type repeat of a sentence from
/// the same or a neighbouring page) are dropped as pure duplicates.
///
/// **Outline headings** (PDF bookmarks) are the most reliable structure a
/// PDF has: each entry's title is matched to the line(s) on its
/// destination page (or the next one — destinations are often off by one)
/// and those lines become a heading block at the bookmark's depth.
class PdfFlowAssembler {
  PdfFlowAssembler(this.pages, {this.outline = const []});

  final List<AnalyzedPage> pages;
  final List<PdfOutlineEntry> outline;
  final AssemblyStats stats = AssemblyStats();

  static final RegExp _caption = RegExp(
    r'^(?:figure|fig\.|table|plate|illustration|chart|map|exhibit|şekil|tablo|resim)'
    r'\s*[\dIVXivx]+[a-z]?\s*[.:|—–-]',
    caseSensitive: false,
  );
  static final RegExp _noteMarker = RegExp(r'^[\d*†‡§¶]{1,3}[.)]?\s?\S');
  static final RegExp _numericOnly = RegExp(r'^[\d\s.,]+$');
  static final RegExp _leadingDigits = RegExp(r'^\d+');
  static final RegExp _norm = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  late double _bodySize;

  List<RawBlock> assemble() {
    _measure();
    final headingAt = _matchOutline();
    final bodyNorm = [for (final p in pages) _normalize(p.plainText)];

    final out = <RawBlock>[];
    final pendingAsides = <RawBlock>[];
    void flushAsides() {
      out.addAll(pendingAsides);
      pendingAsides.clear();
    }

    for (var pi = 0; pi < pages.length; pi++) {
      final page = pages[pi];
      final roles = _classify(page);
      _dropPullQuotes(page, roles, bodyNorm, pi);

      final headings = headingAt[page.pageIndex] ?? const <_OutlineHit>[];
      final consumed = <int>{};
      for (final h in headings) {
        consumed.addAll(h.lineIndices.skip(1));
      }

      for (var li = 0; li < page.lines.length; li++) {
        if (roles[li] != _Role.body || consumed.contains(li)) continue;
        final line = page.lines[li];
        final hit = headings.where((h) => h.lineIndices.first == li);
        if (hit.isNotEmpty) {
          flushAsides();
          out.add(_headingBlock(page, hit.first));
          continue;
        }
        if (_opensSection(line)) flushAsides();
        out.add(_lineBlock(page, line));
      }
      // This page's asides wait for the end of the section — after the
      // page's own lines, so a chapter opening on it doesn't flush them
      // ahead of its heading.
      pendingAsides.addAll(_asideParagraphs(page, roles));
    }
    flushAsides();
    return out;
  }

  // ---------------------------------------------------------------------

  void _measure() {
    final weight = <double, int>{};
    for (final p in pages) {
      for (final l in p.lines) {
        final k = (l.fontSize * 2).roundToDouble() / 2;
        weight[k] = (weight[k] ?? 0) + l.text.length;
      }
    }
    _bodySize = weight.isEmpty
        ? 10
        : weight.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  bool _isBody(LayoutLine l) =>
      (l.fontSize - _bodySize).abs() <= math.max(0.6, _bodySize * 0.06);

  bool _isSmall(LayoutLine l) => l.fontSize <= _bodySize * 0.88;

  /// Role of each line on the page: body flow, or one of the asides.
  List<_Role> _classify(AnalyzedPage page) {
    final lines = page.lines;
    final roles = List<_Role>.filled(lines.length, _Role.body);
    if (lines.isEmpty) return roles;

    // --- captions: "Figure 3. …" plus its continuation lines ------------
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (!_caption.hasMatch(l.text) || l.fontSize > _bodySize * 1.05) continue;
      roles[i] = _Role.caption;
      for (var j = i + 1; j < lines.length; j++) {
        final n = lines[j];
        if (n.column != l.column ||
            (n.fontSize - l.fontSize).abs() > 0.3 ||
            n.top - lines[j - 1].top > n.fontSize * 1.6 ||
            !_isSmall(n) && !_isSmall(l)) {
          break;
        }
        roles[j] = _Role.caption;
      }
    }

    // --- marginal notes: narrow text outside the main text block --------
    final bodyLines = [
      for (var i = 0; i < lines.length; i++)
        if (_isBody(lines[i]) && roles[i] == _Role.body) lines[i],
    ];
    if (bodyLines.length >= 5) {
      final lefts = bodyLines.map((l) => l.left).toList()..sort();
      final rights = bodyLines.map((l) => l.right).toList()..sort();
      final blockLeft = lefts[lefts.length ~/ 10];
      final blockRight = rights[(rights.length * 9) ~/ 10];
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (roles[i] != _Role.body) continue;
        final outside =
            l.right < blockLeft - _bodySize || l.left > blockRight + _bodySize;
        if (outside && l.width < page.width * 0.25 && !l.isDropCap) {
          roles[i] = _numericOnly.hasMatch(l.text)
              ? _Role
                    .dropped // line numbers, margin page refs
              : _Role.marginal;
        }
      }
    }

    // --- footnotes: small type at the bottom of each column -------------
    final columns = <int>{for (final l in lines) l.column};
    for (final col in columns) {
      final idx = [
        for (var i = 0; i < lines.length; i++)
          if (lines[i].column == col && roles[i] == _Role.body) i,
      ];
      if (idx.isEmpty) continue;
      // Walk up from the bottom of this column.
      var k = idx.length - 1;
      final notes = <int>[];
      while (k >= 0) {
        final l = lines[idx[k]];
        if (HeaderFooterPass.isPageNumber(l.text) && notes.isEmpty) {
          k--; // page number under the notes stays in the flow
          continue;
        }
        if (!_isSmall(l) || l.isDropCap) break;
        notes.add(idx[k]);
        k--;
      }
      if (notes.isEmpty || k < 0) continue; // nothing above: not a note
      final firstNote = lines[notes.last];
      final above = lines[idx[k]];
      if (firstNote.top < page.height * 0.45) continue;
      if (!_isBody(above) && !(above.fontSize > _bodySize)) continue;
      final extra = firstNote.top - above.bottom;
      final separated =
          extra >= _bodySize * 0.5 || _noteMarker.hasMatch(firstNote.text);
      if (!separated) continue;
      for (final i in notes) {
        roles[i] = _Role.footnote;
      }
    }
    return roles;
  }

  /// Large-type lines whose text repeats body text on this page or a
  /// neighbour are pull quotes: pure duplicates, dropped.
  void _dropPullQuotes(
    AnalyzedPage page,
    List<_Role> roles,
    List<String> bodyNorm,
    int pi,
  ) {
    final lines = page.lines;
    var i = 0;
    while (i < lines.length) {
      if (roles[i] != _Role.body ||
          lines[i].fontSize < _bodySize * 1.25 ||
          lines[i].isDropCap) {
        i++;
        continue;
      }
      var j = i;
      final buf = StringBuffer();
      while (j < lines.length &&
          roles[j] == _Role.body &&
          (lines[j].fontSize - lines[i].fontSize).abs() < 0.5) {
        buf.write(lines[j].text);
        j++;
      }
      final norm = _normalize(buf.toString());
      final words = buf.toString().split(RegExp(r'\s+')).length;
      if (words >= 6 && norm.length >= 24) {
        // Body text of the neighbourhood, minus the quote itself.
        final own = _normalize(
          [
            for (var k = 0; k < lines.length; k++)
              if (k < i || k >= j) lines[k].text,
          ].join(' '),
        );
        final near = [
          own,
          if (pi > 0) bodyNorm[pi - 1],
          if (pi + 1 < bodyNorm.length) bodyNorm[pi + 1],
        ];
        if (near.any((t) => t.contains(norm))) {
          for (var k = i; k < j; k++) {
            roles[k] = _Role.dropped;
          }
          stats.pullQuotesDropped++;
        }
      }
      i = math.max(j, i + 1);
    }
  }

  List<RawBlock> _asideParagraphs(AnalyzedPage page, List<_Role> roles) {
    final out = <RawBlock>[];
    final lines = page.lines;
    LayoutLine? first;
    final buf = StringBuffer();
    _Role? role;

    void flush() {
      final f = first;
      if (f != null && buf.isNotEmpty) {
        out.add(
          RawBlock(
            buf.toString(),
            kind: BlockKind.paragraph,
            quote: true,
            pageIndex: page.pageIndex,
            y: f.top,
            x: f.left,
            width: f.width,
            pageHeight: page.height,
            pageWidth: page.width,
            fontSize: f.fontSize,
          ),
        );
        switch (role) {
          case _Role.footnote:
            stats.footnotesMoved++;
          case _Role.marginal:
            stats.marginalNotesMoved++;
          case _Role.caption:
            stats.captionsMoved++;
          default:
        }
      }
      first = null;
      buf.clear();
      role = null;
    }

    LayoutLine? prev;
    for (var i = 0; i < lines.length; i++) {
      final r = roles[i];
      if (r == _Role.body || r == _Role.dropped) {
        flush();
        prev = null;
        continue;
      }
      final l = lines[i];
      final newNote =
          r != role ||
          // Another segment of the same row (folio vs. running foot).
          (prev != null && l.top < prev.bottom - 1) ||
          prev == null ||
          l.top - prev.bottom > l.fontSize * 0.6 ||
          (r == _Role.footnote && _noteMarker.hasMatch(l.text)) ||
          (r == _Role.caption && _caption.hasMatch(l.text));
      if (newNote) {
        flush();
        first = l;
        role = r;
        buf.write(l.text);
      } else {
        final s = buf.toString();
        if (s.endsWith('-') &&
            RegExp(r'^\p{Ll}', unicode: true).hasMatch(l.text)) {
          buf
            ..clear()
            ..write(s.substring(0, s.length - 1))
            ..write(l.text);
        } else {
          buf.write(' ${l.text}');
        }
      }
      prev = l;
    }
    flush();
    return out;
  }

  /// A line that opens a new section: asides collected so far are emitted
  /// before it.
  bool _opensSection(LayoutLine l) {
    if (l.isDropCap) return true;
    if (l.fontSize >= _bodySize * 1.25) return true;
    final p = HeadingInferencePass.patternOf(l.text);
    return p == HeadingPattern.chapter || p == HeadingPattern.part;
  }

  RawBlock _lineBlock(AnalyzedPage page, LayoutLine l) => RawBlock(
    l.text,
    kind: BlockKind.line,
    spans: l.spans,
    pageIndex: page.pageIndex,
    y: l.top,
    x: l.left,
    width: l.width,
    pageHeight: page.height,
    pageWidth: page.width,
    fontSize: l.fontSize,
    leadInitial: l.leadInitial,
  );

  RawBlock _headingBlock(AnalyzedPage page, _OutlineHit hit) {
    final lines = [for (final i in hit.lineIndices) page.lines[i]];
    final first = lines.first;
    final labelOnly =
        lines.length > 1 && HeadingInferencePass.patternOf(first.text) != null;
    final text = lines.map((l) => l.text.trim()).join(labelOnly ? '\n' : ' ');
    stats.outlineHeadings++;
    return RawBlock(
      text,
      kind: BlockKind.heading,
      level: (hit.depth + 1).clamp(1, 6),
      pageIndex: page.pageIndex,
      y: first.top,
      x: first.left,
      width: lines.map((l) => l.right).reduce(math.max) - first.left,
      pageHeight: page.height,
      pageWidth: page.width,
      fontSize: lines.map((l) => l.fontSize).reduce(math.max),
    );
  }

  // ---------------------------------------------------------------------
  // Outline matching
  // ---------------------------------------------------------------------

  static String _normalize(String s) => s.toLowerCase().replaceAll(_norm, '');

  Map<int, List<_OutlineHit>> _matchOutline() {
    final hits = <int, List<_OutlineHit>>{};
    if (outline.isEmpty) return hits;
    final byIndex = {for (final p in pages) p.pageIndex: p};
    final used = <String>{};
    for (final entry in outline) {
      final title = _normalize(entry.title);
      if (title.length < 2) continue;
      for (final pageIndex in [entry.pageIndex, entry.pageIndex + 1]) {
        final page = byIndex[pageIndex];
        if (page == null) continue;
        final hit = _findTitle(page, title, used);
        if (hit != null) {
          for (final i in hit) {
            used.add('$pageIndex:$i');
          }
          hits
              .putIfAbsent(pageIndex, () => [])
              .add(_OutlineHit(hit, entry.depth));
          break;
        }
      }
    }
    return hits;
  }

  /// Indices of 1–3 consecutive lines on [page] whose text is the title.
  List<int>? _findTitle(AnalyzedPage page, String title, Set<String> used) {
    List<int>? best;
    var bestScore = 0.0;
    final lines = page.lines;
    for (var i = 0; i < lines.length; i++) {
      if (used.contains('${page.pageIndex}:$i')) continue;
      final l = lines[i];
      // Skip small running heads that repeat chapter titles.
      if (l.top < page.height * 0.07 && l.fontSize <= _bodySize * 1.1) {
        continue;
      }
      var concat = '';
      for (var n = 0; n < 3 && i + n < lines.length; n++) {
        if (used.contains('${page.pageIndex}:${i + n}')) break;
        concat += _normalize(lines[i + n].text);
        if (concat.isEmpty) continue;
        // Section numbers are often in the text but not the bookmark
        // ("3.2.1 Scaled Dot-Product Attention" vs "Scaled Dot-Product
        // Attention") — and a numbered line beats an unnumbered figure
        // label with the same words.
        final unnumbered = concat.replaceFirst(_leadingDigits, '');
        double score;
        if (concat == title) {
          score = 3;
        } else if (unnumbered == title && unnumbered.length < concat.length) {
          score = 3.5;
        } else if (n == 0 &&
            concat.startsWith(title) &&
            title.length >= 4 &&
            concat.length <= title.length * 2) {
          // The line carries the title plus more ("Chapter 1: Title").
          score = 2;
        } else if ((title.startsWith(concat) || title.startsWith(unnumbered)) &&
            concat.length >= 3) {
          continue; // partial: maybe the next line completes it
        } else {
          break;
        }
        score += l.fontSize / _bodySize; // prefer display type
        if (score > bestScore) {
          bestScore = score;
          best = [for (var k = i; k <= i + n; k++) k];
        }
        break;
      }
    }
    return best;
  }
}

enum _Role { body, footnote, marginal, caption, dropped }

class _OutlineHit {
  _OutlineHit(this.lineIndices, this.depth);

  final List<int> lineIndices;
  final int depth;
}
