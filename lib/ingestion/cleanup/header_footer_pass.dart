import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Removes running headers, running footers and standalone page numbers
/// from coordinate-bearing (PDF) blocks. A line is furniture when its
/// *normalized* form (digits → `#`) recurs across many pages within the
/// top or bottom band of the page. No-ops on sources without coordinates.
class HeaderFooterPass implements CleanupPass {
  const HeaderFooterPass();

  /// Fraction of page height treated as the top / bottom band.
  static const double _bandFraction = 0.12;

  /// A normalized line recurring on more than this fraction of pages
  /// (within its band) is treated as a running header/footer.
  static const double _recurrenceThreshold = 0.3;

  static final RegExp _digits = RegExp(r'\d+');
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _pageNumberOnly = RegExp(
    r'^[\s\-–—]*([ivxlcdm]{1,7}|\d{1,4})[\s\-–—.]*$',
    caseSensitive: false,
  );

  String _normalize(String text) => text
      .toLowerCase()
      .trim()
      .replaceAll(_digits, '#')
      .replaceAll(_spaces, ' ');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final coordBlocks = blocks.where((b) => b.hasCoordinates).toList();
    if (coordBlocks.length < 6) return blocks; // too little to be sure

    final pages = <int>{};
    // band: 0 = top, 1 = bottom. Map normalized form -> set of pages.
    final topForms = <String, Set<int>>{};
    final bottomForms = <String, Set<int>>{};

    int? bandOf(RawBlock b) {
      final h = b.pageHeight;
      final y = b.y;
      if (h == null || y == null || h <= 0) return null;
      if (y <= h * _bandFraction) return 0;
      if (y >= h * (1 - _bandFraction)) return 1;
      return null;
    }

    for (final b in coordBlocks) {
      pages.add(b.pageIndex!);
      final band = bandOf(b);
      if (band == null) continue;
      final form = _normalize(b.text);
      if (form.isEmpty) continue;
      (band == 0 ? topForms : bottomForms)
          .putIfAbsent(form, () => <int>{})
          .add(b.pageIndex!);
    }

    final pageCount = pages.length;
    if (pageCount < 3) return blocks;
    final minPages = (pageCount * _recurrenceThreshold).ceil();

    bool isRecurring(RawBlock b) {
      final band = bandOf(b);
      if (band == null) return false;
      final form = _normalize(b.text);
      final seen = (band == 0 ? topForms : bottomForms)[form];
      return seen != null && seen.length >= minPages;
    }

    final result = <RawBlock>[];
    for (final b in blocks) {
      if (!b.hasCoordinates) {
        result.add(b);
        continue;
      }
      final band = bandOf(b);
      if (band != null && _pageNumberOnly.hasMatch(b.text.trim())) {
        stats.pageNumbersStripped++;
        continue;
      }
      if (isRecurring(b)) {
        stats.headerFooterLinesStripped++;
        continue;
      }
      result.add(b);
    }
    return result;
  }
}
