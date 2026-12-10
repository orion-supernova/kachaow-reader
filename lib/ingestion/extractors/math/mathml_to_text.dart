import 'package:html/dom.dart' as dom;

import 'math_text.dart';

/// Whether a `<math>` element is a display (block) equation.
bool mathmlIsDisplay(dom.Element math) {
  final display = (math.attributes['display'] ?? '').trim().toLowerCase();
  final mode = (math.attributes['mode'] ?? '').trim().toLowerCase();
  return display == 'block' || mode == 'display';
}

/// Presentation MathML (`<math>`, also prefixed as `<m:math>`) as readable
/// linear text — see `math_text.dart` for the conventions. `semantics`
/// reads its presentation child; annotations are skipped. The `alttext`
/// attribute is used only when the tree yields nothing.
///
/// With [display], a table that *is* the equation (aligned equations)
/// comes back one row per line (`\n`); otherwise rows are joined "; ".
String mathmlToText(dom.Element math, {bool display = false}) {
  final converter = _MathMl();
  var text = '';
  if (display) {
    final table = converter.soleTable(math);
    if (table != null) {
      text = converter
          .tableRows(table)
          .map((r) => r.join(' ').trim())
          .where((r) => r.isNotEmpty)
          .join('\n');
    }
  }
  if (text.isEmpty) text = converter.seq(math);
  if (text.isEmpty) {
    final alt = (math.attributes['alttext'] ?? '').trim();
    text = alt.replaceAll(RegExp(r'\s+'), ' ');
  }
  return text;
}

String _local(dom.Element e) {
  final name = (e.localName ?? '').toLowerCase();
  final colon = name.lastIndexOf(':');
  return colon < 0 ? name : name.substring(colon + 1);
}

class _MathMl {
  int _depth = 0;
  static const int _maxDepth = 120;

  List<dom.Element> _kids(dom.Element e) => e.children.where((c) {
    final l = _local(c);
    return l != 'annotation' && l != 'annotation-xml';
  }).toList();

  /// The table that is the whole of [el] (through rows and `semantics`).
  dom.Element? soleTable(dom.Element el) {
    final kids = _kids(el);
    if (kids.length != 1) return null;
    final only = kids.single;
    final l = _local(only);
    if (l == 'mtable') return only;
    if (l == 'mrow' || l == 'mstyle' || l == 'semantics' || l == 'mpadded') {
      return soleTable(only);
    }
    return null;
  }

  List<List<String>> tableRows(dom.Element table) {
    final rows = <List<String>>[];
    for (final row in table.children) {
      final l = _local(row);
      if (l != 'mtr' && l != 'mlabeledtr') continue;
      var cells = row.children.where((c) => _local(c) == 'mtd').toList();
      // A labelled row's first cell is the equation number.
      if (l == 'mlabeledtr' && cells.isNotEmpty) cells = cells.sublist(1);
      rows.add([for (final c in cells) seq(c)]);
    }
    return rows;
  }

  /// The children of [el] as one expression.
  String seq(dom.Element? el, {bool compact = false}) {
    if (el == null) return '';
    final line = MathLine(compact: compact);
    _into(el, line);
    return line.build();
  }

  /// One child element as its own expression.
  String _one(dom.Element? el, {bool compact = false}) {
    if (el == null) return '';
    final line = MathLine(compact: compact);
    _element(el, line);
    return line.build();
  }

  void _into(dom.Element el, MathLine line) {
    if (++_depth > _maxDepth) {
      _depth--;
      line.text(el.text);
      return;
    }
    for (final node in el.nodes) {
      if (node is dom.Element) {
        _element(node, line);
      } else if (node is dom.Text) {
        if (node.data.trim().isNotEmpty) line.text(node.data);
      }
    }
    _depth--;
  }

  String _tokenText(dom.Element e) =>
      normalizeMathChars(e.text.replaceAll(RegExp(r'\s+'), ' ').trim());

