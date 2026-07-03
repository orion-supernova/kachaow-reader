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

    final xmlString = _decode(docFile.content as List<int>);
    final document = XmlDocument.parse(xmlString);

    final blocks = <RawBlock>[];
    for (final p in document.findAllElements('w:p')) {
      final block = _paragraph(p);
      if (block != null) blocks.add(block);
    }

    if (blocks.isEmpty) {
      throw const ExtractionException(
        'No readable text was found in this document.',
      );
    }

    return ExtractionResult(
      blocks: blocks,
      title: _title(document) ?? titleFromFileName(fileName),
    );
  }

  RawBlock? _paragraph(XmlElement p) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];

    for (final run in p.findElements('w:r')) {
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
      kind: _isHeading(p) ? BlockKind.heading : BlockKind.paragraph,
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

  bool _isHeading(XmlElement p) {
    final style = p
        .getElement('w:pPr')
        ?.getElement('w:pStyle')
        ?.getAttribute('w:val');
    if (style == null) return false;
    final lower = style.toLowerCase();
    return lower.startsWith('heading') || lower == 'title';
  }

  String? _title(XmlDocument document) {
    // First Title/Heading1-styled paragraph, if any.
    for (final p in document.findAllElements('w:p')) {
      if (_isHeading(p)) {
        final text = p
            .findAllElements('w:t')
            .map((e) => e.innerText)
            .join()
            .trim();
        if (text.isNotEmpty) return text;
      }
    }
    return null;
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
