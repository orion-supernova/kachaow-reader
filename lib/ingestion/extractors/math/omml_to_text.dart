import 'package:xml/xml.dart';

import 'math_text.dart';

/// Office Math (OMML: `m:oMath`, `m:oMathPara` in a Word document) as
/// readable linear text — see `math_text.dart` for the conventions.
///
/// Elements are matched by local name, so Transitional and Strict
/// namespaces (and stray `w:r`/`w:t` runs inside the math) all read.
/// Anything unrecognised falls back to the text of its children.
///
/// With [display], an equation array or matrix that *is* the equation
/// comes back one row per line (`\n`), as does each `m:oMath` of an
/// `m:oMathPara`; otherwise rows are joined with "; ".
String ommlToText(XmlElement element, {bool display = false}) {
  final converter = _Omml();
  final local = element.name.local;
  if (local == 'oMathPara') {
    final lines = <String>[];
    var hasMath = false;
    for (final c in element.childElements) {
      if (c.name.local == 'oMath') {
        hasMath = true;
        final s = converter.top(c, display: display);
        if (s.isNotEmpty) lines.add(s);
      }
    }
    if (!hasMath) {
      final s = converter.top(element, display: display);
      if (s.isNotEmpty) lines.add(s);
    }
    return lines.join(display ? '\n' : '; ');
  }
  return converter.top(element, display: display);
}

/// [source] — an OMML fragment as markup — as linear text. Undeclared
/// namespace prefixes are tolerated; markup that will not parse at all
/// falls back to its text with the tags stripped.
String ommlMarkupToText(String source, {bool display = false}) {
  try {
    final doc = XmlDocument.parse(source);
    return ommlToText(doc.rootElement, display: display);
  } on XmlException {
    return _stripTags(source);
  }
}

