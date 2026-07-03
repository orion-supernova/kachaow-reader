import 'dart:convert';

/// Summary of what the cleanup pipeline did during import, shown to the
/// user before committing a book to the library so they can judge how well
/// a badly formatted source was recovered.
class ImportQuality {
  const ImportQuality({
    this.wordsRecovered = 0,
    this.headerFooterLinesStripped = 0,
    this.pageNumbersStripped = 0,
    this.tocLinesStripped = 0,
    this.footnoteMarkersStripped = 0,
    this.hyphensRepaired = 0,
    this.linesMerged = 0,
    this.suspiciousBlocks = 0,
    this.warnings = const [],
  });

  final int wordsRecovered;
  final int headerFooterLinesStripped;
  final int pageNumbersStripped;
  final int tocLinesStripped;
  final int footnoteMarkersStripped;
  final int hyphensRepaired;
  final int linesMerged;

  /// Blocks the pipeline kept but could not confidently classify.
  final int suspiciousBlocks;

  final List<String> warnings;

  int get totalRepairs =>
      headerFooterLinesStripped +
      pageNumbersStripped +
      tocLinesStripped +
      footnoteMarkersStripped +
      hyphensRepaired +
      linesMerged;

  ImportQuality copyWith({
    int? wordsRecovered,
    int? headerFooterLinesStripped,
    int? pageNumbersStripped,
    int? tocLinesStripped,
    int? footnoteMarkersStripped,
    int? hyphensRepaired,
    int? linesMerged,
    int? suspiciousBlocks,
    List<String>? warnings,
  }) {
    return ImportQuality(
      wordsRecovered: wordsRecovered ?? this.wordsRecovered,
      headerFooterLinesStripped:
          headerFooterLinesStripped ?? this.headerFooterLinesStripped,
      pageNumbersStripped: pageNumbersStripped ?? this.pageNumbersStripped,
      tocLinesStripped: tocLinesStripped ?? this.tocLinesStripped,
      footnoteMarkersStripped:
          footnoteMarkersStripped ?? this.footnoteMarkersStripped,
      hyphensRepaired: hyphensRepaired ?? this.hyphensRepaired,
      linesMerged: linesMerged ?? this.linesMerged,
      suspiciousBlocks: suspiciousBlocks ?? this.suspiciousBlocks,
      warnings: warnings ?? this.warnings,
    );
  }

  Map<String, Object?> toJson() => {
    'wordsRecovered': wordsRecovered,
    'headerFooterLinesStripped': headerFooterLinesStripped,
    'pageNumbersStripped': pageNumbersStripped,
    'tocLinesStripped': tocLinesStripped,
    'footnoteMarkersStripped': footnoteMarkersStripped,
    'hyphensRepaired': hyphensRepaired,
    'linesMerged': linesMerged,
    'suspiciousBlocks': suspiciousBlocks,
    'warnings': warnings,
  };

  factory ImportQuality.fromJson(Map<String, Object?> json) {
    int i(Object? v) => v is num ? v.toInt() : 0;
    return ImportQuality(
      wordsRecovered: i(json['wordsRecovered']),
      headerFooterLinesStripped: i(json['headerFooterLinesStripped']),
      pageNumbersStripped: i(json['pageNumbersStripped']),
      tocLinesStripped: i(json['tocLinesStripped']),
      footnoteMarkersStripped: i(json['footnoteMarkersStripped']),
      hyphensRepaired: i(json['hyphensRepaired']),
      linesMerged: i(json['linesMerged']),
      suspiciousBlocks: i(json['suspiciousBlocks']),
      warnings: (json['warnings'] as List?)?.cast<String>() ?? const [],
    );
  }

  String encode() => jsonEncode(toJson());

  factory ImportQuality.decode(String source) {
    try {
      return ImportQuality.fromJson(jsonDecode(source) as Map<String, Object?>);
    } catch (_) {
      return const ImportQuality();
    }
  }
}
