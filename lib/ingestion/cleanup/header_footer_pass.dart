import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Removes running headers, running footers and standalone page numbers
/// from coordinate-bearing (PDF/OCR) blocks. No-ops on sources without
/// coordinates.
///
/// A line in the top or bottom band of its page is furniture when:
///
///  * it is a page number: "12", "xii", "- 12 -", "[12]", "Page 3",
///    "Page 3 of 200", "3 / 200", "p. 3" — at most a little larger than
///    the body text (a big "I" at the top of a page is a chapter number);
///  * its *normalized* form (digits → `#`, roman numerals → `#`) recurs
///    on many pages — "A History of Reading · 12" on every page; or
///  * it recurs on a few pages *close together* — the running head that
///    carries the current chapter title changes every chapter, and books
///    alternate the book title (verso) with the chapter title (recto), so
///    each form only covers a fraction of the book. Three sightings within
///    a short page window is the signature; a chapter's first page simply
///    lacks the header, which costs nothing here.
///
/// Forms are keyed by font size too, so a chapter title set large on the
/// chapter's opening page is never mistaken for the small running head
/// that repeats it.
class HeaderFooterPass implements CleanupPass {
  const HeaderFooterPass();

  /// Fraction of page height treated as the top / bottom band. Small
  /// trade paperbacks put running feet 14–15% up from the edge.
  static const double _bandFraction = 0.15;

  /// A normalized line recurring on more than this fraction of pages
  /// (within its band) is treated as a running header/footer.
  static const double _recurrenceThreshold = 0.3;

  static final RegExp _digits = RegExp(r'\d+');
  static final RegExp _romanWord = RegExp(
    r'\b[ivxlcdm]{1,7}\b',
    caseSensitive: false,
  );
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _pageNumberOnly = RegExp(
    r'^[\s\-–—\[\(|·•]*'
    r'(?:(?:page|p\.|pg\.?|sayfa|s\.)\s*)?'
    r'([ivxlcdm]{1,7}|\d{1,4})'
    r'(?:\s*(?:of|/|de|von|sur)\s*(\d{1,5}))?'
    r'[\s\-–—\]\)|·•.]*$',
    caseSensitive: false,
  );

  String _normalize(String text) => text
      .toLowerCase()
      .trim()
      .replaceAll(_digits, '#')
      .replaceAll(_romanWord, '#')
      .replaceAll(_spaces, ' ');

  /// True for text that is only a page number in any common dress.
  static bool isPageNumber(String text) =>
      _pageNumberOnly.hasMatch(text.trim());

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final coordBlocks = blocks.where((b) => b.hasCoordinates).toList();
    if (coordBlocks.length < 6) return blocks; // too little to be sure

    // Body size, to keep big chapter numbers out of the page-number rule.
    final sizeWeight = <double, int>{};
    for (final b in coordBlocks) {
      final fs = b.fontSize;
      if (fs == null) continue;
      final k = (fs * 2).roundToDouble() / 2;
      sizeWeight[k] = (sizeWeight[k] ?? 0) + b.text.length;
    }
    final bodySize = sizeWeight.isEmpty
        ? null
        : sizeWeight.entries.reduce((a, b) => b.value > a.value ? b : a).key;

    final pages = <int>{};
    // Keyed by band (0 top / 1 bottom) + size bucket + normalized form.
    final forms = <String, Set<int>>{};

    int? bandOf(RawBlock b) {
      final h = b.pageHeight;
      final y = b.y;
      if (h == null || y == null || h <= 0) return null;
      if (y <= h * _bandFraction) return 0;
      if (y >= h * (1 - _bandFraction)) return 1;
      return null;
    }

    String? keyOf(RawBlock b) {
      final band = bandOf(b);
      if (band == null) return null;
      final form = _normalize(b.text);
      if (form.isEmpty) return null;
      final size = b.fontSize == null ? '-' : b.fontSize!.round().toString();
      return '$band|$size|$form';
    }

    for (final b in coordBlocks) {
      pages.add(b.pageIndex!);
      final key = keyOf(b);
      if (key == null) continue;
      forms.putIfAbsent(key, () => <int>{}).add(b.pageIndex!);
    }

    final pageCount = pages.length;
    if (pageCount < 3) return blocks;
    final minPages = (pageCount * _recurrenceThreshold).ceil();

    final verdict = <String, bool>{};
    bool isRecurring(String key) => verdict.putIfAbsent(key, () {
      final seen = forms[key];
      if (seen == null || seen.length < 2) return false;
      // Running heads are short. A long line that happens to repeat
      // (the same sentence opening two pages) is content.
      final form = key.substring(key.indexOf('|', key.indexOf('|') + 1) + 1);
      if (form.split(' ').length > 12) return false;
      if (seen.length >= minPages && (seen.length >= 3 || pageCount <= 5)) {
        return true;
      }
      return _clustered(seen);
    });

    final result = <RawBlock>[];
    for (final b in blocks) {
      if (!b.hasCoordinates) {
        result.add(b);
        continue;
      }
      final band = bandOf(b);
      if (band != null && isPageNumber(b.text)) {
        final fs = b.fontSize;
        final modest = fs == null || bodySize == null || fs <= bodySize * 1.3;
        if (modest) {
          stats.pageNumbersStripped++;
          continue;
        }
      }
      final key = keyOf(b);
      if (key != null && isRecurring(key)) {
        stats.headerFooterLinesStripped++;
        continue;
      }
      result.add(b);
    }
    return result;
  }

  /// Three or more sightings where each is within three pages of the
  /// previous one (alternating running heads appear every other page).
  bool _clustered(Set<int> pages) {
    final sorted = pages.toList()..sort();
    var streak = 1;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i] - sorted[i - 1] <= 3) {
        streak++;
        if (streak >= 3) return true;
      } else {
        streak = 1;
      }
    }
    return false;
  }
}
