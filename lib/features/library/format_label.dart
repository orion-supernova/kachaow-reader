/// The short, human label for a book's stored format (its lowercase file
/// extension), as shown on library cards, generated covers and the book
/// detail eyebrow.
///
/// Variants of one format collapse to the name readers know it by —
/// `htm`/`xhtml` read as HTML, `markdown` as MD, Word templates and
/// macro documents as DOCX, OpenDocument templates and flat files as ODT,
/// zipped FictionBooks (`fbz`, `.fb2.zip`, stored as `zip`) as FB2 —
/// while Kindle formats keep their own names (MOBI, AZW, AZW3), since
/// that is what the file says. Anything unknown falls back to the
/// uppercased extension, so a future format still gets a sensible badge.
String formatLabel(String format) {
  final f = format.trim().toLowerCase();
  return switch (f) {
    'epub' => 'EPUB',
    'pdf' => 'PDF',
    'docx' || 'docm' || 'dotx' || 'dotm' => 'DOCX',
    'txt' => 'TXT',
    'md' || 'markdown' => 'MD',
    'html' || 'htm' || 'xhtml' => 'HTML',
    'rtf' => 'RTF',
    'odt' || 'ott' || 'fodt' => 'ODT',
    'fb2' || 'fbz' || 'zip' => 'FB2',
    'mobi' => 'MOBI',
    'azw' => 'AZW',
    'azw3' => 'AZW3',
    'prc' => 'PRC',
    'pdb' => 'PDB',
    _ => f.toUpperCase(),
  };
}
