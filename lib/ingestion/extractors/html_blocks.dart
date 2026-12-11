import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'html/css.dart';
import 'html/fixed_layout.dart';
import 'html/text_hygiene.dart';
import 'math/mathml_to_text.dart';
import 'raw_block.dart';

/// Resolves a stylesheet `href` (as written in a `<link>`) to a parsed
/// sheet, or null when it can't be found.
typedef StylesheetLoader = CssStyleSheet? Function(String href);

/// Everything one (X)HTML document yields: its blocks plus the facts the
/// EPUB extractor needs to stitch documents into a book.
class HtmlConversion {
  const HtmlConversion({
    required this.blocks,
    required this.anchors,
    this.title,
    this.firstHeading,
    this.language,
    this.author,
    this.linkChars = 0,
    this.textChars = 0,
    this.fragmentary = false,
    this.skippedFrontMatter = false,
  });

  final List<RawBlock> blocks;

  /// Element id → index of the block that holds (or follows) it. Used to
  /// land table-of-contents `#fragment` links on the right block.
  final Map<String, int> anchors;

  /// `<title>`, `<meta name="author">`, `<html lang>`, first `<h1>`.
  final String? title;
  final String? firstHeading;
  final String? language;
  final String? author;

  /// Characters of text inside links vs. all text — a document that is
  /// almost all links is a table of contents, not prose.
  final int linkChars;
  final int textChars;

  /// Fixed-layout text came out as scattered fragments (per-glyph or
  /// per-word positioning) and the reconstruction is a best guess.
  final bool fragmentary;

  /// Content was dropped because it was marked as front matter (cover,
  /// title page, copyright…). Callers can retry with it kept when the
  /// result would otherwise be empty.
  final bool skippedFrontMatter;
}

/// Converts an (X)HTML document — an EPUB spine item or a standalone web
/// page — into [RawBlock]s.
///
/// It walks the DOM once, in document order, accumulating inline text into
/// a paragraph and closing the paragraph at every block boundary, so text
/// is never glued across blocks ("end.<p>Start") and never split inside a
/// word ("<i>W</i>ord"). Along the way it applies the book's CSS (hidden
/// content, centring, quotations, small caps, bold/italic classes, display
/// overrides) and recovers the structure the reader renders: heading
/// levels, verse lines, scene breaks, block quotes, lists, tables, drop
/// caps, and the dropping of footnotes, page numbers and noterefs.
class HtmlBlockConverter {
  const HtmlBlockConverter();

  /// Blocks only, for callers that need nothing else.
  List<RawBlock> convert(String htmlSource) =>
      convertDocument(htmlSource).blocks;

  /// Full conversion. [loadStylesheet] resolves `<link rel="stylesheet">`
  /// hrefs (EPUB); `<style>` elements and `style=""` attributes are always
  /// honoured. [fixedLayout] turns on reading-order reconstruction for
  /// absolutely positioned text (pre-paginated EPUBs).
  /// [skipFrontMatter] drops sections marked `epub:type="cover"`,
  /// `"titlepage"`, `"copyright-page"`, `"toc"` and the like.
  /// [collectFigures] emits a [BlockKind.figure] block for every picture
  /// (`<img>`, SVG `<image>`, `<figure>` with its caption) where it sits
  /// between paragraphs — a picture inside a paragraph follows it. The
  /// caller resolves each [RawFigure.src] to image bytes. Off, pictures are
  /// dropped as before. Never on for fixed layout, whose page art is the
  /// background the text was set over.
  HtmlConversion convertDocument(
    String source, {
    StylesheetLoader? loadStylesheet,
    bool fixedLayout = false,
    bool skipFrontMatter = true,
    bool collectFigures = false,
  }) {
    final document = html_parser.parse(prepareMarkup(source));
    final root = document.documentElement;
    if (root == null) {
      return const HtmlConversion(blocks: [], anchors: {});
    }

    // Stylesheets in document order: linked sheets and <style> blocks
    // interleave in the cascade exactly as written.
    final sheets = <CssStyleSheet>[];
    final heads = <dom.Element>[];
    _collectStyleElements(root, heads);
    for (final el in heads) {
      if (el.localName == 'style') {
        final media = (el.attributes['media'] ?? '').toLowerCase();
        if (media.contains('print') && !media.contains('screen')) continue;
        sheets.add(CssStyleSheet.parse(el.text));
      } else if (loadStylesheet != null) {
        final rel = (el.attributes['rel'] ?? '').toLowerCase();
        final href = el.attributes['href'];
        if (!rel.contains('stylesheet') || rel.contains('alternate')) continue;
        if (href == null || href.isEmpty) continue;
        final sheet = loadStylesheet(href);
        if (sheet != null) sheets.add(sheet);
      }
    }

    final walker = _Walker(
      CssCascade(sheets),
      fixedLayout: fixedLayout,
      skipFrontMatter: skipFrontMatter,
      collectFigures: collectFigures && !fixedLayout,
    );
    final body = document.body ?? root;
    walker.run(body);

    String? metaAuthor;
    String? title;
    for (final el in heads) {
      if (el.localName == 'title') title ??= _squash(el.text);
    }
    for (final meta in root.getElementsByTagName('meta')) {
      final name = (meta.attributes['name'] ?? '').toLowerCase();
      if (name == 'author' ||
          name == 'dc.creator' ||
          name == 'dcterms.creator') {
        metaAuthor ??= _squash(meta.attributes['content'] ?? '');
      }
    }
    if (title == null) {
      final titleEl = root.getElementsByTagName('title').firstOrNull;
      if (titleEl != null) title = _squash(titleEl.text);
    }
    final lang = root.attributes['lang'] ?? root.attributes['xml:lang'];

    return HtmlConversion(
      blocks: walker.finish(),
      anchors: walker.anchors,
      title: (title?.isEmpty ?? true) ? null : title,
      firstHeading: walker.firstH1,
      language: (lang?.trim().isEmpty ?? true) ? null : lang!.trim(),
      author: (metaAuthor?.isEmpty ?? true) ? null : metaAuthor,
      linkChars: walker.linkChars,
      textChars: walker.textChars,
      fragmentary: walker.fragmentary,
      skippedFrontMatter: walker.skippedFrontMatter,
    );
  }

  static void _collectStyleElements(dom.Element root, List<dom.Element> out) {
    // <link>/<style>/<title> live in <head> in valid documents, but tag
    // soup puts them anywhere; a full scan is still linear.
    for (final el in root.getElementsByTagName('*')) {
      final t = el.localName;
      if (t == 'style' || t == 'link' || t == 'title') out.add(el);
    }
  }
}

/// Pictures smaller than this (in either dimension, in pixels) are
/// decoration — spacers, rules, inline glyphs — never illustrations.
const int kMinFigurePixels = 32;

/// The source of an `<img>` (`src`) or SVG `<image>` (`xlink:href`, or
/// SVG 2's plain `href`). The HTML parser keys namespaced attributes by an
/// `AttributeName`, so they are matched by their printed name.
String? imageSource(dom.Element el) {
  String? src, xlink, href;
  el.attributes.forEach((key, value) {
    switch (key.toString().toLowerCase()) {
      case 'src':
        src = value;
      case 'xlink:href':
        xlink = value;
      case 'href':
        href = value;
    }
  });
  final v = (src ?? xlink ?? href)?.trim();
  return v == null || v.isEmpty ? null : v;
}

String _squash(String s) => cleanTextNode(s).replaceAll(_ws, ' ').trim();

/// Shifts heading levels so the shallowest one used becomes 1 (a book
/// whose chapters are all `<h2>` reads as top-level chapters, not as
/// sections of a missing part) and drops a heading that merely repeats
/// the one just before it ("CHAPTER ONE" followed by "Chapter One").
List<RawBlock> normalizeHeadingLevels(List<RawBlock> blocks) {
  var minLevel = 7;
  for (final b in blocks) {
    if (b.kind == BlockKind.heading) {
      final l = b.level ?? 1;
      if (l < minLevel) minLevel = l;
    }
  }
  final shift = minLevel <= 6 ? minLevel - 1 : 0;
  final out = <RawBlock>[];
  for (final b in blocks) {
    if (b.kind == BlockKind.heading) {
      final prev = out.isEmpty ? null : out.last;
      if (prev != null &&
          prev.kind == BlockKind.heading &&
          normalizeForCompare(prev.text) == normalizeForCompare(b.text)) {
        continue;
      }
      if (shift > 0) {
        out.add(b.withStructure(level: ((b.level ?? 1) - shift).clamp(1, 6)));
        continue;
      }
    }
    out.add(b);
  }
  return out;
}

final RegExp _nonAlnum = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Case- and punctuation-insensitive form for comparing heading texts.
String normalizeForCompare(String s) =>
    s.toLowerCase().replaceAll(_nonAlnum, '');

// ---------------------------------------------------------------------------

final RegExp _ws = RegExp(r'\s+');
final RegExp _letterRe = RegExp(r'\p{L}', unicode: true);
final RegExp _lowerRe = RegExp(r'\p{Ll}', unicode: true);
final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

const Set<String> _blockTags = {
  'address', 'article', 'aside', 'blockquote', 'body', 'caption', 'center', //
  'dd', 'details', 'dialog', 'dir', 'div', 'dl', 'dt', 'fieldset',
  'figcaption', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
  'header', 'hgroup', 'html', 'legend', 'li', 'listing', 'main', 'menu',
  'ol', 'p', 'plaintext', 'pre', 'section', 'summary', 'table', 'tbody',
  'td', 'tfoot', 'th', 'thead', 'tr', 'ul', 'xmp',
};

