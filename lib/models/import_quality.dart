import 'dart:convert';

import 'import_issue.dart';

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
    this.garbledCharsRemoved = 0,
    this.dropCapsRepaired = 0,
    this.headingsInferred = 0,
    this.pagesRecognized = 0,
    this.unreadablePages = 0,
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

  /// Unmappable characters dropped: "(cid:N)" placeholders, private-use
  /// glyph codes, replacement characters — fonts without a text map.
  final int garbledCharsRemoved;

  /// Oversized initial letters re-joined to the rest of their word.
  final int dropCapsRepaired;

  /// Headings recognised from layout or wording (not declared by the
  /// source's own structure).
  final int headingsInferred;

  /// Pages whose text came from on-device text recognition (OCR).
  final int pagesRecognized;

  /// Pages whose text could not be recovered reliably (garbled fonts
  /// with no working fallback). Non-zero means the import is degraded.
  final int unreadablePages;

  /// Caveats for the preview sheet, as codes the UI localizes (see
  /// [ImportIssueCode]).
  final List<ImportIssue> warnings;

  /// True when part of the book is known to be missing or garbled — the
  /// preview should present the import as low quality.
  bool get isDegraded => unreadablePages > 0;

  int get totalRepairs =>
      headerFooterLinesStripped +
      pageNumbersStripped +
      tocLinesStripped +
      footnoteMarkersStripped +
      hyphensRepaired +
      linesMerged +
      garbledCharsRemoved +
      dropCapsRepaired;

  ImportQuality copyWith({
    int? wordsRecovered,
    int? headerFooterLinesStripped,
    int? pageNumbersStripped,
    int? tocLinesStripped,
    int? footnoteMarkersStripped,
    int? hyphensRepaired,
    int? linesMerged,
    int? suspiciousBlocks,
    int? garbledCharsRemoved,
    int? dropCapsRepaired,
    int? headingsInferred,
    int? pagesRecognized,
    int? unreadablePages,
    List<ImportIssue>? warnings,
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
      garbledCharsRemoved: garbledCharsRemoved ?? this.garbledCharsRemoved,
      dropCapsRepaired: dropCapsRepaired ?? this.dropCapsRepaired,
      headingsInferred: headingsInferred ?? this.headingsInferred,
      pagesRecognized: pagesRecognized ?? this.pagesRecognized,
      unreadablePages: unreadablePages ?? this.unreadablePages,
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
    'garbledCharsRemoved': garbledCharsRemoved,
    'dropCapsRepaired': dropCapsRepaired,
    'headingsInferred': headingsInferred,
    'pagesRecognized': pagesRecognized,
    'unreadablePages': unreadablePages,
    'warnings': [for (final w in warnings) w.toJson()],
  };

  /// Missing keys (reports saved before a field existed) read as 0;
  /// warnings saved as plain English strings (before issue codes) read as
  /// [ImportIssueCode.legacy].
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
      garbledCharsRemoved: i(json['garbledCharsRemoved']),
      dropCapsRepaired: i(json['dropCapsRepaired']),
      headingsInferred: i(json['headingsInferred']),
      pagesRecognized: i(json['pagesRecognized']),
      unreadablePages: i(json['unreadablePages']),
      warnings: [
        for (final w in (json['warnings'] as List?) ?? const [])
          ImportIssue.fromJson(w),
      ],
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
