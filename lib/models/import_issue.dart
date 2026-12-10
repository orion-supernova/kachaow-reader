/// Every user-facing problem or caveat the import engine can report, as a
/// stable code the UI translates.
///
/// The ingestion code runs in isolates and has no `BuildContext`, so it
/// can't localize anything itself. Instead each failure ([ImportIssue]
/// carried by an `ExtractionException`) and each preview-sheet caveat
/// (`ImportQuality.warnings`) names one of these codes plus its arguments;
/// the import flow maps the code to an `imp…` string in the user's
/// language. [ImportIssue.message] keeps the original English wording for
/// logs and tests.
///
/// Adding a value: give it an English message in [ImportIssue.message],
/// and the compiler will point at the UI's exhaustive switch
/// (`localizeImportIssue`) that needs the EN+TR strings.
enum ImportIssueCode {
  // --- any format -------------------------------------------------------
  /// The file extension has no registered extractor. Detail: extension.
  unsupportedFormat,

  /// The picked file's bytes couldn't be read from disk.
  fileUnreadable,

  /// Cleanup left no words at all.
  noReadableText,

  /// Warning: under ~40 words survived cleanup.
  littleText,

  /// The user cancelled a long-running import.
  importCancelled,

  // --- PDF ---------------------------------------------------------------
  /// Image-only pages and no on-device text recognition.
  pdfScannedNoOcr,

  /// Password-protected / encrypted PDF.
  pdfPassword,

  /// Neither PDF engine could open the file.
  pdfDamaged,

  /// The PDF failed for a reason neither engine could name.
  pdfUnreadable,

  /// A PDF with zero pages.
  pdfNoPages,

  /// Warning: the primary parser failed; read by the lenient engine.
  pdfRecovered,

  /// Warning: [ImportIssue.count] pages were OCR'd.
  pdfOcrPages,

  /// Warning: OCR stopped after the first [ImportIssue.count] pages.
  pdfOcrCapped,

  /// Warning: [ImportIssue.count] image pages skipped (no OCR available).
  pdfImagePagesSkipped,

  /// A scanned PDF where OCR found no text on any page.
  pdfScannedNothingRecognized,

  /// Warning: [ImportIssue.count] pages use fonts with no text map.
  pdfGarbledPages,

  /// Warning: [ImportIssue.count] damaged pages could not be read at all.
  pdfUnreadablePages,

  /// Warning: footnotes / margin notes / captions moved to section ends.
  notesMoved,

  // --- HTML --------------------------------------------------------------
  /// An HTML page with no readable text.
  htmlNoText,

  // --- EPUB --------------------------------------------------------------
  /// Not a zip / not an EPUB.
  epubOpenFailed,

  /// Package document missing or broken.
  epubUnreadable,

  /// An EPUB whose spine has no text (image-only).
  epubNoText,

  /// An EPUB with DRM-encrypted content.
  epubDrm,

  /// Warning: fixed-layout EPUB stitched from scattered text fragments.
  epubFixedLayout,

  // --- DOCX --------------------------------------------------------------
  /// Not a zip archive. Detail: the parser's error.
  docxOpenFailed,

  /// No main document part.
  notDocx,

  /// The main document XML is malformed.
  docxDamaged,

  // --- ODT ---------------------------------------------------------------
  /// Not a zip archive. Detail: the parser's error.
  odtOpenFailed,

  /// A content / styles part (or the flat file) is malformed XML.
  odtDamaged,

  /// No content.xml: not an OpenDocument text.
  notOdt,

  // --- RTF ---------------------------------------------------------------
  /// Missing the `{\rtf` signature.
  notRtf,

  /// DOCX, ODT or RTF parsed fine but held no text.
  noTextInDocument,

  // --- FB2 ---------------------------------------------------------------
  /// The XML root isn't `<FictionBook>`.
  notFb2,

  /// An FB2 with no body text.
  fb2NoText,

  /// The .zip/.fbz couldn't be opened. Detail: the parser's error.
  fb2ArchiveOpenFailed,

  /// The archive holds no FB2 file.
  noFb2InArchive,

  /// The FB2 XML is malformed. Detail: the parser's error.
  fb2Damaged,

