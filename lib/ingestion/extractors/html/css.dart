import 'package:html/dom.dart' as dom;

/// A deliberately small CSS engine: just enough of the cascade to answer
/// the questions a *reader* cares about — is this hidden, centred, a
/// quotation, bold/italic, small caps, how big is the type — from the
/// book's own stylesheets.
///
/// EPUBs express a great deal of their structure only through classes
/// (`<p class="ct">` for a chapter title, `<span class="sc">` for small
/// caps, `<div class="ext">` for an extract), so ignoring CSS loses it.
/// Full selector support is unnecessary; what's here covers the forms
/// that real ebook stylesheets use:
///
///  * type, `.class`, `#id`, `*` and compound forms (`p.noindent.first`)
///  * attribute selectors (`[epub|type~="z3998:poem"]`, `[lang]`)
///  * descendant, child (`>`), adjacent (`+`) and sibling (`~`)
///    combinators
///  * `:first-child`, `:last-child`, `:only-child`
///
/// Any selector with a pseudo-element (`::first-letter`) or an unknown
/// pseudo-class is *skipped* rather than approximated — applying a
/// `p::first-letter { font-size: 3em }` rule to the whole paragraph
/// would be worse than not applying it.
class CssStyleSheet {
  CssStyleSheet._(this._rules);

  /// Parses [source]. Never throws; unparseable fragments are skipped.
  factory CssStyleSheet.parse(String source) {
    final rules = <_CssRule>[];
    _CssParser(source, rules).parse();
    return CssStyleSheet._(rules);
  }

  static final CssStyleSheet empty = CssStyleSheet._(const []);

  final List<_CssRule> _rules;

  bool get isEmpty => _rules.isEmpty;
}

/// The stylesheets in effect for one document, in cascade order, indexed
/// by each rule's rightmost compound so matching an element only tests
/// the rules that could possibly apply.
class CssCascade {
  CssCascade(List<CssStyleSheet> sheets) {
    var order = 0;
    for (final sheet in sheets) {
      for (final rule in sheet._rules) {
        final indexed = _IndexedRule(rule, order++);
        final key = rule.selector.compounds.first;
        // A rule whose match depends on more than the element's own tag,
        // classes and attributes (ancestors, siblings, position).
        final contextual =
            rule.selector.compounds.length > 1 || key.pseudo.isNotEmpty;
        for (final a in key.attrs) {
          _attrNames.add(a.name);
        }
        if (key.id != null) {
          (_byId[key.id!] ??= []).add(indexed);
        } else if (key.classes.isNotEmpty) {
          (_byClass[key.classes.first] ??= []).add(indexed);
          if (contextual) _contextualClasses.add(key.classes.first);
        } else if (key.tag != null) {
          (_byTag[key.tag!] ??= []).add(indexed);
          if (contextual) _contextualTags.add(key.tag!);
        } else {
          _universal.add(indexed);
          if (contextual) _universalContextual = true;
        }
      }
    }
  }

  final Map<String, List<_IndexedRule>> _byId = {};
  final Map<String, List<_IndexedRule>> _byClass = {};
  final Map<String, List<_IndexedRule>> _byTag = {};
  final List<_IndexedRule> _universal = [];

  // Memoization: for elements matched only by context-free rules the
  // result depends on tag, class, the attributes rules test, and the
  // inline style — so it is computed once per distinct combination.
  final Set<String> _attrNames = {};
  final Set<String> _contextualClasses = {};
  final Set<String> _contextualTags = {};
  bool _universalContextual = false;
  final Map<String, Map<String, String>> _memo = {};

  bool get isEmpty =>
      _byId.isEmpty && _byClass.isEmpty && _byTag.isEmpty && _universal.isEmpty;

  /// The declarations that apply to [element] itself (not inherited
  /// ones), cascade-resolved, with its `style` attribute applied last.
  Map<String, String> declarationsFor(dom.Element element) {
    final inline = element.attributes['style'];
    if (isEmpty) {
      if (inline == null || inline.isEmpty) return const {};
      return {
        for (final e in parseDeclarations(inline).entries) e.key: e.value.value,
      };
    }
    final tag = element.localName?.toLowerCase() ?? '';
    final classAttr = element.attributes['class'];
    final id = element.attributes['id'];
    var cacheable =
        !_universalContextual &&
        !_contextualTags.contains(tag) &&
        (id == null || !_byId.containsKey(id));
    if (cacheable && classAttr != null && _contextualClasses.isNotEmpty) {
      for (final c in classAttr.split(_ws)) {
        if (_contextualClasses.contains(c)) {
          cacheable = false;
          break;
        }
      }
    }
    if (!cacheable) return _compute(element, inline);
    final key = StringBuffer(tag)
      ..write('\u0000')
      ..write(classAttr ?? '')
      ..write('\u0000')
      ..write(inline ?? '');
    for (final a in _attrNames) {
      key
        ..write('\u0000')
        ..write(element.attributes[a] ?? '\u0001');
    }
    return _memo.putIfAbsent(key.toString(), () => _compute(element, inline));
  }

