# Starter books: sources and licences

The starter books bundled with Ka-Chaow Reader, offered from the empty
library and the Free classics screen ("Add a sample book"). Nothing is added
to a library unless the reader taps it. Both are public domain works.
Downloaded on 2026-12-11 from the official sources listed below.

## Children's Stories, by Oscar Wilde (English)

- File: `oscar-wilde_childrens-stories.epub` (about 270 KB)
- Source: Standard Ebooks,
  https://standardebooks.org/ebooks/oscar-wilde/childrens-stories
  (EPUB "compatible" download, revision of 2026-12-08; original download
  SHA-256 `fd5e2fcfcc4dc2d28717f1d9026521912410c6754d79c4f07bc278e51da95d4f`).
- Author: Oscar Wilde (1854–1900). The text is in the public domain.
- Licence: Standard Ebooks releases its editions under the
  CC0 1.0 Universal Public Domain Dedication
  (https://creativecommons.org/publicdomain/zero/1.0/). The book keeps its
  own "Uncopyright" and colophon pages, which credit the transcriptions
  (Project Gutenberg) and page scans (Internet Archive).
- Cover art: *Pallas Athene* by Gustav Klimt (1898), public domain, as
  chosen by Standard Ebooks.
- Our changes (allowed by CC0): the cover image was scaled from 1400×2100
  to 600×900 and recompressed, and the EPUB was repacked, to keep the app
  small. The text is unchanged.

## Kaşağı ve Başka Hikâyeler, by Ömer Seyfettin (Turkish)

- File: `omer-seyfettin_kasagi-ve-baska-hikayeler.md` (about 73 KB)
- Author: Ömer Seyfettin (1884–1920). He died more than 70 years ago, so
  under Turkish law (FSEK art. 27) and in the EU his works are in the
  public domain.
- Source: Turkish Wikisource (Vikikaynak), fetched through the official
  MediaWiki API (`action=query&prop=revisions`), revisions:
  - Kaşağı, https://tr.wikisource.org/wiki/Ka%C5%9Fa%C4%9F%C4%B1 (rev 172873)
  - Falaka, https://tr.wikisource.org/wiki/Falaka (rev 170798)
  - Pembe İncili Kaftan, https://tr.wikisource.org/wiki/Pembe_%C4%B0ncili_Kaftan (rev 173155)
  - Topuz, https://tr.wikisource.org/wiki/Topuz (rev 166553)
  - Kurbağa Duası, https://tr.wikisource.org/wiki/Kurba%C4%9Fa_Duas%C4%B1 (rev 155658)
  - Yüksek Ökçeler, https://tr.wikisource.org/wiki/Y%C3%BCksek_%C3%96k%C3%A7eler (rev 153284)
- Licence: the stories themselves are public domain. Wikisource offers its
  own pages under CC BY-SA; to be safe we treat the transcription as such:
  the book ends with an attribution to Vikikaynak and its volunteers, and
  this file (only this file) may be reused under CC BY-SA 4.0.
- Our changes: Wikisource templates (page header, Ottoman-script title,
  footnote and bibliography boxes, categories) and editors' footnotes were
  removed, wiki markup was turned into Markdown, and a short Turkish
  introduction and the "Bu kitap hakkında" attribution were added. The
  story text is unchanged. Built once with a script; the bundled copy is
  never re-fetched.
- Note: the Latin-script text on Vikikaynak is a transcription of stories
  first printed in Ottoman script (first-publication details are kept after
  each story where Vikikaynak gives them).

## Also bundled (onboarding)

`assets/onboarding/sample_en.md` and `sample_tr.md`: five Aesop fables
(public domain), retold for Ka-Chaow Reader by its authors.

## Free classics catalog (downloaded on demand, not bundled)

- English: Project Gutenberg's official OPDS feeds
  (https://www.gutenberg.org/ebooks.opds/). Before downloading, the app
  reads the book's rights line and refuses anything not marked "Public
  domain in the USA"; the screen tells readers outside the USA to check
  their local law before sharing.
- Turkish: Vikikaynak via the MediaWiki API, limited to five curated
  categories of public-domain authors (Ömer Seyfettin, Dede Korkut,
  folk tales, Tevfik Fikret, Ahmet Haşim). Downloads are converted to
  Markdown and end with a "Kaynak" attribution to Vikikaynak (with the page
  URL for single stories).
- Both: requests are made only when the screen opens, the reader searches
  or taps a book (no crawling or prefetching); listings are cached for 24
  hours in memory and on disk; every request carries the generic
  `KaChaowReader/1.0 (+https://walhallaa.com)` User-Agent and nothing
  personal.
- Standard Ebooks' OPDS feed now requires a Patrons Circle login, so the
  app does not query it.