  void _element(dom.Element e, MathLine line) {
    final local = _local(e);
    final kids = _kids(e);
    dom.Element? kid(int i) => i < kids.length ? kids[i] : null;
    final compact = line.compact;
    switch (local) {
      case 'mi':
        final t = _tokenText(e);
        if (t.isEmpty) return;
        final word =
            t.runes.length > 1 &&
            RegExp(r'^\p{L}+$', unicode: true).hasMatch(t);
        line.operand(t, word: word);
      case 'mn':
        line.operand(_tokenText(e));
      case 'mo':
        final t = _tokenText(e);
        if (t.isEmpty) {
          // An empty <mo> may still be an invisible operator.
          line.text(e.text);
          return;
        }
        if (t.runes.length > 1 &&
            RegExp(r'^\p{L}+$', unicode: true).hasMatch(t)) {
          if (limitWords.contains(t)) {
            line.operand(t, word: true);
          } else {
            line.word(t);
          }
        } else {
          line.text(t);
        }
      case 'mtext':
        line.text(e.text, literal: true);
      case 'ms':
        line.operand('"${e.text.trim()}"');
      case 'mspace':
        line.space();
      case 'mglyph':
        line.operand((e.attributes['alt'] ?? '').trim());
      case 'mphantom' || 'annotation' || 'annotation-xml' || 'none':
        return;
      case 'mprescripts':
        return;
      case 'semantics':
        // The first child is the presentation; the rest annotate it.
        final first = kid(0);
        if (first != null) _element(first, line);
      case 'maction':
        final sel = int.tryParse(e.attributes['selection'] ?? '') ?? 1;
        final chosen = kid(sel - 1) ?? kid(0);
        if (chosen != null) _element(chosen, line);
      case 'msup':
        line.operand(
          '${scriptBase(_one(kid(0), compact: compact))}'
          '${scriptSuffix(_one(kid(1), compact: true), sup: true)}',
        );
      case 'msub':
        line.operand(
          '${scriptBase(_one(kid(0), compact: compact))}'
          '${scriptSuffix(_one(kid(1), compact: true), sup: false)}',
        );
      case 'msubsup':
        line.operand(
          '${scriptBase(_one(kid(0), compact: compact))}'
          '${scriptSuffix(_one(kid(1), compact: true), sup: false)}'
          '${scriptSuffix(_one(kid(2), compact: true), sup: true)}',
        );
      case 'mmultiscripts':
        line.operand(_multiscripts(kids, compact));
      case 'mfrac':
        final num = _one(kid(0), compact: compact);
        final den = _one(kid(1), compact: compact);
        final thickness = (e.attributes['linethickness'] ?? '').trim();
        if (thickness == '0' || thickness == '0px' || thickness == '0em') {
          line.operand(
            num.isEmpty || den.isEmpty
                ? '$num$den'
                : '${needsParens(num) ? '($num)' : num} '
                      '${needsParens(den) ? '($den)' : den}',
          );
        } else {
          line.operand(fraction(num, den));
        }
      case 'msqrt':
        line.operand(radical(seq(e, compact: compact), ''));
      case 'mroot':
        line.operand(
          radical(_one(kid(0), compact: compact), _one(kid(1), compact: true)),
        );
      case 'munder' || 'mover' || 'munderover':
        _underOver(e, local, kids, line);
      case 'mfenced':
        line.operand(_fenced(e, kids, compact));
      case 'mtable':
        line.operand(matrix(tableRows(e), bracketed: !line.endsWithOpen));
      case 'menclose':
        final notation = (e.attributes['notation'] ?? '').toLowerCase();
        final inner = seq(e, compact: compact);
        if (notation.contains('radical')) {
          line.operand(radical(inner, ''));
        } else {
          line.operand(inner);
        }
      default:
        // math, mrow, mstyle, mpadded, merror, unknown: their children.
        _into(e, line);
    }
  }

