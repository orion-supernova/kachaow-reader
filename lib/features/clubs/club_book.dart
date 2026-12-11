import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/db/app_database.dart';
import '../../providers.dart';
import '../classics/catalog_models.dart';
import '../classics/starter_books.dart';
import 'club_models.dart';

/// A club stores only the book's title, author, language and (when known)
/// where a copy can be had. Every member reads their own copy, so the app
/// finds it in the member's library: a book they linked by hand wins,
/// else the same title and author.

/// Lower-cased, Turkish I folded, accents and punctuation dropped, spaces
/// collapsed: "Kürk  Mantolu Madonna!" and "kurk mantolu madonna" match.
String normalizeBookText(String input) {
  const folds = {
    'ı': 'i', 'İ': 'i', 'I': 'i', 'ş': 's', 'Ş': 's', 'ğ': 'g', 'Ğ': 'g', //
    'ü': 'u', 'Ü': 'u', 'ö': 'o', 'Ö': 'o', 'ç': 'c', 'Ç': 'c', 'â': 'a', //
    'Â': 'a', 'î': 'i', 'û': 'u', 'é': 'e', 'è': 'e', 'ê': 'e', 'á': 'a', //
    'à': 'a', 'ä': 'a', 'ó': 'o', 'ò': 'o', 'í': 'i', 'ñ': 'n', 'ú': 'u', //
    '’': "'", //
  };
  final buf = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    buf.write(folds[ch] ?? ch);
  }
  return buf
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), ' ')
      .trim();
}

/// Whether a library book is (most likely) the club's book. Titles match
/// exactly, or one starts with the other ("Moby-Dick" and "Moby-Dick; or,
/// The Whale"). Authors, when both are known, share a name.
bool isSameBook(ClubBook club, {required String title, required String author}) {
  final a = normalizeBookText(club.title);
  final b = normalizeBookText(title);
  if (a.isEmpty || b.isEmpty) return false;
  final titleMatch =
      a == b ||
      (a.length >= 4 && b.startsWith('$a ')) ||
      (b.length >= 4 && a.startsWith('$b '));
  if (!titleMatch) return false;
  final ca = normalizeBookText(club.author);
  final cb = normalizeBookText(author);
  if (ca.isEmpty || cb.isEmpty) return true;
  final wa = ca.split(' ').where((w) => w.length > 1).toSet();
  final wb = cb.split(' ').where((w) => w.length > 1).toSet();
  return wa.intersection(wb).isNotEmpty;
}

/// The member's copy of [club] in [books]: the one they linked by hand
/// ([linkedId]), else the first that looks like the same book.
Book? findClubBook(ClubBook club, List<Book> books, {String? linkedId}) {
  if (linkedId != null) {
    final linked = books.where((b) => b.id == linkedId).firstOrNull;
    if (linked != null) return linked;
  }
  return books
      .where((b) => isSameBook(club, title: b.title, author: b.author))
      .firstOrNull;
}

/// A library book as a club book: metadata only, plus where to get a copy
/// when it's one of the bundled starter books.
ClubBook clubBookFrom(Book book) {
  final starter = kStarterBooks
      .where(
        (s) => isSameBook(
          ClubBook(title: s.title, author: s.author),
          title: book.title,
          author: book.author,
        ),
      )
      .firstOrNull;
  final lang = book.language?.toLowerCase().split(RegExp('[-_]')).first;
  return ClubBook(
    title: book.title,
    author: book.author,
    language: lang != null && RegExp(r'^[a-z]{2,3}$').hasMatch(lang)
        ? lang
        : starter?.languageCode,
    source: starter == null ? null : 'starter:${starter.id}',
  );
}

/// How far a member is in [book], 0–100, by the furthest place they
/// reached ([reachToken], from recaps) or their saved place.
double progressPctOf(Book book, {int reachToken = 0}) {
  if (book.tokenCount <= 0) return 0;
  final at = book.currentToken + 1 > reachToken
      ? book.currentToken + 1
      : reachToken;
  return (at / book.tokenCount * 100).clamp(0, 100).toDouble();
}