  Map<String, String> _compute(dom.Element element, String? inline) {
    final matched = <_IndexedRule>[];
    void consider(List<_IndexedRule>? rules) {
      if (rules == null) return;
      for (final r in rules) {
        if (r.rule.selector.matches(element)) matched.add(r);
      }
    }

    consider(_universal);
    consider(_byTag[element.localName?.toLowerCase()]);
    final classAttr = element.attributes['class'];
    if (classAttr != null && classAttr.isNotEmpty) {
      for (final c in classAttr.split(_ws).toSet()) {
        if (c.isNotEmpty) consider(_byClass[c]);
      }
    }
    final id = element.attributes['id'];
    if (id != null) consider(_byId[id]);

    if (matched.isEmpty && (inline == null || inline.isEmpty)) {
      return const {};
    }
    matched.sort((a, b) {
      final s = a.rule.specificity.compareTo(b.rule.specificity);
      return s != 0 ? s : a.order.compareTo(b.order);
    });
    final result = <String, String>{};
    final important = <String>{};
    for (final r in matched) {
      r.rule.declarations.forEach((k, v) {
        if (important.contains(k)) return;
        result[k] = v.value;
        if (v.important) important.add(k);
      });
    }
    if (inline != null && inline.isNotEmpty) {
      parseDeclarations(inline).forEach((k, v) {
        if (important.contains(k) && !v.important) return;
        result[k] = v.value;
      });
    }
    return result;
  }
}

final RegExp _ws = RegExp(r'\s+');

class CssValue {
  const CssValue(this.value, {this.important = false});
  final String value;
  final bool important;
}

/// Parses a declaration block (`a: b; c: d !important`) with shorthand
/// expansion for the properties the reader consumes. Property names and
/// values are lowercased — nothing we read is case-sensitive.
Map<String, CssValue> parseDeclarations(String block) {
  final out = <String, CssValue>{};
  for (final part in _splitTopLevel(block, ';')) {
    final colon = part.indexOf(':');
    if (colon <= 0) continue;
    final name = part.substring(0, colon).trim().toLowerCase();
    var value = part.substring(colon + 1).trim().toLowerCase();
    var important = false;
    final bang = value.indexOf('!important');
    if (bang >= 0) {
      important = true;
      value = value.substring(0, bang).trim();
    }
    if (name.isEmpty || value.isEmpty) continue;
    void put(String k, String v) => out[k] = CssValue(v, important: important);
    switch (name) {
      case 'margin':
      case 'padding':
        final values = value.split(_ws);
        // 1–4 value box shorthand: top right bottom left.
        final right = values.length > 1 ? values[1] : values[0];
        final left = values.length > 3 ? values[3] : right;
        put('$name-left', left);
        put('$name-right', right);
        put('$name-top', values[0]);
      case 'font':
        // `font: italic small-caps bold 1.2em/1.5 serif` — pick out the
        // keywords we use; the size is the token before an optional '/'.
        for (final token in value.split(_ws)) {
          if (token == 'italic' || token == 'oblique') put('font-style', token);
          if (token == 'small-caps') put('font-variant', token);
          if (token == 'bold' ||
              token == 'bolder' ||
              RegExp(r'^[6-9]00$').hasMatch(token)) {
            put('font-weight', token);
          }
          final size = token.split('/').first;
          if (RegExp(r'^[\d.]+(em|rem|px|pt|%)$').hasMatch(size) ||
              _fontSizeKeywords.containsKey(size)) {
            put('font-size', size);
          }
        }
        out.putIfAbsent(
          'font-style',
          () => CssValue('normal', important: important),
        );
        out.putIfAbsent(
          'font-weight',
          () => CssValue('normal', important: important),
        );
      case 'list-style':
        put('list-style-type', value.contains('none') ? 'none' : value);
      case 'font-variant-caps':
        put('font-variant', value);
      case 'page-break-before':
      case 'break-before':
        put('break-before', value);
      default:
        put(name, value);
    }
  }
  return out;
}

