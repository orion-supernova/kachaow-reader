import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

class Books extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get author => text().withDefault(const Constant(''))();

  /// Lowercase source extension: epub, pdf, docx, txt, md.
  TextColumn get format => text()();

  /// Path to an extracted/rendered cover image, if any.
  TextColumn get coverPath => text().nullable()();

  /// Seed for the generated fallback cover (stable per book).
  IntColumn get coverSeed => integer().withDefault(const Constant(0))();

  IntColumn get tokenCount => integer()();
  IntColumn get sentenceCount => integer()();
  IntColumn get paragraphCount => integer()();

  /// True page count from the source (PDF); null for reflowable formats,
  /// which fall back to a word-count estimate at display time.
  IntColumn get pageCount => integer().nullable()();

  /// Heading-led sections found in the text; null when none were detected.
  IntColumn get chapterCount => integer().nullable()();

  /// Declared source metadata (EPUB dc:*, PDF document info), if any.
  TextColumn get language => text().nullable()();
  TextColumn get publisher => text().nullable()();
  TextColumn get description => text().nullable()();

  /// Resume position: index of the current token.
  IntColumn get currentToken => integer().withDefault(const Constant(0))();

  DateTimeColumn get importedAt => dateTime()();
  DateTimeColumn get lastOpenedAt => dateTime().nullable()();

  /// Serialized [ImportQuality] report.
  TextColumn get qualityJson => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {id};
}

/// A reader-placed bookmark in Normal (self-paced) reading mode.
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bookId => text()();

  /// First token of the bookmarked paragraph.
  IntColumn get tokenIndex => integer()();

  /// Short text excerpt shown in the bookmark list.
  TextColumn get preview => text().withDefault(const Constant(''))();

  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(tables: [Books, Bookmarks])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'kachow_reader'));

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.addColumn(books, books.pageCount);
      if (from < 3) await m.createTable(bookmarks);
      if (from < 4) {
        await m.addColumn(books, books.chapterCount);
        await m.addColumn(books, books.language);
        await m.addColumn(books, books.publisher);
        await m.addColumn(books, books.description);
      }
    },
  );
}