String _stripTags(String s) => s
    .replaceAll(RegExp(r'<[^>]*>?'), ' ')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class _Omml {
  int _depth = 0;
  int _eqArr = 0;

  static const int _maxDepth = 120;

  String top(XmlElement math, {required bool display}) {
    if (display) {
      final only = _soleStructure(math);
      if (only != null) {
        if (only.name.local == 'eqArr') {
          return _rows(only).where((r) => r.isNotEmpty).join('\n');
        }
        if (only.name.local == 'm') {
          return [
            for (final row in _matrixRows(only)) row.join(' '),
          ].where((r) => r.trim().isNotEmpty).join('\n');
        }
      }
    }
    return seq(math);
  }

  /// The one structural child of [el] (ignoring properties), if that is
  /// all it holds.
  XmlElement? _soleStructure(XmlElement el) {
    XmlElement? only;
    for (final c in el.childElements) {
      final local = c.name.local;
      if (local.endsWith('Pr')) continue;
      if (only != null) return null;
      only = c;
    }
    if (only != null && only.name.local == 'oMath') return _soleStructure(only);
    return only;
  }

  /// The children of [el] as one expression.
  String seq(XmlElement? el, {bool compact = false}) {
    if (el == null) return '';
    final line = MathLine(compact: compact);
    _into(el, line);
    return line.build();
  }

  void _into(XmlElement el, MathLine line) {
    if (++_depth > _maxDepth) {
      _depth--;
      line.text(el.innerText);
      return;
    }
    for (final node in el.children) {
      if (node is XmlElement) {
        _element(node, line);
      } else if (node is XmlText || node is XmlCDATA) {
        final t = node.value ?? '';
        if (t.trim().isNotEmpty) line.text(t, dropAmpersand: _eqArr > 0);
      }
    }
    _depth--;
  }

  XmlElement? _child(XmlElement? el, String local) {
    if (el == null) return null;
    for (final c in el.childElements) {
      if (c.name.local == local) return c;
    }
    return null;
  }

  Iterable<XmlElement> _children(XmlElement el, String local) =>
      el.childElements.where((c) => c.name.local == local);

  /// `m:val` (or any `val`) of the property [local] in [props]; null when
  /// the property is absent.
  String? _val(XmlElement? props, String local) {
    final p = _child(props, local);
    if (p == null) return null;
    for (final a in p.attributes) {
      if (a.name.local == 'val') return a.value;
    }
    return '';
  }

  /// An on/off property: on when present unless `val` says off.
  bool _flag(XmlElement? props, String local) {
    final v = _val(props, local);
    if (v == null) return false;
    return v != '0' && v != 'false' && v != 'off';
  }

  void _element(XmlElement e, MathLine line) {
    final local = e.name.local;
    if (local.endsWith('Pr') && local != 'Pr') return;
    final compact = line.compact;
    switch (local) {
      case 'r':
        _run(e, line);
      case 't':
        line.text(e.innerText, dropAmpersand: _eqArr > 0);
      case 'tab' || 'br' || 'cr':
        line.space();
      case 'f':
        line.operand(_fraction(e, compact));
      case 'sSup' || 'sSub' || 'sSubSup':
        line.operand(_scripts(e, compact));
      case 'sPre':
        line.operand(_preScripts(e, compact));
      case 'rad':
        line.operand(_radical(e, compact));
      case 'nary':
        line.operand(_nary(e, compact));
      case 'd':
        line.operand(_delimiter(e, compact));
      case 'func':
        line.operand(_function(e, compact));
      case 'acc':
        final pr = _child(e, 'accPr');
        line.operand(
          accent(seq(_child(e, 'e'), compact: compact), _val(pr, 'chr') ?? '̂'),
        );
      case 'bar':
        final pos = _val(_child(e, 'barPr'), 'pos') ?? 'bot';
        line.operand(
          overline(seq(_child(e, 'e'), compact: compact), under: pos != 'top'),
        );
      case 'limLow' || 'limUpp':
        final base = seq(_child(e, 'e'), compact: compact);
        final lim = seq(_child(e, 'lim'), compact: true);
        if (lim.isEmpty) {
          line.operand(base);
        } else {
          final mark = local == 'limLow' ? '_' : '^';
          line.operand(
            '${scriptBase(base)}$mark${wrapScript(lim)}',
            spaceAfter: _isLimitName(base),
          );
        }
      case 'groupChr' || 'box' || 'borderBox':
        line.operand(seq(_child(e, 'e'), compact: compact));
      case 'eqArr':
        line.operand(_rows(e).where((r) => r.isNotEmpty).join('; '));
      case 'm':
        line.operand(matrix(_matrixRows(e), bracketed: !line.endsWithOpen));
      case 'phant':
        // Invisible spacing (a phantom): not read.
        return;
      case 'del' || 'moveFrom' || 'delText' || 'instrText':
        return;
      default:
        // oMath, e, num, den, sub, sup, deg, lim, fName, sdt…: containers.
        _into(e, line);
    }
  }

  bool _isLimitName(String base) => limitWords.contains(base.trim());

  void _run(XmlElement r, MathLine line) {
    final rPr = _child(r, 'rPr');
    final literal = _flag(rPr, 'nor');
    for (final c in r.childElements) {
      switch (c.name.local) {
        case 't':
          line.text(c.innerText, literal: literal, dropAmpersand: _eqArr > 0);
        case 'tab' || 'br' || 'cr':
          line.space();
        case 'noBreakHyphen':
          line.text('-');
      }
    }
  }

  String _fraction(XmlElement f, bool compact) {
    final type = _val(_child(f, 'fPr'), 'type') ?? 'bar';
    final num = seq(_child(f, 'num'), compact: compact);
    final den = seq(_child(f, 'den'), compact: compact);
    if (type == 'noBar') {
      if (num.isEmpty || den.isEmpty) return num.isEmpty ? den : num;
      return '${_wrap(num)} ${_wrap(den)}';
    }
    return fraction(num, den);
  }

  String _wrap(String s) => needsParens(s) ? '($s)' : s;

  String _scripts(XmlElement e, bool compact) {
    final base = seq(_child(e, 'e'), compact: compact);
    final sub = seq(_child(e, 'sub'), compact: true);
    final sup = seq(_child(e, 'sup'), compact: true);
    return '${scriptBase(base)}'
        '${scriptSuffix(sub, sup: false)}'
        '${scriptSuffix(sup, sup: true)}';
  }

  String _preScripts(XmlElement e, bool compact) {
    final base = seq(_child(e, 'e'), compact: compact);
    final sub = seq(_child(e, 'sub'), compact: true);
    final sup = seq(_child(e, 'sup'), compact: true);
    return '${scriptSuffix(sup, sup: true)}'
        '${scriptSuffix(sub, sup: false)}'
        '${scriptBase(base)}';
  }

  String _radical(XmlElement e, bool compact) {
    final pr = _child(e, 'radPr');
    final degree = _flag(pr, 'degHide')
        ? ''
        : seq(_child(e, 'deg'), compact: true);
    return radical(seq(_child(e, 'e'), compact: compact), degree);
  }

  String _nary(XmlElement e, bool compact) {
    final pr = _child(e, 'naryPr');
    final chr = _val(pr, 'chr');
    final op = chr == null || chr.isEmpty ? '∫' : chr;
    final sub = _flag(pr, 'subHide')
        ? ''
        : seq(_child(e, 'sub'), compact: true);
    final sup = _flag(pr, 'supHide')
        ? ''
        : seq(_child(e, 'sup'), compact: true);
    final body = seq(_child(e, 'e'), compact: compact);
    final out = StringBuffer(op);
    if (sub.isNotEmpty) out.write('_${wrapScript(sub)}');
    if (sup.isNotEmpty) out.write('^${wrapScript(sup)}');
    if (body.isNotEmpty) out.write(' $body');
    return out.toString();
  }

  String _delimiter(XmlElement d, bool compact) {
    final pr = _child(d, 'dPr');
    final beg = _val(pr, 'begChr') ?? '(';
    final end = _val(pr, 'endChr') ?? ')';
    final sep = _val(pr, 'sepChr') ?? '|';
    final parts = <String>[];
    for (final e in _children(d, 'e')) {
      final matrixOnly = _soleStructure(e);
      if (matrixOnly != null && matrixOnly.name.local == 'm') {
        parts.add(matrix(_matrixRows(matrixOnly), bracketed: false));
      } else {
        parts.add(seq(e, compact: compact));
      }
    }
    final joiner = (sep == ',' || sep == ';') && !compact ? '$sep ' : sep;
    final inner = parts.join(joiner);
    if (inner.isEmpty && beg.isEmpty && end.isEmpty) return '';
    return '$beg$inner$end';
  }

  String _function(XmlElement e, bool compact) {
    final name = seq(_child(e, 'fName'), compact: compact);
    final arg = seq(_child(e, 'e'), compact: compact);
    if (arg.isEmpty) return name;
    if (name.isEmpty) return arg;
    if (name.contains('_') || name.contains('^') || _isLimitName(name)) {
      return '$name $arg';
    }
    if (isEnclosed(arg)) return '$name$arg';
    if (needsParens(arg)) return '$name($arg)';
    return '$name $arg';
  }

  List<String> _rows(XmlElement eqArr) {
    _eqArr++;
    try {
      return [for (final e in _children(eqArr, 'e')) seq(e)];
    } finally {
      _eqArr--;
    }
  }

  List<List<String>> _matrixRows(XmlElement m) {
    _eqArr++;
    try {
      return [
        for (final row in _children(m, 'mr'))
          [for (final cell in _children(row, 'e')) seq(cell)],
      ];
    } finally {
      _eqArr--;
    }
  }
}