/// Never content: scripts, metadata, interactive widgets, media, and the
/// annotation half of `<ruby>` (the reading aid, not the text).
const Set<String> _dropTags = {
  'audio', 'button', 'canvas', 'embed', 'figure', 'head', 'iframe', 'input', //
  'link', 'map', 'meta', 'nav', 'noscript', 'object', 'rp', 'rt',
  'rtc', 'script', 'select', 'style', 'template', 'textarea', 'title',
  'video',
};

const Set<String> _italicTags = {'i', 'em', 'cite', 'dfn', 'var', 'address'};
const Set<String> _boldTags = {
  'b', 'strong', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'th', //
};

/// `epub:type` values for whole sections a reader skips (EPUB 3 structural
/// semantics vocabulary).
const Set<String> _frontMatterTypes = {
  'cover', 'titlepage', 'halftitlepage', 'copyright-page', 'toc', 'loi', //
  'lot', 'imprint', 'colophon', 'index', 'landmarks', 'page-list',
  'seriespage', 'other-credits', 'errata',
};

/// Footnote / endnote bodies. They're removed from the reading flow: in a
/// paginated reader or an RSVP stream they interrupt the prose at
/// arbitrary points (or pile up at the end as orphaned fragments). A later
/// notes feature could surface them on demand from these same markers.
const Set<String> _noteTypes = {
  'footnote', 'footnotes', 'endnote', 'endnotes', 'rearnote', 'rearnotes', //
  'note', 'notes',
};
const Set<String> _noteRoles = {
  'doc-footnote', 'doc-endnote', 'doc-endnotes', 'doc-footnotes', //
};
const Set<String> _noteClasses = {
  'footnote', 'footnotes', 'endnote', 'endnotes', 'notes', 'rearnote', //
  'rearnotes', 'fn', 'fnote', 'footnotebody', 'footnote-body',
};

/// Page-number furniture from print-faithful ebooks (Gutenberg's
/// `<span class="pagenum">[Pg 12]</span>`, EPUB 3 page-list targets).
const Set<String> _pageClasses = {
  'pagenum', 'page-num', 'pagenumber', 'page-number', 'pageno', 'pagebreak', //
  'page-break', 'pg', 'pgnum', 'page',
};

const Set<String> _noteRefClasses = {
  'noteref', 'footnote-ref', 'footnoteref', 'fnref', 'fn-ref', 'fnanchor', //
  'footnote-link', 'endnote-ref', 'endnoteref', 'ref-footnote', 'note-ref',
  'footnote-anchor', 'footnote-reference', 'fn-anchor',
};

final RegExp _quoteClass = RegExp(
  r'^(block-?quote|bq|extract|ext|epigraph|epi|quote|quotation|quoted|'
  r'excerpt|pullquote|inset|letter|epistle|indented-block)\d*$',
);
final RegExp _verseClass = RegExp(
  r'^(poem|poetry|verse|stanza|song|lyrics?|lines|psalm|hymn|'
  r'poem-?\w+|verse-?\w+|stanza-?\w*)$',
);
final RegExp _lineClass = RegExp(r'^((verse|poem)-?)?line\d*$|^vl$');
final RegExp _breakClass = RegExp(
  r'(scene|section|space|chapter|text|para|thought)-?break|^break$|'
  r'ornament|dinkus|separator|asterism|divider|transition|scene-?change|'
  r'^space$|^spacer$|^sb$|^tb$',
);
final RegExp _headingClass = RegExp(
  r'^((chapter|chap|ch|part|book|section|sect|act|scene|volume|vol)[-_]?'
  r'(title|head|heading|hd|name|num|number|no|label|ttl|t|n)\d*|'
  r'ct|cn|ctnum|chaptitle|chapternumber|chapterhead|chaptertitle|title|titre|'
  r'heading\d?|head\d?|hd\d?|subhead|subheading|subtitle|sub-title|'
  r'h[1-6]|parttitle|booktitle)$',
);
final RegExp _dropCapClass = RegExp(
  r'drop|initial|first-?letter|firstletter|lettrine|versal|^dc$|^fl$|'
  r'^cap$|bigcap|big-cap|bigletter|big-letter|^init',
);
const Set<String> _contentsClasses = {
  'toc', 'table-of-contents', 'tableofcontents', 'contents-list', 'toclist', //
  'toc-entry', 'tocentry', 'contentsentry',
};
final RegExp _figureClass = RegExp(
  r'^(fig\w*|figure\w*|illus\w*|illustration\w*|image|img|picture|photo|plate'
  r'|graphic)$',
);

final RegExp _contentsLabel = RegExp(
  r'^(table ?of ?contents|contents|toc|list ?of ?illustrations|'
  r'illustrations|list ?of ?plates|inhalt|inhaltsverzeichnis|sommaire|'
  r'tabledesmatieres|indice|índice|içindekiler|содержание|оглавление)$',
);

/// "Contents", "Table of Contents", "List of Illustrations" and their
/// translations — navigation headings, never reading matter.
bool isContentsLabel(String text) {
  final t = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L} ]', unicode: true), '')
      .trim();
  return _contentsLabel.hasMatch(t);
}

final RegExp _smallCapsClass = RegExp(
  r'^(small-?caps?|smcaps?|smcap|sc|scaps|caps-small|allsmcaps|lsc)$',
);

/// Titles that precede a name; in a capitals lead-in they and the next
/// word keep their capital letter.
const Set<String> _honorifics = {
  'MR', 'MRS', 'MS', 'MESSRS', 'DR', 'ST', 'SIR', 'MISS', 'LADY', 'LORD', //
  'MADAME', 'MADAM', 'MME', 'MLLE', 'MONSIEUR', 'CAPT', 'CAPTAIN', 'COL',
  'COLONEL', 'GEN', 'REV', 'PROF', 'HERR', 'FRAU', 'DON', 'DOÑA', 'SEÑOR',
};

/// Single uppercase letters that are words in their own right. A drop cap
/// "A" followed by " man" is the article; followed by " nd" it is "And".
/// For these, the stray-space repair only fires for the listed words.
const Map<String, Set<String>> _wordInitials = {
  'A': _aioWords,
  'I': _aioWords,
  'O': _aioWords,
  // Spanish "Y" (and) vs English "You"/"Yes"/"Yet".
  'Y': {
    'you', 'your', 'yours', 'yes', 'yet', 'year', 'years', 'yesterday', //
    'young', 'yellow', 'yonder',
  },
};

/// Uppercase letters that are words in Cyrillic and Romance texts; an
/// initial among them never absorbs the next word.
const Set<String> _neverGlueInitials = {
  'À', 'Á', 'Ó', 'Ò', 'В', 'И', 'О', 'С', 'К', 'У', 'Я', 'А', //
};

/// Words an A/I/O drop cap can be the first letter of, when the rest of
/// the word was set apart from it by a stray space ("I t was"). Words
/// whose remainder is itself a word ("A long" / "Along", "A way" /
/// "Away", "A round", "A cross") are left out: there the space may be
/// real, and keeping it is the smaller error.
const Set<String> _aioWords = {
  'above', 'after', 'afterwards', 'against', //
  'all', 'almost', 'already', 'also', 'although',
  'always', 'among', 'an', 'and', 'another', 'any', 'anything', 'are',
  'as', 'at', 'if', 'in', 'indeed', 'inside', 'instead',
  'into', 'is', 'it', 'its', 'of', 'off', 'often', 'oh', 'on', 'once',
  'one', 'only', 'or', 'other', 'our', 'out', 'over', 'ah', 'am', 'ill',
};

/// Whether drop cap [initial] (an uppercase letter) joins [rest] without
/// a space.
bool _initialGlues(String initial, String rest) {
  final word = _leadingWord.firstMatch(rest)?.group(0) ?? '';
  if (word.isEmpty) return false;
  if (_neverGlueInitials.contains(initial)) return false;
  final allowed = _wordInitials[initial];
  if (allowed != null) return allowed.contains('$initial$word'.toLowerCase());
  return true;
}

final RegExp _leadingWord = RegExp(r'^\p{L}+', unicode: true);
final RegExp _loneInitial = RegExp(r'''^["'“‘«(\[]?(\p{Lu})$''', unicode: true);
final RegExp _startsLower = RegExp(r'^\p{Ll}', unicode: true);

final RegExp _noteMarkerText = RegExp(
  r'^(\[\s*[\dA-Za-z]{1,4}\s*\]|\(\s*\d{1,3}\s*\)|\{\d{1,3}\}|[*†‡§¶#]+|'
  r'\d{1,3}[a-z]?|[ivxlc]{1,6})$',
);
final RegExp _bracketedMarker = RegExp(r'^(\[[^\]]{1,6}\]|[*†‡§¶]+)$');
final RegExp _backlinkText = RegExp(
  r'^(↩︎?|↩︎|↑|⤴|\^|⮌|back|return|go back|top|↵)$',
  caseSensitive: false,
);
final RegExp _noteHref = RegExp(
  r'#.*(fn|note|ftn|foot|endn|^#n\d|ref)',
  caseSensitive: false,
);
final RegExp _supMarker = RegExp(r'^([*†‡§¶]+|\[\d{1,3}\]|\d{1,3})$');

class _Style {
  const _Style({
    this.italic = false,
    this.bold = false,
    this.smallCaps = false,
    this.fontSize = 1,
    this.align,
    this.pre = false,
    this.listNone = false,
  });

  final bool italic;
  final bool bold;
  final bool smallCaps;

  /// Relative to the document's root size.
  final double fontSize;
  final String? align;
  final bool pre;
  final bool listNone;
}

