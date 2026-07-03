import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Drops table-of-contents and index cruft: dot-leader lines
/// ("Chapter 3 .......... 42") and dense number columns that pollute the
/// reading stream. Conservative — only lines with an unmistakable leader
/// or an almost-all-digits shape are removed.
class TocJunkPass implements CleanupPass {
  const TocJunkPass();

  // "text .... 42"  or  "text . . . . 42"
  static final RegExp _dotLeader = RegExp(r'(\.\s?){4,}\s*\d+\s*$');
  // A line that is mostly digits / punctuation (index page lists).
  static final RegExp _mostlyNumeric = RegExp(r'^[\s\d.,;:–—\-]+$');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = <RawBlock>[];
    for (final b in blocks) {
      final text = b.text.trim();
      if (_dotLeader.hasMatch(text) ||
          (_mostlyNumeric.hasMatch(text) && text.length > 6)) {
        stats.tocLinesStripped++;
        continue;
      }
      result.add(b);
    }
    return result;
  }
}
