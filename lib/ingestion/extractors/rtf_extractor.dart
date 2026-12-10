import 'dart:typed_data';

import 'block_builder.dart';
import 'docx_extractor.dart' show symbolFontChar;
import 'extractor.dart';
import 'raw_block.dart';
import 'text_decoding.dart';
import 'txt_extractor.dart' show PlainTextStructurer, titleFromFileName;

/// Rich Text Format, read with a real tokenizer rather than by stripping
/// backslashes.
///
/// RTF is a stream of control words, control symbols, groups `{…}` and
/// text. Character and paragraph properties are group-scoped, so the
/// parser keeps a stack of states. What matters for reading:
///
///  * **Text**: `\'hh` bytes decode in the current font's charset or the
///    document's `\ansicpg` (1251 Cyrillic, 1254 Turkish, 932/936/949/950
///    double-byte CJK…); `\uN` is Unicode, followed by `\ucN` fallback
///    characters that are skipped; Symbol/Wingdings fonts map to Unicode
///    equivalents.
///  * **Structure**: `\par` ends a paragraph, `\line` is a line break,
///    `\qc` centres, `\outlinelevelN` or a stylesheet style named
///    "heading N"/"Title" makes a heading, a quote-named style or
///    two-sided indentation makes a quote, `\cell`/`\row` make one
///    paragraph per table row, `\listtext`/`\pntext` list labels are kept.
///  * **Not prose**: font/colour/style tables, `\info` (read for title and
///    author), pictures (and their `\bin` data), headers/footers,
///    footnotes, annotations, field instructions, TOC/INDEX field results,
///    hidden text (`\v`), and any unknown `\*` destination.
class RtfExtractor implements Extractor {
  const RtfExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    var start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      start = 3;
    }
    while (start < bytes.length && _isWhitespace(bytes[start])) {
      start++;
    }
    if (bytes.length - start < 5 ||
        String.fromCharCodes(bytes.sublist(start, start + 5)) != r'{\rtf') {
      throw const ExtractionException(ImportIssueCode.notRtf);
    }
    final parser = _RtfParser(Uint8List.sublistView(bytes, start))..parse();
    final blocks = PlainTextStructurer.stripGutenbergBlocks(parser.blocks);
    if (blocks.isEmpty) {
      throw const ExtractionException(ImportIssueCode.noTextInDocument);
    }
    final firstHeading = blocks
        .where((b) => b.kind == BlockKind.heading)
        .firstOrNull
        ?.text
        .replaceAll('\n', ' ');
    return ExtractionResult(
      blocks: blocks,
      title:
          _nonEmpty(parser.metaTitle) ??
          firstHeading ??
          titleFromFileName(fileName),
      author: _nonEmpty(parser.metaAuthor),
      description: _nonEmpty(parser.metaSubject),
    );
  }

  static String? _nonEmpty(StringBuffer b) {
    final s = b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? null : s;
  }

  static bool _isWhitespace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D;
}

/// Where a group's text goes.
enum _Dest {
  body,
  skip,
  fontTable,
  font,
  styleSheet,
  style,
  meta,
  fieldInstruction,
}

class _Font {
  String name = '';
  String? codePage;
  bool symbol = false;
}

class _StyleDef {
  int? index;
  int? basedOn;
  int? outline;
  bool centered = false;
  final StringBuffer name = StringBuffer();
}

class _Field {
  final StringBuffer instruction = StringBuffer();
}

/// Group-scoped state, copied on `{` and restored on `}`.
class _State {
  _Dest dest = _Dest.body;
  StringBuffer? metaTarget;
  _Font? fontDef;
  _StyleDef? styleDef;
  _Field? field;

  /// Inside an `\object`: only its `\result` group is visible.
  bool inObject = false;

  bool bold = false;
  bool italic = false;
  bool hidden = false;
  int uc = 1;
  int font = -1;

  // Paragraph properties (reset by \pard).
  bool centered = false;
  int? outline;
  int style = 0;
  int leftIndent = 0;
  int rightIndent = 0;
  bool inTable = false;