/// Splits on [separator] outside parentheses and quotes (so `url(a;b)` and
/// `content: ";"` survive).
List<String> _splitTopLevel(String s, String separator) {
  final parts = <String>[];
  var depth = 0;
  String? quote;
  var start = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == quote) quote = null;
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == '(' || c == '[') {
      depth++;
    } else if (c == ')' || c == ']') {
      if (depth > 0) depth--;
    } else if (c == separator && depth == 0) {
      parts.add(s.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(s.substring(start));
  return parts;
}

const Map<String, double> _fontSizeKeywords = {
  'xx-small': 0.6,
  'x-small': 0.75,
  'small': 0.89,
  'medium': 1,
  'large': 1.2,
  'x-large': 1.5,
  'xx-large': 2,
  'xxx-large': 3,
};

/// Resolves a CSS `font-size` to a multiple of the root size, given the
/// parent's (also relative to root). Unknown values keep the parent size.
double resolveFontSize(String value, double parent) {
  final v = value.trim();
  final keyword = _fontSizeKeywords[v];
  if (keyword != null) return keyword;
  if (v == 'larger') return parent * 1.2;
  if (v == 'smaller') return parent / 1.2;
  final m = _length.firstMatch(v);
  if (m == null) return parent;
  final n = double.tryParse(m.group(1)!) ?? 1;
  switch (m.group(2)) {
    case 'em':
    case '':
      return m.group(2) == '' ? n / 16 : parent * n;
    case '%':
      return parent * n / 100;
    case 'rem':
      return n;
    case 'px':
      return n / 16;
    case 'pt':
      return n / 12;
    case 'ex':
    case 'ch':
      return parent * n / 2;
    case 'vw':
    case 'vh':
      return n / 3;
  }
  return parent;
}

final RegExp _length = RegExp(
  r'^(-?[\d.]+)\s*(em|rem|px|pt|%|ex|ch|vw|vh|cm|mm|in|pc)?$',
);

/// A length (margin, padding, offset) in ems of the current font. Percent
/// lengths are taken against a nominal 30em measure — margins are relative
/// to the containing block's width, which a reader never knows.
double? lengthInEm(String? value, {double fontSize = 1}) {
  if (value == null) return null;
  final m = _length.firstMatch(value.trim());
  if (m == null) return value.trim() == 'auto' ? null : null;
  final n = double.tryParse(m.group(1)!);
  if (n == null) return null;
  switch (m.group(2)) {
    case null:
      return n == 0 ? 0 : n / 16;
    case 'em':
      return n;
    case 'rem':
      return n / fontSize;
    case '%':
      return n * 0.3;
    case 'px':
      return n / 16;
    case 'pt':
      return n / 12;
    case 'pc':
      return n;
    case 'cm':
      return n * 2.36;
    case 'mm':
      return n * 0.236;
    case 'in':
      return n * 6;
    case 'ex':
    case 'ch':
      return n / 2;
    case 'vw':
    case 'vh':
      return n * 0.3;
  }
  return null;
}

/// A length in CSS pixels, for absolutely positioned fixed-layout text.
double? lengthInPx(String? value, {double fontSizePx = 16}) {
  if (value == null) return null;
  final m = _length.firstMatch(value.trim());
  if (m == null) return null;
  final n = double.tryParse(m.group(1)!);
  if (n == null) return null;
  switch (m.group(2)) {
    case null:
    case 'px':
      return n;
    case 'pt':
      return n * 4 / 3;
    case 'em':
      return n * fontSizePx;
    case 'rem':
      return n * 16;
    case '%':
      return n * 10; // of a nominal 1000px page
    case 'cm':
      return n * 37.8;
    case 'mm':
      return n * 3.78;
    case 'in':
      return n * 96;
    case 'vw':
    case 'vh':
      return n * 10;
  }
  return n;
}

// ---------------------------------------------------------------------------
// Parsing

class _CssRule {
  _CssRule(this.selector, this.declarations, this.specificity);
  final _Selector selector;
  final Map<String, CssValue> declarations;
  final int specificity;
}

class _IndexedRule {
  _IndexedRule(this.rule, this.order);
  final _CssRule rule;
  final int order;
}

class _CssParser {
  _CssParser(String source, this.rules)
    : src = source
          .replaceAll(_comment, ' ')
          .replaceAll('<!--', ' ')
          .replaceAll('-->', ' ')
          .replaceAll('<![CDATA[', ' ')
          .replaceAll(']]>', ' ');

  static final RegExp _comment = RegExp(r'/\*[\s\S]*?\*/');

  final String src;
  final List<_CssRule> rules;
  int pos = 0;

  void parse() => _parseBlockContents(src.length);

  /// Parses rules until [end] (exclusive).
  void _parseBlockContents(int end) {
    while (pos < end) {
      final brace = src.indexOf('{', pos);
      if (brace < 0 || brace >= end) return;
      final prelude = src.substring(pos, brace).trim();
      final close = _matchingBrace(brace, end);
      if (prelude.startsWith('@')) {
        // An `@import url(x);` before the next rule shares the prelude.
        final semicolon = prelude.lastIndexOf(';');
        final at = semicolon >= 0
            ? prelude.substring(semicolon + 1).trim()
            : prelude;
        if (at.startsWith('@media') && _mediaApplies(at)) {
          pos = brace + 1;
          _parseBlockContents(close);
        } else if (at.startsWith('@supports')) {
          pos = brace + 1;
          _parseBlockContents(close);
        } else if (!at.startsWith('@')) {
          _addRule(at, src.substring(brace + 1, close));
        }
      } else {
        // Strip any stray `@charset "x";` / `@import` lines before a rule.
        final semicolon = prelude.lastIndexOf(';');
        final selectorText = semicolon >= 0 && prelude.contains('@')
            ? prelude.substring(semicolon + 1)
            : prelude;
        _addRule(selectorText, src.substring(brace + 1, close));
      }
      pos = close + 1;
    }
  }

  int _matchingBrace(int open, int end) {
    var depth = 0;
    for (var i = open; i < end; i++) {
      final c = src.codeUnitAt(i);
      if (c == 0x7B) depth++;
      if (c == 0x7D) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return end;
  }

  /// `@media` blocks for print, or for Kindle's own renderers, are not for
  /// us; screen/all/`not amzn-*` blocks are.
  bool _mediaApplies(String query) {
    final q = query.toLowerCase();
    if (q.contains('amzn') && !q.contains('not')) return false;
    if (q.contains('print') && !q.contains('screen')) return false;
    if (q.contains('speech') || q.contains('aural')) return false;
    return true;
  }

  void _addRule(String selectorText, String body) {
    final declarations = parseDeclarations(body);
    if (declarations.isEmpty) return;
    for (final raw in _splitTopLevel(selectorText, ',')) {
      final selector = _Selector.parse(raw.trim());
      if (selector == null) continue;
      rules.add(_CssRule(selector, declarations, selector.specificity));
    }
  }
}

enum _Combinator { descendant, child, adjacent, sibling }

class _AttrTest {
  _AttrTest(this.name, this.op, this.value);
  final String name;
  final String? op; // null = presence, '=', '~=', '|=', '^=', '$=', '*='
  final String? value;

  bool matches(dom.Element e) {
    final actual = e.attributes[name];
    if (actual == null) return false;
    final v = value;
    if (op == null || v == null) return true;
    switch (op) {
      case '=':
        return actual == v;
      case '~=':
        return actual.split(_ws).contains(v);
      case '|=':
        return actual == v || actual.startsWith('$v-');
      case '^=':
        return actual.startsWith(v);
      case r'$=':
        return actual.endsWith(v);
      case '*=':
        return actual.contains(v);
    }
    return false;
  }
}

class _Compound {
  _Compound({
    this.tag,
    this.id,
    this.classes = const [],
    this.attrs = const [],
    this.pseudo = const [],
  });
  final String? tag;
  final String? id;
  final List<String> classes;
  final List<_AttrTest> attrs;
  final List<String> pseudo;

  bool matches(dom.Element e) {
    if (tag != null && e.localName?.toLowerCase() != tag) return false;
    if (id != null && e.attributes['id'] != id) return false;
    if (classes.isNotEmpty) {
      final own = (e.attributes['class'] ?? '').split(_ws);
      for (final c in classes) {
        if (!own.contains(c)) return false;
      }
    }
    for (final a in attrs) {
      if (!a.matches(e)) return false;
    }
    for (final p in pseudo) {
      final parent = e.parent;
      if (parent == null) return false;
      final siblings = parent.children;
      switch (p) {
        case 'first-child':
          if (siblings.isEmpty || !identical(siblings.first, e)) return false;
        case 'last-child':
          if (siblings.isEmpty || !identical(siblings.last, e)) return false;
        case 'only-child':
          if (siblings.length != 1) return false;
      }
    }
    return true;
  }
}

class _Selector {
  _Selector(this.compounds, this.combinators, this.specificity);

  /// Rightmost first. combinators[i] joins compounds[i] to compounds[i+1].
  final List<_Compound> compounds;
  final List<_Combinator> combinators;
  final int specificity;

  static final RegExp _token = RegExp(
    r'\s*([>+~])\s*|\s+|([^\s>+~\[]+(?:\[[^\]]*\][^\s>+~\[]*)*|\[[^\]]*\][^\s>+~\[]*(?:\[[^\]]*\][^\s>+~\[]*)*)',
  );
  static final RegExp _part = RegExp(
    r'([.#][\w\-\\]+)|(\[[^\]]*\])|(::?[\w-]+(?:\([^)]*\))?)|(\*|[A-Za-z][\w-]*(?:\|[\w-]+)?)',
  );
  static final RegExp _attr = RegExp(
    r'''^\[\s*([\w\-|:*]+)\s*(?:([~|^$*]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]\s]+))\s*(?:i\s*)?)?\]$''',
  );
  static const _supportedPseudo = {'first-child', 'last-child', 'only-child'};

  static _Selector? parse(String text) {
    if (text.isEmpty) return null;
    final compounds = <_Compound>[];
    final combinators = <_Combinator>[];
    var pendingCombinator = _Combinator.descendant;
    var ids = 0, classes = 0, tags = 0;
    var pos = 0;
    while (pos < text.length) {
      final m = _token.matchAsPrefix(text, pos);
      if (m == null || m.end == pos) return null;
      pos = m.end;
      if (m.group(1) != null) {
        pendingCombinator = switch (m.group(1)) {
          '>' => _Combinator.child,
          '+' => _Combinator.adjacent,
          _ => _Combinator.sibling,
        };
        continue;
      }
      final compoundText = m.group(2);
      if (compoundText == null) continue; // whitespace = descendant
      final compound = _parseCompound(compoundText);
      if (compound == null) return null;
      ids += compound.id != null ? 1 : 0;
      classes += compound.classes.length + compound.attrs.length;
      classes += compound.pseudo.length;
      tags += compound.tag != null ? 1 : 0;
      if (compounds.isNotEmpty) combinators.add(pendingCombinator);
      compounds.add(compound);
      pendingCombinator = _Combinator.descendant;
    }
    if (compounds.isEmpty) return null;
    return _Selector(
      compounds.reversed.toList(),
      combinators.reversed.toList(),
      ids * 10000 + classes * 100 + tags,
    );
  }

  static _Compound? _parseCompound(String text) {
    String? tag;
    String? id;
    final classes = <String>[];
    final attrs = <_AttrTest>[];
    final pseudo = <String>[];
    var pos = 0;
    while (pos < text.length) {
      final m = _part.matchAsPrefix(text, pos);
      if (m == null || m.end == pos) return null;
      pos = m.end;
      if (m.group(1) != null) {
        final v = m.group(1)!;
        final name = v.substring(1).replaceAll(r'\', '');
        if (v.startsWith('#')) {
          id = name;
        } else {
          classes.add(name);
        }
      } else if (m.group(2) != null) {
        final a = _attr.firstMatch(m.group(2)!);
        if (a == null) return null;
        // `epub|type` (namespaced) is serialized by the HTML parser as the
        // attribute `epub:type`.
        final name = a.group(1)!.replaceAll('|', ':').toLowerCase();
        if (name.startsWith('*:')) return null;
        attrs.add(
          _AttrTest(name, a.group(2), a.group(3) ?? a.group(4) ?? a.group(5)),
        );
      } else if (m.group(3) != null) {
        final p = m.group(3)!;
        if (p.startsWith('::')) return null; // pseudo-element
        final name = p.substring(1).toLowerCase();
        if (!_supportedPseudo.contains(name)) return null;
        pseudo.add(name);
      } else {
        final t = m.group(4)!;
        if (t != '*') {
          // `svg|text` and the like: drop the namespace prefix.
          tag = t.contains('|')
              ? t.split('|').last.toLowerCase()
              : t.toLowerCase();
        }
      }
    }
    return _Compound(
      tag: tag,
      id: id,
      classes: classes,
      attrs: attrs,
      pseudo: pseudo,
    );
  }

  bool matches(dom.Element element) => _matchFrom(0, element);

  bool _matchFrom(int index, dom.Element element) {
    if (!compounds[index].matches(element)) return false;
    if (index == compounds.length - 1) return true;
    switch (combinators[index]) {
      case _Combinator.child:
        final parent = element.parent;
        return parent != null && _matchFrom(index + 1, parent);
      case _Combinator.descendant:
        for (var a = element.parent; a != null; a = a.parent) {
          if (_matchFrom(index + 1, a)) return true;
        }
        return false;
      case _Combinator.adjacent:
        final prev = element.previousElementSibling;
        return prev != null && _matchFrom(index + 1, prev);
      case _Combinator.sibling:
        for (
          var s = element.previousElementSibling;
          s != null;
          s = s.previousElementSibling
        ) {
          if (_matchFrom(index + 1, s)) return true;
        }
        return false;
    }
  }
}
