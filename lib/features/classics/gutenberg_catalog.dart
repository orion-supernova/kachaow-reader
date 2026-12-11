import 'dart:io' show File, gzip;
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'catalog_models.dart';
import 'gutenberg_opds.dart';

/// Project Gutenberg's offline catalog (the weekly CSV export listed on
/// gutenberg.org/ebooks/offline_catalogs.html), searched on the device.
///
/// Gutenberg's robots.txt forbids `/ebooks/search`, and its catalog page
/// asks automated tools to use these files instead of crawling. So the
/// app downloads the CSV at most once a week and searches it locally.
///
/// The CSV has no rights column, so listings include every English text;
/// the download checks the book's own rights line (Gutenberg's "Public
/// domain in the USA.") and refuses anything else (see
/// `GutenbergOpds.isPublicDomain`).
abstract final class GutenbergCatalog {
  /// The gzipped CSV (about 5 MB). Same file as [csvUrl], compressed.
  static final Uri csvGzUrl = Uri.https(
    GutenbergOpds.host,
    '/cache/epub/feeds/pg_catalog.csv.gz',
  );

  /// The plain CSV the catalog page links to (about 20 MB), used only if
  /// the gzipped copy is ever missing.
  static final Uri csvUrl = Uri.https(
    GutenbergOpds.host,
    '/cache/epub/feeds/pg_catalog.csv',
  );

  /// How often the local copy is refreshed (Gutenberg rebuilds it weekly).
  static const Duration refreshEvery = Duration(days: 7);

  /// Parses the catalog (raw CSV or gzipped bytes) into the books of
  /// [language]. Pure and synchronous: call it through
  /// [parseFileInBackground] for the real 80,000-row file.
  static List<GutenbergEntry> parse(
    Uint8List bytes, {
    required String language,
  }) {
    final raw = _isGzip(bytes) ? gzip.decode(bytes) : bytes;
    final text = utf8.decode(raw, allowMalformed: true);
    final out = <GutenbergEntry>[];
    var header = true;
    var iNumber = 0, iType = 1, iTitle = 3, iLanguage = 4, iAuthors = 5;
    for (final row in _CsvRows(text)) {
      if (header) {
        header = false;
        iNumber = row.indexOf('Text#');
        iType = row.indexOf('Type');
        iTitle = row.indexOf('Title');
        iLanguage = row.indexOf('Language');
        iAuthors = row.indexOf('Authors');
        if ([iNumber, iType, iTitle, iLanguage, iAuthors].contains(-1)) {
          return const [];
        }
        continue;
      }
      if (row.length <= iAuthors ||
          row.length <= iTitle ||
          row.length <= iLanguage) {
        continue;
      }
      if (row[iType] != 'Text') continue;
      if (!row[iLanguage].split(';').any((l) => l.trim() == language)) {
        continue;
      }
      final number = row[iNumber].trim();
      if (number.isEmpty || int.tryParse(number) == null) continue;
      final people = GutenbergPerson.parseAll(row[iAuthors]);
      final title = cleanTitle(row[iTitle]);
      if (title.isEmpty) continue;
      out.add(
        GutenbergEntry(
          number: number,
          title: title,
          author: displayAuthors(people),
        ),
      );
    }
    return out;
  }

  /// Reads and parses the catalog file at [path] on a background isolate
  /// (the 5 MB file never crosses to the UI isolate).
  static Future<List<GutenbergEntry>> parseFileInBackground(
    String path, {
    required String language,
  }) =>
      compute(_parseFileJob, (path, language), debugLabel: 'gutenberg catalog');

  static List<GutenbergEntry> _parseFileJob((String, String) job) =>
      parse(File(job.$1).readAsBytesSync(), language: job.$2);

  /// Whether [bytes] look like a usable catalog (gzip, or a CSV header).
  static bool looksLikeCatalog(Uint8List bytes) =>
      _isGzip(bytes) ||
      (bytes.length > 5 &&
          ascii.decode(bytes.sublist(0, 5), allowInvalid: true) == 'Text#');

  static bool _isGzip(Uint8List b) =>
      b.length > 2 && b[0] == 0x1f && b[1] == 0x8b;

