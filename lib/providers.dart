import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/db/app_database.dart';
import 'data/repositories/library_repository.dart';
import 'data/repositories/settings_repository.dart';
import 'data/repositories/stats_repository.dart';
import 'data/repositories/token_cache_store.dart';
import 'models/app_settings.dart';
import 'models/reading_stats.dart';

/// Overridden with the real instance in main().
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('overridden in main'),
);

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final tokenCacheStoreProvider = Provider<TokenCacheStore>(
  (ref) => TokenCacheStore(),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(sharedPrefsProvider)),
);

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(tokenCacheStoreProvider),
  ),
);

final booksProvider = StreamProvider<List<Book>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchBooks(),
);

/// Live bookmark list for one book (Normal reading mode).
final bookmarksProvider = StreamProvider.family<List<Bookmark>, String>(
  (ref, bookId) => ref.watch(libraryRepositoryProvider).watchBookmarks(bookId),
);

/// Live highlights (and notes) for one book, in reading order.
final highlightsProvider = StreamProvider.family<List<Highlight>, String>(
  (ref, bookId) => ref.watch(libraryRepositoryProvider).watchHighlights(bookId),
);

/// Every highlight in the library, most recently touched first.
final allHighlightsProvider = StreamProvider<List<Highlight>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchAllHighlights(),
);

/// SharedPreferences key for the highlighter's last-used ink.
const kLastHighlightColorPrefKey = 'reader.lastHighlightColor';

/// The ink a one-tap "Highlight" uses: whatever colour was picked last,
/// remembered across launches (yellow until the reader picks another).
class LastHighlightColorNotifier extends Notifier<HighlightColor> {
  @override
  HighlightColor build() => HighlightColor.fromName(
    ref.read(sharedPrefsProvider).getString(kLastHighlightColorPrefKey),
  );

  void set(HighlightColor color) {
    if (color == state) return;
    state = color;
    ref
        .read(sharedPrefsProvider)
        .setString(kLastHighlightColorPrefKey, color.name);
  }
}

final lastHighlightColorProvider =
    NotifierProvider<LastHighlightColorNotifier, HighlightColor>(
      LastHighlightColorNotifier.new,
    );

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final s = ref.read(settingsRepositoryProvider).load();
    if (!s.followSystemLanguage) return s;
    // "System default": start in the device's language.
    final system = systemLanguageCode();
    return s.localeCode == system ? s : s.copyWith(localeCode: system);
  }

  void update(AppSettings Function(AppSettings) transform) {
    state = transform(state);
    ref.read(settingsRepositoryProvider).save(state);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// MaterialApp's `locale`: the chosen language, or null to follow the
/// device ("App language: System default").
Locale? appLocaleOf({required bool followSystem, required String localeCode}) =>
    followSystem ? null : Locale(localeCode);

/// MaterialApp's `localeListResolutionCallback`: picks the device language
/// the app speaks and, while following the system, keeps the stored
/// [AppSettings.localeCode] (voices, sample book, reminders) in step with
/// it — including when the device language changes while the app runs.
Locale resolveAppLocale(WidgetRef ref, List<Locale>? locales) {
  final code = systemLanguageCode(locales ?? const []);
  final s = ref.read(settingsProvider);
  if (s.followSystemLanguage && s.localeCode != code) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final now = ref.read(settingsProvider);
      if (now.followSystemLanguage && now.localeCode != code) {
        ref
            .read(settingsProvider.notifier)
            .update((x) => x.copyWith(localeCode: code));
      }
    });
  }
  return s.followSystemLanguage ? Locale(code) : Locale(s.localeCode);
}

// ---- Reading stats ------------------------------------------------------

final statsRepositoryProvider = Provider<StatsRepository>(
  (ref) => StatsRepository(ref.watch(appDatabaseProvider)),
);

final dayTotalsProvider = StreamProvider<List<DayTotal>>(
  (ref) => ref.watch(statsRepositoryProvider).watchDayTotals(),
);

/// Derived streak/goal math over the raw day totals.
final readingStatsProvider = Provider<AsyncValue<ReadingStats>>(
  (ref) => ref
      .watch(dayTotalsProvider)
      .whenData((t) => ReadingStats.fromDayTotals(t, now: DateTime.now())),
);

/// Lifetime totals for one book (time, words, session count).
final bookStatsProvider = StreamProvider.family<BookTotal, String>(
  (ref, bookId) => ref.watch(statsRepositoryProvider).watchBookTotals(bookId),
);

final timePerBookProvider = StreamProvider<List<BookTime>>(
  (ref) => ref.watch(statsRepositoryProvider).watchTimePerBook(),
);

final booksFinishedProvider = StreamProvider<int>(
  (ref) => ref.watch(statsRepositoryProvider).watchBooksFinished(),
);

// ---- Collections --------------------------------------------------------

final collectionsProvider = StreamProvider<List<Collection>>(
  (ref) => ref.watch(libraryRepositoryProvider).watchCollections(),
);

final collectionBookIdsProvider = StreamProvider.family<Set<String>, String>(
  (ref, collectionId) => ref
      .watch(libraryRepositoryProvider)
      .watchBookIdsInCollection(collectionId),
);

final bookCollectionsProvider = StreamProvider.family<Set<String>, String>(
  (ref, bookId) =>
      ref.watch(libraryRepositoryProvider).watchCollectionIdsForBook(bookId),
);

/// SharedPreferences key for the library's collection filter.
const kSelectedCollectionPrefKey = 'library.selectedCollection';

/// The collection filtering the library grid; null shows all books.
/// Persisted, so the library reopens on the shelf the reader left it on.
/// A stored id whose collection has since been deleted is ignored (and
/// cleared) by the library screen.
class SelectedCollectionNotifier extends Notifier<String?> {
  @override
  String? build() =>
      ref.read(sharedPrefsProvider).getString(kSelectedCollectionPrefKey);

  void select(String? id) {
    state = id;
    final prefs = ref.read(sharedPrefsProvider);
    if (id == null) {
      prefs.remove(kSelectedCollectionPrefKey);
    } else {
      prefs.setString(kSelectedCollectionPrefKey, id);
    }
  }
}

final selectedCollectionProvider =
    NotifierProvider<SelectedCollectionNotifier, String?>(
      SelectedCollectionNotifier.new,
    );
