import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/models/token.dart';

/// Zips [files] (a `String` is written as UTF-8, a `List<int>` as raw
/// bytes), in order.
Uint8List zipFiles(Map<String, Object> files) {
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = content is String
        ? utf8.encode(content)
        : content as List<int>;
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

const String containerXml = '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';

/// An XHTML content document.
String xhtml(String body, {String head = '', String bodyAttrs = ''}) =>
    '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Doc</title>$head</head>
<body$bodyAttrs>$body</body>
</html>''';

/// A TOC entry for [buildEpub]: depth (1 = top), label, href.
typedef Toc = (int, String, String);

/// Builds an EPUB 3 with one spine document per entry of [docs]
/// (`ch1.xhtml`, `ch2.xhtml`, …, or the given names), a nav document built
/// from [toc], and `style.css` linked from every document when [css] is
/// given. [spineExtra] adds raw `<itemref>` attributes per document.
Uint8List buildEpub({
  required List<String> docs,
  List<String>? names,
  List<Toc> toc = const [],
  String css = '',
  String metadata =
      '<dc:title>Torture</dc:title><dc:creator>Tester</dc:creator>',
  Map<int, String> spineExtra = const {},
  Map<String, Object> extraFiles = const {},
  String extraManifest = '',
  bool ncx = false,
}) {
  final docNames =
      names ?? [for (var i = 0; i < docs.length; i++) 'ch${i + 1}.xhtml'];
  final head = css.isEmpty
      ? ''
      : '<link rel="stylesheet" type="text/css" href="style.css"/>';

  String navList(List<Toc> entries) {
    // Nested <ol> from flat (depth, label, href) entries.
    final b = StringBuffer('<ol>');
    var depth = 1;
    var first = true;
    for (final (d, label, href) in entries) {
      if (!first) {
        if (d > depth) {
          b.write('<ol>');
        } else {
          b.write('</li>');
          for (var i = d; i < depth; i++) {
            b.write('</ol></li>');
          }
        }
      }
      depth = d;
      first = false;
      b.write('<li><a href="$href">$label</a>');
    }
    if (!first) {
      b.write('</li>');
      for (var i = 1; i < depth; i++) {
        b.write('</ol></li>');
      }
    }
    b.write('</ol>');
    return b.toString();
  }

  String ncxPoints(List<Toc> entries) {
    final b = StringBuffer();
    var depth = 0;
    var n = 0;
    for (final (d, label, href) in entries) {
      for (var i = d; i <= depth; i++) {
        b.write('</navPoint>');
      }
      depth = d;
      n++;
      b.write(
        '<navPoint id="np$n" playOrder="$n"><navLabel><text>$label</text>'
        '</navLabel><content src="$href"/>',
      );
    }
    for (var i = 0; i < depth; i++) {
      b.write('</navPoint>');
    }
    return b.toString();
  }

  return zipFiles({
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': containerXml,
    'OEBPS/content.opf':
        '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    $metadata
    <dc:identifier id="id">urn:uuid:torture</dc:identifier>
  </metadata>
  <manifest>
    ${ncx ? '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>' : '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'}
    ${css.isEmpty ? '' : '<item id="css" href="style.css" media-type="text/css"/>'}
    ${[for (var i = 0; i < docs.length; i++) '<item id="d$i" href="${docNames[i]}" media-type="application/xhtml+xml"/>'].join('\n    ')}
    $extraManifest
  </manifest>
  <spine${ncx ? ' toc="ncx"' : ''}>
    ${[for (var i = 0; i < docs.length; i++) '<itemref idref="d$i" ${spineExtra[i] ?? ''}/>'].join('\n    ')}
  </spine>
</package>''',
    if (!ncx)
      'OEBPS/nav.xhtml': xhtml(
        '<nav epub:type="toc"><h1>Contents</h1>${navList(toc)}</nav>',
      ),
    if (ncx)
      'OEBPS/toc.ncx':
          '''<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head></head><docTitle><text>Torture</text></docTitle>
  <navMap>${ncxPoints(toc)}</navMap>
</ncx>''',
    if (css.isNotEmpty) 'OEBPS/style.css': css,
    for (var i = 0; i < docs.length; i++)
      'OEBPS/${docNames[i]}':
          docs[i].startsWith('<?xml') || docs[i].startsWith('<html')
          ? docs[i]
          : xhtml(docs[i], head: head),
    ...extraFiles,
  });
}

String? _frequencyText;

/// Runs the full import pipeline (extract → cleanup → tokenize).
Future<IngestionResult> ingest(
  Extractor extractor,
  Uint8List bytes, {
  String fileName = 'book.epub',
}) {
  _frequencyText ??= File('assets/data/top_2000_words.txt').readAsStringSync();
  final dot = fileName.lastIndexOf('.');
  return runIngestionPipeline(
    extractor: extractor,
    format: fileName.substring(dot + 1),
    fileName: fileName,
    bytes: bytes,
    frequencyText: _frequencyText!,
  );
}

/// One line per paragraph, rebuilt from the token stream with its
/// structure spelled out as prefixes:
///
///   `* `  section break before      `#2 ` heading level 2
///   `> `  block quote               `^ `  centred
///
/// Source line breaks inside a paragraph come back as `\n`.
List<String> describe(List<Token> tokens) {
  final out = <String>[];
  StringBuffer? b;
  for (final t in tokens) {
    if (t.isParagraphStart) {
      if (b != null) out.add(b.toString());
      b = StringBuffer();
      if (t.hasSectionBreakBefore) b.write('* ');
      if (t.isHeading) b.write('#${t.headingLevel} ');
      if (t.isBlockquote) b.write('> ');
      if (t.isCentered) b.write('^ ');
      b.write(t.text);
    } else {
      b!.write(t.breaksLineBefore ? '\n' : ' ');
      b.write(t.text);
    }
  }
  if (b != null) out.add(b.toString());
  return out;
}

Future<List<String>> paragraphsOf(
  Extractor extractor,
  Uint8List bytes, {
  String fileName = 'book.epub',
}) async =>
    describe((await ingest(extractor, bytes, fileName: fileName)).tokens);
