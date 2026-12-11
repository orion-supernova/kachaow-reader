import '../html_blocks.dart';
import '../raw_block.dart';
import 'opf_package.dart';

/// One converted spine document.
class SpineDocument {
  const SpineDocument(this.path, this.conversion);
  final String path;
  final HtmlConversion conversion;
}

final RegExp _ws = RegExp(r'\s+');
final RegExp _endsLikeSentence = RegExp(r'''[.!?,;:…]["'”’)\]]*$''');
final RegExp _opensLikeDialogue = RegExp(r'''^["'“‘«—–-]''');
final RegExp _numberOnly = RegExp(
  r'^[\[(]?([IVXLCDM]+|\d+)[.)\]]?$',
  caseSensitive: false,
);

/// Gives the book its chapter structure from the table of contents.
///
/// In-text headings are unreliable in EPUBs: chapter titles are often
/// images, `<p class="chapter-title">`, or `<div>`s in large type, and
/// `<h1>`–`<h6>` levels are frequently arbitrary. The TOC is what the
/// author/publisher declared, so each entry's *target* becomes a heading at
/// the entry's depth:
///
///  * the target is already a heading → its level becomes the TOC depth;
///  * an anchor placed just after a heading → that heading;
///  * the target is a short, title-like paragraph ("CHAPTER ONE", "IV") →
///    promoted to a heading (no duplicate label is added);
///  * otherwise (image heading, body text) → the TOC label is inserted as
///    a heading before it.
///
/// Headings the TOC doesn't mention keep their place relative to the
/// nearest TOC-placed heading before them, so `<h3>` sections under a TOC
/// `<h2>` chapter stay one level deeper.
List<RawBlock> applyTocHeadings(List<SpineDocument> docs, List<TocEntry> toc) {
  // Real <h*> levels first: shallowest used anywhere becomes 1.
  var minLevel = 7;
  for (final d in docs) {
    for (final b in d.conversion.blocks) {
      if (b.kind == BlockKind.heading && (b.level ?? 1) < minLevel) {
        minLevel = b.level ?? 1;
      }
    }
  }
  final shift = minLevel <= 6 ? minLevel - 1 : 0;

  final byPath = <String, List<TocEntry>>{};
  for (final e in toc) {
    (byPath[e.path] ??= []).add(e);
  }
  // Paths are compared case-insensitively: TOC hrefs and manifest hrefs
  // disagree on case in the same books where the zip does.
  final byLowerPath = {
    for (final entry in byPath.entries) entry.key.toLowerCase(): entry.value,
  };

  final out = <RawBlock>[];
  for (final doc in docs) {
    final blocks = [
      for (final b in doc.conversion.blocks)
        b.kind == BlockKind.heading && shift > 0
            ? b.withStructure(level: ((b.level ?? 1) - shift).clamp(1, 6))
            : b,
    ];
    final entries =
        byPath[doc.path] ?? byLowerPath[doc.path.toLowerCase()] ?? const [];
    // A page of pictures alone (a plate, a map) keeps no TOC label: its
    // entry would make a chapter of a caption-less picture.
    if (entries.isEmpty || blocks.every((b) => b.isFigure)) {
      out.addAll(titleBeforeOpeningFigures(blocks));
      continue;
    }
    out.addAll(
      titleBeforeOpeningFigures(
        _applyToDocument(blocks, doc.conversion.anchors, entries),
      ),
    );
  }
  return out;
}

/// A chapter document that opens on its illustration and then its title
/// (`<img/><h1>Chapter One</h1>`) reads title-first: the reader opens a
/// chapter at its heading, so art set before the title would otherwise
/// end the previous chapter. Only a document's *opening* pictures move,
/// and only past the heading run right after them.
List<RawBlock> titleBeforeOpeningFigures(List<RawBlock> blocks) {
  var figures = 0;
  while (figures < blocks.length && blocks[figures].isFigure) {
    figures++;
  }
  if (figures == 0 || figures == blocks.length) return blocks;
  var headings = figures;
  while (headings < blocks.length &&
      blocks[headings].kind == BlockKind.heading) {
    headings++;
  }
  if (headings == figures) return blocks;
  return [
    ...blocks.sublist(figures, headings),
    ...blocks.sublist(0, figures),
    ...blocks.sublist(headings),
  ];
}

