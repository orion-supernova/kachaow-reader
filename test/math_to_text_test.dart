// OMML/MathML fixtures read best concatenated piece by piece.
// ignore_for_file: prefer_interpolation_to_compose_strings

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:kachaow_reader/ingestion/extractors/docx_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/epub_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/html_blocks.dart';
import 'package:kachaow_reader/ingestion/extractors/math/math_text.dart';
import 'package:kachaow_reader/ingestion/extractors/math/mathml_to_text.dart';
import 'package:kachaow_reader/ingestion/extractors/math/omml_to_text.dart';

import 'helpers/ingest_harness.dart' as docx_harness;
import 'support/ingest_harness.dart' as epub_harness;

// ---------------------------------------------------------------------------
// OMML builders

const _mNs = 'http://schemas.openxmlformats.org/officeDocument/2006/math';

String r(String t) => '<m:r><m:t>$t</m:t></m:r>';
String nor(String t) =>
    '<m:r><m:rPr><m:nor/></m:rPr><m:t xml:space="preserve">$t</m:t></m:r>';
String e(String inner) => '<m:e>$inner</m:e>';
String sup(String base, String s) =>
    '<m:sSup><m:sSupPr><m:ctrlPr/></m:sSupPr>${e(base)}<m:sup>$s</m:sup></m:sSup>';
String sub(String base, String s) =>
    '<m:sSub>${e(base)}<m:sub>$s</m:sub></m:sSub>';
String subSup(String base, String b, String t) =>
    '<m:sSubSup>${e(base)}<m:sub>$b</m:sub><m:sup>$t</m:sup></m:sSubSup>';
String frac(String n, String d, {String? type}) =>
    '<m:f>${type == null ? '' : '<m:fPr><m:type m:val="$type"/></m:fPr>'}'
    '<m:num>$n</m:num><m:den>$d</m:den></m:f>';
String rad(String body, {String? deg, bool hide = false}) =>
    '<m:rad>${hide ? '<m:radPr><m:degHide m:val="1"/></m:radPr>' : ''}'
    '<m:deg>${deg ?? ''}</m:deg>${e(body)}</m:rad>';
String nary(String body, {String? chr, String lo = '', String hi = ''}) =>
    '<m:nary><m:naryPr>${chr == null ? '' : '<m:chr m:val="$chr"/>'}'
    '<m:limLoc m:val="undOvr"/></m:naryPr>'
    '<m:sub>$lo</m:sub><m:sup>$hi</m:sup>${e(body)}</m:nary>';
String delim(List<String> parts, {String? beg, String? end, String? sep}) =>
    '<m:d><m:dPr>'
    '${beg == null ? '' : '<m:begChr m:val="$beg"/>'}'
    '${end == null ? '' : '<m:endChr m:val="$end"/>'}'
    '${sep == null ? '' : '<m:sepChr m:val="$sep"/>'}'
    '</m:dPr>${parts.map(e).join()}</m:d>';
String func(String name, String arg) =>
    '<m:func><m:fName>$name</m:fName>${e(arg)}</m:func>';
String acc(String base, {String? chr}) =>
    '<m:acc><m:accPr>${chr == null ? '' : '<m:chr m:val="$chr"/>'}</m:accPr>'
    '${e(base)}</m:acc>';
String bar(String base, {String pos = 'top'}) =>
    '<m:bar><m:barPr><m:pos m:val="$pos"/></m:barPr>${e(base)}</m:bar>';
String limLow(String base, String lim) =>
    '<m:limLow>${e(base)}<m:lim>$lim</m:lim></m:limLow>';
String limUpp(String base, String lim) =>
    '<m:limUpp>${e(base)}<m:lim>$lim</m:lim></m:limUpp>';
String eqArr(List<String> rows) => '<m:eqArr>${rows.map(e).join()}</m:eqArr>';
String mat(List<List<String>> rows) =>
    '<m:m><m:mPr/>'
    '${rows.map((row) => '<m:mr>${row.map(e).join()}</m:mr>').join()}</m:m>';

String omath(String inner, {bool display = false}) => ommlMarkupToText(
  '<m:oMath xmlns:m="$_mNs">$inner</m:oMath>',
  display: display,
);