  /// No token seen yet in this group: a control word here may name the
  /// group's destination.
  bool fresh = true;
  bool ignorable = false;

  _State copy() => _State()
    ..dest = dest
    ..metaTarget = metaTarget
    ..fontDef = fontDef
    ..styleDef = styleDef
    ..field = field
    ..inObject = inObject
    ..bold = bold
    ..italic = italic
    ..hidden = hidden
    ..uc = uc
    ..font = font
    ..centered = centered
    ..outline = outline
    ..style = style
    ..leftIndent = leftIndent
    ..rightIndent = rightIndent
    ..inTable = inTable;

  void resetParagraph() {
    centered = false;
    outline = null;
    style = 0;
    leftIndent = 0;
    rightIndent = 0;
    inTable = false;
  }

  void resetCharacter() {
    bold = false;
    italic = false;
    hidden = false;
  }
}

class _RtfParser {
  _RtfParser(this.data);

  final Uint8List data;
  final List<RawBlock> blocks = [];
  final StringBuffer metaTitle = StringBuffer();
  final StringBuffer metaAuthor = StringBuffer();
  final StringBuffer metaSubject = StringBuffer();

  final List<_State> _stack = [];
  _State _state = _State();
  String _codePage = 'cp1252';
  int _defaultFont = -1;
  final Map<int, _Font> _fonts = {};
  final Map<int, _StyleDef> _styles = {};

  BlockBuilder _para = BlockBuilder();
  final List<RawBlock> _cells = [];
  BlockBuilder _cell = BlockBuilder();
  bool _pendingBreak = false;

  /// Raw bytes from `\'hh` or 8-bit text, decoded together so multi-byte
  /// sequences survive.
  final List<int> _pendingBytes = [];

  /// Fallback characters still to skip after a `\uN`.
  int _skip = 0;

  /// Destinations that are never reading text.
  static const _skipDestinations = {
    'colortbl', 'pict', 'header', 'headerl', 'headerr', 'headerf', //
    'footer', 'footerl', 'footerr', 'footerf', 'footnote', 'annotation', //
    'atnid', 'atnauthor', 'atndate', 'atnref', 'atrfstart', 'atrfend', //
    'listtable', 'listoverridetable', 'revtbl', 'rsidtbl', 'generator', //
    'xmlnstbl', 'themedata', 'colorschememapping', 'latentstyles', //
    'datastore', 'mmathPr', 'pgdsctbl', 'filetbl', 'nonshppict', 'sp', //
    'docvar', 'userprops', 'wgrffmtfilter', 'pnseclvl', 'ftnsep', //
    'ftnsepc', 'ftncn', 'aftnsep', 'aftnsepc', 'aftncn', 'objdata', //
    'objclass', 'objname', 'xe', 'tc', 'txe', 'bkmkstart', 'bkmkend', //
    'pntxta', 'pntxtb', 'pn', 'template', 'company', 'operator', //
    'keywords', 'doccomm', 'hlinkbase', 'category', 'manager', //
    'passwordhash', 'protusertbl', 'background', 'blipuid', 'panose', //
    'falt', 'fname', 'shppict', 'oldcprops', 'oldpprops', 'oldtprops', //
    'oldsprops', 'stylesheet_ignored', 'printim', 'buptim', 'revtim', //
    'creatim', 'version', 'vern', 'edmins', 'nofpages', 'nofwords', //
    'nofchars', 'id', 'listpicture', 'fchars', 'lchars', 'factoidname', //
    'shprslt', //
  };

  static const _skippedFields = {
    'TOC',
    'INDEX',
    'BIBLIOGRAPHY',
    'TOA',
    'PAGE',
    'NUMPAGES',
    'SECTIONPAGES',
  };

