import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/highlights_export/highlights_formats.dart';
import 'package:kachaow_reader/features/highlights_export/readwise.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _t0 = DateTime.utc(2026, 3, 4, 5, 6, 7);

ExportHighlight _h(
  int id,
  String text, {
  String? note,
  String? chapter,
  int start = 0,
  HighlightColor color = HighlightColor.yellow,
  bool underline = false,
  DateTime? updated,
}) => ExportHighlight(
  id: id,
  text: text,
  startToken: start,
  color: color,
  underline: underline,
  note: note,
  chapter: chapter,
  createdAt: _t0,
  updatedAt: updated ?? _t0,
);

const _book = ExportBook(title: 'Kuyucaklı Yusuf', author: 'Sabahattin Ali');

final _labels = HighlightsExportLabels(
  colorName: (c) => c.name,
  underline: 'underline',
  untitledChapter: 'Beginning',
  notePrefix: 'Note',
  byAuthor: (a) => 'by $a',
);

class _MemoryTokens implements ReadwiseTokenStore {
  _MemoryTokens([this.token]);
  String? token;
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> delete() async => token = null;
}

void main() {
  group('csv', () {
    test('quotes per RFC 4180 and guards formulas', () {
      expect(csvField('plain'), 'plain');
      expect(csvField('a,b'), '"a,b"');
      expect(csvField('say "hi"'), '"say ""hi"""');
      expect(csvField('two\nlines'), '"two\nlines"');
      expect(csvField('=SUM(A1)'), "'=SUM(A1)");
      expect(csvField('-12'), '-12');
      expect(csvField('@home'), "'@home");
    });

    test('header, BOM, CRLF rows, Turkish text intact', () {
      final csv = buildHighlightsCsv(
        book: _book,
        highlights: [
          _h(1, 'Şöyle, dedi: "gel"', note: 'çok güzel', chapter: 'Bir'),
          _h(2, 'İkinci', start: 41, color: HighlightColor.blue),
        ],
        colorName: (c) => c.name,
      );
      expect(csv.startsWith(kUtf8Bom), isTrue);
      final lines = csv.substring(1).split('\r\n');
      expect(lines[0], kHighlightsCsvHeader.join(','));
      expect(
        lines[1],
        '"Şöyle, dedi: ""gel""",Kuyucaklı Yusuf,Sabahattin Ali,,çok güzel,1,'
        '2026-03-04T05:06:07.000Z,Bir,yellow',
      );
      expect(lines[2], startsWith('İkinci,Kuyucaklı Yusuf,'));
      expect(lines[2], endsWith(',42,2026-03-04T05:06:07.000Z,,blue'));
      expect(lines.last, '');
      expect(
        buildHighlightsCsv(
          book: _book,
          highlights: const [],
          colorName: (c) => c.name,
          bom: false,
        ).startsWith('Highlight,'),
        isTrue,
      );
    });
  });

  group('plain text', () {
    test('title, author, chapters, curly quotes, notes; no markdown', () {
      final text = buildHighlightsPlainText(
        book: _book,
        highlights: [
          _h(1, 'One', chapter: 'Part 1', note: 'mine'),
          _h(2, 'Two', chapter: 'Part 1'),
          _h(3, 'Three\n\nFour', chapter: 'Part 2'),
        ],
        labels: _labels,
      );
      expect(
        text,
        'Kuyucaklı Yusuf\nby Sabahattin Ali\n\n\nPART 1\n\n“One”\nNote: mine'
        '\n\n“Two”\n\n\nPART 2\n\n“Three\nFour”\n',
      );
      expect(text, isNot(contains('>')));
      expect(text, isNot(contains('#')));
    });

    test('no chapters → the untitled heading once', () {
      final text = buildHighlightsPlainText(
        book: const ExportBook(title: 'T'),
        highlights: [_h(1, 'a'), _h(2, 'b')],
        labels: _labels,
      );
      expect('BEGINNING'.allMatches(text).length, 1);
      expect(text, isNot(contains('by ')));
    });
  });

  group('obsidian', () {
    test('front-matter is valid, escaped YAML', () {
      final fm = buildObsidianFrontMatter(
        book: const ExportBook(
          title: 'Dune: "Part" #1',
          author: 'Frank Herbert',
          source: 'https://example.com/a?b=1',
          language: 'en',
        ),
        highlightCount: 3,
        exportedAt: DateTime(2026, 12, 1, 23, 59),
      );
      expect(
        fm,
        '---\n'
        'title: "Dune: \\"Part\\" #1"\n'
        'author: "Frank Herbert"\n'
        'source: "https://example.com/a?b=1"\n'
        'language: "en"\n'
        'tags:\n  - books\n  - highlights\n  - kachaow\n'
        'highlights: 3\n'
        'exported: 2026-12-01\n'
        '---',
      );
    });

    test('omits empty author and source', () {
      final fm = buildObsidianFrontMatter(
        book: const ExportBook(title: 'T'),
        highlightCount: 0,
        exportedAt: DateTime(2026),
      );
      expect(fm, isNot(contains('author:')));
      expect(fm, isNot(contains('source:')));
    });

    test('note body: headings, quotes, verse lines, notes, ink', () {
      final note = buildObsidianNote(
        book: _book,
        highlights: [
          _h(1, 'Line one\nline two\n\nNext', chapter: 'Bir', note: 'n'),
          _h(2, 'x', chapter: 'Bir', underline: true),
        ],
        labels: _labels,
        exportedAt: DateTime(2026),
      );
      final body = note.substring(note.indexOf('---', 3) + 4);
      expect(
        body,
        '\n# Kuyucaklı Yusuf\n_Sabahattin Ali_\n\n## Bir\n\n'
        '> Line one\n> line two\n>\n> Next\n\nn\n\n_yellow_\n\n'
        '> x\n\n_yellow · underline_\n',
      );
    });

    test('file names are safe everywhere', () {
      expect(safeFileName('Dune: Part 1/2'), 'Dune Part 1 2');
      expect(safeFileName('a*b?c"d<e>f|g#h^[i]'), 'a b c d e f g h i');
      expect(safeFileName('...hidden.'), 'hidden');
      expect(safeFileName('  '), 'Highlights');
      expect(safeFileName('Ç' * 300).length, 120);
      expect(safeFileName('Kürk Mantolu Madonna'), 'Kürk Mantolu Madonna');
    });
  });

  test('collectExportHighlights: reading order, passages, chapters', () {
    final tokens = Tokenizer(FrequencySet(const ['the'])).tokenize([
      RawBlock('Chapter One', kind: BlockKind.heading),
      RawBlock('alpha beta gamma delta'),
      RawBlock('epsilon zeta'),
    ]);
    final chapters = [
      BookChapter(
        index: 0,
        title: 'Chapter One',
        firstParagraph: 0,
        endParagraph: 3,
        startToken: 0,
        endToken: tokens.length,
      ),
    ];
    final alpha = tokens.indexWhere((t) => t.text == 'alpha');
    final epsilon = tokens.indexWhere((t) => t.text == 'epsilon');
    Highlight hl(int id, int s, int e) => Highlight(
      id: id,
      bookId: 'b',
      startToken: s,
      endToken: e,
      color: HighlightColor.pink,
      underline: false,
      note: '  hi  ',
      createdAt: _t0,
      updatedAt: _t0,
    );
    final out = collectExportHighlights(
      tokens: tokens,
      chapters: chapters,
      highlights: [hl(2, epsilon, epsilon + 2), hl(1, alpha + 2, epsilon + 1)],
    );
    expect(out.map((h) => h.id), [1, 2]);
    expect(out[0].text, 'gamma delta\n\nepsilon');
    expect(out[1].text, 'epsilon zeta');
    expect(out[0].chapter, 'Chapter One');
    expect(out[0].note, 'hi');
  });

  group('readwise', () {
    test('payload shape and limits', () {
      final long = 'x' * 9000;
      final p = readwisePayload(
        book: _book,
        highlights: [
          _h(1, long, note: 'n', start: 9),
          _h(2, 'b'),
        ],
      );
      final list = p['highlights']! as List;
      final first = list[0] as Map<String, Object?>;
      expect((first['text']! as String).length, ReadwiseClient.maxText);
      expect(first['title'], 'Kuyucaklı Yusuf');
      expect(first['author'], 'Sabahattin Ali');
      expect(first['category'], 'books');
      expect(first['location'], 10);
      expect(first['location_type'], 'order');
      expect(first['note'], 'n');
      expect(first['highlighted_at'], '2026-03-04T05:06:07.000Z');
      expect((list[1] as Map).containsKey('note'), isFalse);
      // Articles carry their address.
      final art = readwisePayload(
        book: const ExportBook(title: 'A', source: 'https://x.y/z'),
        highlights: [_h(1, 't')],
      );
      final a = (art['highlights']! as List).single as Map;
      expect(a['category'], 'articles');
      expect(a['source_url'], 'https://x.y/z');
      expect(a.containsKey('author'), isFalse);
    });

    test('verify: 204 yes, 401 no, 500 throws, offline throws', () async {
      String? auth;
      Future<bool> run(int code) => ReadwiseClient(
        client: MockClient((req) async {
          auth = req.headers['Authorization'];
          expect(req.url.toString(), 'https://readwise.io/api/v2/auth/');
          return http.Response('', code);
        }),
      ).verify(' tok ');
      expect(await run(204), isTrue);
      expect(auth, 'Token tok');
      expect(await run(401), isFalse);
      await expectLater(
        run(500),
        throwsA(
          isA<ReadwiseException>().having(
            (e) => e.failure,
            'failure',
            ReadwiseFailure.server,
          ),
        ),
      );
      final offline = ReadwiseClient(
        client: MockClient((_) async => throw http.ClientException('down')),
      );
      await expectLater(
        offline.verify('t'),
        throwsA(
          isA<ReadwiseException>().having(
            (e) => e.failure,
            'failure',
            ReadwiseFailure.offline,
          ),
        ),
      );
    });

    test('sends only new or edited highlights, in chunks', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final ledger = ReadwiseSentLedger(prefs);
      final posted = <List<dynamic>>[];
      final client = ReadwiseClient(
        client: MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, '/api/v2/highlights/');
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          posted.add(body['highlights'] as List<dynamic>);
          return http.Response('[]', 200);
        }),
      );
      final tokens = _MemoryTokens('tok');
      final many = [for (var i = 0; i < 150; i++) _h(i, 'h$i', start: i)];

      final r1 = await sendBookToReadwise(
        client: client,
        tokens: tokens,
        ledger: ledger,
        bookId: 'b',
        book: _book,
        highlights: many,
      );
      expect(r1.sent, 150);
      expect(posted.map((c) => c.length), [100, 50]);

      // Nothing changed: nothing goes.
      posted.clear();
      final r2 = await sendBookToReadwise(
        client: client,
        tokens: tokens,
        ledger: ledger,
        bookId: 'b',
        book: _book,
        highlights: many,
      );
      expect(r2.sent, 0);
      expect(r2.skipped, 150);
      expect(posted, isEmpty);

      // One edited, one new, one deleted: two go.
      final next = [
        ...many.skip(1).take(148),
        _h(
          149,
          'h149 edited',
          start: 149,
          updated: _t0.add(const Duration(minutes: 1)),
        ),
        _h(500, 'new', start: 500),
      ];
      final r3 = await sendBookToReadwise(
        client: client,
        tokens: tokens,
        ledger: ledger,
        bookId: 'b',
        book: _book,
        highlights: next,
      );
      expect(r3.sent, 2);
      expect(posted.single.map((h) => h['text']), ['h149 edited', 'new']);

      // Another book is tracked separately.
      expect(ledger.pending('other', many).length, 150);
      await ledger.clearAll();
      expect(ledger.pending('b', next).length, next.length);
    });

    test('a failed chunk keeps what was already sent', () async {
      SharedPreferences.setMockInitialValues({});
      final ledger = ReadwiseSentLedger(await SharedPreferences.getInstance());
      var calls = 0;
      final client = ReadwiseClient(
        client: MockClient((req) async {
          calls++;
          return calls == 1
              ? http.Response('[]', 200)
              : http.Response('', 429, headers: {'retry-after': '30'});
        }),
      );
      final many = [for (var i = 0; i < 120; i++) _h(i, 'h$i', start: i)];
      await expectLater(
        sendBookToReadwise(
          client: client,
          tokens: _MemoryTokens('t'),
          ledger: ledger,
          bookId: 'b',
          book: _book,
          highlights: many,
        ),
        throwsA(
          isA<ReadwiseException>()
              .having((e) => e.failure, 'failure', ReadwiseFailure.rateLimited)
              .having(
                (e) => e.retryAfter,
                'retryAfter',
                const Duration(seconds: 30),
              ),
        ),
      );
      expect(ledger.pending('b', many).length, 20);
    });

    test('no token → notConnected, 401 → badToken', () async {
      SharedPreferences.setMockInitialValues({});
      final ledger = ReadwiseSentLedger(await SharedPreferences.getInstance());
      Future<void> run(ReadwiseTokenStore tokens) => sendBookToReadwise(
        client: ReadwiseClient(
          client: MockClient((_) async => http.Response('', 401)),
        ),
        tokens: tokens,
        ledger: ledger,
        bookId: 'b',
        book: _book,
        highlights: [_h(1, 'a')],
      );
      await expectLater(
        run(_MemoryTokens()),
        throwsA(
          isA<ReadwiseException>().having(
            (e) => e.failure,
            'f',
            ReadwiseFailure.notConnected,
          ),
        ),
      );
      await expectLater(
        run(_MemoryTokens('bad')),
        throwsA(
          isA<ReadwiseException>().having(
            (e) => e.failure,
            'f',
            ReadwiseFailure.badToken,
          ),
        ),
      );
    });
  });
}