  /// The first line of a catalog title ("Title\r\nSubtitle" → "Title"),
  /// with whitespace collapsed.
  static String cleanTitle(String raw) =>
      raw.split(RegExp(r'[\r\n]')).first.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// "Charles Dickens", or "Jacob Grimm & Wilhelm Grimm": the people with
  /// no role (the authors); translators and illustrators are left out
  /// unless nobody else is named.
  static String displayAuthors(List<GutenbergPerson> people) {
    final main = people.where((p) => p.role == null).toList();
    final shown = (main.isEmpty ? people.take(1) : main.take(2)).toList();
    return shown.map((p) => p.displayName).join(' & ');
  }

  /// Books in [index] matching [query] (every word, in the title or the
  /// author, ignoring case and accents). Titles that start with the query
  /// come first, then title matches, then author matches; books on
  /// [popular] lead within each group.
  static List<GutenbergEntry> search(
    List<GutenbergEntry> index,
    String query, {
    Set<String> popular = const {},
    int limit = 60,
  }) {
    final q = fold(query.trim());
    final words = q.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final hits = <(int, int, GutenbergEntry)>[];
    for (final e in index) {
      final title = e.foldedTitle;
      final hay = e.foldedHaystack;
      if (!words.every(hay.contains)) continue;
      final rank = title.startsWith(q)
          ? 0
          : words.every(title.contains)
          ? 1
          : 2;
      hits.add((rank * 2 + (popular.contains(e.number) ? 0 : 1), e.order, e));
    }
    hits.sort((a, b) {
      final r = a.$1.compareTo(b.$1);
      return r != 0 ? r : a.$2.compareTo(b.$2);
    });
    return [for (final h in hits.take(limit)) h.$3];
  }

  /// Lowercase, accents removed, punctuation turned into spaces.
  static String fold(String s) {
    final b = StringBuffer();
    var space = false;
    for (final r in s.toLowerCase().runes) {
      final c = _fold[r] ?? String.fromCharCode(r);
      // A digit, a cased letter, or any script without case (CJK…).
      final isWord =
          (r >= 0x30 && r <= 0x39) ||
          c.toUpperCase() != c.toLowerCase() ||
          r >= 0x2e80;
      if (c == "'") continue; // "Alice's" → "alices" (a query of "alice" hits).
      if (isWord) {
        b.write(c);
        space = false;
      } else if (!space) {
        b.write(' ');
        space = true;
      }
    }
    return b.toString().trim();
  }

  static final Map<int, String> _fold = {
    for (final (from, to) in const [
      ('àáâãäåāă', 'a'),
      ('çćč', 'c'),
      ('ďđ', 'd'),
      ('èéêëēėęě', 'e'),
      ('ğ', 'g'),
      ('ìíîïīı', 'i'),
      ('ñńň', 'n'),
      ('òóôõöøō', 'o'),
      ('řŕ', 'r'),
      ('śšşș', 's'),
      ('ťţț', 't'),
      ('ùúûüūů', 'u'),
      ('ýÿ', 'y'),
      ('źżž', 'z'),
      ('æ', 'ae'),
      ('œ', 'oe'),
      ('ß', 'ss'),
      ('’‘', "'"),
    ])
      for (final r in from.runes) r: to,
  };
}

/// One person in a catalog Authors field, e.g.
/// "Garnett, Constance, 1861-1946 [Translator]".
@immutable
class GutenbergPerson {
  const GutenbergPerson({
    required this.name,
    required this.deathYear,
    this.role,
  });

  /// "Garnett, Constance" (catalog order).
  final String name;

  /// Negative for BCE; null when unknown or still living.
  final int? deathYear;

  /// "Translator", "Illustrator"…; null for an author.
  final String? role;

  static final RegExp _role = RegExp(r'\s*\[([^\]]+)\]\s*$');
  static final RegExp _active = RegExp(
    r'^active\s+(\d+)(?:st|nd|rd|th)\s+century(?:\s*-\s*(\d+)(?:st|nd|rd|th)\s+century)?$',
  );

