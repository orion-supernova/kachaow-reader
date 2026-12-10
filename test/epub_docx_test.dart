import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/docx_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/epub_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _minimalEpub({required String bodyHtml, String title = 'Test Book'}) {
  return _zip({
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
    'OEBPS/content.opf':
        '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>$title</dc:title>
    <dc:creator>A. Writer</dc:creator>
    <dc:identifier id="id">urn:uuid:test</dc:identifier>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
  </spine>
</package>''',
    'OEBPS/nav.xhtml': '''<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body>
  <nav epub:type="toc">
    <ol><li><a href="ch1.xhtml">Chapter One</a></li></ol>
  </nav>
</body>
</html>''',
    'OEBPS/ch1.xhtml':
        '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>Chapter</title></head>
<body>$bodyHtml</body>
</html>''',
  });
}

String _encryptionXml({required String algorithm, required String uri}) =>
    '''<?xml version="1.0"?>
<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"
    xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
  <enc:EncryptedData>
    <enc:EncryptionMethod Algorithm="$algorithm"/>
    <enc:CipherData><enc:CipherReference URI="$uri"/></enc:CipherData>
  </enc:EncryptedData>
</encryption>''';

void main() {
  group('EpubExtractor', () {
    test('reads spine content, title, author and styles', () async {
      final bytes = _minimalEpub(
        title: 'The Great Test',
        bodyHtml:
            '<h1>Chapter One</h1>'
            '<p>The <strong>quick</strong> brown fox.</p>'
            '<p>It jumped <em>gracefully</em> over the log.</p>',
      );
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'book.epub',
      );

      expect(result.title, 'The Great Test');
      expect(result.author, contains('Writer'));
      expect(result.blocks.length, 3);
      expect(result.blocks.first.kind, BlockKind.heading);
      // Bold + italic runs preserved.
      final p1 = result.blocks[1];
      expect(p1.rangeBold(0, p1.text.length), isTrue);
      final p2 = result.blocks[2];
      expect(p2.rangeItalic(0, p2.text.length), isTrue);
    });

    test('falls back to manual spine read when TOC is missing', () async {
      // No nav doc and no NCX — epub_pro throws, manual fallback recovers.
      final bytes = _zip({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf"
    media-type="application/oebps-package+xml"/></rootfiles>
</container>''',
        'OEBPS/content.opf': '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Salvaged Book</dc:title><dc:creator>Nobody</dc:creator>
    <dc:identifier id="id">x</dc:identifier>
  </metadata>
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="ch1"/></spine>
</package>''',
        'OEBPS/ch1.xhtml':
            '<html><body><p>Recovered text here.</p>'
            '<p>Second paragraph.</p></body></html>',
      });
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'ugly.epub',
      );
      expect(result.title, 'Salvaged Book');
      expect(result.blocks.length, 2);
      expect(result.blocks.first.text, 'Recovered text here.');
    });

    test('rejects DRM-encrypted books with a clear message', () async {
      final bytes = _zip({
        'mimetype': 'application/epub+zip',
        'META-INF/encryption.xml': _encryptionXml(
          algorithm: 'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
          uri: 'OEBPS/ch1.xhtml',
        ),
        'META-INF/container.xml': '<container/>',
      });
      expect(
        () => const EpubExtractor().extract(bytes, fileName: 'drm.epub'),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('DRM'),
          ),
        ),
      );
    });

    test('font obfuscation alone is not DRM', () async {
      final epub = _minimalEpub(bodyHtml: '<p>Readable prose.</p>');
      final archive = ZipDecoder().decodeBytes(epub);
      final xml = utf8.encode(
        _encryptionXml(
          algorithm: 'http://www.idpf.org/2008/embedding',
          uri: 'OEBPS/fonts/Body.otf',
        ),
      );
      archive.addFile(ArchiveFile('META-INF/encryption.xml', xml.length, xml));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'fonts.epub',
      );
      // The nav's "Chapter One" label heads the untitled chapter.
      expect(result.blocks.map((b) => b.text), [
        'Chapter One',
        'Readable prose.',
      ]);
    });

    test('encryptsContent distinguishes fonts from content documents', () {
      expect(
        EpubExtractor.encryptsContent(
          _encryptionXml(
            algorithm: 'http://ns.adobe.com/pdf/enc#RC',
            uri: 'OEBPS/ch1.xhtml',
          ),
        ),
        isFalse,
      );
      expect(
        EpubExtractor.encryptsContent(
          _encryptionXml(
            algorithm: 'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
            uri: 'OEBPS/font.ttf',
          ),
        ),
        isFalse,
      );
      expect(
        EpubExtractor.encryptsContent(
          _encryptionXml(
            algorithm: 'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
            uri: 'OEBPS/Text/chapter.html',
          ),
        ),
        isTrue,
      );
    });

    test('manual fallback resolves ../ and percent-encoded hrefs', () async {
      final bytes = _zip({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/opf/content.opf"
    media-type="application/oebps-package+xml"/></rootfiles>
</container>''',
        'OEBPS/opf/content.opf': '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Odd Paths</dc:title><dc:identifier id="id">x</dc:identifier>
  </metadata>
  <manifest>
    <item id="ch1" href="../Text/Chapter%201.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="ch1"/></spine>
</package>''',
        'OEBPS/Text/Chapter 1.xhtml':
            '<html><body><p>Found it.</p></body></html>',
      });
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'paths.epub',
      );
      expect(result.blocks.single.text, 'Found it.');
    });

    test('resolveEpubHref normalizes paths', () {
      expect(
        EpubExtractor.resolveEpubHref('OEBPS/', './a/../b/c.xhtml#frag'),
        'OEBPS/b/c.xhtml',
      );
      expect(EpubExtractor.resolveEpubHref('', 'x%20y.html'), 'x y.html');
    });

    test('a malformed OPF fails with a clean extraction message', () async {
      final bytes = _zip({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml':
            '<container><rootfiles><rootfile full-path="content.opf"/>'
            '</rootfiles></container>',
        'content.opf': '<package><manifest><item id="a"',
      });
      expect(
        () => const EpubExtractor().extract(bytes, fileName: 'bad.epub'),
        throwsA(isA<ExtractionException>()),
      );
    });
  });

  group('DocxExtractor', () {
    Uint8List docx(String bodyXml, {String? stylesXml}) => _zip({
      '[Content_Types].xml': '<Types/>',
      'word/document.xml':
          '''<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006">
  <w:body>$bodyXml</w:body>
</w:document>''',
      if (stylesXml != null)
        'word/styles.xml':
            '''<?xml version="1.0" encoding="UTF-8"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  $stylesXml
</w:styles>''',
    });

    Future<List<RawBlock>> blocksOf(Uint8List bytes) async =>
        (await const DocxExtractor().extract(
          bytes,
          fileName: 'doc.docx',
        )).blocks;

    test('reads runs inside hyperlinks, insertions, sdt and fields', () async {
      final blocks = await blocksOf(
        docx('''
        <w:p>
          <w:r><w:t xml:space="preserve">See </w:t></w:r>
          <w:hyperlink><w:r><w:t>the site</w:t></w:r></w:hyperlink>
          <w:ins><w:r><w:t xml:space="preserve"> now</w:t></w:r></w:ins>
          <w:smartTag><w:r><w:t xml:space="preserve"> in</w:t></w:r></w:smartTag>
          <w:sdt><w:sdtContent><w:r><w:t xml:space="preserve"> Paris</w:t></w:r></w:sdtContent></w:sdt>
          <w:fldSimple><w:r><w:t xml:space="preserve"> today</w:t></w:r></w:fldSimple>
          <w:del><w:r><w:delText> GONE</w:delText><w:t> GONE</w:t></w:r></w:del>
          <w:r><w:t>.</w:t></w:r>
        </w:p>'''),
      );
      expect(blocks.single.text, 'See the site now in Paris today.');
    });

    test('text boxes are read once, not again from mc:Fallback', () async {
      final blocks = await blocksOf(
        docx('''
        <w:p>
          <w:r><w:t>Body text.</w:t></w:r>
          <w:r><mc:AlternateContent>
            <mc:Choice><w:drawing><w:txbxContent>
              <w:p><w:r><w:t>Boxed.</w:t></w:r></w:p>
            </w:txbxContent></w:drawing></mc:Choice>
            <mc:Fallback><w:pict><w:txbxContent>
              <w:p><w:r><w:t>Boxed.</w:t></w:r></w:p>
            </w:txbxContent></w:pict></mc:Fallback>
          </mc:AlternateContent></w:r>
        </w:p>'''),
      );
      expect(blocks.map((b) => b.text), ['Body text.', 'Boxed.']);
    });

    test('headings via outline level and localized style ids', () async {
      final blocks = await blocksOf(
        docx(
          '''
          <w:p><w:pPr><w:pStyle w:val="berschrift1"/></w:pPr>
            <w:r><w:t>Kapitel Eins</w:t></w:r></w:p>
          <w:p><w:pPr><w:outlineLvl w:val="1"/></w:pPr>
            <w:r><w:t>Direct outline</w:t></w:r></w:p>
          <w:p><w:pPr><w:outlineLvl w:val="9"/></w:pPr>
            <w:r><w:t>Body level text.</w:t></w:r></w:p>
          <w:p><w:pPr><w:pStyle w:val="KonuBal"/></w:pPr>
            <w:r><w:t>Başlık</w:t></w:r></w:p>''',
          stylesXml: '''
          <w:style w:type="paragraph" w:styleId="berschrift1">
            <w:name w:val="heading 1"/></w:style>
          <w:style w:type="paragraph" w:styleId="KonuBal">
            <w:name w:val="Title"/></w:style>''',
        ),
      );
      expect(blocks.map((b) => b.kind), [
        BlockKind.heading,
        BlockKind.heading,
        BlockKind.paragraph,
        BlockKind.heading,
      ]);
    });

    test('damaged document.xml fails with an extraction message', () async {
      final bytes = _zip({'word/document.xml': '<w:document><w:body>'});
      expect(
        () => const DocxExtractor().extract(bytes, fileName: 'x.docx'),
        throwsA(isA<ExtractionException>()),
      );
    });

    test('reads paragraphs with bold/italic runs', () async {
      final bytes = docx('''
        <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
          <w:r><w:t>My Title</w:t></w:r></w:p>
        <w:p>
          <w:r><w:t xml:space="preserve">Plain and </w:t></w:r>
          <w:r><w:rPr><w:b/></w:rPr><w:t>bold</w:t></w:r>
          <w:r><w:t xml:space="preserve"> and </w:t></w:r>
          <w:r><w:rPr><w:i/></w:rPr><w:t>italic</w:t></w:r>
          <w:r><w:t>.</w:t></w:r>
        </w:p>''');
      final result = await const DocxExtractor().extract(
        bytes,
        fileName: 'doc.docx',
      );

      expect(result.title, 'My Title');
      expect(result.blocks.length, 2);
      expect(result.blocks.first.kind, BlockKind.heading);
      final para = result.blocks[1];
      expect(para.text, 'Plain and bold and italic.');
      final boldStart = para.text.indexOf('bold');
      expect(para.rangeBold(boldStart, boldStart + 4), isTrue);
      final italicStart = para.text.indexOf('italic');
      expect(para.rangeItalic(italicStart, italicStart + 6), isTrue);
    });

    test('toggle val="0" is not bold', () async {
      final bytes = docx(
        '''
        <w:p><w:r><w:rPr><w:b w:val="0"/></w:rPr><w:t>not bold</w:t></w:r></w:p>''',
      );
      final result = await const DocxExtractor().extract(
        bytes,
        fileName: 'doc.docx',
      );
      expect(result.blocks.single.rangeBold(0, 8), isFalse);
    });

    test('rejects a non-Word zip', () async {
      final bytes = _zip({'random.txt': 'hello'});
      expect(
        () => const DocxExtractor().extract(bytes, fileName: 'x.docx'),
        throwsA(isA<ExtractionException>()),
      );
    });
  });
}