  static final RegExp _headingName = RegExp(
    r'^(?:heading|überschrift|başlık|titre|título|titolo|kop|заголовок|'
    r'nagłówek|rubrik|overskrift|otsikko|nadpis|címsor)\s*([1-9])$',
  );
  static final RegExp _titleName = RegExp(
    r'^(?:title|titel|titre|título|titolo|konu başlığı|tytuł|название)$',
  );
  static final RegExp _quoteName = RegExp(
    r'^(?:quote|intense quote|block text|quotation|quotations|block quote|'
    r'epigraph|zitat|alıntı|citation|cita|citazione|цитата|cytat)$',
  );

  void parse() {
    final n = data.length;
    var i = 0;
    while (i < n) {
      final c = data[i];
      if (c == 0x7B) {
        // {
        _flushBytes();
        _skip = 0;
        _stack.add(_state);
        _state = _state.copy();
        i++;
      } else if (c == 0x7D) {
        // }
        _flushBytes();
        _skip = 0;
        _endGroup();
        i++;
      } else if (c == 0x5C) {
        i = _control(i);
      } else if (c == 0x0D || c == 0x0A) {
        i++;
      } else {
        _state.fresh = false;
        if (_skip > 0) {
          _skip--;
        } else if (c >= 0x80 || _awaitsTrailByte) {
          _pendingBytes.add(c);
        } else {
          _flushBytes();
          _text(c == 0x09 ? ' ' : String.fromCharCode(c));
        }
        i++;
      }
    }
    _flushBytes();
    _endParagraph();
    _endRow();
  }

  void _endGroup() {
    final closing = _state;
    if (_stack.isEmpty) return;
    _state = _stack.removeLast();
    // A finished style definition inside the stylesheet.
    final def = closing.styleDef;
    if (def != null && def != _state.styleDef && def.index != null) {
      _styles[def.index!] = def;
    }
  }

  /// Parses a control word/symbol at [i]; returns the next index.
  int _control(int i) {
    final n = data.length;
    if (i + 1 >= n) return n;
    final next = data[i + 1];
    if (_isLetter(next)) {
      var j = i + 1;
      while (j < n && _isLetter(data[j]) && j - i <= 32) {
        j++;
      }
      final word = String.fromCharCodes(data, i + 1, j);
      var negative = false;
      int? param;
      if (j < n && data[j] == 0x2D) {
        negative = true;
        j++;
      }
      final digitsStart = j;
      while (j < n &&
          data[j] >= 0x30 &&
          data[j] <= 0x39 &&
          j - digitsStart < 10) {
        j++;
      }
      if (j > digitsStart) {
        param = int.parse(String.fromCharCodes(data, digitsStart, j));
        if (negative) param = -param;
      }
      if (j < n && data[j] == 0x20) j++;
      if (word == 'bin') {
        // Binary data: skip it whatever the destination.
        _flushBytes();
        return j + (param ?? 0);
      }
      if (word != 'u' && word != 'uc') _flushBytes();
      _word(word, param);
      return j;
    }

    // Control symbols.
    switch (next) {
      case 0x27: // \'hh
        if (i + 3 < n + 1) {
          final hex = String.fromCharCodes(data, i + 2, (i + 4).clamp(0, n));
          final value = int.tryParse(hex, radix: 16);
          _state.fresh = false;
          if (_skip > 0) {
            _skip--;
          } else if (value != null) {
            _pendingBytes.add(value);
          }
        }
        return i + 4;
      case 0x2A: // \*
        _state.ignorable = true;
        return i + 2;
      case 0x7E: // \~ non-breaking space
        _flushBytes();
        _text(' ');
        return i + 2;
      case 0x2D: // \- optional hyphen
        return i + 2;
      case 0x5F: // \_ non-breaking hyphen
        _flushBytes();
        _text('-');
        return i + 2;
      case 0x0A || 0x0D: // \<newline> = \par
        _flushBytes();
        _word('par', null);
        return i + 2;
      case 0x7B || 0x7D || 0x5C:
        _state.fresh = false;
        if (_skip > 0) {
          _skip--;
        } else if (_awaitsTrailByte) {
          // `\'83\\`: an escaped trail byte of a double-byte character.
          _pendingBytes.add(next);
        } else {
          _flushBytes();
          _text(String.fromCharCode(next));
        }
        return i + 2;
      case 0x09:
        _flushBytes();
        _text(' ');
        return i + 2;
      default:
        _flushBytes();
        return i + 2;
    }
  }

