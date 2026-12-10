import 'dart:typed_data';

import 'extractor.dart';
import 'html_blocks.dart';
import 'txt_extractor.dart' show decodeTextBytes, titleFromFileName;

/// A standalone web page or saved article (`.html`, `.htm`, `.xhtml`):
/// the same block walker the EPUB extractor uses, so CSS, headings, verse,
/// lists, tables, drop caps and footnotes behave identically. Only
/// embedded `<style>` and inline styles apply — linked stylesheets live
/// outside the file.
class HtmlExtractor implements Extractor {
  const HtmlExtractor();

  static const _html = HtmlBlockConverter();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    // BOM → strict UTF-8 → Windows-1252/1254. A `<meta charset>` naming a
    // legacy code page is honoured implicitly: such bytes are not valid
    // UTF-8, so they reach the code-page fallback.
    final source = decodeTextBytes(bytes);
    var conversion = _html.convertDocument(source);
    if (conversion.blocks.isEmpty && conversion.skippedFrontMatter) {
      conversion = _html.convertDocument(source, skipFrontMatter: false);
    }
    final blocks = normalizeHeadingLevels(conversion.blocks);
    if (blocks.isEmpty) {
      throw const ExtractionException('This page has no readable text.');
    }

    var title = conversion.title ?? conversion.firstHeading;
    var author = conversion.author;
    // Project Gutenberg pages: "The Project Gutenberg eBook of Emma, by
    // Jane Austen".
    final pg = _gutenbergTitle.firstMatch(title ?? '');
    if (pg != null) {
      title = pg.group(1)!.trim();
      author ??= pg.group(2)?.trim();
    }
    if (title == null || title.isEmpty) title = titleFromFileName(fileName);

    return ExtractionResult(
      blocks: blocks,
      title: title,
      author: author ?? '',
      language: conversion.language,
    );
  }

  static final RegExp _gutenbergTitle = RegExp(
    r'^The Project Gutenberg e-?Book of (.+?)(?:,\s+by\s+(.+?))?(?:\s*[|–—-].*)?$',
    caseSensitive: false,
  );
}
