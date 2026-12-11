import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/classics/starter_books.dart';
import 'package:kachaow_reader/features/onboarding/sample_book.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Points path_provider (book covers) at the test's temp dir.
class _TempPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TempPathProvider(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kachow_starter_test');
    PathProviderPlatform.instance = _TempPathProvider(dir.path);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        tokenCacheStoreProvider.overrideWithValue(
          TokenCacheStore(booksDir: dir),
        ),
        // The real bundled files, read straight from the repo.
        sampleBytesLoaderProvider.overrideWithValue(
          (asset) async => Uint8List.fromList(File(asset).readAsBytesSync()),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('every starter book is bundled, small and declared', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/books/'));
    var total = 0;
    for (final b in kStarterBooks) {
      final f = File(b.asset);
      expect(f.existsSync(), isTrue, reason: b.asset);
      total += f.lengthSync();
    }
    expect(total, lessThan(1536 * 1024), reason: 'keep the app small');
    expect(kStarterBooks.map((b) => b.languageCode), containsAll(['en', 'tr']));
    final sources = File('assets/books/SOURCES.md').readAsStringSync();
    for (final b in kStarterBooks) {
      expect(sources, contains(b.fileName), reason: 'licence recorded');
    }
  });

  test('the app language comes first', () {
    expect(starterBooksFor('tr').first.languageCode, 'tr');
    expect(starterBooksFor('en').first.languageCode, 'en');
    expect(starterBooksFor('de').length, kStarterBooks.length);
  });

  for (final book in kStarterBooks) {
    test('${book.id} imports once, with title and author', () async {
      final add = container.read(addStarterBookProvider);
      final id = await add(book);
      final books = await db.select(db.books).get();
      expect(books, hasLength(1));
      final row = books.single;
      expect(row.id, id);
      expect(row.title, book.title);
      expect(row.author, book.author);
      expect(row.tokenCount, greaterThan(5000));

      // Tapping again finds the same book instead of adding a copy.
      expect(await add(book), id);
      expect(await db.select(db.books).get(), hasLength(1));
    });
  }

  test('nothing is added until asked', () async {
    expect(await db.select(db.books).get(), isEmpty);
  });
}
