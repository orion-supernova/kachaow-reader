# Starter books: sources and licences

The starter books bundled with Ka-Chaow Reader, offered from the empty
library and the Free classics screen ("Add a sample book"). Nothing is added
to a library unless the reader taps it. Both are public domain works.
Downloaded on 2026-12-11 from the official sources listed below.

## Children's Stories, by Oscar Wilde (English)

- File: `oscar-wilde_childrens-stories.epub` (about 230 KB)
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
- Cover: our own typographic cover (`epub/images/cover.png`, 600×900,
  about 14 KB): title and author in EB Garamond (SIL Open Font Licence,
  bundled in `assets/fonts/`) on a plain navy ground with a gold frame and
  star. Made with a short Pillow script on 2026-12-11. It replaces
  Standard Ebooks' cover painting (Klimt's *Pallas Athene*), which we
  dropped because it includes a small nude figure.
- Our changes (allowed by CC0): the new cover above; the painter credit
  was removed from `content.opf` and the colophon's cover sentence was
  reworded to match; the EPUB was repacked. The text is unchanged.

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

- English: Project Gutenberg. Gutenberg's robots.txt disallows
  `/ebooks/search`, so the app never calls it. Browsing shows a built-in
  list of well-loved books (no request). The first English search
  downloads Gutenberg's offline catalog,
  https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv.gz (the
  gzipped copy of the `pg_catalog.csv` linked from
  https://www.gutenberg.org/ebooks/offline_catalogs.html; the plain CSV is
  the fallback), keeps it in the app's cache directory, refreshes it at
  most once a week and searches it on the device. Before downloading a
  book, the app reads its per-book feed (`/ebooks/<n>.opds`) and refuses
  anything whose rights line isn't "Public domain in the USA"; the file
  itself comes from Gutenberg's official file URL. The screen says that
  Gutenberg's status is for the USA and asks readers elsewhere to check
  their local law.
- Turkish: Vikikaynak via the MediaWiki API, limited to curated
  categories of anonymous folk literature and authors who died at least
  70 years ago (Ömer Seyfettin, Dede Korkut, folk tales, Tevfik Fikret,
  Ahmet Haşim, Mehmet Âkif Ersoy, Orhan Veli Kanık). Downloads are
  converted to Markdown and end with a "Kaynak" attribution to Vikikaynak
  (with the page URL for single stories).
- Both: requests are made only when the reader searches or taps a book
  (no crawling or prefetching); Vikikaynak listings are cached for 24
  hours in memory and on disk; every request carries the generic
  `KaChaowReader/1.0 (+https://walhallaa.com)` User-Agent and nothing
  personal.
- Standard Ebooks' OPDS feed now requires a Patrons Circle login, so the
  app does not query it.