  String _multiscripts(List<dom.Element> kids, bool compact) {
    if (kids.isEmpty) return '';
    final base = _one(kids.first, compact: compact);
    final post = StringBuffer();
    final pre = StringBuffer();
    var inPre = false;
    var i = 1;
    while (i < kids.length) {
      if (_local(kids[i]) == 'mprescripts') {
        inPre = true;
        i++;
        continue;
      }
      final sub = _one(kids[i], compact: true);
      final sup = i + 1 < kids.length && _local(kids[i + 1]) != 'mprescripts'
          ? _one(kids[i + 1], compact: true)
          : '';
      final out = inPre ? pre : post;
      if (inPre) {
        out.write(scriptSuffix(sup, sup: true));
        out.write(scriptSuffix(sub, sup: false));
      } else {
        out.write(scriptSuffix(sub, sup: false));
        out.write(scriptSuffix(sup, sup: true));
      }
      i += 2;
    }
    return '$pre${scriptBase(base)}$post';
  }

  bool _isTrue(String? v) => (v ?? '').trim().toLowerCase() == 'true';

  void _underOver(
    dom.Element e,
    String local,
    List<dom.Element> kids,
    MathLine line,
  ) {
    final compact = line.compact;
    final baseEl = kids.isEmpty ? null : kids.first;
    final base = _one(baseEl, compact: compact);
    String? under;
    String? over;
    if (local == 'munder') {
      under = _one(kids.length > 1 ? kids[1] : null, compact: true);
    } else if (local == 'mover') {
      over = _one(kids.length > 1 ? kids[1] : null, compact: true);
    } else {
      under = _one(kids.length > 1 ? kids[1] : null, compact: true);
      over = _one(kids.length > 2 ? kids[2] : null, compact: true);
    }
    final big =
        bigOperators.contains(base) ||
        limitWords.contains(base) ||
        (baseEl != null && _isTrue(baseEl.attributes['movablelimits']));
    if (big) {
      final out = StringBuffer(base);
      if (under != null && under.isNotEmpty) out.write('_${wrapScript(under)}');
      if (over != null && over.isNotEmpty) out.write('^${wrapScript(over)}');
      line.operand(
        out.toString(),
        word: base.runes.length > 1,
        spaceAfter: true,
      );
      return;
    }
    var result = base;
    if (under != null && under.isNotEmpty) {
      if (groupingChars.contains(under)) {
        // An underbrace: the brace itself is decoration.
      } else if (under == '_' ||
          under == '‾' ||
          under == '¯' ||
          under == '̲' ||
          _isTrue(e.attributes['accentunder']) && isAccentChar(under)) {
        result = overline(result, under: true);
      } else {
        result = '${scriptBase(result)}_${wrapScript(under)}';
      }
    }
    if (over != null && over.isNotEmpty) {
      if (groupingChars.contains(over)) {
        // An overbrace.
      } else if (isAccentChar(over) && over.runes.length == 1) {
        result = accent(result, over);
      } else {
        result = '${scriptBase(result)}^${wrapScript(over)}';
      }
    }
    line.operand(result);
  }

  String _fenced(dom.Element e, List<dom.Element> kids, bool compact) {
    final open = e.attributes['open'] ?? '(';
    final close = e.attributes['close'] ?? ')';
    final seps = (e.attributes['separators'] ?? ',').replaceAll(
      RegExp(r'\s+'),
      '',
    );
    final out = StringBuffer(open.trim());
    for (var i = 0; i < kids.length; i++) {
      if (i > 0 && seps.isNotEmpty) {
        final runes = seps.runes.toList();
        final sep = String.fromCharCode(
          runes[(i - 1).clamp(0, runes.length - 1)],
        );
        out.write(sep);
        if ((sep == ',' || sep == ';') && !compact) out.write(' ');
      }
      final k = kids[i];
      if (_local(k) == 'mtable') {
        out.write(matrix(tableRows(k), bracketed: false));
      } else {
        out.write(_one(k, compact: compact));
      }
    }
    out.write(close.trim());
    return out.toString();
  }
}
