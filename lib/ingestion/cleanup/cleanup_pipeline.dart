import '../enrichment/frequency_set.dart';
import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'dehyphenation_pass.dart';
import 'empty_block_pass.dart';
import 'footnote_marker_pass.dart';
import 'header_footer_pass.dart';
import 'line_merge_pass.dart';
import 'toc_junk_pass.dart';
import 'unicode_normalize_pass.dart';

/// Ordered cleanup pipeline, configured per source format. Coordinate
/// passes (header/footer, TOC, footnotes) are added by the PDF extractor
/// path in a later stage of the build; the shared spine is here.
class CleanupPipeline {
  CleanupPipeline(this.passes);

  /// Passes for a format. [line]-based sources (txt, pdf) get the full
  /// physical-line repair chain; paragraph sources (md, epub, docx) only
  /// need character normalization and the final sweep.
  factory CleanupPipeline.forFormat(String format, FrequencySet frequencySet) {
    final lineBased = format == 'txt' || format == 'pdf';
    final isPdf = format == 'pdf';
    return CleanupPipeline([
      const UnicodeNormalizePass(),
      // Coordinate passes: strip page furniture before merging lines.
      // They no-op on sources without layout metadata, but only PDF has it.
      if (isPdf) const HeaderFooterPass(),
      if (isPdf) const TocJunkPass(),
      if (isPdf) const FootnoteMarkerPass(),
      if (lineBased) DehyphenationPass(frequencySet),
      if (lineBased) const LineMergePass(),
      const EmptyBlockPass(),
    ]);
  }

  final List<CleanupPass> passes;

  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    var current = blocks;
    for (final pass in passes) {
      current = pass.run(current, stats);
    }
    return current;
  }
}