/// Where a member without the book can get it.
sealed class ClubBookSource {
  const ClubBookSource();

  /// Read the club's [ClubBook.source] (and, without one, recognise a
  /// bundled starter book by its title).
  static ClubBookSource of(ClubBook book) {
    final source = book.source ?? '';
    final colon = source.indexOf(':');
    final kind = colon < 0 ? '' : source.substring(0, colon);
    final key = colon < 0 ? '' : source.substring(colon + 1);
    if (kind == 'starter') {
      final s = kStarterBooks.where((b) => b.id == key).firstOrNull;
      if (s != null) return StarterSource(s);
    }
    if ((kind == 'gutenberg' || kind == 'wikisource') && key.isNotEmpty) {
      return CatalogSourceRef(
        CatalogBook(
          source: kind == 'gutenberg'
              ? CatalogSource.gutenberg
              : CatalogSource.wikisource,
          key: key,
          title: book.title,
          author: book.author,
          language: CatalogLanguage.forLocale(book.language),
        ),
      );
    }
    final starter = kStarterBooks
        .where(
          (s) => isSameBook(book, title: s.title, author: s.author),
        )
        .firstOrNull;
    if (starter != null) return StarterSource(starter);
    return const UnknownSource();
  }
}

/// A book that ships inside the app: added at once, no network.
class StarterSource extends ClubBookSource {
  const StarterSource(this.book);
  final StarterBook book;
}

/// A free classic with a known catalog entry: one download.
class CatalogSourceRef extends ClubBookSource {
  const CatalogSourceRef(this.book);
  final CatalogBook book;
}

/// Nothing known: the app can still look in Free classics by title, and
/// otherwise the member gets their own copy.
class UnknownSource extends ClubBookSource {
  const UnknownSource();
}

/// The catalog listing that is this club book, if any (title and author
/// checked, so a search hit for a different book isn't offered).
CatalogBook? pickCatalogMatch(ClubBook club, List<CatalogBook> results) =>
    results
        .where(
          (b) =>
              !b.isCollection &&
              isSameBook(club, title: b.title, author: b.author),
        )
        .firstOrNull;

/// Library books members linked to a club by hand ("This is the club
/// book"), on this device: club id → book id.
class ClubBookLinks {
  ClubBookLinks(this._prefs);

  final SharedPreferences _prefs;
  static const _key = 'clubs.bookLinks';

  Map<String, ({String bookKey, String bookId})> get all {
    try {
      final raw = _prefs.getString(_key);
      if (raw == null) return {};
      final out = <String, ({String bookKey, String bookId})>{};
      (jsonDecode(raw) as Map).forEach((k, v) {
        if (k is String && v is Map && v['k'] is String && v['b'] is String) {
          out[k] = (bookKey: v['k'] as String, bookId: v['b'] as String);
        }
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  /// The linked book, for the club's current book only ([bookKey]).
  String? bookFor(String clubId, String bookKey) {
    final v = all[clubId];
    return v != null && v.bookKey == bookKey ? v.bookId : null;
  }

  Future<void> link(String clubId, String bookKey, String bookId) =>
      _save(all..[clubId] = (bookKey: bookKey, bookId: bookId));

  Future<void> forget(String clubId) => _save(all..remove(clubId));

  Future<void> _save(Map<String, ({String bookKey, String bookId})> links) =>
      _prefs.setString(
        _key,
        jsonEncode({
          for (final e in links.entries)
            e.key: {'k': e.value.bookKey, 'b': e.value.bookId},
        }),
      );
}

final clubBookLinksProvider = Provider<ClubBookLinks>(
  (ref) => ClubBookLinks(ref.watch(sharedPrefsProvider)),
);
