import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../providers.dart';
import '../recaps/recap_providers.dart';
import '../social/social_auth.dart';
import 'club_api.dart';
import 'club_book.dart';
import 'club_models.dart';

/// Club reads never auto-retry, like the rest of social: an offline or
/// signed-out answer is shown calmly and the screens refresh on their own.
Duration? _noRetry(int _, Object _) => null;

/// Your clubs with their unread counts; null when signed out.
final clubsProvider = FutureProvider<ClubsSnapshot?>((ref) async {
  final auth = ref.watch(socialAuthProvider);
  if (!auth.signedIn) return null;
  return ref.read(clubApiProvider).mine();
}, retry: _noRetry);

/// How far into a club's book the member chose to see posts (after
/// "Show anyway"). Kept for this session only: the cover comes back next
/// time the app starts.
class ClubReveal extends Notifier<double?> {
  ClubReveal(this.clubId);

  final String clubId;

  @override
  double? build() => null;

  void showUpTo(double pct) {
    if (state == null || pct > state!) state = pct;
  }

  void reset() => state = null;
}

final clubRevealProvider = NotifierProvider.family<ClubReveal, double?, String>(
  ClubReveal.new,
);

/// One club's page, filtered for spoilers by the server.
final clubPageProvider = FutureProvider.family<ClubPage?, String>((
  ref,
  clubId,
) async {
  final auth = ref.watch(socialAuthProvider);
  if (!auth.signedIn) return null;
  final reveal = ref.watch(clubRevealProvider(clubId));
  return ref.read(clubApiProvider).page(clubId, revealUpTo: reveal);
}, retry: _noRetry);

/// A club invite that arrived before the person could act on it (signed
/// out, or profile not set up yet). The Friends tab picks it up.
class PendingClubInvite extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? code) => state = code;
}

final pendingClubInviteProvider =
    NotifierProvider<PendingClubInvite, String?>(PendingClubInvite.new);

/// The member's own copy of a club book in [books], if they have one.
Book? localClubBookIn(
  List<Book> books,
  ClubBookLinks links,
  String clubId,
  ClubBook book,
) => findClubBook(book, books, linkedId: links.bookFor(clubId, book.key));

Book? localClubBook(Ref ref, String clubId, ClubBook book) => localClubBookIn(
  ref.read(booksProvider).value ?? const <Book>[],
  ref.read(clubBookLinksProvider),
  clubId,
  book,
);

/// The throttle behind [ClubProgressSync]: at most one update a minute
/// per club, only when the number moved, and finishing always goes through.
class ClubSendGate {
  ClubSendGate({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  static const minGap = Duration(minutes: 1);
  final _sent = <String, ({DateTime at, double pct, bool finished})>{};

  bool shouldSend(String clubId, double pct, {bool finished = false}) {
    final last = _sent[clubId];
    if (last == null) return true;
    if (finished && !last.finished) return true;
    if ((last.pct - pct).abs() < 0.1) return false;
    return _now().difference(last.at) >= minGap;
  }

  void sent(String clubId, double pct, {bool finished = false}) =>
      _sent[clubId] = (at: _now(), pct: pct, finished: finished);

  void failed(String clubId) => _sent.remove(clubId);
}

/// Keeps each club's view of your place in its book current, without a
/// beat per page: when a book closes in the reader, when a club page
/// opens, and from the reader's "Discuss in" row.
class ClubProgressSync {
  ClubProgressSync(this._ref, {DateTime Function()? now})
    : _gate = ClubSendGate(now: now);

  final Ref _ref;
  final ClubSendGate _gate;

  Future<void> send(String clubId, double pct, {bool finished = false}) async {
    final rounded = (pct * 10).roundToDouble() / 10;
    if (!_gate.shouldSend(clubId, rounded, finished: finished)) return;
    _gate.sent(clubId, rounded, finished: finished);
    try {
      await _ref
          .read(clubApiProvider)
          .setProgress(clubId, rounded, finished: finished);
    } catch (_) {
      // Offline: the next close or page open sends it again.
      _gate.failed(clubId);
      rethrow;
    }
  }

  /// A book closed in the reader at [progress] (0–1): every club reading
  /// it hears where you are.
  Future<void> bookClosed({
    required String bookId,
    required String title,
    required String author,
    required double progress,
  }) async {
    if (!_ref.read(socialAuthProvider).signedIn) return;
    try {
      final clubs =
          _ref.read(clubsProvider).value ??
          await _ref.read(clubApiProvider).mine();
      if (clubs == null) return;
      final links = _ref.read(clubBookLinksProvider);
      var changed = false;
      for (final c in clubs.clubs) {
        final book = c.book;
        if (book == null) continue;
        final linked = links.bookFor(c.id, book.key);
        final ours = linked != null
            ? linked == bookId
            : isSameBook(book, title: title, author: author);
        if (!ours) continue;
        final finished = progress >= 0.99;
        final pct = progress * 100;
        // Rereading an early chapter doesn't move you back.
        if (!finished && c.progressPct != null && pct <= c.progressPct!) {
          continue;
        }
        await send(c.id, pct, finished: finished);
        changed = true;
      }
      if (changed) _ref.invalidate(clubsProvider);
    } catch (_) {
      // Quietly skipped; the club page syncs on open.
    }
  }

  /// Before a club page loads: sends your place from your own copy, if it
  /// moved on since the club last heard. Answers whether it sent anything.
  Future<bool> syncFromLibrary(
    String clubId,
    ClubBook book, {
    double? known,
    bool knownFinished = false,
  }) async {
    final local = localClubBook(_ref, clubId, book);
    if (local == null || knownFinished) return false;
    final reach = _ref.read(recapReachProvider(local.id));
    final pct = progressPctOf(local, reachToken: reach);
    final finished = pct >= 99;
    if (!finished && known != null && pct <= known + 0.05) return false;
    try {
      await send(clubId, pct, finished: finished);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final clubProgressSyncProvider = Provider<ClubProgressSync>(
  ClubProgressSync.new,
);

/// Re-reads everything about clubs.
void refreshClubs(WidgetRef ref, [String? clubId]) {
  ref.invalidate(clubsProvider);
  if (clubId != null) ref.invalidate(clubPageProvider(clubId));
}

/// [unawaited] for call sites that fire and forget.
void fireAndForget(Future<void> f) => unawaited(f.catchError((_) {}));

/// The first of your clubs reading [book] (your linked copy, or the same
/// title and author), from what's already loaded. Null when none, or
/// before clubs have loaded.
ClubSummary? clubReadingBook(WidgetRef ref, Book book) {
  final clubs = ref.read(clubsProvider).value?.clubs ?? const <ClubSummary>[];
  final links = ref.read(clubBookLinksProvider);
  for (final c in clubs) {
    final b = c.book;
    if (b == null) continue;
    final linked = links.bookFor(c.id, b.key);
    if (linked != null
        ? linked == book.id
        : isSameBook(b, title: book.title, author: book.author)) {
      return c;
    }
  }
  return null;
}

/// Loads your clubs in the background (app start, coming back), so badges
/// and the reader's "Discuss in" row are ready. Signed out: nothing.
void preloadClubs(Ref ref) {
  if (!ref.read(socialAuthProvider).signedIn) return;
  ref.read(clubsProvider.future).ignore();
}
