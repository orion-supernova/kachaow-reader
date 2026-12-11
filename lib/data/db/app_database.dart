import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../models/highlight_color.dart';

export '../../models/highlight_color.dart' show HighlightColor;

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

  /// Lowercase hex SHA-256 of the imported source file's bytes, used to
  /// recognise the exact same file on a later import before parsing it.
  /// Null for books imported before schema v7.
  TextColumn get contentHash => text().nullable()();

  /// The web page a saved article was fetched from (format `web`); null
  /// for books imported from files. Added in schema v8.
  TextColumn get sourceUrl => text().nullable()();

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

/// A highlighted (or underlined) passage, optionally with a note.
///
/// Positions are token indices into the book's token list — the same
/// coordinate system as bookmarks and the reading cursor — so a highlight
/// survives every font, size, margin and page-layout change untouched.
class Highlights extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Declared as a cascading foreign key for SQLite's benefit; deletion
  /// is also done explicitly in [LibraryRepository.deleteBook] because
  /// drift opens connections with `foreign_keys` off.
  TextColumn get bookId =>
      text().references(Books, #id, onDelete: KeyAction.cascade)();

  /// First highlighted token.
  IntColumn get startToken => integer()();

  /// One past the last highlighted token (exclusive).
  IntColumn get endToken => integer()();

  IntColumn get color => intEnum<HighlightColor>()();

  /// Drawn as an underline instead of a wash.
  BoolColumn get underline => boolean().withDefault(const Constant(false))();

  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// One contiguous stretch of actual reading, appended by the reader's
/// SessionRecorder and aggregated for streaks/goals. Rows outlive their
/// book so history survives deletion.
class ReadingSessions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get bookId => text()();

  /// Local calendar day the time was credited to, as yyyyMMdd (e.g.
  /// 20260711) — stamped at flush time so aggregation is a plain GROUP BY.
  IntColumn get dayKey => integer()();

  DateTimeColumn get startedAt => dateTime()();
  IntColumn get seconds => integer().withDefault(const Constant(0))();
  IntColumn get wordsRead => integer().withDefault(const Constant(0))();
}

/// A user-named shelf. Books relate many-to-many via [CollectionBooks].
class Collections extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// Seed for the collection's small identity dot/tint (stable per name).
  IntColumn get colorSeed => integer().withDefault(const Constant(0))();

  IntColumn get sortIndex => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class CollectionBooks extends Table {
  TextColumn get collectionId => text()();
  TextColumn get bookId => text()();
  IntColumn get sortIndex => integer().withDefault(const Constant(0))();
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {collectionId, bookId};
}

@DriftDatabase(
  tables: [
    Books,
    Bookmarks,
    ReadingSessions,
    Collections,
    CollectionBooks,
    Highlights,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'kachow_reader'));

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 8;

  static const _highlightsIndex =
      'CREATE INDEX IF NOT EXISTS idx_highlights_book '
      'ON highlights (book_id, start_token)';

  static const _contentHashIndex =
      'CREATE INDEX IF NOT EXISTS idx_books_content_hash '
      'ON books (content_hash)';

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(_highlightsIndex);
      await customStatement(_contentHashIndex);
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.addColumn(books, books.pageCount);
      if (from < 3) await m.createTable(bookmarks);
      if (from < 4) {
        await m.addColumn(books, books.chapterCount);
        await m.addColumn(books, books.language);
        await m.addColumn(books, books.publisher);
        await m.addColumn(books, books.description);
      }
      if (from < 5) {
        await m.createTable(readingSessions);
        await m.createTable(collections);
        await m.createTable(collectionBooks);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_sessions_day '
          'ON reading_sessions (day_key)',
        );
      }
      if (from < 6) {
        await m.createTable(highlights);
        await customStatement(_highlightsIndex);
      }
      if (from < 7) {
        await m.addColumn(books, books.contentHash);
        await customStatement(_contentHashIndex);
      }
      if (from < 8) await m.addColumn(books, books.sourceUrl);
    },
  );
}
