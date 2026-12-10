import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'extractor.dart';
import 'raw_block.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// DOCX extractor. Office Open XML is a zip; the prose lives in
/// `word/document.xml` as `<w:p>` paragraphs of `<w:r>` runs. We keep
/// paragraph boundaries, heading styles and bold/italic runs — which
/// `docx_to_text`-style flatteners discard.
class DocxExtractor implements Extractor {
  const DocxExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw ExtractionException('This DOCX could not be opened. ($e)');
    }

    final docFile = archive.files.firstWhere(
      (f) => f.name == 'word/document.xml',
      orElse: () => throw const ExtractionException(
        'This file is not a valid Word document (no document.xml).',
      ),
    );

    final XmlDocument document;
    try {
      document = XmlDocument.parse(_decode(docFile.content as List<int>));
    } on XmlException {
      throw const ExtractionException(
        'This Word document is damaged and could not be read.',
      );
    }
    final headingStyles = _headingStyleIds(archive);

    final blocks = <RawBlock>[];
    for (final p in document.findAllElements('w:p')) {
      // Text boxes are stored twice: the modern shape under mc:Choice and
      // a legacy VML copy under mc:Fallback. Read only the former.
      if (p.ancestorElements.any((a) => a.name.local == 'Fallback')) continue;
      final block = _paragraph(p, headingStyles);
      if (block != null) blocks.add(block);
    }

    if (blocks.isEmpty) {
      throw const ExtractionException(
        'No readable text was found in this document.',
      );
    }

    // First Title/Heading-styled paragraph, if any.
    final title = blocks
        .where((b) => b.kind == BlockKind.heading)
        .firstOrNull
        ?.text;
    return ExtractionResult(
      blocks: blocks,
      title: title ?? titleFromFileName(fileName),
    );
  }

  /// Containers whose runs are not part of the paragraph's visible text:
  /// tracked deletions/moves-away, the legacy copy of alternate content,
  /// and nested paragraphs (text boxes), which are emitted on their own.
  static const _skipContainers = {'del', 'moveFrom', 'Fallback', 'p'};

  /// All runs of [element] in document order, including those wrapped in
  /// hyperlinks, tracked insertions, smart tags, content controls (sdt)
  /// and simple fields — not just its direct `<w:r>` children.
  Iterable<XmlElement> _runs(XmlElement element) sync* {
    for (final child in element.childElements) {
      final local = child.name.local;
      if (child.name.qualified == 'w:r') {
        yield child;
      } else if (!_skipContainers.contains(local)) {
        yield* _runs(child);
      }
    }
  }

  RawBlock? _paragraph(XmlElement p, Set<String> headingStyles) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];

    for (final run in _runs(p)) {
      final rPr = run.getElement('w:rPr');
      final bold = _hasToggle(rPr, 'w:b');
      final italic = _hasToggle(rPr, 'w:i');

      for (final child in run.children.whereType<XmlElement>()) {
        switch (child.name.qualified) {
          case 'w:t':
            final text = child.innerText;
            if (text.isEmpty) break;
            final start = buffer.length;
            buffer.write(text);
            if (bold || italic) {
              spans.add(
                StyleSpan(start, buffer.length, italic: italic, bold: bold),
              );
            }
          case 'w:tab':
            buffer.write(' ');
          case 'w:br' || 'w:cr':
            buffer.write(' ');
        }
      }
    }

    final text = buffer.toString().replaceAll(RegExp(r' {2,}'), ' ').trim();
    if (text.isEmpty) return null;
    return RawBlock(
      text,
      kind: _isHeading(p, headingStyles)
          ? BlockKind.heading
          : BlockKind.paragraph,
      spans: _clampSpans(spans, text.length),
    );
  }

  /// A run toggle (`<w:b/>`, `<w:i/>`) is on unless it carries `w:val="0"`
  /// or `"false"`.
  bool _hasToggle(XmlElement? rPr, String name) {
    if (rPr == null) return false;
    final el = rPr.getElement(name);
    if (el == null) return false;
    final val = el.getAttribute('w:val');
    return val != '0' && val != 'false';
  }

  /// A paragraph is a heading when it carries a direct outline level
  /// (`<w:outlineLvl>` 0–8; 9 means body text) or a heading style.
  bool _isHeading(XmlElement p, Set<String> headingStyles) {
    final pPr = p.getElement('w:pPr');
    if (_isOutlineLevel(pPr)) return true;
    final style = pPr?.getElement('w:pStyle')?.getAttribute('w:val');
    if (style == null) return false;
    if (headingStyles.contains(style)) return true;
    final lower = style.toLowerCase();
    return lower.startsWith('heading') || lower == 'title';
  }

  static bool _isOutlineLevel(XmlElement? pPr) {
    final val = pPr?.getElement('w:outlineLvl')?.getAttribute('w:val');
    final level = val == null ? null : int.tryParse(val);
    return level != null && level >= 0 && level < 9;
  }

  static final RegExp _headingName = RegExp(
    r'^(heading\s*\d|title)$',
    caseSensitive: false,
  );

  /// Paragraph style ids that are headings, read from `word/styles.xml`.
  /// Ids are localized ("berschrift1", "Balk1"), but a built-in style's
  /// `w:name` is always the English "heading N" / "Title"; custom styles
  /// count too when they declare an outline level.
  Set<String> _headingStyleIds(Archive archive) {
    final file = archive.files
        .where((f) => f.name == 'word/styles.xml')
        .firstOrNull;
    if (file == null) return const {};
    try {
      final styles = XmlDocument.parse(_decode(file.content as List<int>));
      return {
        for (final style in styles.findAllElements('w:style'))
          if (style.getAttribute('w:type') == 'paragraph' &&
              style.getAttribute('w:styleId') != null &&
              (_headingName.hasMatch(
                    style.getElement('w:name')?.getAttribute('w:val')?.trim() ??
                        '',
                  ) ||
                  _isOutlineLevel(style.getElement('w:pPr'))))
            style.getAttribute('w:styleId')!,
      };
    } on XmlException {
      return const {};
    }
  }

  List<StyleSpan> _clampSpans(List<StyleSpan> spans, int length) {
    // The trailing trim above can move offsets by a couple of chars; clamp
    // defensively so spans never exceed the final text.
    return [
      for (final s in spans)
        if (s.start < length)
          StyleSpan(
            s.start,
            s.end.clamp(0, length),
            italic: s.italic,
            bold: s.bold,
          ),
    ];
  }

  String _decode(List<int> bytes) {
    // document.xml is UTF-8 (optionally BOM-prefixed).
    var data = bytes;
    if (data.length >= 3 &&
        data[0] == 0xEF &&
        data[1] == 0xBB &&
        data[2] == 0xBF) {
      data = data.sublist(3);
    }
    return utf8.decode(data, allowMalformed: true);
  }
}