/// Inherited walking context. Cheap to copy; most fields rarely change.
class _Ctx {
  const _Ctx({
    this.style = const _Style(),
    this.headingLevel,
    this.quote = false,
    this.quoteByMargin = false,
    this.verse = false,
    this.lineJoin = false,
    this.flatten = false,
    this.inLink = false,
    this.lowerCase = false,
    this.decorative = false,
    this.blockFontSize = 1,
    this.blockBold = false,
    this.classHeading,
    this.listItem = false,
    this.originTop = 0,
    this.originLeft = 0,
  });

  final _Style style;
  final int? headingLevel;
  final bool quote;
  final bool quoteByMargin;

  /// Inside a poem/verse container.
  final bool verse;

  /// This element's child blocks are verse *lines* of one stanza.
  final bool lineJoin;

  /// Block boundaries become spaces (table cells, definition terms).
  final bool flatten;
  final bool inLink;

  /// A small-caps lead-in written in capitals: render it as words.
  final bool lowerCase;

  /// A decorative initial (drop cap) — its trailing space is suspect.
  final bool decorative;
  final double blockFontSize;
  final bool blockBold;
  final int? classHeading;
  final bool listItem;
  final double originTop;
  final double originLeft;

  _Ctx copyWith({
    _Style? style,
    int? headingLevel,
    bool clearHeading = false,
    bool? quote,
    bool? quoteByMargin,
    bool? verse,
    bool? lineJoin,
    bool? flatten,
    bool? inLink,
    bool? lowerCase,
    bool? decorative,
    double? blockFontSize,
    bool? blockBold,
    int? classHeading,
    bool clearClassHeading = false,
    bool? listItem,
    double? originTop,
    double? originLeft,
  }) => _Ctx(
    style: style ?? this.style,
    headingLevel: clearHeading ? null : (headingLevel ?? this.headingLevel),
    quote: quote ?? this.quote,
    quoteByMargin: quoteByMargin ?? this.quoteByMargin,
    verse: verse ?? this.verse,
    lineJoin: lineJoin ?? this.lineJoin,
    flatten: flatten ?? this.flatten,
    inLink: inLink ?? this.inLink,
    lowerCase: lowerCase ?? this.lowerCase,
    decorative: decorative ?? this.decorative,
    blockFontSize: blockFontSize ?? this.blockFontSize,
    blockBold: blockBold ?? this.blockBold,
    classHeading: clearClassHeading
        ? null
        : (classHeading ?? this.classHeading),
    listItem: listItem ?? this.listItem,
    originTop: originTop ?? this.originTop,
    originLeft: originLeft ?? this.originLeft,
  );
}

/// The paragraph being accumulated.
class _Para {
  final StringBuffer text = StringBuffer();
  final List<StyleSpan> spans = [];
  _Ctx? ctx;
  int length = 0;
  int lastChar = -1;
  int letters = 0;
  int boldChars = 0;
  int linkChars = 0;
  bool hasSpace = false;

  /// The last character is a `\n` written by a `<br>` (not by a verse-line
  /// boundary) — a second `<br>` right after it ends the paragraph.
  bool endsWithBr = false;
  bool initialDecorated = false;

  bool get isEmpty => length == 0;

  /// One letter (plus optional opening punctuation) and nothing else yet.
  bool get isLoneInitial => letters == 1 && !hasSpace && length <= 3;
}

class _Walker {
  _Walker(
    this.cascade, {
    required this.fixedLayout,
    required this.skipFrontMatter,
    this.collectFigures = false,
  });

  final CssCascade cascade;
  final bool fixedLayout;
  final bool skipFrontMatter;
  final bool collectFigures;

  /// Pictures met inside the paragraph being built: they go in right
  /// after it (a picture never splits a paragraph's text).
  final List<RawFigure> _pendingFigures = [];

  final List<RawBlock> _blocks = [];
  final List<bool> _marginQuote = [];
  final Map<String, int> anchors = {};
  final List<String> _pendingAnchors = [];
  final List<PositionedFragment> _fragments = [];

  _Para _para = _Para();
  bool _pendingSpace = false;
  bool _pendingBreak = false;
  String? _pendingPrefix;
  RawBlock? _pendingInitial;
  bool _pendingInitialMargin = false;

  /// The previous lead-in word was a title ("MR."), so the next is a name.
  bool _leadPrevHonorific = false;

  int linkChars = 0;
  int textChars = 0;
  bool fragmentary = false;
  bool skippedFrontMatter = false;
  String? firstH1;

  void run(dom.Element body) {
    final style = _computeStyle(
      body,
      body.localName ?? 'body',
      cascade.declarationsFor(body),
      const _Style(),
    );
    _visitChildren(body, _Ctx(style: style, blockFontSize: style.fontSize));
    _flush();
  }

  List<RawBlock> finish() {
    _flush();
    if (_pendingInitial != null) {
      _commit(_pendingInitial!, _pendingInitialMargin);
    }
    _pendingInitial = null;

    if (_fragments.isNotEmpty) {
      final laidOut = layoutFragments(_fragments);
      fragmentary = fragmentary || laidOut.fragmentary;
      for (final b in laidOut.blocks) {
        _commit(b, false);
      }
    }
    _applyDocumentGuards();
    return _blocks;
  }

