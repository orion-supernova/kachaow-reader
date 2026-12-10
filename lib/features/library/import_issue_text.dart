import '../../ingestion/extractors/extractor.dart';
import '../../l10n/app_localizations.dart';

/// The user-facing text for one coded import issue, in [l10n]'s language.
///
/// The switch is exhaustive on purpose: adding an [ImportIssueCode]
/// without wording here is a compile error, and
/// `test/import_issue_l10n_test.dart` checks every code renders in both
/// English and Turkish.
///
/// Parser details ([ImportIssue.detail]) are deliberately left out of
/// failures like "could not be opened" — a zip-library error means
/// nothing to a reader — and only appear where they're meaningful (the
/// file extension, the Palm type tag).
String localizeImportIssue(AppLocalizations l10n, ImportIssue issue) {
  final n = issue.count;
  return switch (issue.code) {
    ImportIssueCode.unsupportedFormat => l10n.impUnsupportedFormat(
      issue.detail ?? '',
    ),
    ImportIssueCode.fileUnreadable => l10n.impFileUnreadable,
    ImportIssueCode.noReadableText => l10n.impNoReadableText,
    ImportIssueCode.littleText => l10n.impLittleText,
    ImportIssueCode.importCancelled => l10n.impCancelled,
    ImportIssueCode.pdfScannedNoOcr => l10n.impPdfScannedNoOcr,
    ImportIssueCode.pdfPassword => l10n.impPdfPassword,
    ImportIssueCode.pdfDamaged => l10n.impPdfDamaged,
    ImportIssueCode.pdfUnreadable => l10n.impPdfUnreadable,
    ImportIssueCode.pdfNoPages => l10n.impPdfNoPages,
    ImportIssueCode.pdfRecovered => l10n.impPdfRecovered,
    ImportIssueCode.pdfOcrPages => l10n.impPdfOcrPages(n),
    ImportIssueCode.pdfOcrCapped => l10n.impPdfOcrCapped(n),
    ImportIssueCode.pdfImagePagesSkipped => l10n.impPdfImagePagesSkipped(n),
    ImportIssueCode.pdfScannedNothingRecognized =>
      l10n.impPdfScannedNothingRecognized,
    ImportIssueCode.pdfGarbledPages => l10n.impPdfGarbledPages(n),
    ImportIssueCode.pdfUnreadablePages => l10n.impPdfUnreadablePages(n),
    ImportIssueCode.notesMoved => l10n.impNotesMoved,
    ImportIssueCode.htmlNoText => l10n.impHtmlNoText,
    ImportIssueCode.epubOpenFailed => l10n.impEpubOpenFailed,
    ImportIssueCode.epubUnreadable => l10n.impEpubUnreadable,
    ImportIssueCode.epubNoText => l10n.impEpubNoText,
    ImportIssueCode.epubDrm => l10n.impEpubDrm,
    ImportIssueCode.epubFixedLayout => l10n.impEpubFixedLayout,
    ImportIssueCode.docxOpenFailed => l10n.impDocxOpenFailed,
    ImportIssueCode.notDocx => l10n.impNotDocx,
    ImportIssueCode.docxDamaged => l10n.impDocxDamaged,
    ImportIssueCode.odtOpenFailed => l10n.impOdtOpenFailed,
    ImportIssueCode.odtDamaged => l10n.impOdtDamaged,
    ImportIssueCode.notOdt => l10n.impNotOdt,
    ImportIssueCode.notRtf => l10n.impNotRtf,
    ImportIssueCode.noTextInDocument => l10n.impNoTextInDocument,
    ImportIssueCode.notFb2 => l10n.impNotFb2,
    ImportIssueCode.fb2NoText => l10n.impFb2NoText,
    ImportIssueCode.fb2ArchiveOpenFailed => l10n.impFb2ArchiveOpenFailed,
    ImportIssueCode.noFb2InArchive => l10n.impNoFb2InArchive,
    ImportIssueCode.fb2Damaged => l10n.impFb2Damaged,
    ImportIssueCode.palmUnsupported => l10n.impPalmUnsupported(
      issue.detail ?? '?',
    ),
    ImportIssueCode.kindleDrm => l10n.impKindleDrm,
    ImportIssueCode.ebookDrm => l10n.impEbookDrm,
    ImportIssueCode.kindleDamaged => l10n.impKindleDamaged,
    ImportIssueCode.noTextInBook => l10n.impNoTextInBook,
    ImportIssueCode.ebookTooShort => l10n.impEbookTooShort,
    ImportIssueCode.notKindle => l10n.impNotKindle,
    ImportIssueCode.mobiUnsupportedCompression =>
      l10n.impMobiUnsupportedCompression,
    // Saved before codes existed: all we have is the English text.
    ImportIssueCode.legacy => issue.detail ?? '',
  };
}

/// The toast text for an import that threw [error]: the localized issue
/// for a coded [ExtractionException], else the generic "Import failed: …"
/// with the raw error (unexpected failures should stay diagnosable).
String importErrorText(AppLocalizations l10n, Object error) {
  if (error is ExtractionException) {
    return localizeImportIssue(l10n, error.issue);
  }
  return l10n.importFailed.replaceAll('%s', '$error');
}