  static bool _isLetter(int c) =>
      (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A);

  void _word(String word, int? param) {
    final s = _state;
    final firstInGroup = s.fresh;
    final ignorable = s.ignorable;
    s.fresh = false;
    s.ignorable = false;

    if (firstInGroup || ignorable) {
      if (_destination(word, ignorable)) return;
    }
    if (_skip > 0 && word != 'u') {
      // A control word inside \u fallback text counts as one character.
      _skip--;
      return;
    }

    switch (word) {
      // Document-level.
      case 'ansicpg':
        if (param != null) {
          _codePage = charsetForCodePageNumber(param) ?? _codePage;
        }
      case 'mac':
        _codePage = 'macroman';
      case 'pc':
        _codePage = 'cp437';
      case 'pca':
        _codePage = 'cp850';
      case 'deff':
        _defaultFont = param ?? -1;
        s.font = _defaultFont;

      // Font table entries.
      case 'f':
        if (s.dest == _Dest.fontTable || s.dest == _Dest.font) {
          final font = _Font();
          _fonts[param ?? 0] = font;
          s.fontDef = font;
          s.dest = _Dest.font;
        } else {
          s.font = param ?? _defaultFont;
        }
      case 'fcharset':
        final font = s.fontDef;
        if (font != null && param != null) {
          if (param == 2) font.symbol = true;
          font.codePage ??= _charsetCodePage(param);
        }
      case 'cpg':
        final font = s.fontDef;
        if (font != null && param != null) {
          font.codePage = charsetForCodePageNumber(param) ?? font.codePage;
        }

      // Style sheet entries.
      case 's':
        if (s.dest == _Dest.style || s.dest == _Dest.styleSheet) {
          final def = s.styleDef ??= _StyleDef();
          def.index = param ?? 0;
          s.dest = _Dest.style;
        } else {
          s.style = param ?? 0;
        }
      case 'cs' || 'ds' || 'ts':
        if (s.dest == _Dest.style || s.dest == _Dest.styleSheet) {
          // Character/section/table styles: not paragraph styles.
          s.dest = _Dest.skip;
        }
      case 'sbasedon':
        s.styleDef?.basedOn = param;

      // Character formatting.
      case 'b':
        s.bold = param != 0;
      case 'i':
        s.italic = param != 0;
      case 'v' || 'deleted':
        s.hidden = param != 0;
      case 'plain':
        s
          ..resetCharacter()
          ..font = _defaultFont;
      case 'uc':
        s.uc = param ?? 1;
      case 'u':
        if (param != null) {
          _flushBytes();
          _text(String.fromCharCode(param < 0 ? param + 65536 : param));
          _skip = s.uc;
        }

      // Paragraph formatting.
      case 'pard':
        s.resetParagraph();
      case 'qc':
        s.centered = true;
        if (s.dest == _Dest.style) s.styleDef?.centered = true;
      case 'ql' || 'qr' || 'qj' || 'qd':
        s.centered = false;
      case 'outlinelevel':
        if (s.dest == _Dest.style) {
          s.styleDef?.outline = param;
        } else {
          s.outline = param;
        }
      case 'li' || 'lin':
        s.leftIndent = param ?? 0;
      case 'ri' || 'rin':
        s.rightIndent = param ?? 0;
      case 'intbl':
        s.inTable = true;

      // Breaks and special characters.
      case 'par' || 'sect' || 'page':
        if (s.dest == _Dest.body) _endParagraph();
      case 'line':
        if (_writesBody) _para.lineBreak();
      case 'tab':
        _text(' ');
      case 'cell' || 'nestcell':
        if (s.dest == _Dest.body) _endCell();
      case 'row' || 'nestrow':
        if (s.dest == _Dest.body) _endRow();
      case 'emdash':
        _text('—');
      case 'endash':
        _text('–');
      case 'lquote':
        _text('‘');
      case 'rquote':
        _text('’');
      case 'ldblquote':
        _text('“');
      case 'rdblquote':
        _text('”');
      case 'bullet':
        _text('•');
      case 'emspace' || 'enspace' || 'qmspace':
        _text(' ');
      // chftn (footnote mark), zwj, zwnj, and unknown words: nothing.
    }
  }

