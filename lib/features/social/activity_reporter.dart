import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';
import '../clubs/club_providers.dart' show clubProgressSyncProvider;

import 'social_api.dart';
import 'social_auth.dart';
import 'social_models.dart';
import 'social_providers.dart';

/// What the reader tells the reporter about the open book.
class ActivityBook {
  const ActivityBook({
    required this.id,
    required this.title,
    required this.author,
  });

  final String id;
  final String title;
  final String author;
}

/// The seams [ActivitySession] needs, so its timing logic is testable
/// without a server or a widget tree.
abstract class ActivitySink {
  /// Whether beats should be sent at all (signed in, set up, sharing on).
  bool get sharing;

  bool isPrivateBook(String bookId);

  Future<void> beat(ActivityBook book, ActivityState state);
  Future<void> end({required bool finished});
  Future<void> clear();
}

/// Heartbeats for one open book: the first after [firstBeat] (a quick
/// peek at a book doesn't announce it), then one every [interval] while
/// the app is in front, or while it narrates in the background. Never per
/// word or per page. Closing the book marks the entry "earlier".
///
/// A private session (until the book closes) and a book kept private send
/// nothing, and switching either on mid-session clears what friends see.
class ActivitySession {
  ActivitySession({
    required this.sink,
    required this.book,
    required this.state,
    required this.isPlaying,
    this.isForeground = _appInFront,
    this.firstBeat = const Duration(seconds: 20),
    this.interval = const Duration(minutes: 2),
  }) {
    _timer = Timer(firstBeat, _tick);
  }

  final ActivitySink sink;
  final ActivityBook book;

  /// Reading or listening, asked at each beat (the mode can change).
  final ActivityState Function() state;
  final bool Function() isPlaying;
  final bool Function() isForeground;
  final Duration firstBeat;
  final Duration interval;

  Timer? _timer;
  bool _announced = false;
  bool _privateSession = false;
  bool _closed = false;

  static bool _appInFront() {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  bool get privateSession => _privateSession;

  /// Whether friend activity is on at all (signed in, set up, sharing on),
  /// i.e. whether a private session means anything.
  bool get sharingEnabled => sink.sharing;

  /// Whether friends may currently see this book.
  bool get announced => _announced;

  bool get _allowed =>
      sink.sharing && !_privateSession && !sink.isPrivateBook(book.id);

  Future<void> _tick() async {
    if (_closed) return;
    _timer = Timer(interval, _tick);
    final s = state();
    final awake =
        isForeground() || (s == ActivityState.listening && isPlaying());
    if (!awake) return;
    if (!_allowed) {
      if (_announced) await _clear();
      return;
    }
    try {
      await sink.beat(book, s);
      _announced = true;
    } catch (_) {
      // Offline or signed out: the next beat tries again.
    }
  }

  Future<void> _clear() async {
    _announced = false;
    try {
      await sink.clear();
    } catch (_) {}
  }

  /// Read without appearing, until this book is closed.
  Future<void> setPrivateSession(bool on) async {
    _privateSession = on;
    if (on && _announced) await _clear();
  }

  /// The book's "keep this one private" switch changed while it is open.
  Future<void> privacyChanged() async {
    if (!_allowed && _announced) await _clear();
  }

  /// The book was closed. [finished]: it reached the end.
  Future<void> close({bool finished = false}) async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    if (!_announced) return;
    try {
      await sink.end(finished: finished);
    } catch (_) {
      // The entry simply fades after 24 hours.
    }
  }
}

class _ApiActivitySink implements ActivitySink {
  _ApiActivitySink(this._ref);

  final Ref _ref;

  SocialApi get _api => _ref.read(socialApiProvider);

  @override
  bool get sharing {
    if (!_ref.read(socialAuthProvider).signedIn) return false;
    final profile = _ref.read(socialProfileProvider).value;
    // Unknown yet (still loading): the server checks the switch itself.
    if (profile == null) return true;
    return profile.setupComplete && profile.shareActivity;
  }

  @override
  bool isPrivateBook(String bookId) =>
      _ref.read(socialPrivacyProvider).isPrivate(bookId);

  @override
  Future<void> beat(ActivityBook book, ActivityState state) =>
      _api.beat(state: state, title: book.title, author: book.author);

  @override
  Future<void> end({required bool finished}) =>
      _api.endActivity(finished: finished);

  @override
  Future<void> clear() => _api.clearActivity();
}

/// Starts [ActivitySession]s for the reader.
class FriendActivityReporter {
  FriendActivityReporter(this._ref);

  final Ref _ref;

  /// The session of the book open right now (one reader at a time).
  ActivitySession? current;

  ActivitySession open({
    required ActivityBook book,
    required ActivityState Function() state,
    required bool Function() isPlaying,
  }) {
    final session = ActivitySession(
      sink: _ApiActivitySink(_ref),
      book: book,
      state: state,
      isPlaying: isPlaying,
    );
    current = session;
    return session;
  }

  void closed(ActivitySession session) {
    if (identical(current, session)) current = null;
  }

  /// Book clubs reading this book hear where you got to (at most once a
  /// minute per club; see [ClubProgressSync]).
  void bookClosed(ActivityBook book, double progress) {
    unawaited(
      _ref
          .read(clubProgressSyncProvider)
          .bookClosed(
            bookId: book.id,
            title: book.title,
            author: book.author,
            progress: progress,
          ),
    );
  }
}

final friendActivityReporterProvider = Provider<FriendActivityReporter>(
  FriendActivityReporter.new,
);

/// The reader's one-line hook: starts friend activity for an open book.
/// [isAudio] says whether Listen mode is on (asked at each beat).
ActivitySession startReaderActivity(
  WidgetRef ref, {
  required String bookId,
  required String title,
  required String author,
  required bool Function() isAudio,
  required bool Function() isPlaying,
}) {
  return ref
      .read(friendActivityReporterProvider)
      .open(
        book: ActivityBook(id: bookId, title: title, author: author),
        state: () =>
            isAudio() ? ActivityState.listening : ActivityState.reading,
        isPlaying: isPlaying,
      );
}

/// The reader's closing hook. [progress] is 0–1 through the book.
void endReaderActivity(
  FriendActivityReporter reporter,
  ActivitySession session, {
  required double progress,
}) {
  reporter.closed(session);
  unawaited(session.close(finished: progress >= 0.99));
  reporter.bookClosed(session.book, progress);
}

/// The reader menu's "Private session" row: flips it and says what changed.
void togglePrivateSession(BuildContext context, ActivitySession session) {
  final on = !session.privateSession;
  unawaited(session.setPrivateSession(on));
  final l10n = AppLocalizations.of(context)!;
  KaToast.show(
    context,
    icon: on ? context.icons.lock : context.icons.lockOpen,
    message: on
        ? l10n.socialPrivateSessionOnToast
        : l10n.socialPrivateSessionOffToast,
  );
}
