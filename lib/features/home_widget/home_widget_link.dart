import 'package:flutter/foundation.dart';

/// Where a tap on a home-screen widget should take the reader.
///
/// The widgets open the app with `kachaow://widget/book?id=<book id>`
/// ("Continue") or `kachaow://widget/library` (no book yet). Built on
/// the native side (ios/ListenWidget/ReadingWidgetShared.swift,
/// android/…/ReadingWidget.kt); parsed here.
@immutable
class HomeWidgetLink {
  const HomeWidgetLink.book(String this.bookId);
  const HomeWidgetLink.library() : bookId = null;

  static const scheme = 'kachaow';
  static const host = 'widget';

  /// The book to open, or null for the library.
  final String? bookId;

  /// Null when [raw] isn't a widget link.
  static HomeWidgetLink? parse(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != scheme || uri.host != host) return null;
    final segments = uri.pathSegments;
    if (segments.isEmpty) return const HomeWidgetLink.library();
    switch (segments.first) {
      case 'book':
        final id = uri.queryParameters['id'];
        return (id == null || id.isEmpty)
            ? const HomeWidgetLink.library()
            : HomeWidgetLink.book(id);
      default:
        return const HomeWidgetLink.library();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetLink && other.bookId == bookId;

  @override
  int get hashCode => bookId.hashCode;

  @override
  String toString() => 'HomeWidgetLink(${bookId ?? 'library'})';
}