  /// Handles a destination-introducing control word; true if consumed.
  bool _destination(String word, bool ignorable) {
    final s = _state;
    if (word == 'result' && s.inObject) {
      s
        ..dest = _Dest.body
        ..inObject = false;
      return true;
    }
    if (s.dest == _Dest.skip) return true;
    switch (word) {
      case 'fonttbl':
        s.dest = _Dest.fontTable;
        return true;
      case 'stylesheet':
        s.dest = _Dest.styleSheet;
        return true;
      case 'info':
        // Metadata; only its title/author/subject children are read.
        s
          ..metaTarget = null
          ..dest = _Dest.meta;
        return true;
      case 'title' || 'author' || 'subject':
        if (s.dest != _Dest.meta) return false;
        s.metaTarget = switch (word) {
          'title' => metaTitle,
          'author' => metaAuthor,
          _ => metaSubject,
        };
        return true;
      case 'field':
        s.field = _Field();
        return true;
      case 'fldinst':
        s.dest = _Dest.fieldInstruction;
        return true;
      case 'fldrslt':
        final instruction = s.field?.instruction.toString().trim() ?? '';
        final type = instruction.split(RegExp(r'\s+')).first.toUpperCase();
        if (_skippedFields.contains(type)) s.dest = _Dest.skip;
        return true;
      case 'shpinst' ||
          'shptxt' ||
          'shp' ||
          'listtext' ||
          'pntext' ||
          'upr' ||
          'ud':
        // Containers whose content (shape text, rendered list labels,
        // an object's rendered result, the Unicode branch) is visible.
        return true;
      case 'object':
        s
          ..dest = _Dest.skip
          ..inObject = true;
        return true;
    }
    if (_skipDestinations.contains(word)) {
      s.dest = _Dest.skip;
      return true;
    }
    if (ignorable) {
      // Unknown \* destination: by definition safe to ignore.
      s.dest = _Dest.skip;
      return true;
    }
    if (s.dest == _Dest.meta && s.metaTarget == null) {
      // Other \info children (operator, dates, counts…).
      s.dest = _Dest.skip;
      return true;
    }
    return false;
  }

  static String? _charsetCodePage(int charset) => switch (charset) {
    0 || 1 => null, // ANSI / default: the document code page
    128 || 129 || 134 || 136 => cjkEncodingForRtfCharset(charset)!.key,
    77 => 'macroman',
    161 => 'cp1253',
    162 => 'cp1254',
    163 => 'cp1258',
    177 => 'cp1255',
    178 => 'cp1256',
    186 => 'cp1257',
    204 => 'cp1251',
    222 => 'cp874',
    238 => 'cp1250',
    255 => 'cp437',
    _ => null,
  };

  bool get _writesBody => _state.dest == _Dest.body && !_state.hidden;

  /// Whether the pending `\'hh` bytes end in the lead byte of a
  /// double-byte character (current font charset or `\ansicpg` 932, 936,
  /// 949, 950…). Writers emit an ASCII-range trail byte as a literal
  /// character (`\'83A` for ア), or as `\\`, `\{`, `\}`.
  bool get _awaitsTrailByte {
    if (_pendingBytes.isEmpty) return false;
    final font = _fonts[_state.font];
    if (font != null && font.symbol) return false;
    final encoding = cjkEncodingForLabel(font?.codePage ?? _codePage);
    return encoding != null && cjkBytesNeeded(_pendingBytes, encoding) > 0;
  }