// ---------------------------------------------------------------------------
// MathML

dom.Element _mathElement(String markup) {
  final frag = html_parser.parseFragment(markup);
  dom.Element? found;
  void walk(dom.Node n) {
    if (found != null) return;
    if (n is dom.Element) {
      final l = n.localName ?? '';
      if (l == 'math' || l.endsWith(':math')) {
        found = n;
        return;
      }
    }
    for (final c in n.nodes) {
      walk(c);
    }
  }

  walk(frag);
  return found!;
}

String mml(String inner, {String attrs = '', bool display = false}) =>
    mathmlToText(_mathElement('<math$attrs>$inner</math>'), display: display);

void main() {
  group('OMML: runs and operators', () {
    test('Pythagoras with Unicode squares', () {
      expect(
        omath(
          sup(r('x'), r('2')) +
              r('+') +
              sup(r('y'), r('2')) +
              r('=') +
              sup(r('r'), r('2')),
        ),
        'x² + y² = r²',
      );
    });

    test('operators inside one run are spaced', () {
      expect(omath(r('a+b=c')), 'a + b = c');
      expect(omath(r('a≤b')), 'a ≤ b');
      expect(omath(r('x×y÷z')), 'x × y ÷ z');
    });

    test('hyphen-minus becomes a minus sign; unary minus stays tight', () {
      expect(omath(r('a-b')), 'a − b');
      expect(omath(r('-x')), '−x');
      expect(omath(r('a=-b')), 'a = −b');
      expect(omath(r('(-1)')), '(−1)');
    });

    test('commas get a following space', () {
      expect(omath(r('f(x,y)')), 'f(x, y)');
    });

    test('normal text keeps its words and spaces', () {
      expect(omath(r('x') + nor(' if ') + r('x>0')), 'x if x > 0');
    });

    test('math alphanumerics are plain letters', () {
      expect(omath(r('𝑥+𝐲=𝟐')), 'x + y = 2');
    });

    test('invisible operators vanish', () {
      expect(omath(r('2\u2062x')), '2x');
    });

    test('w:r runs inside math still read', () {
      expect(
        ommlMarkupToText(
          '<m:oMath xmlns:m="$_mNs" xmlns:w="w"><w:r><w:t>k=1</w:t></w:r>'
          '</m:oMath>',
        ),
        'k = 1',
      );
    });
  });

  group('OMML: scripts', () {
    test('subscripts with Unicode digits and letters', () {
      expect(omath(sub(r('x'), r('1'))), 'x₁');
      expect(omath(sub(r('a'), r('ij'))), 'aᵢⱼ');
    });

    test('scripts without Unicode forms fall back to ^ and _', () {
      expect(omath(sup(r('x'), r('q+1'))), 'x^(q+1)');
      expect(omath(sub(r('x'), r('b'))), 'x_b');
      expect(omath(sub(r('x'), r('bc'))), 'x_(bc)');
    });

    test('n+1 has every Unicode superscript', () {
      expect(omath(sup(r('x'), r('n+1'))), 'xⁿ⁺¹');
    });

    test('sub and superscript together', () {
      expect(omath(subSup(r('x'), r('1'), r('2'))), 'x₁²');
    });

    test('a multi-term base is parenthesised', () {
      expect(omath(sup(r('a+b'), r('2'))), '(a + b)²');
    });

    test('nested fraction in a superscript', () {
      expect(omath(sup(r('x'), frac(r('1'), r('2')))), 'x^(1/2)');
      expect(
        omath(sup(r('e'), frac(r('-') + sup(r('x'), r('2')), r('2')))),
        'e^(−x²/2)',
      );
    });

    test('Euler identity', () {
      expect(omath(sup(r('e'), r('iπ')) + r('+1=0')), 'e^(iπ) + 1 = 0');
    });

    test('primes and degrees', () {
      expect(omath(sup(r('f'), r('′')) + r('(x)')), 'f′(x)');
      expect(omath(sup(r('90'), r('∘'))), '90°');
    });

    test('prescripts', () {
      expect(
        omath(
          '<m:sPre><m:sub>${r('6')}</m:sub><m:sup>${r('14')}</m:sup>'
          '${e(r('C'))}</m:sPre>',
        ),
        '¹⁴₆C',
      );
    });
  });

  group('OMML: fractions', () {
    test('simple and multi-term', () {
      expect(omath(frac(r('a'), r('b'))), 'a/b');
      expect(omath(frac(r('a+b'), r('c-d'))), '(a + b)/(c − d)');
    });

    test('nested fractions', () {
      expect(omath(frac(frac(r('1'), r('x')), r('y'))), '(1/x)/y');
    });

    test('a fraction in a sum keeps its neighbours spaced', () {
      expect(omath(r('y=') + frac(r('1'), r('2')) + r('x')), 'y = 1/2x');
    });

    test('linear and skewed types read the same', () {
      expect(omath(frac(r('a'), r('b'), type: 'lin')), 'a/b');
      expect(omath(frac(r('a'), r('b'), type: 'skw')), 'a/b');
    });

    test('binomial (no bar) inside parentheses', () {
      expect(omath(delim([frac(r('n'), r('k'), type: 'noBar')])), '(n k)');
    });

    test('quadratic formula', () {
      final formula =
          r('x=') +
          frac(
            r('-b±') + rad(sup(r('b'), r('2')) + r('-4ac'), hide: true),
            r('2a'),
          );
      expect(omath(formula), 'x = (−b ± √(b² − 4ac))/2a');
    });
  });

  group('OMML: radicals', () {
    test('square, cube, fourth and nth roots', () {
      expect(omath(rad(r('x'), hide: true)), '√x');
      expect(omath(rad(r('x+1'))), '√(x + 1)');
      expect(omath(rad(r('x'), deg: r('3'))), '∛x');
      expect(omath(rad(r('x'), deg: r('4'))), '∜x');
      expect(omath(rad(r('x'), deg: r('n'))), 'ⁿ√x');
      expect(omath(rad(r('x'), deg: r('q'))), '(q)√x');
      expect(omath(rad(r('12'))), '√12');
    });
  });

  group('OMML: n-ary operators', () {
    test('sum with limits', () {
      expect(
        omath(nary(r('i'), chr: '∑', lo: r('i=1'), hi: r('n'))),
        '∑_(i=1)^n i',
      );
    });

    test('integral is the default character', () {
      expect(
        omath(nary(sup(r('x'), r('2')) + r('dx'), lo: r('0'), hi: r('1'))),
        '∫_0^1 x²dx',
      );
    });

    test('product without limits', () {
      expect(omath(nary(r('a'), chr: '∏')), '∏ a');
    });

    test('hidden limits are dropped', () {
      expect(
        omath(
          '<m:nary><m:naryPr><m:chr m:val="∑"/><m:subHide m:val="1"/>'
          '<m:supHide m:val="on"/></m:naryPr><m:sub>${r('k')}</m:sub>'
          '<m:sup/>${e(r('k'))}</m:nary>',
        ),
        '∑ k',
      );
    });

    test('a sum as a numerator is parenthesised', () {
      expect(omath(frac(nary(r('x'), chr: '∑'), r('n'))), '(∑ x)/n');
    });
  });

  group('OMML: delimiters, functions, accents', () {
    test('default parentheses and custom characters', () {
      expect(omath(delim([r('a+b')])), '(a + b)');
      expect(omath(delim([r('x')], beg: '|', end: '|')), '|x|');
      expect(
        omath(delim([r('0'), r('1')], beg: '[', end: ')', sep: ',')),
        '[0, 1)',
      );
      expect(omath(delim([r('ψ'), r('φ')], beg: '⟨', end: '⟩')), '⟨ψ|φ⟩');
      expect(omath(delim([r('x')], beg: '', end: '')), 'x');
    });

    test('functions', () {
      expect(omath(func(r('sin'), r('x'))), 'sin x');
      expect(omath(func(r('sin'), r('x+1'))), 'sin(x + 1)');
      expect(omath(func(r('cos'), delim([r('θ')]))), 'cos(θ)');
      expect(
        omath(func(limLow(r('lim'), r('x→0')), frac(r('sin x'), r('x')))),
        'lim_(x→0) (sin x)/x',
      );
    });

    test('accents and bars as combining marks', () {
      expect(omath(acc(r('x'))), 'x\u0302');
      expect(omath(acc(r('x'), chr: '̄')), 'x\u0304');
      expect(omath(acc(r('v'), chr: '⃗')), 'v\u20D7');
      expect(omath(acc(r('a'), chr: '~')), 'a\u0303');
      expect(omath(bar(r('x'))), 'x\u0305');
      expect(omath(bar(r('ab'), pos: 'bot')), 'a\u0332b\u0332');
    });

    test('upper limit and group characters', () {
      expect(omath(limUpp(r('x'), r('def'))), 'x^(def)');
      expect(
        omath(
          '<m:groupChr><m:groupChrPr><m:chr m:val="⏟"/></m:groupChrPr>'
          '${e(r('a+b'))}</m:groupChr>',
        ),
        'a + b',
      );
    });

    test('boxes are transparent; phantoms are skipped', () {
      expect(omath('<m:box>${e(r('a=b'))}</m:box>'), 'a = b');
      expect(
        omath(
          '<m:borderBox>${e(r('E=m') + sup(r('c'), r('2')))}'
          '</m:borderBox>',
        ),
        'E = mc²',
      );
      expect(
        omath(r('a') + '<m:phant>${e(r('xyz'))}</m:phant>' + r('+b')),
        'a + b',
      );
    });
  });

  group('OMML: arrays and matrices', () {
    test('equation array: one row per line when displayed', () {
      final arr = eqArr([r('x&=1'), r('y&=2')]);
      expect(omath(arr, display: true), 'x = 1\ny = 2');
      expect(omath(arr), 'x = 1; y = 2');
    });

    test('piecewise function inside a brace', () {
      expect(
        omath(
          r('f(x)=') +
              delim(
                [
                  eqArr([
                    r('x') + nor(', ') + r('x≥0'),
                    r('-x') + nor(', otherwise'),
                  ]),
                ],
                beg: '{',
                end: '',
              ),
        ),
        'f(x) = {x, x ≥ 0; −x, otherwise',
      );
    });

    test('matrix: bracketed alone, bare inside delimiters', () {
      final m = mat([
        [r('a'), r('b')],
        [r('c'), r('d')],
      ]);
      expect(omath(m), '[a b; c d]');
      expect(omath(delim([m])), '(a b; c d)');
      expect(omath(delim([m], beg: '[', end: ']')), '[a b; c d]');
      expect(omath(m, display: true), 'a b\nc d');
    });

    test('matrix cells with spaces are comma-separated', () {
      expect(
        omath(
          mat([
            [r('a+1'), r('b')],
            [r('c'), r('d')],
          ]),
        ),
        '[a + 1, b; c, d]',
      );
    });
  });

  group('OMML: robustness', () {
    test('empty elements', () {
      expect(omath(''), '');
      expect(omath(frac('', '')), '');
      expect(omath(frac(r('a'), '')), 'a');
      expect(omath(sup('', r('2'))), '²');
      expect(omath(rad('')), '√');
      expect(omath(nary('')), '∫');
      expect(omath(delim([''])), '()');
      expect(omath(eqArr([]), display: true), '');
      expect(omath(mat([])), '');
      expect(omath(acc('')), '');
      expect(omath(func('', r('x'))), 'x');
    });

    test('unknown elements fall back to their text', () {
      expect(
        omath('<m:futureThing><m:e>${r('a+b')}</m:e></m:futureThing>'),
        'a + b',
      );
      expect(omath('<m:weird>z</m:weird>'), 'z');
    });

    test('malformed markup falls back to stripped text', () {
      expect(ommlMarkupToText('<m:oMath><m:r><m:t>x+1</m:t></m:r>'), 'x+1');
      expect(ommlMarkupToText('<<<'), '');
    });

    test('undeclared prefixes parse', () {
      expect(ommlMarkupToText('<m:oMath>${r('a=b')}</m:oMath>'), 'a = b');
    });

    test('oMathPara with several equations', () {
      final para = ommlMarkupToText(
        '<m:oMathPara xmlns:m="$_mNs"><m:oMath>${r('a=1')}</m:oMath>'
        '<m:oMath>${r('b=2')}</m:oMath></m:oMathPara>',
        display: true,
      );
      expect(para, 'a = 1\nb = 2');
    });

    test('very deep nesting does not overflow', () {
      var inner = r('x');
      for (var i = 0; i < 400; i++) {
        inner = sup(inner, r('2'));
      }
      expect(() => omath(inner), returnsNormally);
    });
  });

  group('shared helpers', () {
    test('needsParens / isEnclosed', () {
      expect(needsParens('a + b'), isTrue);
      expect(needsParens('ab'), isFalse);
      expect(needsParens('(a + b)'), isFalse);
      expect(needsParens('(a)(b)'), isFalse);
      expect(needsParens('(a) + (b)'), isTrue);
      expect(needsParens('−x'), isFalse);
      expect(isEnclosed('|x|'), isTrue);
      expect(isEnclosed('|x| + |y|'), isFalse);
      expect(isEnclosed('(a)(b)'), isFalse);
      expect(isEnclosed('('), isFalse);
    });

    test('script characters', () {
      expect(toScriptChars('2', sup: true), '²');
      expect(toScriptChars('q', sup: true), isNull);
      expect(scriptSuffix('ij', sup: false), 'ᵢⱼ');
      expect(scriptSuffix('bc', sup: false), '_(bc)');
    });

    test('normalizeMathChars covers letters, Greek and digits', () {
      expect(normalizeMathChars('𝐀𝑏𝒄𝔡𝕖'), 'Abcde');
      expect(normalizeMathChars('𝛼𝜋𝟘𝟗'), 'απ09');
      expect(normalizeMathChars('ℎ'), 'h');
    });
  });

  group('MathML', () {
    test('Pythagoras', () {
      expect(
        mml(
          '<msup><mi>x</mi><mn>2</mn></msup><mo>+</mo>'
          '<msup><mi>y</mi><mn>2</mn></msup><mo>=</mo>'
          '<msup><mi>r</mi><mn>2</mn></msup>',
        ),
        'x² + y² = r²',
      );
    });

    test('quadratic formula', () {
      expect(
        mml(
          '<mi>x</mi><mo>=</mo><mfrac><mrow><mo>−</mo><mi>b</mi><mo>±</mo>'
          '<msqrt><msup><mi>b</mi><mn>2</mn></msup><mo>−</mo><mn>4</mn>'
          '<mi>a</mi><mi>c</mi></msqrt></mrow><mrow><mn>2</mn><mi>a</mi>'
          '</mrow></mfrac>',
        ),
        'x = (−b ± √(b² − 4ac))/2a',
      );
    });

    test('subscripts, subsup, roots', () {
      expect(mml('<msub><mi>a</mi><mi>i</mi></msub>'), 'aᵢ');
      expect(mml('<msubsup><mi>x</mi><mn>0</mn><mn>2</mn></msubsup>'), 'x₀²');
      expect(mml('<mroot><mi>x</mi><mn>3</mn></mroot>'), '∛x');
      expect(mml('<msqrt><mi>x</mi><mo>+</mo><mn>1</mn></msqrt>'), '√(x + 1)');
    });

    test('sum with under/over limits', () {
      expect(
        mml(
          '<munderover><mo>∑</mo><mrow><mi>i</mi><mo>=</mo><mn>1</mn>'
          '</mrow><mi>n</mi></munderover><msup><mi>i</mi><mn>2</mn></msup>',
        ),
        '∑_(i=1)^n i²',
      );
      expect(
        mml(
          '<msubsup><mo>∫</mo><mn>0</mn><mn>1</mn></msubsup>'
          '<mi>f</mi><mo>(</mo><mi>x</mi><mo>)</mo><mi>d</mi><mi>x</mi>',
        ),
        '∫₀¹f(x)dx',
      );
    });

    test('limits and functions', () {
      expect(
        mml(
          '<munder><mo>lim</mo><mrow><mi>x</mi><mo>→</mo><mn>0</mn></mrow>'
          '</munder><mfrac><mrow><mi>sin</mi><mo>&#x2061;</mo><mi>x</mi>'
          '</mrow><mi>x</mi></mfrac>',
        ),
        'lim_(x→0) (sin x)/x',
      );
      expect(mml('<mi>sin</mi><mi>x</mi>'), 'sin x');
      expect(mml('<mi>log</mi><mo>(</mo><mi>x</mi><mo>)</mo>'), 'log(x)');
      expect(mml('<mi>a</mi><mo>mod</mo><mi>n</mi>'), 'a mod n');
    });

    test('accents and over/under', () {
      expect(mml('<mover><mi>x</mi><mo>^</mo></mover>'), 'x\u0302');
      expect(
        mml('<mover accent="true"><mi>x</mi><mo>¯</mo></mover>'),
        'x\u0304',
      );
      expect(mml('<munder><mi>x</mi><mo>_</mo></munder>'), 'x\u0332');
      expect(mml('<mover><mi>a</mi><mo>⏞</mo></mover>'), 'a');
      expect(mml('<mover><mo>=</mo><mtext>def</mtext></mover>'), '=^(def)');
    });

    test('fenced, tables, matrices', () {
      expect(mml('<mfenced><mi>a</mi><mi>b</mi></mfenced>'), '(a, b)');
      expect(
        mml(
          '<mfenced open="[" close="]" separators=";"><mi>a</mi><mi>b</mi>'
          '</mfenced>',
        ),
        '[a; b]',
      );
      const table =
          '<mtable><mtr><mtd><mi>a</mi></mtd><mtd><mi>b</mi></mtd>'
          '</mtr><mtr><mtd><mi>c</mi></mtd><mtd><mi>d</mi></mtd></mtr></mtable>';
      expect(mml('<mo>(</mo>$table<mo>)</mo>'), '(a b; c d)');
      expect(mml('<mfenced>$table</mfenced>'), '(a b; c d)');
      expect(mml('<mi>A</mi><mo>=</mo>$table'), 'A = [a b; c d]');
      expect(mml(table, display: true), 'a b\nc d');
    });

    test('aligned equations in display mode', () {
      expect(
        mml(
          '<mtable><mtr><mtd><mi>x</mi></mtd><mtd><mo>=</mo><mn>1</mn></mtd>'
          '</mtr><mtr><mtd><mi>y</mi></mtd><mtd><mo>=</mo><mn>2</mn></mtd>'
          '</mtr></mtable>',
          display: true,
        ),
        'x = 1\ny = 2',
      );
    });

    test('semantics prefers the presentation; annotations skipped', () {
      expect(
        mml(
          '<semantics><mrow><mi>a</mi><mo>+</mo><mi>b</mi></mrow>'
          '<annotation encoding="application/x-tex">a+b</annotation>'
          '<annotation-xml encoding="MathML-Content"><apply><plus/><ci>a</ci>'
          '<ci>b</ci></apply></annotation-xml></semantics>',
        ),
        'a + b',
      );
    });

    test('alttext only when the tree yields nothing', () {
      expect(mml('', attrs: ' alttext="x squared"'), 'x squared');
      expect(mml('<mi>y</mi>', attrs: ' alttext="ignored"'), 'y');
    });

    test('mtext, mspace, menclose, mstyle, mpadded, mphantom', () {
      expect(
        mml('<mi>x</mi><mtext> for all </mtext><mi>y</mi>'),
        'x for all y',
      );
      expect(mml('<mi>a</mi><mspace width="1em"/><mi>b</mi>'), 'a b');
      expect(mml('<menclose notation="box"><mi>z</mi></menclose>'), 'z');
      expect(mml('<menclose notation="radical"><mi>z</mi></menclose>'), '√z');
      expect(
        mml(
          '<mstyle mathvariant="bold"><mpadded><mi>v</mi></mpadded></mstyle>'
          '<mphantom><mi>hidden</mi></mphantom>',
        ),
        'v',
      );
    });

    test('mmultiscripts and mathvariant characters', () {
      expect(
        mml(
          '<mmultiscripts><mi>C</mi><none/><none/><mprescripts/><mn>6</mn>'
          '<mn>14</mn></mmultiscripts>',
        ),
        '¹⁴₆C',
      );
      expect(mml('<mi>𝑥</mi><mo>=</mo><mn>𝟏</mn>'), 'x = 1');
    });

    test('binomial via linethickness 0', () {
      expect(
        mml(
          '<mo>(</mo><mfrac linethickness="0"><mi>n</mi><mi>k</mi></mfrac>'
          '<mo>)</mo>',
        ),
        '(n k)',
      );
    });

    test('namespaced m:math', () {
      final el = _mathElement(
        '<p><m:math xmlns:m="http://www.w3.org/1998/Math/MathML"><m:msup>'
        '<m:mi>e</m:mi><m:mrow><m:mi>i</m:mi><m:mi>π</m:mi></m:mrow></m:msup>'
        '<m:mo>+</m:mo><m:mn>1</m:mn><m:mo>=</m:mo><m:mn>0</m:mn></m:math></p>',
      );
      expect(mathmlToText(el), 'e^(iπ) + 1 = 0');
    });

    test('unknown children and empty math', () {
      expect(mml('<mrow><foo>q</foo></mrow>'), 'q');
      expect(mml(''), '');
      expect(mml('<mfrac><mi>a</mi></mfrac>'), 'a');
      expect(mml('<msup></msup>'), '');
    });
  });

  // -------------------------------------------------------------------------
  // End to end

  group('DOCX end to end', () {
    Uint8List docx(String body) => _docx(body);

    test('inline math reads within its sentence', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t xml:space="preserve">We know that </w:t></w:r>'
          '<m:oMath>${sup(r('x'), r('2')) + r('+') + sup(r('y'), r('2')) + r('=') + sup(r('r'), r('2'))}</m:oMath>'
          '<w:r><w:t xml:space="preserve"> on the circle.</w:t></w:r></w:p>',
        ),
      );
      expect(ing.texts, ['We know that x² + y² = r² on the circle.']);
      expect(ing.tokens.map((t) => t.text).toList(), [
        'We',
        'know',
        'that',
        'x²',
        '+',
        'y²',
        '=',
        'r²',
        'on',
        'the',
        'circle.',
      ]);
    });

    test('display math is its own paragraph', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t>The roots are given by the formula.</w:t></w:r></w:p>'
          '<w:p><m:oMathPara><m:oMath>${r('x=') + frac(r('-b±') + rad(sup(r('b'), r('2')) + r('-4ac'), hide: true), r('2a'))}'
          '</m:oMath></m:oMathPara></w:p>'
          '<w:p><w:r><w:t>That is all there is to it.</w:t></w:r></w:p>',
        ),
      );
      expect(ing.texts, [
        'The roots are given by the formula.',
        // The cleanup pipeline canonicalises U+2212 to an ASCII hyphen.
        'x = (-b ± √(b² - 4ac))/2a',
        'That is all there is to it.',
      ]);
    });

    test('display math splits a paragraph that has text around it', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t>Consider the sum</w:t></w:r>'
          '<m:oMathPara><m:oMath>${nary(r('i'), chr: '∑', lo: r('i=1'), hi: r('n'))}'
          '${r('=')}${frac(r('n(n+1)'), r('2'))}</m:oMath></m:oMathPara>'
          '<w:r><w:t>which Gauss found as a boy.</w:t></w:r></w:p>',
        ),
      );
      expect(ing.texts, [
        'Consider the sum',
        '∑_(i=1)^n i = n(n + 1)/2',
        'which Gauss found as a boy.',
      ]);
    });

    test('equation array rows become lines', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t>Solve the system below.</w:t></w:r></w:p>'
          '<w:p><m:oMathPara><m:oMath>${eqArr([r('2x+y&=5'), r('x-y&=1')])}'
          '</m:oMath></m:oMathPara></w:p>',
        ),
      );
      expect(ing.texts, ['Solve the system below.', '2x + y = 5\nx - y = 1']);
    });

    test('math inside a hyperlink and a list item', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t xml:space="preserve">Area is </w:t></w:r>'
          '<w:hyperlink><m:oMath>${r('π') + sup(r('r'), r('2'))}</m:oMath></w:hyperlink>'
          '<w:r><w:t>.</w:t></w:r></w:p>',
        ),
      );
      expect(ing.texts, ['Area is πr².']);
    });

    test('math skipped inside a TOC field result', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r>'
          '<w:r><w:instrText>TOC \\o</w:instrText></w:r>'
          '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
          '<m:oMath>${r('a=b')}</m:oMath>'
          '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>'
          '<w:p><w:r><w:t>Body text here.</w:t></w:r></w:p>',
        ),
      );
      expect(ing.texts, ['Body text here.']);
    });

    test('math directly in the body', () async {
      final ing = await _runDocx(
        docx(
          '<w:p><w:r><w:t>Intro sentence here.</w:t></w:r></w:p>'
          '<m:oMathPara><m:oMath>${r('E=m') + sup(r('c'), r('2'))}</m:oMath></m:oMathPara>',
        ),
      );
      expect(ing.texts, ['Intro sentence here.', 'E = mc²']);
    });
  });

  group('HTML / EPUB end to end', () {
    const converter = HtmlBlockConverter();
    List<String> texts(String body) => converter
        .convert('<html><body>$body</body></html>')
        .map((b) => b.text)
        .toList();

    test('inline MathML in a paragraph', () {
      expect(
        texts(
          '<p>We know <math><msup><mi>x</mi><mn>2</mn></msup><mo>+</mo>'
          '<msup><mi>y</mi><mn>2</mn></msup><mo>=</mo><msup><mi>r</mi>'
          '<mn>2</mn></msup></math> holds.</p>',
        ),
        ['We know x² + y² = r² holds.'],
      );
    });

    test('display MathML is its own paragraph', () {
      expect(
        texts(
          '<p>Before the formula <math display="block"><mi>a</mi>'
          '<mo>=</mo><mfrac><mi>b</mi><mi>c</mi></mfrac></math> after it.'
          '</p>',
        ),
        ['Before the formula', 'a = b/c', 'after it.'],
      );
    });

    test('alttext fallback through the converter', () {
      expect(texts('<p>See <math alttext="x squared"></math> here.</p>'), [
        'See x squared here.',
      ]);
    });

    test('EPUB with namespaced and default-namespace MathML', () async {
      final bytes = epub_harness.buildEpub(
        docs: [
          epub_harness.xhtml(
            '<p>Euler wrote <m:math xmlns:m="http://www.w3.org/1998/Math/MathML">'
            '<m:msup><m:mi>e</m:mi><m:mrow><m:mi>i</m:mi><m:mi>π</m:mi>'
            '</m:mrow></m:msup><m:mo>+</m:mo><m:mn>1</m:mn><m:mo>=</m:mo>'
            '<m:mn>0</m:mn></m:math> in his notes.</p>'
            '<math xmlns="http://www.w3.org/1998/Math/MathML" display="block">'
            '<munderover><mo>∑</mo><mrow><mi>k</mi><mo>=</mo><mn>1</mn></mrow>'
            '<mi>n</mi></munderover><mi>k</mi><mo>=</mo><mfrac><mrow><mi>n</mi>'
            '<mo>(</mo><mi>n</mi><mo>+</mo><mn>1</mn><mo>)</mo></mrow><mn>2</mn>'
            '</mfrac></math>'
            '<p>The end of the chapter.</p>',
          ),
        ],
      );
      final paragraphs = await epub_harness.paragraphsOf(
        const EpubExtractor(),
        bytes,
      );
      expect(paragraphs, [
        'Euler wrote e^(iπ) + 1 = 0 in his notes.',
        '∑_(k=1)^n k = n(n + 1)/2',
        'The end of the chapter.',
      ]);
    });
  });
}

const _wT = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

Uint8List _docx(String body) => docx_harness.zipOf({
  '[Content_Types].xml': '<Types/>',
  'word/document.xml':
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="$_wT" xmlns:m="$_mNs"><w:body>$body</w:body>'
      '</w:document>',
});

Future<docx_harness.Ingested> _runDocx(Uint8List bytes) => docx_harness.ingest(
  const DocxExtractor(),
  bytes,
  format: 'docx',
  fileName: 'math.docx',
);
