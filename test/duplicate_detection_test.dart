import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/features/library/position_remap.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/import_quality.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';

/// Distinct sentences so every 8-word window is unique — like real prose.
List<String> _paragraphs(String prefix, int count) => [
  for (var p = 0; p < count; p++)
    '$prefix paragraph $p opens with $prefix${p}a and $prefix${p}b, then '
        'carries on through $prefix${p}c and $prefix${p}d before it closes.',
];

List<Token> _tokenize(List<String> paragraphs) => Tokenizer(
  FrequencySet.empty(),
).tokenize([for (final p in paragraphs) RawBlock(p)]);

PendingImport _pending(
  List<Token> tokens, {
  String title = 'The Book',
  String fileName = 'book.txt',
  String? hash,
}) => PendingImport(
  fileName: fileName,
  bytes: Uint8List(0),
  contentHash: hash,
  result: IngestionResult(
    tokens: tokens,
    quality: const ImportQuality(),
    title: title,
    author: 'An Author',
  ),
);

void main() {
  late Directory dir;
  late AppDatabase db;
  late TokenCacheStore cache;
  late LibraryRepository library;
  late ProviderContainer container;
  late ImportService service;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kachow_dupes_test');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cache = TokenCacheStore(booksDir: dir);
    library = LibraryRepository(db, cache);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenCacheStoreProvider.overrideWithValue(cache),
        libraryRepositoryProvider.overrideWithValue(library),
      ],
    );
    service = container.read(importServiceProvider);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> insert(
    String id, {
    String title = 'The Book',
    String format = 'txt',
    int tokenCount = 100,
    String? hash,
    DateTime? importedAt,
  }) => library.insertBook(
    BooksCompanion.insert(
      id: id,
      title: title,
      format: format,
      tokenCount: tokenCount,
      sentenceCount: 1,
      paragraphCount: 1,
      importedAt: importedAt ?? DateTime(2026, 7, 1),
      contentHash: Value(hash),
    ),
  );

  group('content hash', () {
    test('is the SHA-256 of the bytes, lowercase hex', () async {
      expect(
        ImportService.sha256Hex(Uint8List.fromList(utf8.encode('abc'))),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      final file = await service.hashed(
        PickedFile(name: 'a.txt', bytes: Uint8List.fromList([1, 2, 3])),
      );
      expect(file.hash, ImportService.sha256Hex(Uint8List.fromList([1, 2, 3])));
      // Already hashed: returned as is.
      expect(identical(await service.hashed(file), file), isTrue);
    });

    test('large files hash off the main isolate to the same value', () async {
      final bytes = Uint8List.fromList(
        List.generate(3 << 20, (i) => i * 31 & 0xFF),
      );
      final file = await service.hashed(
        PickedFile(name: 'b.pdf', bytes: bytes),
      );
      expect(file.hash, ImportService.sha256Hex(bytes));
    });

    test('findByContentHash finds the oldest copy, or nothing', () async {
      await insert('newer', hash: 'h1', importedAt: DateTime(2026, 8, 1));
      await insert('older', hash: 'h1', importedAt: DateTime(2026, 6, 1));
      await insert('other', hash: 'h2');
      expect((await library.findByContentHash('h1'))?.id, 'older');
      expect((await library.findByContentHash('nope')), isNull);
    });

    test(
      'an exact file is found before parsing; commit stores the hash',
      () async {
        final bytes = Uint8List.fromList(utf8.encode('same bytes'));
        final pending = _pending(
          _tokenize(_paragraphs('A', 2)),
          hash: ImportService.sha256Hex(bytes),
        );
        final id = await service.commit(pending);
        expect((await library.getBook(id))?.contentHash, pending.contentHash);

        final match = await service.findExactDuplicate(
          PickedFile(name: 'renamed copy.txt', bytes: bytes),
        );
        expect(match?.book.id, id);
        expect(match?.kind, DuplicateKind.exact);

        final different = await service.findExactDuplicate(
          PickedFile(name: 'x.txt', bytes: Uint8List.fromList([9])),
        );
        expect(different, isNull);
      },
    );
  });

  group('fuzzy match', () {
    test('same title and format, length within 2% (min 3 words)', () async {
      await insert('b', tokenCount: 1000);
      Future<Book?> find(
        int n, {
        String title = 'the book',
        String f = 'txt',
      }) => library.findDuplicate(title: title, format: f, tokenCount: n);
      expect((await find(1000))?.id, 'b');
      expect((await find(1020))?.id, 'b');
      expect((await find(980))?.id, 'b');
      expect(await find(1021), isNull);
      expect(await find(1000, f: 'epub'), isNull);
      expect(await find(1000, title: 'Another Book'), isNull);
    });

    test('small books still tolerate a few words; the closest wins', () async {
      await insert('far', tokenCount: 50);
      await insert('near', tokenCount: 52);
      final hit = await library.findDuplicate(
        title: 'THE BOOK',
        format: 'txt',
        tokenCount: 53,
      );
      expect(hit?.id, 'near');
    });

    test('checkDuplicate prefers the exact hash over a similar book', () async {
      final similarTokens = _tokenize(_paragraphs('S', 1)..add('x y'));
      // A different download: a couple of words apart.
      await insert('similar', tokenCount: similarTokens.length + 2);
      await insert('exact', title: 'Renamed by reader', hash: 'h');
      final tokens = _tokenize(['one two three four five six seven']);
      final exact = await service.checkDuplicate(_pending(tokens, hash: 'h'));
      expect((exact?.book.id, exact?.kind), ('exact', DuplicateKind.exact));

      final similar = await service.checkDuplicate(
        _pending(similarTokens, hash: 'other'),
      );
      expect(similar?.kind, DuplicateKind.similar);
      expect(similar?.book.id, 'similar');
    });
  });

  group('keep both naming', () {
    test('a free title is kept; a taken one gets the next (n)', () async {
      expect(await service.copyTitle('Dune'), 'Dune');
      await insert('1', title: 'Dune');
      expect(await service.copyTitle('Dune'), 'Dune (2)');
      expect(await service.copyTitle('  dune '), 'dune (2)');
      await insert('2', title: 'Dune (2)');
      expect(await service.copyTitle('Dune'), 'Dune (3)');
      // Copying a copy continues the series instead of nesting.
      expect(await service.copyTitle('Dune (2)'), 'Dune (3)');
    });

    test('titles compare with Unicode and Turkish case folding', () async {
      await insert('t', title: 'Çalışma İzni');
      expect(await service.copyTitle('ÇALIŞMA izni'), 'ÇALIŞMA izni (2)');
    });
  });

  group('position remapping', () {
    List<String> words(List<Token> t) => [for (final x in t) x.text];

    test('identical text maps every index to itself', () {
      final w = words(_tokenize(_paragraphs('A', 3)));
      final r = PositionRemapper(w, List.of(w));
      expect(r.identical, isTrue);
      expect(r.map(17), (17, true));
    });

    test('text inserted before a position shifts it onto the same word', () {
      final before = words(_tokenize(_paragraphs('A', 6)));
      final after = words(
        _tokenize([..._paragraphs('New', 2), ..._paragraphs('A', 6)]),
      );
      final r = PositionRemapper(before, after);
      final shift = after.length - before.length;
      for (final i in [0, 5, 40, before.length - 1]) {
        final (n, found) = r.map(i);
        expect(found, isTrue, reason: 'index $i');
        expect(n, i + shift);
        expect(after[n], before[i]);
      }
    });

    test('a repeated passage maps to the occurrence nearest by proportion', () {
      final chorus = 'and the chorus comes around again just like before';
      final before = words(_tokenize([chorus, ..._paragraphs('A', 4), chorus]));
      final after = words(
        _tokenize(['Preface.', chorus, ..._paragraphs('A', 4), chorus]),
      );
      final lastChorus = before.length - 9;
      final (n, found) = PositionRemapper(before, after).map(lastChorus);
      expect(found, isTrue);
      expect(n, lastChorus + 1);
    });

    test('a passage that is gone falls back to the same proportion', () {
      final before = words(_tokenize(_paragraphs('A', 4)));
      final after = words(_tokenize(_paragraphs('Z', 8)));
      final r = PositionRemapper(before, after);
      final i = before.length ~/ 2;
      final (n, found) = r.map(i);
      expect(found, isFalse);
      expect(n, r.proportional(i));
      expect(n / after.length, closeTo(i / before.length, 0.02));
    });

    test('quote and dash changes still match', () {
      final r = PositionRemapper(
        ['"Hello,', 'world,"', 'she', 'said', '—', 'quietly.'],
        ['“Hello,', 'world,”', 'she', 'said', '–', 'quietly.'],
      );
      expect(r.map(2), (2, true));
    });
  });

  group('replace', () {
    late List<Token> oldTokens;

    Future<Book> seedExisting({bool writeCache = true}) async {
      oldTokens = _tokenize(_paragraphs('A', 6));
      await library.insertBook(
        BooksCompanion.insert(
          id: 'b',
          title: 'My Renamed Title',
          format: 'txt',
          tokenCount: oldTokens.length,
          sentenceCount: 6,
          paragraphCount: 6,
          importedAt: DateTime(2026, 1, 2),
          currentToken: const Value(40),
          lastOpenedAt: Value(DateTime(2026, 3, 4)),
          contentHash: const Value('old-hash'),
        ),
      );
      if (writeCache) await cache.write('b', oldTokens);
      await library.addBookmark(bookId: 'b', tokenIndex: 60, preview: 'p');
      await library.addHighlight(
        bookId: 'b',
        startToken: 20,
        endToken: 26,
        color: HighlightColor.green,
        note: 'keep me',
      );
      final collection = await library.createCollection('Shelf');
      await library.addToCollection(collection, 'b');
      return (await library.getBook('b'))!;
    }

    test('keeps identity and moves place, bookmarks and highlights onto the '
        'same words in the new text', () async {
      final existing = await seedExisting();
      final newTokens = _tokenize([
        ..._paragraphs('Foreword', 2),
        ..._paragraphs('A', 6),
      ]);
      final shift = newTokens.length - oldTokens.length;

      final outcome = await service.replace(
        _pending(newTokens, title: 'Title In File', hash: 'new-hash'),
        existing,
      );
      expect(outcome.bookId, 'b');
      expect(outcome.positionsExact, isTrue);

      final book = (await library.getBook('b'))!;
      expect(book.title, 'My Renamed Title');
      expect(book.importedAt, DateTime(2026, 1, 2));
      expect(book.lastOpenedAt, DateTime(2026, 3, 4));
      expect(book.tokenCount, newTokens.length);
      expect(book.contentHash, 'new-hash');
      expect(book.author, 'An Author');
      expect(book.currentToken, 40 + shift);
      expect(newTokens[book.currentToken].text, oldTokens[40].text);

      final mark = (await library.bookmarksFor('b')).single;
      expect(mark.tokenIndex, 60 + shift);
      final h = (await library.highlightsFor('b')).single;
      expect((h.startToken, h.endToken), (20 + shift, 26 + shift));
      expect(h.note, 'keep me');
      expect(
        [for (var i = h.startToken; i < h.endToken; i++) newTokens[i].text],
        [for (var i = 20; i < 26; i++) oldTokens[i].text],
      );

      expect(await library.watchCollectionIdsForBook('b').first, hasLength(1));
      // The cache now holds the new text, and no staging file is left.
      expect((await cache.read('b')).length, newTokens.length);
      expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['b.tokens']);
    });

    test('an unreadable old cache keeps the progress ratio', () async {
      final existing = await seedExisting(writeCache: false);
      final newTokens = _tokenize(_paragraphs('A', 12));
      final outcome = await service.replace(_pending(newTokens), existing);
      expect(outcome.positionsExact, isFalse);
      final book = (await library.getBook('b'))!;
      final oldRatio = 40 / (oldTokens.length - 1);
      final newRatio = book.currentToken / (newTokens.length - 1);
      expect(newRatio, closeTo(oldRatio, 0.01));
      expect((await library.bookmarksFor('b')), hasLength(1));
      expect((await library.highlightsFor('b')), hasLength(1));
    });

    test('a failed update leaves the old book and cache untouched', () async {
      final existing = await seedExisting();
      final failing = ProviderContainer(
        overrides: [
          tokenCacheStoreProvider.overrideWithValue(cache),
          libraryRepositoryProvider.overrideWithValue(
            _FailingReplace(db, cache),
          ),
        ],
      );
      addTearDown(failing.dispose);
      await expectLater(
        failing
            .read(importServiceProvider)
            .replace(_pending(_tokenize(_paragraphs('Q', 2))), existing),
        throwsStateError,
      );
      expect((await cache.read('b')).length, oldTokens.length);
      expect((await library.getBook('b'))!.currentToken, 40);
      expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['b.tokens']);
    });
  });

  test('planReplacement keeps highlights sane when their end was edited', () {
    final before = _tokenize(_paragraphs('A', 4));
    final w = [for (final t in before) t.text];
    final edited = List.of(w)..replaceRange(24, 30, ['rewritten']);
    final plan = planReplacement(
      oldWords: w,
      oldTokenCount: w.length,
      newWords: edited,
      currentToken: 0,
      highlights: [(1, 20, 26)],
    );
    final (_, s, e) = plan.highlights.single;
    expect(s, 20);
    expect(e, greaterThan(s));
    expect(e - s, lessThanOrEqualTo(6 * 2 + 8));
  });
}

class _FailingReplace extends LibraryRepository {
  _FailingReplace(super.db, super.cache);

  @override
  Future<void> applyReplacement(
    String id,
    BooksCompanion content, {
    List<(int, int)> bookmarks = const [],
    List<(int, int, int)> highlights = const [],
  }) async => throw StateError('disk full');
}