  /// Splits a whole Authors field ("A; B [Illustrator]").
  static List<GutenbergPerson> parseAll(String field) => [
    for (final part in field.split(';'))
      if (part.trim().isNotEmpty) parse(part.trim()),
  ];

  static GutenbergPerson parse(String raw) {
    var s = raw.trim();
    String? role;
    final m = _role.firstMatch(s);
    if (m != null) {
      role = m.group(1)!.trim();
      s = s.substring(0, m.start).trim();
    }
    final parts = s.split(', ');
    int? death;
    var nameParts = parts;
    if (parts.length > 1) {
      final dates = parts.last.trim();
      final parsed = _deathYear(dates);
      if (parsed.$1) {
        death = parsed.$2;
        nameParts = parts.sublist(0, parts.length - 1);
      }
    }
    return GutenbergPerson(
      name: nameParts.join(', '),
      deathYear: death,
      role: role,
    );
  }

  /// (is this a dates part, the death year if it gives one).
  static (bool, int?) _deathYear(String dates) {
    final century = _active.firstMatch(dates);
    if (century != null) {
      // Someone active in the Nth century died by the end of the next.
      final n = int.parse(century.group(2) ?? century.group(1)!);
      return (true, n * 100 + 100);
    }
    if (dates.startsWith('active')) {
      // "active 1909-1917": we know when they wrote, not when they died
      // (B.C. dates are the one safe case).
      return (true, dates.contains('B.C') ? 0 : null);
    }
    final i = dates.lastIndexOf('-');
    if (i < 0) {
      // "1066 BCE" alone, or no digits at all (not a dates part).
      if (!dates.contains(RegExp(r'\d'))) return (false, null);
      return (true, null);
    }
    final birth = dates.substring(0, i).trim();
    final died = dates.substring(i + 1).trim();
    if (!RegExp(r'^\d*\??( BCE)?$').hasMatch(birth) ||
        !RegExp(r'^(\d+\??( BCE)?)?$').hasMatch(died)) {
      return (false, null);
    }
    if (died.isEmpty) return (true, null); // "1957-": living (or unknown).
    final year = int.parse(RegExp(r'\d+').firstMatch(died)!.group(0)!);
    return (true, died.contains('BCE') ? -year : year);
  }

  /// "Constance Garnett", "F. Scott Fitzgerald", "O. Henry",
  /// "Pliny the Elder", "Marcus Aurelius".
  String get displayName {
    final parts = name
        .split(', ')
        .map((p) => p.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) return parts.firstOrNull ?? name;
    final last = parts[0];
    final first = parts[1];
    if (first.isNotEmpty && first[0] == first[0].toLowerCase()) {
      return '$last $first'; // "Pliny, the Elder", "Chrétien, de Troyes"
    }
    if (_titles.contains(first.split(' ').first)) return last;
    final suffix = parts.length > 2 && _suffixes.contains(parts[2])
        ? ' ${parts[2]}'
        : '';
    return '$first $last$suffix';
  }

  static const _titles = {
    'Emperor',
    'King',
    'Queen',
    'Saint',
    'Pope',
    'Bishop',
    'Archbishop',
    'Cardinal',
    'Duke',
    'Duchess',
    'Earl',
    'Baron',
    'Prince',
    'Princess',
  };
  static const _suffixes = {'Jr.', 'Sr.', 'Jr', 'Sr'};
}

/// One searchable book from the offline catalog.
@immutable
class GutenbergEntry {
  GutenbergEntry({
    required this.number,
    required this.title,
    required this.author,
  }) : order = int.tryParse(number) ?? 1 << 30,
       foldedTitle = GutenbergCatalog.fold(title),
       foldedHaystack = GutenbergCatalog.fold('$title $author');

  /// The ebook number ("1342").
  final String number;
  final String title;
  final String author;

  /// Numeric [number], for a stable sort.
  final int order;
  final String foldedTitle;
  final String foldedHaystack;

  CatalogBook asBook(CatalogLanguage language) => CatalogBook(
    source: CatalogSource.gutenberg,
    key: number,
    title: title,
    author: author,
    language: language,
    coverUrl: GutenbergOpds.cover(number),
  );
}

