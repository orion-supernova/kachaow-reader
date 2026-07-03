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

  /// Resume position: index of the current token.
  IntColumn get currentToken => integer().withDefault(const Constant(0))();

  DateTimeColumn get importedAt => dateTime()();
  DateTimeColumn get lastOpenedAt => dateTime().nullable()();

  /// Serialized [ImportQuality] report.
  TextColumn get qualityJson => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Books])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'kachow_reader'));

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.addColumn(books, books.pageCount);
    },
  );
}
