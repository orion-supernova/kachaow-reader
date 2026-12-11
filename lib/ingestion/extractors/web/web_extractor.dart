import 'dart:convert';
import 'dart:typed_data';

import '../extractor.dart';
import '../html_blocks.dart';
import '../image_info.dart';
import '../raw_block.dart';
import 'web_bundle.dart';

/// Reads a [WebBundle] (a fetched, cleaned web article) into blocks: the
/// same HTML walker as EPUB and saved pages, with the article's pictures
/// as figures between paragraphs.
class WebArticleExtractor implements Extractor {
  const WebArticleExtractor();

  static const _html = HtmlBlockConverter();

  /// Total picture budget for one article; a gallery page can't fill the
  /// device.
  static const int maxTotalImageBytes = 60 << 20;
  static const int maxImageBytes = 12 << 20;

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final bundle = WebBundle.decode(bytes);
    if (bundle == null) {
      throw const ExtractionException(ImportIssueCode.htmlNoText);
    }
    final conversion = _html.convertDocument(
      bundle.html,
      skipFrontMatter: false,
      collectFigures: true,
    );

    final kept = <String, SizedImage?>{};
    var total = 0;
    SizedImage? picture(String src) {
      if (kept.containsKey(src)) return kept[src];
      Uint8List? data = bundle.images[src];
      if (data == null && src.startsWith('data:image/')) {
        data = _dataUri(src);
      }
      SizedImage? image;
      if (data != null &&
          data.length >= 64 &&
          data.length <= maxImageBytes &&
          total + data.length <= maxTotalImageBytes) {
        image = normalizeImage(data);
        if (image != null &&
            (image.width < kMinFigurePixels ||
                image.height < kMinFigurePixels)) {
          image = null;
        }
        if (image != null) total += image.bytes.length;
      }
      return kept[src] = image;
    }

    final blocks = <RawBlock>[];
    for (final b in conversion.blocks) {
      final f = b.figure;
      if (b.isFigure && f != null) {
        final image = picture(f.src);
        if (image == null) continue;
        blocks.add(
          RawBlock.figureBlock(
            f.copyWith(
              bytes: image.bytes,
              width: image.width,
              height: image.height,
            ),
          ),
        );
      } else {
        blocks.add(b);
      }
    }

    final normalized = normalizeHeadingLevels(blocks);
    if (!normalized.any((b) => !b.isFigure)) {
      throw const ExtractionException(ImportIssueCode.htmlNoText);
    }

    final title = bundle.title.trim().isNotEmpty
        ? bundle.title.trim()
        : (conversion.title ?? conversion.firstHeading ?? fileName);
    return ExtractionResult(
      blocks: normalized,
      title: title,
      author: bundle.byline ?? '',
      language: bundle.language ?? conversion.language,
      publisher: bundle.siteName,
      description: bundle.excerpt,
      sourceUrl: bundle.url.isEmpty ? null : bundle.url,
    );
  }

  static Uint8List? _dataUri(String src) {
    final comma = src.indexOf(',');
    if (comma < 0 || !src.substring(0, comma).contains(';base64')) return null;
    try {
      return base64Decode(src.substring(comma + 1).trim());
    } catch (_) {
      return null;
    }
  }
}