/// A minimal RFC 4180 reader: quoted fields may hold commas, doubled
/// quotes and line breaks. Rows are produced lazily.
class _CsvRows extends Iterable<List<String>> {
  _CsvRows(this.text);

  final String text;

  @override
  Iterator<List<String>> get iterator => _CsvIterator(text);
}

class _CsvIterator implements Iterator<List<String>> {
  _CsvIterator(this.text);

  final String text;
  int _i = 0;
  List<String> _row = const [];

  static const int _quote = 0x22, _comma = 0x2c, _cr = 0x0d, _lf = 0x0a;

  @override
  List<String> get current => _row;

  @override
  bool moveNext() {
    final n = text.length;
    if (_i >= n) return false;
    final row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    var start = _i;
    while (_i < n) {
      final c = text.codeUnitAt(_i);
      if (quoted) {
        if (c == _quote) {
          if (_i + 1 < n && text.codeUnitAt(_i + 1) == _quote) {
            field.write(text.substring(start, _i + 1));
            _i += 2;
            start = _i;
            continue;
          }
          field.write(text.substring(start, _i));
          quoted = false;
          _i++;
          start = _i;
          continue;
        }
        _i++;
        continue;
      }
      if (c == _quote) {
        field.write(text.substring(start, _i));
        quoted = true;
        _i++;
        start = _i;
      } else if (c == _comma) {
        field.write(text.substring(start, _i));
        row.add(field.toString());
        field.clear();
        _i++;
        start = _i;
      } else if (c == _cr || c == _lf) {
        field.write(text.substring(start, _i));
        row.add(field.toString());
        if (c == _cr && _i + 1 < n && text.codeUnitAt(_i + 1) == _lf) _i++;
        _i++;
        _row = row;
        return true;
      } else {
        _i++;
      }
    }
    field.write(text.substring(start, _i));
    row.add(field.toString());
    _row = row;
    return true;
  }
}