  /// A stylesheet that indents or centres *every* paragraph (`p { margin:
  /// 0 2em }`, `body { text-align: center }`) is the book's measure, not
  /// a signal. When most paragraphs carry the flag it is cleared.
  void _applyDocumentGuards() {
    var paragraphs = 0, marginQuotes = 0, centered = 0;
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (b.kind != BlockKind.paragraph) continue;
      paragraphs++;
      if (_marginQuote[i]) marginQuotes++;
      if (b.centered) centered++;
    }
    if (paragraphs < 5) return;
    final clearQuotes = marginQuotes > paragraphs * 0.6;
    final clearCentered = centered > paragraphs * 0.6;
    if (!clearQuotes && !clearCentered) return;
    for (var i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (b.kind != BlockKind.paragraph) continue;
      if ((clearQuotes && _marginQuote[i]) || (clearCentered && b.centered)) {
        _blocks[i] = b.withStructure(
          quote: clearQuotes && _marginQuote[i] ? false : null,
          centered: clearCentered ? false : null,
        );
      }
    }
  }

  // -------------------------------------------------------------------------
  // Tree walk

  void _visitChildren(dom.Element element, _Ctx ctx) {
    for (final node in element.nodes) {
      _visit(node, ctx);
    }
  }

  void _visit(dom.Node node, _Ctx ctx) {
    if (node is dom.Text) {
      _text(node.data, ctx);
      return;
    }
    if (node is! dom.Element) return;
    final el = node;
    final tag = el.localName?.toLowerCase() ?? '';
    final figureTag = tag == 'figure' && collectFigures;
    if (_dropTags.contains(tag) && !figureTag) return;

    final decls = cascade.declarationsFor(el);
    if (_isHidden(el, decls)) return;
    if (_isNoteBody(el, tag)) return;
    if (_isPageFurniture(el)) return;
    if (figureTag) {
      if (_isFrontMatter(el)) {
        skippedFrontMatter = true;
        return;
      }
      _figure(el, ctx);
      return;
    }
    if (_isFigureOrContents(el, tag)) {
      if (collectFigures && _isFigureContainer(el) && !_isFrontMatter(el)) {
        _figure(el, ctx);
      }
      return;
    }
    if (_isFrontMatter(el)) {
      skippedFrontMatter = true;
      return;
    }

    final id =
        el.attributes['id'] ?? (tag == 'a' ? el.attributes['name'] : null);
    if (id != null && id.isNotEmpty) _pendingAnchors.add(id);

    final style = _computeStyle(el, tag, decls, ctx.style);

    if (tag == 'math' || tag.endsWith(':math')) {
      _math(el, ctx.copyWith(style: style, lowerCase: false), decls);
      return;
    }

    switch (tag) {
      case 'br':
        _lineBreak(ctx);
        return;
      case 'wbr':
        return;
      case 'hr':
        if (ctx.flatten) {
          _pendingSpace = true;
        } else {
          _flush();
          _pendingBreak = true;
        }
        return;
      case 'img':
      case 'image':
        _image(el, ctx.copyWith(style: style));
        return;
      case 'svg':
        _svg(el, ctx.copyWith(style: style));
        return;
      case 'a':
        if (_isNoteRefOrBacklink(el)) return;
      case 'sup':
      case 'sub':
        if (_isSupMarker(el)) return;
      case 'table':
        if (!_isInlineDisplay(decls)) {
          _table(el, ctx.copyWith(style: style));
          return;
        }
      case 'dl':
        if (!ctx.flatten && !_isInlineDisplay(decls)) {
          _definitionList(el, ctx, style, decls);
          return;
        }
      case 'ul':
      case 'ol':
      case 'menu':
      case 'dir':
        if (!ctx.flatten && !_isInlineDisplay(decls)) {
          _list(el, tag, ctx, style, decls);
          return;
        }
    }

    if (fixedLayout && !ctx.flatten && _isPositioned(decls)) {
      _positioned(el, ctx.copyWith(style: style), decls, style);
      return;
    }

    if (_isBlock(tag, decls)) {
      _block(el, tag, ctx, style, decls);
    } else {
      _inline(el, tag, ctx, style, decls);
    }
  }

  void _inline(
    dom.Element el,
    String tag,
    _Ctx ctx,
    _Style style,
    Map<String, String> decls,
  ) {
    var child = ctx.copyWith(style: style);
    if (tag == 'a' && _isInternalLink(el.attributes['href'])) {
      child = child.copyWith(inLink: true);
    }
    // A small-caps lead-in typed in capitals ("<span class="sc">IT
    // WAS</span> a bright…") reads as words, not shouting: small caps is a
    // rendering of lowercase letters. Mixed-case runs are kept as written,
    // as are capital runs later in a paragraph (acronyms: A.D., NASA).
    if (style.smallCaps && !ctx.style.smallCaps && _atLeadIn()) {
      if (!_lowerRe.hasMatch(el.text)) child = child.copyWith(lowerCase: true);
    }
    if (_para.letters == 0 &&
        !ctx.decorative &&
        _isDecorative(el, tag, decls, style, ctx)) {
      child = child.copyWith(decorative: true);
    }
    final verseLine = ctx.verse && _hasClass(el, _lineClass) && !ctx.flatten;
    if (verseLine) _lineBoundary();
    _visitChildren(el, child);
    if (verseLine) _lineBoundary();
  }

  void _block(
    dom.Element el,
    String tag,
    _Ctx ctx,
    _Style style,
    Map<String, String> decls,
  ) {
    if (ctx.flatten) {
      _pendingSpace = true;
      _visitChildren(el, ctx.copyWith(style: style));
      _pendingSpace = true;
      return;
    }

    // Scene-break markers: <div class="space-break"/>, <p class="orn">❧</p>.
    if (_hasClass(el, _breakClass) && !_letterOrDigit.hasMatch(el.text)) {
      _flush();
      _pendingBreak = true;
      return;
    }

    final verse = ctx.verse || _isVerseContainer(el);
    final joinChildren = _childrenAreLines(el, verse);

    if (ctx.lineJoin) {
      // A verse line inside a stanza: a line break, not a new paragraph.
      final before = _para.length;
      final hadText = el.text.trim().isNotEmpty;
      if (!hadText) {
        // An empty line between lines is a stanza break.
        _flush();
        return;
      }
      _lineBoundary();
      _visitChildren(
        el,
        ctx.copyWith(style: style, lineJoin: joinChildren, verse: verse),
      );
      if (_para.length != before) _lineBoundary();
      return;
    }

    _flush();

    var child = ctx.copyWith(
      style: style,
      verse: verse,
      lineJoin: joinChildren,
      blockFontSize: style.fontSize,
      blockBold: style.bold,
    );

    // Headings.
    final hLevel = _headingTagLevel(tag);
    if (hLevel != null) {
      child = child.copyWith(headingLevel: hLevel);
      if (hLevel == 1 && firstH1 == null) {
        final t = _squash(el.text);
        if (t.isNotEmpty) firstH1 = t;
      }
    } else if (tag == 'hgroup') {
      // Non-<h*> members of a heading group (SE's subtitle <p>) belong to
      // the heading, one level below its first <h*>.
      final first = el.children
          .map((c) => _headingTagLevel(c.localName ?? ''))
          .whereType<int>()
          .firstOrNull;
      child = child.copyWith(headingLevel: (first ?? 1) + 1);
    } else if (ctx.headingLevel == null) {
      final semantic = _semanticHeadingLevel(el);
      if (semantic != null) {
        child = child.copyWith(headingLevel: semantic);
      } else {
        final classLevel = _classHeadingLevel(el);
        if (classLevel != null) {
          child = child.copyWith(classHeading: classLevel);
        }
      }
    }
    if (tag == 'li') child = child.copyWith(listItem: true);

    // Quotations.
    if (!ctx.quote) {
      if (tag == 'blockquote' || _isQuoteMarked(el)) {
        child = child.copyWith(quote: true, quoteByMargin: false);
      } else if (_isMarginQuote(el, tag, decls, style)) {
        child = child.copyWith(quote: true, quoteByMargin: true);
      }
    }

    _visitChildren(el, child);
    _flush();
  }

  void _list(
    dom.Element el,
    String tag,
    _Ctx ctx,
    _Style style,
    Map<String, String> decls,
  ) {
    _flush();
    final ordered = tag == 'ol';
    final type = (decls['list-style-type'] ?? el.attributes['type'] ?? '')
        .toLowerCase();
    var counter = int.tryParse(el.attributes['start'] ?? '') ?? 1;
    final child = ctx.copyWith(style: style, blockFontSize: style.fontSize);
    for (final node in el.nodes) {
      if (node is dom.Element && node.localName?.toLowerCase() == 'li') {
        final value = int.tryParse(node.attributes['value'] ?? '');
        if (value != null) counter = value;
        final liDecls = cascade.declarationsFor(node);
        final liNone =
            style.listNone ||
            (liDecls['list-style-type'] ?? '') == 'none' ||
            type == 'none';
        _flush();
        if (!_isHidden(node, liDecls)) {
          _pendingPrefix = liNone
              ? null
              : ordered
              ? '${_formatCounter(counter, type)}. '
              : '• ';
          counter++;
        }
        _visit(node, child);
        _flush();
        _pendingPrefix = null;
      } else {
        _visit(node, child);
      }
    }
    _flush();
  }

  static String _formatCounter(int n, String type) {
    switch (type) {
      case 'a':
      case 'lower-alpha':
      case 'lower-latin':
        return _alpha(n).toLowerCase();
      case 'upper-alpha':
      case 'upper-latin':
        return _alpha(n);
      case 'i':
      case 'lower-roman':
        return _roman(n).toLowerCase();
      case 'upper-roman':
        return _roman(n);
    }
    // HTML's type="A"/"I" are case-sensitive; lowercase only above.
    return '$n';
  }

  static String _alpha(int n) {
    var s = '';
    var v = n;
    while (v > 0) {
      v--;
      s = String.fromCharCode(65 + v % 26) + s;
      v ~/= 26;
    }
    return s.isEmpty ? '$n' : s;
  }

  static String _roman(int n) {
    if (n <= 0 || n >= 4000) return '$n';
    const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
    const symbols = [
      'M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I', //
    ];
    final b = StringBuffer();
    var v = n;
    for (var i = 0; i < values.length; i++) {
      while (v >= values[i]) {
        b.write(symbols[i]);
        v -= values[i];
      }
    }
    return b.toString();
  }

  /// Glossaries: "term — definition" reads as one thought.
  void _definitionList(
    dom.Element el,
    _Ctx ctx,
    _Style style,
    Map<String, String> decls,
  ) {
    _flush();
    final child = ctx.copyWith(style: style);
    var termOpen = false;
    for (final node in el.nodes) {
      if (node is! dom.Element) {
        _visit(node, child);
        continue;
      }
      final t = node.localName?.toLowerCase();
      final nodeDecls = cascade.declarationsFor(node);
      if (_isHidden(node, nodeDecls)) continue;
      final nodeStyle = _computeStyle(node, t ?? '', nodeDecls, style);
      if (t == 'dt') {
        if (termOpen) _flush();
        _registerAnchor(node);
        _visitChildren(node, child.copyWith(style: nodeStyle, flatten: true));
        termOpen = !_para.isEmpty;
      } else if (t == 'dd' && termOpen) {
        _registerAnchor(node);
        if (node.text.trim().isNotEmpty) {
          _appendRaw(' — ');
          _visitChildren(node, child.copyWith(style: nodeStyle, flatten: true));
        }
        _flush();
        termOpen = false;
      } else {
        if (termOpen) _flush();
        termOpen = false;
        _visit(node, child);
      }
    }
    _flush();
  }

  void _registerAnchor(dom.Element el) {
    final id = el.attributes['id'];
    if (id != null && id.isNotEmpty) _pendingAnchors.add(id);
  }

  /// Data tables become one paragraph per row ("cell — cell — cell");
  /// layout tables (a single cell, or one cell per row, used to box or
  /// indent prose) are read as ordinary content.
  void _table(dom.Element table, _Ctx ctx) {
    if (ctx.flatten) {
      _pendingSpace = true;
      _visitChildren(table, ctx);
      _pendingSpace = true;
      return;
    }
    final rows = <dom.Element>[];
    final captions = <dom.Element>[];
    void collect(dom.Element e) {
      for (final c in e.children) {
        final t = c.localName?.toLowerCase();
        if (t == 'tr') {
          rows.add(c);
        } else if (t == 'thead' || t == 'tbody' || t == 'tfoot') {
          collect(c);
        } else if (t == 'caption') {
          captions.add(c);
        }
      }
    }

    collect(table);
    var maxCells = 0;
    for (final r in rows) {
      final n = r.children
          .where((c) => c.localName == 'td' || c.localName == 'th')
          .length;
      if (n > maxCells) maxCells = n;
    }
    // A contents / list-of-illustrations table: most rows hold a cell
    // that is nothing but an in-book link ("CHAPTER I." | "Down the
    // Rabbit-Hole", or a caption | page-number link).
    var linkRows = 0;
    for (final r in rows) {
      for (final cell in r.children) {
        final links = cell.getElementsByTagName('a');
        if (links.length == 1 &&
            _isInternalLink(links.first.attributes['href']) &&
            links.first.text.trim().isNotEmpty &&
            links.first.text.trim() == cell.text.trim()) {
          linkRows++;
          break;
        }
      }
    }
    if (rows.length >= 2 && linkRows * 10 >= rows.length * 6) {
      _flush();
      return;
    }
    if (maxCells <= 1) {
      // Layout table: walk it like nested divs.
      _flush();
      _visitChildren(table, ctx);
      _flush();
      return;
    }

    _flush();
    for (final caption in captions) {
      _visit(caption, ctx);
    }
    _flush();
    for (final row in rows) {
      final rowDecls = cascade.declarationsFor(row);
      if (_isHidden(row, rowDecls)) continue;
      _registerAnchor(row);
      var first = true;
      for (final cell in row.children) {
        final t = cell.localName?.toLowerCase();
        if (t != 'td' && t != 'th') continue;
        final cellDecls = cascade.declarationsFor(cell);
        if (_isHidden(cell, cellDecls)) continue;
        if (cell.text.trim().isEmpty &&
            cell.getElementsByTagName('img').isEmpty) {
          continue;
        }
        final cellStyle = _computeStyle(cell, t!, cellDecls, ctx.style);
        if (!first && !_para.isEmpty) _appendRaw(' — ');
        _pendingSpace = false;
        _registerAnchor(cell);
        _visitChildren(cell, ctx.copyWith(style: cellStyle, flatten: true));
        if (!_para.isEmpty) first = false;
      }
      _flush();
    }
  }

  void _image(dom.Element el, _Ctx ctx) {
    final alt = cleanTextNode(el.attributes['alt'] ?? '').trim();
    if (alt.isNotEmpty && _loneInitial.hasMatch(alt)) {
      // An image drop cap: its alt text is the letter.
      _write(alt, ctx.copyWith(decorative: true));
      return;
    }
    if (ctx.headingLevel != null || ctx.classHeading != null) {
      // A chapter title set as an image: the alt is the title (and the
      // picture of it would only say the same again).
      if (alt.isNotEmpty &&
          !_genericAlt.hasMatch(alt) &&
          !alt.contains('.jpg') &&
          !alt.contains('.png')) {
        if (!_para.isEmpty) _pendingSpace = true;
        _write(alt.replaceAll(_ws, ' '), ctx);
        _pendingSpace = true;
        return;
      }
    }
    if (!collectFigures) return;
    final figure = _figureFrom(el);
    if (figure != null) _queueFigure(figure);
  }

  // -------------------------------------------------------------------------
  // Figures

  /// `<figure>`, or a container classed as one (`<div class="figcenter">`,
  /// `role="figure"`): its pictures, then its caption under the last.
  /// One without a picture (a code listing, a pull quote) is dropped, as
  /// all figures were before pictures were kept.
  void _figure(dom.Element el, _Ctx ctx) {
    final images = <dom.Element>[];
    final captions = <dom.Element>[];
    void walk(dom.Element e) {
      for (final c in e.children) {
        final t = c.localName?.toLowerCase() ?? '';
        if (_isHidden(c, cascade.declarationsFor(c))) continue;
        if (t == 'img' || t == 'image') {
          images.add(c);
        } else if (t == 'figcaption' || _isCaption(c)) {
          captions.add(c);
        } else {
          walk(c);
        }
      }
    }

    walk(el);
    final figures = [for (final i in images) ?_figureFrom(i)];
    if (figures.isEmpty) return;

    var caption = captions
        .map((c) => _squash(c.text))
        .where((t) => t.isNotEmpty)
        .join(' ');
    if (caption.isEmpty && el.localName?.toLowerCase() != 'figure') {
      // `<div class="figcenter"><img/><p>Alice and the Duchess.</p></div>`:
      // the container's own words are the caption.
      caption = _squash(el.text);
    }
    if (caption.length > _maxCaption) {
      caption = '${caption.substring(0, _maxCaption).trimRight()}…';
    }

    if (!ctx.flatten) _flush();
    for (var i = 0; i < figures.length; i++) {
      final last = i == figures.length - 1;
      _queueFigure(
        last && caption.isNotEmpty
            ? figures[i].copyWith(caption: caption)
            : figures[i],
      );
    }
    if (!ctx.flatten) _flush();
  }

  static const int _maxCaption = 400;

  bool _isCaption(dom.Element el) {
    for (final lc in _classTokens(el)) {
      if (lc.contains('caption') || lc == 'legend' || lc == 'credit') {
        return true;
      }
    }
    return false;
  }

  /// A container classed as a figure (not a caption or a contents list).
  bool _isFigureContainer(dom.Element el) {
    if (el.attributes['role'] == 'figure') return true;
    return _classTokens(el).any(_figureClass.hasMatch);
  }

  /// The picture an `<img>` / SVG `<image>` shows, or null when it has no
  /// source or says it is a tiny decoration (`width="1"`, a spacer).
  RawFigure? _figureFrom(dom.Element el) {
    final src = imageSource(el);
    if (src == null || src.isEmpty || src.startsWith('data:')) return null;
    final w = _pixels(el.attributes['width']);
    final h = _pixels(el.attributes['height']);
    if ((w != null && w < kMinFigurePixels) ||
        (h != null && h < kMinFigurePixels)) {
      return null;
    }
    final alt = cleanTextNode(el.attributes['alt'] ?? '').trim();
    return RawFigure(
      src: src,
      alt: alt.isEmpty || _genericAlt.hasMatch(alt) ? null : _squash(alt),
    );
  }

  static int? _pixels(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(px)?\s*$').firstMatch(v);
    return m == null ? null : double.parse(m.group(1)!).round();
  }

  void _queueFigure(RawFigure figure) {
    _pendingFigures.add(figure);
    // Between paragraphs it goes in now; inside one, after it.
    if (_para.isEmpty) _emitFigures();
  }

  void _emitFigures() {
    for (final f in _pendingFigures) {
      _blocks.add(RawBlock.figureBlock(f));
      _marginQuote.add(false);
    }
    _pendingFigures.clear();
  }

  static final RegExp _genericAlt = RegExp(
    r'^(image|img|picture|illustration|decoration|decorative|ornament|cover|'
    r'logo|graphic|figure|icon|\W+)$',
    caseSensitive: false,
  );

  /// Inline SVG: only `<text>` carries readable words (titles set as
  /// vector art, fixed-layout captions). Each `<text>` is a line.
  void _svg(dom.Element svg, _Ctx ctx) {
    if (collectFigures) {
      // `<svg><image xlink:href="…"/></svg>`: how covers and full-page
      // plates are usually set.
      for (final image in svg.getElementsByTagName('image')) {
        final f = _figureFrom(image);
        if (f != null) _queueFigure(f);
      }
    }
    final texts = svg.getElementsByTagName('text');
    if (texts.isEmpty) return;
    if (!ctx.flatten) _flush();
    for (final t in texts) {
      final parts = <String>[];
      for (final node in t.nodes) {
        final s = node is dom.Text
            ? node.data
            : node is dom.Element
            ? node.text
            : '';
        final cleaned = cleanTextNode(s).replaceAll(_ws, ' ').trim();
        if (cleaned.isNotEmpty) parts.add(cleaned);
      }
      final line = parts.join(' ');
      if (line.isEmpty) continue;
      if (ctx.flatten) {
        _pendingSpace = true;
        _write(line, ctx);
        _pendingSpace = true;
      } else {
        _write(line, ctx);
        _flush();
      }
    }
  }

  /// MathML, read as linear text ("x² + y² = r²"). A display equation
  /// (`display="block"`) is a paragraph of its own, aligned rows on their
  /// own lines; inline math reads within the sentence.
  void _math(dom.Element el, _Ctx ctx, Map<String, String> decls) {
    final display =
        !ctx.flatten &&
        (mathmlIsDisplay(el) ||
            (decls['display'] ?? '').trim().toLowerCase() == 'block');
    final text = mathmlToText(el, display: display);
    if (text.isEmpty) return;
    if (!display) {
      _write(text.replaceAll('\n', '; '), ctx);
      return;
    }
    _flush();
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) _newline();
      final line = lines[i].trim();
      if (line.isNotEmpty) _write(line, ctx);
    }
    _flush();
  }

  /// Fixed layout: each absolutely positioned box is read on its own and
  /// placed later by its coordinates.
  void _positioned(
    dom.Element el,
    _Ctx ctx,
    Map<String, String> decls,
    _Style style,
  ) {
    final fontPx = style.fontSize * 16;
    final top =
        ctx.originTop + (lengthInPx(decls['top'], fontSizePx: fontPx) ?? 0);
    final left =
        ctx.originLeft + (lengthInPx(decls['left'], fontSizePx: fontPx) ?? 0);
    final saved = _para;
    final savedSpace = _pendingSpace;
    final savedPrefix = _pendingPrefix;
    _para = _Para();
    _pendingSpace = false;
    _pendingPrefix = null;
    _visitChildren(
      el,
      ctx.copyWith(flatten: true, originTop: top, originLeft: left),
    );
    final text = _para.text.toString().trim();
    if (text.isNotEmpty) {
      _fragments.add(
        PositionedFragment(
          top: top,
          left: left,
          fontSizePx: fontPx,
          text: text,
          bold: style.bold,
          italic: style.italic,
        ),
      );
    }
    _para = saved;
    _pendingSpace = savedSpace;
    _pendingPrefix = savedPrefix;
  }

  // -------------------------------------------------------------------------
  // Text accumulation

  void _text(String data, _Ctx ctx) {
    if (data.isEmpty) return;
    final s = cleanTextNode(data);
    if (ctx.style.pre && !ctx.flatten) {
      final lines = s
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (i > 0) _newline();
        final line = lines[i].replaceAll('\t', '    ').trimRight();
        if (line.trim().isEmpty) continue;
        // Keep the line's own indentation (code, ASCII art).
        if (_para.isEmpty || _para.lastChar == 0x0A) {
          final lead = line.length - line.trimLeft().length;
          if (lead > 0 && !_para.isEmpty) _appendRaw(' ' * lead);
          _write(line.trimLeft(), ctx);
        } else {
          _write(line, ctx);
        }
      }
      return;
    }
    final core = s.trim();
    if (core.isEmpty) {
      _pendingSpace = true;
      return;
    }
    // String.trim() strips exactly the whitespace we collapse, so a length
    // difference tells us about leading/trailing space without a regex.
    if (s.codeUnitAt(0) != core.codeUnitAt(0)) _pendingSpace = true;
    _write(_needsCollapse(core) ? core.replaceAll(_ws, ' ') : core, ctx);
    if (s.codeUnitAt(s.length - 1) != core.codeUnitAt(core.length - 1)) {
      _pendingSpace = true;
    }
  }

  /// Whether [s] has whitespace other than single plain spaces.
  static bool _needsCollapse(String s) {
    var prevSpace = false;
    for (var i = 0; i < s.length; i++) {
      final c = s.codeUnitAt(i);
      if (c == 0x20) {
        if (prevSpace) return true;
        prevSpace = true;
      } else {
        if (c <= 0x0D && c >= 0x09) return true; // \t \n \v \f \r
        if (c == 0x85 ||
            c == 0xA0 ||
            c == 0x1680 ||
            (c >= 0x2000 && c <= 0x200A) ||
            c == 0x2028 ||
            c == 0x2029 ||
            c == 0x202F ||
            c == 0x205F ||
            c == 0x3000 ||
            c == 0xFEFF) {
          return true;
        }
        prevSpace = false;
      }
    }
    return false;
  }

  /// Appends [s] (already whitespace-collapsed, non-empty, no leading or
  /// trailing space) to the paragraph.
  void _write(String input, _Ctx ctx) {
    var s = input;
    if (s.isEmpty) return;
    if (ctx.lowerCase) {
      final carried = _para.isLoneInitial ? _lastLetter(_para) : '';
      s = _recaseLeadIn(
        s,
        capitalizeFirst: _para.letters == 0 && _pendingInitial == null,
        firstWordPrefix: carried,
      );
    }
    final p = _para;
    if (p.isEmpty) {
      p.ctx = ctx;
      final prefix = _pendingPrefix;
      if (prefix != null) {
        _appendRaw(prefix);
        _pendingPrefix = null;
      }
    } else if (_pendingSpace && p.lastChar != 0x20 && p.lastChar != 0x0A) {
      final strayDropCapSpace =
          p.initialDecorated &&
          p.isLoneInitial &&
          _startsLower.hasMatch(s) &&
          _initialGlues(_lastLetter(p), s);
      if (!strayDropCapSpace) {
        _appendRaw(' ');
      }
    }
    _pendingSpace = false;
    p.endsWithBr = false;

    if (ctx.decorative && p.letters == 0) p.initialDecorated = true;
    final start = p.length;
    p.text.write(s);
    p.length += s.length;
    p.lastChar = s.codeUnitAt(s.length - 1);
    if (p.letters < 3) {
      for (final _ in _letterRe.allMatches(s)) {
        if (++p.letters >= 3) break;
      }
    }
    if (!p.hasSpace && s.contains(' ')) p.hasSpace = true;
    final st = ctx.style;
    if (st.bold) p.boldChars += s.length;
    if (st.italic || st.bold) {
      final last = p.spans.isEmpty ? null : p.spans.last;
      if (last != null &&
          last.end >= start - 1 &&
          last.italic == st.italic &&
          last.bold == st.bold) {
        p.spans[p.spans.length - 1] = StyleSpan(
          last.start,
          p.length,
          italic: st.italic,
          bold: st.bold,
        );
      } else {
        p.spans.add(
          StyleSpan(start, p.length, italic: st.italic, bold: st.bold),
        );
      }
    }
    textChars += s.length;
    if (ctx.inLink) {
      linkChars += s.length;
      p.linkChars += s.length;
    }
  }

  static final RegExp _wordOrSpace = RegExp(r'\S+|\s+');
  static final RegExp _nonLetters = RegExp(r'[^\p{L}]', unicode: true);

  /// Re-cases a lead-in typed in capitals: sentence case, except that
  /// titles ("MR.", "MISS") and the name after them keep a capital —
  /// "MR. BENNET was" → "Mr. Bennet was", "IT WAS a" → "It was a".
  /// [firstWordPrefix] is a drop-cap letter already written, so "R." after
  /// an initial "M" is judged as "MR.".
  String _recaseLeadIn(
    String s, {
    required bool capitalizeFirst,
    String firstWordPrefix = '',
  }) {
    final out = StringBuffer();
    var first = true;
    for (final m in _wordOrSpace.allMatches(s)) {
      final token = m.group(0)!;
      if (token.trim().isEmpty) {
        out.write(token);
        continue;
      }
      final core =
          (first ? firstWordPrefix : '') +
          token.replaceAll(_nonLetters, '').toUpperCase();
      final honorific = _honorifics.contains(core);
      final lower = token.toLowerCase();
      if (lower.length != token.length) {
        out.write(token); // length-changing case map (Turkish İ): keep
      } else if (core == 'I' && firstWordPrefix.isEmpty) {
        out.write(token);
      } else if ((first && capitalizeFirst) ||
          (honorific && !(first && firstWordPrefix.isNotEmpty)) ||
          _leadPrevHonorific) {
        out.write(_capitalize(lower));
      } else {
        out.write(lower);
      }
      _leadPrevHonorific = honorific;
      first = false;
    }
    return out.toString();
  }

  static final RegExp _capsAfterInitial = RegExp(
    r'''^(["'“‘«(]?\p{Lu})(\p{Lu}[\p{Lu}’'.\-]*(?:[ ]+\p{Lu}[\p{Lu}’'.\-]*)*)(?=[ ]+(?:[\p{Ll}“"‘'(\d]|\p{Lu}\p{Ll}))''',
    unicode: true,
  );

  /// Print convention without small-caps markup: a decorative initial
  /// followed by the rest of the opening words in capitals ("W" + "ITH
  /// no greater"). Re-cased like a small-caps lead-in.
  String _recaseCapsAfterInitial(String text) {
    final m = _capsAfterInitial.firstMatch(text);
    if (m == null) return text;
    final initial = m.group(1)!;
    final rest = m.group(2)!;
    _leadPrevHonorific = false;
    final recased = _recaseLeadIn(
      rest,
      capitalizeFirst: false,
      firstWordPrefix: initial.replaceAll(_nonLetters, ''),
    );
    _leadPrevHonorific = false;
    if (recased.length != rest.length) return text;
    return '$initial$recased${text.substring(m.end)}';
  }

  String _lastLetter(_Para p) {
    final t = p.text.toString();
    final m = _loneInitial.firstMatch(t);
    return m?.group(1) ?? '';
  }

  static String _capitalize(String s) {
    final m = _letterRe.firstMatch(s);
    if (m == null) return s;
    return s.substring(0, m.start) +
        s.substring(m.start, m.end).toUpperCase() +
        s.substring(m.end);
  }

  void _appendRaw(String s) {
    final p = _para;
    p.endsWithBr = false;
    p.text.write(s);
    p.length += s.length;
    p.lastChar = s.codeUnitAt(s.length - 1);
    if (s.contains(' ') && p.letters > 0) p.hasSpace = true;
  }

  void _newline() {
    final p = _para;
    if (p.isEmpty || p.lastChar == 0x0A) return;
    p.text.write('\n');
    p.length++;
    p.lastChar = 0x0A;
    p.hasSpace = true;
    _pendingSpace = false;
  }

  /// `<br>`: a line the source meant. Two in a row end the paragraph —
  /// sloppy HTML separates paragraphs that way.
  void _lineBreak(_Ctx ctx) {
    if (ctx.flatten) {
      _pendingSpace = true;
      return;
    }
    if (_para.isEmpty) return;
    final inHeading = ctx.headingLevel != null || ctx.classHeading != null;
    if (_para.lastChar == 0x0A && _para.endsWithBr && !inHeading) {
      _flush();
      return;
    }
    _newline();
    _para.endsWithBr = true;
  }

  void _lineBoundary() => _newline();

  bool _atLeadIn() {
    if (_para.isEmpty) return true;
    return _para.letters <= 2 && !_para.hasSpace;
  }

  // -------------------------------------------------------------------------
  // Paragraph emission

  /// Ends the paragraph being built, then places the pictures it held.
  void _flush() {
    _flushText();
    if (_pendingFigures.isNotEmpty) _emitFigures();
  }

  void _flushText() {
    final p = _para;
    if (p.isEmpty) {
      _pendingSpace = false;
      return;
    }
    _para = _Para();
    _pendingSpace = false;
    _leadPrevHonorific = false;

    var text = p.text.toString();
    // Trim trailing line breaks/spaces (a closing <br/>), and leading ones.
    var end = text.length;
    while (end > 0 &&
        (text.codeUnitAt(end - 1) == 0x0A ||
            text.codeUnitAt(end - 1) == 0x20)) {
      end--;
    }
    var start = 0;
    while (start < end &&
        (text.codeUnitAt(start) == 0x0A || text.codeUnitAt(start) == 0x20)) {
      start++;
    }
    if (start > 0 || end < text.length) text = text.substring(start, end);
    final spans = <StyleSpan>[
      for (final s in p.spans)
        if (s.end - start > 0 && s.start - start < text.length)
          StyleSpan(
            (s.start - start).clamp(0, text.length),
            (s.end - start).clamp(0, text.length),
            italic: s.italic,
            bold: s.bold,
          ),
    ];
    final ctx = p.ctx ?? const _Ctx();
    if (p.initialDecorated) text = _recaseCapsAfterInitial(text);

    if (!_letterOrDigit.hasMatch(text)) {
      // An ornament ("* * *", "❧", "⁂", "#") standing in for a scene break.
      if (text.trim().isNotEmpty) _pendingBreak = true;
      return;
    }

    if (p.linkChars >= text.length * 0.85 && ctx.headingLevel == null) {
      // A line that is nothing but an in-book link ("CHAPTER 1.
      // Loomings." in an inline contents list): navigation, not prose.
      return;
    }
    if (ctx.headingLevel != null && isContentsLabel(text)) return;

    var kind = ctx.headingLevel != null
        ? BlockKind.heading
        : BlockKind.paragraph;
    var level = ctx.headingLevel;
    final loneInitial =
        kind == BlockKind.paragraph &&
        _pendingInitial == null &&
        _loneInitial.hasMatch(text);
    if (kind == BlockKind.paragraph &&
        !loneInitial &&
        !ctx.quote &&
        !ctx.listItem &&
        !ctx.verse) {
      final candidate = _visualHeadingLevel(text, ctx, p);
      if (candidate != null) {
        kind = BlockKind.heading;
        level = candidate;
      }
    }

    final block = RawBlock(
      text,
      kind: kind,
      spans: spans,
      level: kind == BlockKind.heading ? level : null,
      quote: ctx.quote,
      centered: ctx.style.align == 'center',
      breakBefore: _pendingBreak && kind == BlockKind.paragraph && _hasEmitted,
    );
    _pendingBreak = false;

    if (loneInitial) {
      // A drop cap set as its own block (<div class="drop">T</div>): hold
      // it and see whether the next paragraph continues the word.
      _pendingInitial = block;
      _pendingInitialMargin = ctx.quoteByMargin;
      return;
    }

    final initial = _pendingInitial;
    if (initial != null) {
      _pendingInitial = null;
      if (kind == BlockKind.paragraph && _startsLower.hasMatch(text)) {
        final letter = _loneInitial.firstMatch(initial.text)!.group(1)!;
        final glue = _initialGlues(letter, text) ? '' : ' ';
        final merged = RawBlock(
          '${initial.text}$glue$text',
          kind: kind,
          spans: [
            ...initial.spans,
            for (final s in spans) s.shift(initial.text.length + glue.length),
          ],
          quote: block.quote,
          centered: block.centered,
          breakBefore: initial.breakBefore || block.breakBefore,
        );
        _commit(merged, ctx.quoteByMargin);
        return;
      }
      _commit(initial, _pendingInitialMargin);
    }
    _commit(block, ctx.quoteByMargin);
  }

  bool get _hasEmitted => _blocks.isNotEmpty || _pendingInitial != null;

  void _commit(RawBlock block, bool marginQuote) {
    final index = _blocks.length;
    for (final a in _pendingAnchors) {
      anchors.putIfAbsent(a, () => index);
    }
    _pendingAnchors.clear();
    _blocks.add(block);
    _marginQuote.add(marginQuote);
  }

  /// Headings typeset only through CSS: a short paragraph in a class named
  /// like a title, or in much larger (and usually bold) type.
  int? _visualHeadingLevel(String text, _Ctx ctx, _Para p) {
    if (text.length > 120) return null;
    final classLevel = ctx.classHeading;
    final size = ctx.blockFontSize;
    if (classLevel == null && size < 1.2) return null; // the common case
    final words = text.split(_ws).length;
    if (classLevel != null && words <= 16) return classLevel;
    final allBold = ctx.blockBold || p.boldChars >= text.length * 0.9;
    if (size < 1.2 || (size < 1.5 && !allBold)) return null;
    if (words > 12) return null;
    final last = text[text.length - 1];
    if (',;:'.contains(last)) return null;
    if ('.!?…'.contains(last) && words > 4) return null;
    if (size >= 1.8) return 1;
    if (size >= 1.4) return 2;
    return 3;
  }

  // -------------------------------------------------------------------------
  // Classification helpers

  static int? _headingTagLevel(String tag) {
    if (tag.length == 2 && tag.codeUnitAt(0) == 0x68) {
      final n = tag.codeUnitAt(1) - 0x30;
      if (n >= 1 && n <= 6) return n;
    }
    return null;
  }

  static List<String> _tokens(String? attr) =>
      attr == null || attr.isEmpty ? const [] : attr.trim().split(_ws);

  // Class attributes repeat across a book (thousands of `class="body"`),
  // so the token split and every class-name pattern test is memoized per
  // distinct attribute string.
  final Map<String, List<String>> _classTokenCache = {};
  final Map<RegExp, Map<String, bool>> _classMatchCache = {};

  List<String> _classTokens(dom.Element el) {
    final cls = el.attributes['class'];
    if (cls == null || cls.isEmpty) return const [];
    return _classTokenCache.putIfAbsent(
      cls,
      () => [
        for (final c in cls.split(_ws))
          if (c.isNotEmpty) c.toLowerCase(),
      ],
    );
  }

  bool _hasClass(dom.Element el, RegExp pattern) {
    final cls = el.attributes['class'];
    if (cls == null || cls.isEmpty) return false;
    final memo = _classMatchCache[pattern] ??= {};
    return memo[cls] ??= _classTokens(el).any(pattern.hasMatch);
  }

  static List<String> _epubTypes(dom.Element el) {
    final raw = el.attributes['epub:type'];
    if (raw == null || raw.isEmpty) return const [];
    return _tokens(raw).map(_stripVocab).toList();
  }

  /// `z3998:poem` → `poem`, `se:short-story` → `short-story`.
  static String _stripVocab(String t) {
    final colon = t.indexOf(':');
    return (colon >= 0 ? t.substring(colon + 1) : t).toLowerCase();
  }

  bool _isHidden(dom.Element el, Map<String, String> decls) {
    if (el.attributes.containsKey('hidden')) return true;
    if (decls['display'] == 'none') return true;
    final v = decls['visibility'];
    return v == 'hidden' || v == 'collapse';
  }

  bool _isNoteBody(dom.Element el, String tag) {
    if (tag == 'aside') return true;
    for (final t in _epubTypes(el)) {
      if (_noteTypes.contains(t)) return true;
    }
    for (final r in _tokens(el.attributes['role'])) {
      if (_noteRoles.contains(r)) return true;
    }
    if (tag != 'a' && tag != 'sup' && tag != 'span') {
      for (final c in _classTokens(el)) {
        if (_noteClasses.contains(c)) return true;
      }
    }
    return false;
  }

  bool _isPageFurniture(dom.Element el) {
    final id = el.attributes['id'];
    if (id == 'pg-header' || id == 'pg-footer' || id == 'pg-machine-header') {
      return true; // Project Gutenberg licence boilerplate
    }
    for (final t in _epubTypes(el)) {
      if (t == 'pagebreak') return true;
    }
    for (final r in _tokens(el.attributes['role'])) {
      if (r == 'doc-pagebreak') return true;
    }
    for (final lc in _classTokens(el)) {
      if (lc == 'pg-boilerplate') return true;
      if (_pageClasses.contains(lc)) {
        // A page marker holds a number, never prose.
        final t = el.text.trim();
        if (t.length <= 16) return true;
      }
    }
    return false;
  }

  bool _isFrontMatter(dom.Element el) {
    if (!skipFrontMatter) return false;
    for (final t in _epubTypes(el)) {
      if (_frontMatterTypes.contains(t)) return true;
    }
    return false;
  }

  bool _isNoteRefOrBacklink(dom.Element el) {
    final types = _epubTypes(el);
    final roles = _tokens(el.attributes['role']);
    if (types.contains('noteref') ||
        types.contains('annoref') ||
        types.contains('backlink') ||
        roles.contains('doc-noteref') ||
        roles.contains('doc-backlink')) {
      return true;
    }
    if (el.parent?.localName?.toLowerCase() == 'sup') return true;
    for (final lc in _classTokens(el)) {
      if (_noteRefClasses.contains(lc) ||
          lc.contains('backlink') ||
          lc.contains('footnote-back')) {
        return true;
      }
    }
    final href = el.attributes['href'];
    if (href == null) return false;
    final text = el.text.trim();
    if (text.isEmpty) return false;
    if (_backlinkText.hasMatch(text)) return true;
    if (!href.contains('#')) return false;
    if (!_noteMarkerText.hasMatch(text)) return false;
    // "[3]", "*" and "†" are always markers; a bare "12" only when it is
    // glued to the word before it ("claim12") or the target is a note —
    // "see chapter <a>12</a>" keeps its number.
    if (_bracketedMarker.hasMatch(text)) return true;
    if (_noteHref.hasMatch(href)) return true;
    return !_para.isEmpty && !_pendingSpace && _para.lastChar != 0x0A;
  }

  /// A superscript that is a footnote marker without a link ("end.³",
  /// "word*"). Superscripts glued to letters stay ("mc²", "1st").
  bool _isSupMarker(dom.Element el) {
    if (el.localName != 'sup') return false;
    final text = el.text.trim();
    if (text.isEmpty) return false;
    if (!_supMarker.hasMatch(text)) return false;
    if (!RegExp(r'^\d').hasMatch(text)) return true;
    if (text.startsWith('[')) return true;
    if (_para.isEmpty || _pendingSpace) return false;
    final last = String.fromCharCode(_para.lastChar);
    return '.,;:!?”’"\')'.contains(last);
  }

  static bool _isInternalLink(String? href) {
    if (href == null || href.isEmpty) return false;
    final h = href.trim().toLowerCase();
    return !(h.startsWith('http:') ||
        h.startsWith('https:') ||
        h.startsWith('mailto:') ||
        h.startsWith('ftp:') ||
        h.startsWith('tel:'));
  }

  /// Illustrations with their captions (`<div class="figcenter"><img/>
  /// <p class="caption">…</p></div>`, a caption span inside a chapter
  /// heading) and inline contents lists (`<p class="toc">`). Like HTML5
  /// `<figure>`, which is dropped outright, these interrupt the prose.
  bool _isFigureOrContents(dom.Element el, String tag) {
    if (el.attributes['role'] == 'figure') return true;
    for (final lc in _classTokens(el)) {
      if (_contentsClasses.contains(lc)) return true;
      if (lc == 'caption' || lc == 'figcaption' || lc == 'imgcaption') {
        return true;
      }
      if (_figureClass.hasMatch(lc) &&
          (el.getElementsByTagName('img').isNotEmpty ||
              el.getElementsByTagName('svg').isNotEmpty)) {
        return true;
      }
    }
    return false;
  }

  bool _isVerseContainer(dom.Element el) {
    if (_hasClass(el, _verseClass)) return true;
    for (final t in _epubTypes(el)) {
      if (t == 'poem' ||
          t == 'verse' ||
          t == 'stanza' ||
          t == 'song' ||
          t == 'hymn' ||
          t == 'lyrics') {
        return true;
      }
    }
    return false;
  }

  /// Whether [el]'s child blocks are the lines of a single stanza: there
  /// are several, none contains further blocks, and they are not each a
  /// multi-line stanza of their own (`<p>line<br/>line</p>`). Outside
  /// poetry containers, children all classed "line" also qualify.
  bool _childrenAreLines(dom.Element el, bool verse) {
    // Outside poetry only children classed as lines qualify; checking
    // for one first keeps prose documents (thousands of <p> children
    // under one <body>) from paying for the full scan.
    if (!verse && !el.children.any((c) => _hasClass(c, _lineClass))) {
      return false;
    }
    var lines = 0, withBr = 0, lineClassed = 0;
    for (final c in el.children) {
      final t = c.localName?.toLowerCase() ?? '';
      if (_dropTags.contains(t)) continue;
      final isLineClass = _hasClass(c, _lineClass);
      final isBlock = _blockTags.contains(t) || isLineClass;
      if (!isBlock) {
        // Inline content beside the lines: not a pure stanza.
        if (t == 'br' || t == 'span' || t == 'a') continue;
        continue;
      }
      if (c.text.trim().isEmpty) continue;
      for (final g in c.children) {
        if (_blockTags.contains(g.localName?.toLowerCase())) return false;
      }
      lines++;
      if (isLineClass) lineClassed++;
      if (c.getElementsByTagName('br').isNotEmpty) withBr++;
    }
    if (lines < 2) return false;
    if (withBr * 2 >= lines) return false;
    final explicitStanza =
        _hasClass(el, _stanzaClass) || _epubTypes(el).contains('stanza');
    if (verse && (explicitStanza || lineClassed * 2 >= lines)) return true;
    if (verse) {
      // A poem whose children are lines directly (no stanza wrappers):
      // short children read as lines.
      var short = 0;
      for (final c in el.children) {
        final len = c.text.trim().length;
        if (len > 0 && len < 90) short++;
      }
      return short * 10 >= lines * 8;
    }
    return lineClassed == lines;
  }

  bool _isQuoteMarked(dom.Element el) {
    if (_hasClass(el, _quoteClass)) return true;
    for (final t in _epubTypes(el)) {
      if (t == 'epigraph' || t == 'pullquote' || t == 'letter') return true;
    }
    return false;
  }

  /// Indented on both sides (or deeply on the left): an extract. Only for
  /// leaf blocks — a wrapper `<div>` with page margins is not a quote.
  bool _isMarginQuote(
    dom.Element el,
    String tag,
    Map<String, String> decls,
    _Style style,
  ) {
    if (tag != 'p' && tag != 'div') return false;
    if (decls.isEmpty) return false;
    final ml =
        (lengthInEm(decls['margin-left']) ?? 0) +
        (lengthInEm(decls['padding-left']) ?? 0);
    final mr =
        (lengthInEm(decls['margin-right']) ?? 0) +
        (lengthInEm(decls['padding-right']) ?? 0);
    if (!((ml >= 1.5 && mr >= 1) || ml >= 2.5)) return false;
    for (final c in el.children) {
      if (_blockTags.contains(c.localName?.toLowerCase())) return false;
    }
    return true;
  }

  int? _semanticHeadingLevel(dom.Element el) {
    final types = _epubTypes(el);
    if (types.contains('title') || types.contains('fulltitle')) return 2;
    if (types.contains('subtitle')) return 3;
    if (el.attributes['role'] == 'heading') {
      return int.tryParse(el.attributes['aria-level'] ?? '') ?? 2;
    }
    return null;
  }

  static final RegExp _stanzaClass = RegExp('stanza');
  final Map<String, int?> _headingClassCache = {};

  int? _classHeadingLevel(dom.Element el) {
    final cls = el.attributes['class'];
    if (cls == null || cls.isEmpty) return null;
    if (_headingClassCache.containsKey(cls)) return _headingClassCache[cls];
    return _headingClassCache[cls] = _computeClassHeadingLevel(el);
  }

  int? _computeClassHeadingLevel(dom.Element el) {
    for (final lc in _classTokens(el)) {
      if (!_headingClass.hasMatch(lc)) continue;
      if (lc.startsWith('part') ||
          lc.startsWith('book') ||
          lc.startsWith('vol')) {
        return 1;
      }
      if (lc.contains('sub')) return 3;
      final h = RegExp(r'^h([1-6])$').firstMatch(lc);
      if (h != null) return int.parse(h.group(1)!);
      return 2;
    }
    return null;
  }

  bool _isDecorative(
    dom.Element el,
    String tag,
    Map<String, String> decls,
    _Style style,
    _Ctx ctx,
  ) {
    final text = el.text.trim();
    if (text.isEmpty || text.length > 3) return false;
    if (_hasClass(el, _dropCapClass)) return true;
    if (tag == 'big' || tag == 'font') return true;
    final float = decls['float'];
    if (float == 'left' || float == 'right') return true;
    return style.fontSize >= ctx.style.fontSize * 1.4;
  }

  bool _isBlock(String tag, Map<String, String> decls) {
    final display = decls['display'];
    if (display != null) {
      if (display.startsWith('inline') ||
          display == 'contents' ||
          display == 'ruby' ||
          display == 'ruby-base') {
        return false;
      }
      if (display == 'block' ||
          display == 'list-item' ||
          display == 'flex' ||
          display == 'grid' ||
          display == 'table' ||
          display == 'flow-root' ||
          display == 'table-row' ||
          display == 'table-caption') {
        return true;
      }
    }
    return _blockTags.contains(tag);
  }

  static bool _isInlineDisplay(Map<String, String> decls) {
    final d = decls['display'];
    return d != null && d.startsWith('inline');
  }

  static bool _isPositioned(Map<String, String> decls) {
    final p = decls['position'];
    return (p == 'absolute' || p == 'fixed') &&
        (decls.containsKey('top') || decls.containsKey('left'));
  }

  static const Map<String, double> _fontTagSizes = {
    '1': 0.63, '2': 0.82, '3': 1, '4': 1.13, '5': 1.5, '6': 2, '7': 3, //
  };

  _Style _computeStyle(
    dom.Element el,
    String tag,
    Map<String, String> decls,
    _Style parent,
  ) {
    var italic = parent.italic || _italicTags.contains(tag);
    var bold = parent.bold || _boldTags.contains(tag);
    var smallCaps = parent.smallCaps;
    var fontSize = parent.fontSize;
    var align = parent.align;
    var pre =
        parent.pre ||
        tag == 'pre' ||
        tag == 'listing' ||
        tag == 'xmp' ||
        tag == 'plaintext';
    var listNone = parent.listNone;

    switch (tag) {
      case 'big':
        fontSize *= 1.2;
      case 'small':
        fontSize /= 1.2;
      case 'center':
        align = 'center';
      case 'font':
        final size = el.attributes['size']?.trim();
        if (size != null && size.isNotEmpty) {
          if (size.startsWith('+') || size.startsWith('-')) {
            final delta = int.tryParse(size.replaceFirst('+', '')) ?? 0;
            fontSize *= _fontTagSizes['${(3 + delta).clamp(1, 7)}']!;
          } else {
            fontSize *= _fontTagSizes[size] ?? 1;
          }
        }
    }
    final alignAttr = el.attributes['align']?.toLowerCase();
    if (alignAttr != null && _blockTags.contains(tag)) {
      align = alignAttr == 'middle' ? 'center' : alignAttr;
    }
    if (_hasClass(el, _smallCapsClass)) smallCaps = true;

    if (decls.isNotEmpty) {
      final fs = decls['font-style'];
      if (fs != null) {
        italic = fs.startsWith('italic') || fs.startsWith('oblique');
      }
      final fw = decls['font-weight'];
      if (fw != null) {
        final n = int.tryParse(fw);
        bold = n != null ? n >= 600 : (fw == 'bold' || fw == 'bolder');
      }
      final fv = decls['font-variant'];
      if (fv != null) smallCaps = fv.contains('small-caps');
      final size = decls['font-size'];
      if (size != null) fontSize = resolveFontSize(size, fontSize);
      final ta = decls['text-align'];
      if (ta != null) align = ta == 'middle' ? 'center' : ta;
      final ws = decls['white-space'];
      if (ws != null) pre = ws.startsWith('pre') || ws == 'break-spaces';
      final ls = decls['list-style-type'];
      if (ls != null) listNone = ls == 'none';
    }
    if (italic == parent.italic &&
        bold == parent.bold &&
        smallCaps == parent.smallCaps &&
        fontSize == parent.fontSize &&
        align == parent.align &&
        pre == parent.pre &&
        listNone == parent.listNone) {
      return parent;
    }
    return _Style(
      italic: italic,
      bold: bold,
      smallCaps: smallCaps,
      fontSize: fontSize,
      align: align,
      pre: pre,
      listNone: listNone,
    );
  }
}