List<RawBlock> _applyToDocument(
  List<RawBlock> blocks,
  Map<String, int> anchors,
  List<TocEntry> entries,
) {
  final assigned = <int, int>{}; // block index → TOC level
  final inserts = <int, List<RawBlock>>{}; // labels inserted before index
  final claimed = <int>{};

  RawBlock labelHeading(TocEntry e) =>
      RawBlock(e.label, kind: BlockKind.heading, level: e.depth);

  for (final e in entries) {
    // Entries for the contents page itself (dropped from the text).
    if (isContentsLabel(e.label)) continue;
    int? index;
    if (e.fragment == null) {
      index = 0;
    } else {
      index = anchors[e.fragment];
      // A fragment we can't place (its element was dropped, or the id is
      // misspelt): fall back to the document start if nothing has it.
      if (index == null && !claimed.contains(0) && !inserts.containsKey(0)) {
        index = 0;
      }
    }
    if (index == null || index >= blocks.length) continue;

    if (inserts.containsKey(index) && blocks[index].kind != BlockKind.heading) {
      // Several entries land on the same body paragraph.
      inserts[index]!.add(labelHeading(e));
      continue;
    }

    if (claimed.contains(index)) {
      // Part + chapter entries both pointing at the file start: the second
      // takes the next unclaimed heading, if one follows closely.
      var j = index + 1;
      while (j < blocks.length && claimed.contains(j)) {
        j++;
      }
      if (j < blocks.length &&
          j <= index + 3 &&
          (blocks[j].kind == BlockKind.heading ||
              _titleLike(blocks[j], e.label))) {
        assigned[j] = e.depth;
        claimed.add(j);
      } else if (j <= blocks.length) {
        (inserts[j] ??= []).add(labelHeading(e));
        claimed.add(j);
      }
      continue;
    }

    final b = blocks[index];
    if (b.kind == BlockKind.heading) {
      assigned[index] = e.depth;
      claimed.add(index);
    } else if (e.fragment != null &&
        index > 0 &&
        blocks[index - 1].kind == BlockKind.heading &&
        !claimed.contains(index - 1)) {
      assigned[index - 1] = e.depth;
      claimed.add(index - 1);
    } else if (_titleLike(b, e.label)) {
      assigned[index] = e.depth;
      claimed.add(index);
    } else {
      (inserts[index] ??= []).add(labelHeading(e));
      claimed.add(index);
    }
  }

  final out = <RawBlock>[];
  int? delta;
  for (var i = 0; i <= blocks.length; i++) {
    final inserted = inserts[i];
    if (inserted != null) {
      out.addAll(inserted);
      delta = inserted.last.level! - 1;
    }
    if (i == blocks.length) break;
    final b = blocks[i];
    final level = assigned[i];
    if (level != null) {
      final source = b.kind == BlockKind.heading ? (b.level ?? 1) : 1;
      delta = level - source;
      out.add(b.withStructure(kind: BlockKind.heading, level: level));
    } else if (b.kind == BlockKind.heading && delta != null) {
      out.add(b.withStructure(level: ((b.level ?? 1) + delta).clamp(1, 6)));
    } else {
      out.add(b);
    }
  }
  return out;
}

/// A paragraph that reads as a title, not prose: it matches the TOC label,
/// or it is a bare number/numeral, or it is short with no sentence
/// punctuation and doesn't open like dialogue.
bool _titleLike(RawBlock b, String label) {
  final text = b.text.trim();
  if (text.isEmpty || text.length > 100) return false;
  final nt = normalizeForCompare(text);
  final nl = normalizeForCompare(label);
  if (nt.isEmpty) return false;
  if (nt == nl) return true;
  if (nt.length >= 3 &&
      nl.length >= 3 &&
      (nl.startsWith(nt) || nt.startsWith(nl))) {
    return true;
  }
  if (_numberOnly.hasMatch(text)) return true;
  final words = text.split(_ws).length;
  return words <= 8 &&
      !text.contains('\n') &&
      !_endsLikeSentence.hasMatch(text) &&
      !_opensLikeDialogue.hasMatch(text);
}