  // --- MOBI / AZW / PalmDOC ------------------------------------------------
  /// A Palm database of a type we don't read. Detail: the 4-char type.
  palmUnsupported,

  /// A Kindle (MOBI/AZW) book with DRM.
  kindleDrm,

  /// A PalmDOC-style e-book with DRM.
  ebookDrm,

  /// A Kindle book whose records are corrupt. Detail: the parser's error.
  kindleDamaged,

  /// A Kindle/Palm book with no text records.
  noTextInBook,

  /// Shorter than a Palm database header.
  ebookTooShort,

  /// Header looks nothing like a Palm database.
  notKindle,

  /// A compression scheme other than none / PalmDOC / HUFF/CDIC.
  mobiUnsupportedCompression,

  // --- persistence ---------------------------------------------------------
  /// A free-text warning saved by an older build, before codes existed.
  /// [ImportIssue.detail] holds the text; it is shown verbatim.
  legacy,
}

/// One coded import problem or caveat, with its arguments.
///
/// Plain data (an enum, an int, a string) so it crosses isolate
/// boundaries and round-trips through the stored quality report.
class ImportIssue {
  const ImportIssue(this.code, {this.count = 0, this.detail});

  /// What happened.
  final ImportIssueCode code;

  /// The number the message talks about (pages recognized, pages
  /// skipped, …); 0 when the code takes no count.
  final int count;

  /// Extra context for logs: a file extension, a Palm type tag or a
  /// parser error. The UI only shows it where it means something to a
  /// reader ([ImportIssueCode.unsupportedFormat],
  /// [ImportIssueCode.palmUnsupported], [ImportIssueCode.legacy]).
  final String? detail;

