import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/import_service.dart';
import '../onboarding/sample_book.dart' show sampleBytesLoaderProvider;

/// A small public-domain book that ships inside the app, so a new reader
/// has something to open before importing anything. Offered (never added
/// on its own) from the empty library and the Free classics screen.
/// Sources and licences: assets/books/SOURCES.md.
@immutable
class StarterBook {
  const StarterBook({
    required this.id,
    required this.title,
    required this.author,
    required this.languageCode,
    required this.asset,
  });

  final String id;
  final String title;
  final String author;

  /// ISO 639-1 code of the book's language.
  final String languageCode;

  /// The bundled file, imported through the ordinary pipeline.
  final String asset;

  String get fileName => asset.split('/').last;
}

/// Every bundled starter book.
const List<StarterBook> kStarterBooks = [
  StarterBook(
    id: 'wilde-childrens-stories',
    title: 'Children’s Stories',
    author: 'Oscar Wilde',
    languageCode: 'en',
    asset: 'assets/books/oscar-wilde_childrens-stories.epub',
  ),
  StarterBook(
    id: 'seyfettin-kasagi',
    title: 'Kaşağı ve Başka Hikâyeler',
    author: 'Ömer Seyfettin',
    languageCode: 'tr',
    asset: 'assets/books/omer-seyfettin_kasagi-ve-baska-hikayeler.md',
  ),
];

/// [kStarterBooks] with the app language's books first.
List<StarterBook> starterBooksFor(String appLanguageCode) => [
  ...kStarterBooks.where((b) => b.languageCode == appLanguageCode),
  ...kStarterBooks.where((b) => b.languageCode != appLanguageCode),
];

/// Adds [book] to the library through the regular import pipeline and
/// returns its id. Idempotent: the same bundled file is recognised by its
/// hash (and a same-looking book after parsing), so tapping twice never
/// makes a second copy.
Future<String> addStarterBook(Ref ref, StarterBook book) async {
  final bytes = await ref.read(sampleBytesLoaderProvider)(book.asset);
  final service = ref.read(importServiceProvider);
  final file = await service.hashed(
    PickedFile(name: book.fileName, bytes: bytes),
  );
  final exact = await service.findExactDuplicate(file);
  if (exact != null) return exact.book.id;
  final pending = await service.ingest(file);
  final existing = await service.checkDuplicate(pending);
  if (existing != null) return existing.book.id;
  return service.commit(pending);
}

/// [addStarterBook] for widgets.
final addStarterBookProvider = Provider<Future<String> Function(StarterBook)>(
  (ref) =>
      (book) => addStarterBook(ref, book),
);
