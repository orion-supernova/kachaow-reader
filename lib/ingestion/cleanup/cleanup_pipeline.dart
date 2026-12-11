import '../enrichment/frequency_set.dart';
import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'dehyphenation_pass.dart';
import 'drop_cap_pass.dart';
import 'empty_block_pass.dart';
import 'footnote_marker_pass.dart';
import 'header_footer_pass.dart';
import 'heading_inference_pass.dart';
import 'line_merge_pass.dart';
import 'scene_break_pass.dart';
import 'smart_quotes_pass.dart';
import 'toc_junk_pass.dart';
import 'unicode_normalize_pass.dart';

/// Ordered cleanup pipeline, configured per source format.
///
/// The order matters:
///
///  1. characters first (ligatures, garbage, NFC, letter spacing) so every
///     later pattern sees clean text;
///  2. page furniture (PDF) before anything that measures layout, so a
///     running head never looks like a heading or a verse line;
///  3. scene-break ornaments and drop caps before heading inference — a
///     40-pt "T" is not a heading, and "* * *" is not a paragraph;
///  4. headings before dehyphenation/merging, so a heading line is never
///     glued to the paragraph under it;
///  5. merging, then quote styling on whole paragraphs, then the sweep.
class CleanupPipeline {
  CleanupPipeline(this.passes);

  /// Passes for a format. [line]-based sources (txt, pdf) get the full
  /// physical-line repair chain; paragraph sources (md, epub, docx, …)
  /// get character normalization, scene breaks, drop caps (and, for MOBI,
  /// heading inference) and the
  /// final sweep.
  factory CleanupPipeline.forFormat(String format, FrequencySet frequencySet) {
    final lineBased = format == 'txt' || format == 'pdf';
    final isPdf = format == 'pdf';
    // KindleGen MOBI 6 has no heading markup: chapters are only styled.
    const unmarkedHeadings = {'mobi', 'azw', 'azw3', 'prc'};
    final inferHeadings = lineBased || unmarkedHeadings.contains(format);
    return CleanupPipeline([
      const UnicodeNormalizePass(),
      // Coordinate passes: strip page furniture before merging lines.
      // They no-op on sources without layout metadata, but only PDF has it.
      if (isPdf) const HeaderFooterPass(),
      if (isPdf) const TocJunkPass(),
      if (isPdf) const FootnoteMarkerPass(),
      const SceneBreakPass(),
      DropCapPass(frequencySet),
      if (inferHeadings) const HeadingInferencePass(),
      if (lineBased) DehyphenationPass(frequencySet),
      if (lineBased) const LineMergePass(),
      // Plain-text sources only: typeset formats already carry the
      // quotes their author chose (and code in Markdown must not change).
      if (lineBased) const SmartQuotesPass(),
      const EmptyBlockPass(),
    ]);
  }

  final List<CleanupPass> passes;

  /// Runs every pass over [blocks]. Figure blocks never enter a pass (no
  /// pass knows them, and a text pass must not drop or merge a picture):
  /// the text runs between figures are cleaned one by one and the figures
  /// put back between them. Figures are a barrier — nothing merges across
  /// a picture, which is also how the page reads. Without figures this is
  /// exactly one run over the whole list.
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    if (!blocks.any((b) => b.isFigure)) return _runText(blocks, stats);
    final out = <RawBlock>[];
    var run = <RawBlock>[];
    for (final b in blocks) {
      if (b.isFigure) {
        if (run.isNotEmpty) out.addAll(_runText(run, stats));
        run = <RawBlock>[];
        out.add(b);
      } else {
        run.add(b);
      }
    }
    if (run.isNotEmpty) out.addAll(_runText(run, stats));
    return out;
  }

  List<RawBlock> _runText(List<RawBlock> blocks, CleanupStats stats) {
    var current = blocks;
    for (final pass in passes) {
      current = pass.run(current, stats);
    }
    return current;
  }
}
