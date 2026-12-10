import '../../models/import_issue.dart';
import '../../models/import_quality.dart';
import '../extractors/raw_block.dart';

/// Mutable counters shared by all passes in one pipeline run; folded into
/// the final [ImportQuality] report.
class CleanupStats {
  int headerFooterLinesStripped = 0;
  int pageNumbersStripped = 0;
  int tocLinesStripped = 0;
  int footnoteMarkersStripped = 0;
  int hyphensRepaired = 0;
  int linesMerged = 0;
  int suspiciousBlocks = 0;
  int garbledCharsRemoved = 0;
  int dropCapsRepaired = 0;
  int headingsInferred = 0;
  int pagesRecognized = 0;
  int unreadablePages = 0;
  final List<ImportIssue> warnings = [];

  ImportQuality toQuality({required int wordsRecovered}) => ImportQuality(
    wordsRecovered: wordsRecovered,
    headerFooterLinesStripped: headerFooterLinesStripped,
    pageNumbersStripped: pageNumbersStripped,
    tocLinesStripped: tocLinesStripped,
    footnoteMarkersStripped: footnoteMarkersStripped,
    hyphensRepaired: hyphensRepaired,
    linesMerged: linesMerged,
    suspiciousBlocks: suspiciousBlocks,
    garbledCharsRemoved: garbledCharsRemoved,
    dropCapsRepaired: dropCapsRepaired,
    headingsInferred: headingsInferred,
    pagesRecognized: pagesRecognized,
    unreadablePages: unreadablePages,
    warnings: List.unmodifiable(warnings),
  );
}

/// One ordered stage of the cleanup pipeline. Passes are pure functions
/// over the block list; passes that need layout metadata no-op when the
/// blocks carry none.
// ignore: one_member_abstracts
abstract interface class CleanupPass {
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats);
}