  void _flushBytes() {
    if (_pendingBytes.isEmpty) return;
    final bytes = Uint8List.fromList(_pendingBytes);
    _pendingBytes.clear();
    final font = _fonts[_state.font];
    String text;
    if (font != null &&
        (font.symbol ||
            RegExp(
              r'symbol|wingdings|webdings',
              caseSensitive: false,
            ).hasMatch(font.name))) {
      text = bytes.map((b) => symbolFontChar(font.name, b)).join();
    } else {
      final codePage = font?.codePage ?? _codePage;
      text =
          decodeWithCharset(bytes, codePage) ??
          decodeSingleByte(bytes, 'cp1252');
    }
    _text(text);
  }

  void _text(String text) {
    final s = _state;
    switch (s.dest) {
      case _Dest.body:
        if (!s.hidden) _para.write(text, italic: s.italic, bold: s.bold);
      case _Dest.meta:
        s.metaTarget?.write(text);
      case _Dest.font:
        final font = s.fontDef;
        if (font != null) font.name += text.replaceAll(';', '');
      case _Dest.style:
        s.styleDef?.name.write(text);
      case _Dest.fieldInstruction:
        s.field?.instruction.write(text);
      case _Dest.skip || _Dest.fontTable || _Dest.styleSheet:
        break;
    }
  }

  /// The paragraph style [index] resolved through `\sbasedon`.
  (String name, int? outline) _styleInfo(int index) {
    var name = '';
    int? outline;
    var current = _styles[index];
    final seen = <int>{};
    while (current != null && seen.add(current.index ?? -1)) {
      if (name.isEmpty) {
        name = current.name.toString().replaceAll(';', '').trim().toLowerCase();
      }
      outline ??= current.outline;
      final base = current.basedOn;
      current = base == null ? null : _styles[base];
    }
    return (name, outline);
  }

  void _endParagraph() {
    if (_state.inTable) {
      // A paragraph inside a table cell joins the cell's text.
      final block = _para.build();
      _para = BlockBuilder();
      if (block != null) {
        if (!_cell.isEmpty) _cell.write(' ');
        _cell.write(block.text);
      }
      return;
    }
    final s = _state;
    final (styleName, styleOutline) = _styleInfo(s.style);
    final outline = s.outline ?? styleOutline;
    int? level;
    if (outline != null && outline >= 0 && outline < 9) {
      level = (outline + 1).clamp(1, 6);
    } else if (_headingName.firstMatch(styleName) case final m?) {
      level = int.parse(m.group(1)!);
    } else if (_titleName.hasMatch(styleName)) {
      level = 1;
    }
    final quote =
        level == null &&
        !s.centered &&
        (_quoteName.hasMatch(styleName) ||
            (s.leftIndent >= 567 && s.rightIndent >= 567));
    final centered = s.centered || (_styles[s.style]?.centered ?? false);

    final block = _para.build(
      kind: level == null ? BlockKind.paragraph : BlockKind.heading,
      level: level,
      quote: quote,
      centered: centered,
    );
    _para = BlockBuilder();
    if (block == null) return;
    if (sceneBreakOrnament.hasMatch(block.text)) {
      if (blocks.isNotEmpty) _pendingBreak = true;
      return;
    }
    _emit(block);
  }

  void _emit(RawBlock block) {
    if (_pendingBreak) {
      if (block.kind != BlockKind.heading) {
        block = block.withStructure(breakBefore: true);
      }
      _pendingBreak = false;
    }
    blocks.add(block);
  }

  void _endCell() {
    final rest = _para.build();
    _para = BlockBuilder();
    if (rest != null) {
      if (!_cell.isEmpty) _cell.write(' ');
      _cell.write(rest.text);
    }
    final cell = _cell.build();
    _cell = BlockBuilder();
    if (cell != null) _cells.add(cell);
  }

  void _endRow() {
    if (!_para.isEmpty && _cells.isNotEmpty) _endCell();
    if (_cells.isEmpty) return;
    var row = _cells.first;
    for (final cell in _cells.skip(1)) {
      row = row.join(cell, ' — ');
    }
    _cells.clear();
    _emit(row);
  }
}