/// What English browse shows before any search: well-loved books from
/// Gutenberg's "Top 100" list, as the catalog describes them (number,
/// title, Authors field), shown with no request at all.
const kGutenbergPopular = <(String, String, String)>[
  ('1342', 'Pride and Prejudice', 'Austen, Jane, 1775-1817'),
  (
    '84',
    'Frankenstein; or, The modern Prometheus',
    'Shelley, Mary Wollstonecraft, 1797-1851',
  ),
  ('2701', 'Moby Dick; Or, The Whale', 'Melville, Herman, 1819-1891'),
  ('11', "Alice's Adventures in Wonderland", 'Carroll, Lewis, 1832-1898'),
  (
    '1661',
    'The Adventures of Sherlock Holmes',
    'Doyle, Arthur Conan, 1859-1930',
  ),
  ('345', 'Dracula', 'Stoker, Bram, 1847-1912'),
  (
    '46',
    'A Christmas Carol in Prose; Being a Ghost Story of Christmas',
    'Dickens, Charles, 1812-1870; Leech, John, 1817-1864 [Illustrator]',
  ),
  ('98', 'A Tale of Two Cities', 'Dickens, Charles, 1812-1870'),
  ('174', 'The Picture of Dorian Gray', 'Wilde, Oscar, 1854-1900'),
  (
    '64317',
    'The Great Gatsby',
    'Fitzgerald, F. Scott (Francis Scott), 1896-1940',
  ),
  (
    '1260',
    'Jane Eyre: An Autobiography',
    'Brontë, Charlotte, 1816-1855; Townsend, F. H. (Frederick Henry), 1868-1920 [Illustrator]',
  ),
  ('1400', 'Great Expectations', 'Dickens, Charles, 1812-1870'),
  (
    '2554',
    'Crime and Punishment',
    'Dostoyevsky, Fyodor, 1821-1881; Garnett, Constance, 1861-1946 [Translator]',
  ),
  (
    '2600',
    'War and Peace',
    'Tolstoy, Leo, graf, 1828-1910; Maude, Aylmer, 1858-1938 [Translator]; Maude, Louise, 1855-1939 [Translator]',
  ),
  ('514', 'Little Women', 'Alcott, Louisa May, 1832-1888'),
  (
    '1184',
    'The Count of Monte Cristo',
    'Dumas, Alexandre, 1802-1870; Maquet, Auguste, 1813-1888',
  ),
  ('74', 'The Adventures of Tom Sawyer, Complete', 'Twain, Mark, 1835-1910'),
  (
    '1727',
    'The Odyssey',
    'Homer, 751? BCE-651? BCE; Butler, Samuel, 1835-1902 [Translator]',
  ),
  ('768', 'Wuthering Heights', 'Brontë, Emily, 1818-1848'),
  (
    '76',
    'Adventures of Huckleberry Finn',
    'Twain, Mark, 1835-1910; Kemble, E. W. (Edward Windsor), 1861-1933 [Illustrator]',
  ),
  (
    '55',
    'The Wonderful Wizard of Oz',
    'Baum, L. Frank (Lyman Frank), 1856-1919',
  ),
  ('35', 'The Time Machine', 'Wells, H. G. (Herbert George), 1866-1946'),
  (
    '120',
    'Treasure Island',
    'Stevenson, Robert Louis, 1850-1894; Rhead, Louis, 1857-1926 [Illustrator]',
  ),
  ('4300', 'Ulysses', 'Joyce, James, 1882-1941'),
  ('45', 'Anne of Green Gables', 'Montgomery, L. M. (Lucy Maud), 1874-1942'),
  (
    '28054',
    'The Brothers Karamazov',
    'Dostoyevsky, Fyodor, 1821-1881; Garnett, Constance, 1861-1946 [Translator]',
  ),
  ('158', 'Emma', 'Austen, Jane, 1775-1817'),
  (
    '135',
    'Les Misérables',
    'Hugo, Victor, 1802-1885; Hapgood, Isabel Florence, 1850-1928 [Translator]',
  ),
  ('36', 'The war of the worlds', 'Wells, H. G. (Herbert George), 1866-1946'),
  ('219', 'Heart of Darkness', 'Conrad, Joseph, 1857-1924'),
  ('16', 'Peter Pan', 'Barrie, J. M. (James Matthew), 1860-1937'),
  ('161', 'Sense and Sensibility', 'Austen, Jane, 1775-1817'),
  ('2852', 'The Hound of the Baskervilles', 'Doyle, Arthur Conan, 1859-1930'),
  (
    '1399',
    'Anna Karenina',
    'Tolstoy, Leo, graf, 1828-1910; Garnett, Constance, 1861-1946 [Translator]',
  ),
  (
    '996',
    'Don Quixote',
    'Cervantes Saavedra, Miguel de, 1547-1616; Ormsby, John, 1829-1895 [Translator]',
  ),
  ('113', 'The Secret Garden', 'Burnett, Frances Hodgson, 1849-1924'),
  ('105', 'Persuasion', 'Austen, Jane, 1775-1817'),
  (
    '43',
    'The strange case of Dr. Jekyll and Mr. Hyde',
    'Stevenson, Robert Louis, 1850-1894',
  ),
  (
    '829',
    "Gulliver's Travels into Several Remote Nations of the World",
    'Swift, Jonathan, 1667-1745',
  ),
  ('2814', 'Dubliners', 'Joyce, James, 1882-1941'),
  ('1952', 'The Yellow Wallpaper', 'Gilman, Charlotte Perkins, 1860-1935'),
  (
    '205',
    'Walden, and On The Duty Of Civil Disobedience',
    'Thoreau, Henry David, 1817-1862',
  ),
  ('2680', 'Meditations', 'Marcus Aurelius, Emperor of Rome, 121-180'),
  (
    '1497',
    'The Republic',
    'Plato, 428? BCE-348? BCE; Jowett, Benjamin, 1817-1893 [Translator]',
  ),
  ('1513', 'Romeo and Juliet', 'Shakespeare, William, 1564-1616'),
  (
    '100',
    'The Complete Works of William Shakespeare',
    'Shakespeare, William, 1564-1616',
  ),
];