  /// The English wording — what the app showed before localization, kept
  /// verbatim for logs and tests. Not for display: the UI localizes
  /// [code] instead.
  String get message {
    final d = detail;
    final n = count;
    return switch (code) {
      ImportIssueCode.unsupportedFormat => 'Unsupported file type ".$d"',
      ImportIssueCode.fileUnreadable => 'Could not read the selected file.',
      ImportIssueCode.noReadableText =>
        'No readable text could be recovered from this file. '
            'If it is a scanned PDF, it contains images rather than text.',
      ImportIssueCode.littleText =>
        'Very little text was recovered — '
            'the file may be mostly images or unsupported layout.',
      ImportIssueCode.importCancelled => 'Import cancelled.',
      ImportIssueCode.pdfScannedNoOcr =>
        'This PDF is scanned images (no selectable text), and text '
            'recognition isn’t available on this device.',
      ImportIssueCode.pdfPassword =>
        'This PDF is password-protected. Remove the password (for example '
            'by printing it to a new PDF) and import it again.',
      ImportIssueCode.pdfDamaged =>
        'This PDF could not be opened — the file looks damaged.',
      ImportIssueCode.pdfUnreadable => 'Unreadable PDF.',
      ImportIssueCode.pdfNoPages => 'This PDF has no pages.',
      ImportIssueCode.pdfRecovered =>
        'The file is damaged; it was read in recovery mode.',
      ImportIssueCode.pdfOcrPages =>
        '$n page(s) were read with text recognition; '
            'expect occasional misread words.',
      ImportIssueCode.pdfOcrCapped =>
        'Only the first $n scanned pages were recognized.',
      ImportIssueCode.pdfImagePagesSkipped =>
        '$n pages are images; text recognition '
            'isn’t available on this device, so they were skipped.',
      ImportIssueCode.pdfScannedNothingRecognized =>
        'This PDF is scanned images, and no text could be recognized '
            'in them.',
      ImportIssueCode.pdfGarbledPages =>
        n == 1
            ? '1 page uses a font without a text map; its text may be '
                  'garbled or missing.'
            : '$n pages use fonts without a text map; '
                  'their text may be garbled or missing.',
      ImportIssueCode.pdfUnreadablePages =>
        '$n damaged page(s) could not be read.',
      ImportIssueCode.notesMoved =>
        'Footnotes, margin notes and captions were moved to the end of '
            'their section.',
      ImportIssueCode.htmlNoText => 'This page has no readable text.',
      ImportIssueCode.epubOpenFailed =>
        'This EPUB could not be opened. The file may be damaged or not '
            'actually an EPUB.',
      ImportIssueCode.epubUnreadable =>
        'This EPUB could not be read. It may be corrupt, empty, or use an '
            'unsupported structure.',
      ImportIssueCode.epubNoText =>
        'This EPUB has no readable text. It may contain only images.',
      ImportIssueCode.epubDrm =>
        'This EPUB is DRM-protected and cannot be imported.',
      ImportIssueCode.epubFixedLayout =>
        'This is a fixed-layout book whose text is stored in scattered '
            'pieces; some words or line breaks may be out of place.',
      ImportIssueCode.docxOpenFailed => 'This DOCX could not be opened. ($d)',
      ImportIssueCode.notDocx =>
        'This file is not a valid Word document (no document.xml).',
      ImportIssueCode.docxDamaged =>
        'This Word document is damaged and could not be read.',
      ImportIssueCode.odtOpenFailed =>
        'This document could not be opened. ($d)',
      ImportIssueCode.odtDamaged =>
        'This document is damaged and could not be read.',
      ImportIssueCode.notOdt =>
        'This file is not a valid OpenDocument text (no content.xml).',
      ImportIssueCode.notRtf => 'This file is not a valid RTF document.',
      ImportIssueCode.noTextInDocument =>
        'No readable text was found in this document.',
      ImportIssueCode.notFb2 =>
        'This file is not a FictionBook (FB2) document.',
      ImportIssueCode.fb2NoText =>
        'No readable text was found in this FB2 book.',
      ImportIssueCode.fb2ArchiveOpenFailed =>
        'This archive could not be opened. ($d)',
      ImportIssueCode.noFb2InArchive =>
        'This archive does not contain a FictionBook (FB2) book.',
      ImportIssueCode.fb2Damaged =>
        'This FB2 book is damaged and could not be read. ($d)',
      ImportIssueCode.palmUnsupported =>
        'This Palm e-book format ($d) is not supported.',
      ImportIssueCode.kindleDrm =>
        'This Kindle book is DRM-protected and cannot be imported.',
      ImportIssueCode.ebookDrm =>
        'This e-book is DRM-protected and cannot be imported.',
      ImportIssueCode.kindleDamaged =>
        'This Kindle book is damaged and could not be read. ($d)',
      ImportIssueCode.noTextInBook =>
        'No readable text was found in this book.',
      ImportIssueCode.ebookTooShort =>
        'This file is too short to be an e-book.',
      ImportIssueCode.notKindle =>
        'This file is not a valid Kindle/Palm e-book.',
      ImportIssueCode.mobiUnsupportedCompression =>
        'This MOBI uses an unsupported compression.',
      ImportIssueCode.legacy => d ?? '',
    };
  }

  Map<String, Object?> toJson() => {
    'code': code.name,
    if (count != 0) 'count': count,
    if (detail != null) 'detail': detail,
  };

  /// Reads a stored issue. Accepts the pre-code format too — a bare
  /// English string — as [ImportIssueCode.legacy]; an unknown code name
  /// (saved by a newer build) degrades to its English message if one was
  /// stored, else to an empty legacy issue.
  factory ImportIssue.fromJson(Object? json) {
    if (json is String) {
      return ImportIssue(ImportIssueCode.legacy, detail: json);
    }
    if (json is Map) {
      final name = json['code'];
      final count = json['count'];
      final detail = json['detail'];
      final code = ImportIssueCode.values
          .where((c) => c.name == name)
          .firstOrNull;
      return ImportIssue(
        code ?? ImportIssueCode.legacy,
        count: count is num ? count.toInt() : 0,
        detail: detail is String ? detail : null,
      );
    }
    return const ImportIssue(ImportIssueCode.legacy);
  }

  @override
  bool operator ==(Object other) =>
      other is ImportIssue &&
      other.code == code &&
      other.count == count &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(code, count, detail);

  /// The English [message], so `warnings.join()` in logs and tests reads
  /// as it always did.
  @override
  String toString() => message;
}
