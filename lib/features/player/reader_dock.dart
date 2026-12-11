import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/log/log.dart';
import '../../core/nav/ka_book_route.dart';
import '../../core/theme/ka_tokens.dart';
import '../../data/db/app_database.dart';
import '../audio/listen_session.dart';
import '../goals/goal_notifications.dart' show rootNavigatorKey;
import '../library/cover_art.dart';
import '../reader/reader_screen.dart';

/// Where the docked reader is.
enum ReaderDockState {
  /// No book open in the dock.
  idle,

  /// The reader fills the screen.
  expanded,

  /// The reader keeps running out of sight (narration goes on) and the
  /// mini-player stands in for it above the tab bar.
  minimized,
}

/// The reader as a persistent player: books open in a layer above the app's
/// own navigator ([ReaderDockHost]), so a book that is being listened to can
/// be *minimized* — the reader stays alive off screen, narration and the
/// lock-screen controls carry on, and a mini-player floats over the tabs
/// until the reader is expanded again or the listening is stopped.
///
/// Open books with [openReader]; it falls back to a plain push where no
/// host is mounted (tests, widgets pumped on their own).
class ReaderDock extends ChangeNotifier {
  ReaderDock._();

  static final ReaderDock instance = ReaderDock._();

  _ReaderDockHostState? _host;

  /// Whether a [ReaderDockHost] is mounted (the real app).
  bool get attached => _host != null;

  ReaderDockState _state = ReaderDockState.idle;
  ReaderDockState get state => _state;

  Book? _book;

  /// The book open in the dock (null when idle).
  Book? get book => _book;

  ListenSession? _session;

  /// The docked reader's Listen session (null when no reader is docked).
  /// Its controller is the source of truth for play state and position.
  ListenSession? get session => _session;

  /// The mini-player shows: a reader is docked and out of sight.
  bool get showsMiniPlayer =>
      _state == ReaderDockState.minimized && _book != null;

  void _notify() => notifyListeners();

  void _set(ReaderDockState s) {
    if (_state == s) return;
    Log.i('dock', 'state', {'from': _state.name, 'to': s.name});
    TapProbe.noteChange();
    _state = s;
    notifyListeners();
  }

  /// Opens [book] in the dock (replacing any docked book). Returns false
  /// when there's no host, so the caller pushes the reader itself.
  bool open(Book book) {
    final host = _host;
    if (host == null) return false;
    host._open(book);
    return true;
  }

  void minimize() => _host?._minimize();
  void expand() => _host?._expand();

  /// Closes the docked reader (stops narration).
  void close() => _host?._close();

  /// Called by the docked reader: its Listen session, for the mini-player.
  void attachSession(ListenSession session, Book book) {
    _session = session;
    if (_book?.id == book.id) _book = book;
    notifyListeners();
  }

  void detachSession(ListenSession session) {
    if (_session != session) return;
    _session = null;
    notifyListeners();
  }

  /// Puts [book] in the minimized state without a host (widget tests and
  /// screenshots of the mini-player); null clears it.
  @visibleForTesting
  void debugShowMinimized(Book? book, {ListenSession? session}) {
    _book = book;
    _session = session;
    _state = book == null ? ReaderDockState.idle : ReaderDockState.minimized;
    notifyListeners();
  }

  /// Whether [context] sits inside the dock (the reader offers "minimize"
  /// only there).
  static bool isDocked(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DockScope>() != null;

  /// Watches the app's own navigator: anything pushed there while the
  /// reader is expanded (a notification opening Stats, a shared file being
  /// imported) would land unseen beneath the reader, so the reader steps
  /// aside to the mini-player.
  late final NavigatorObserver rootObserver = _RootObserver(this);
}

/// Opens [book] in the reader: in the dock when the app's host is mounted,
/// else pushed on [context]'s navigator as a plain page.
Future<void> openReader(BuildContext context, Book book) async {
  if (ReaderDock.instance.open(book)) return;
  await Navigator.of(context, rootNavigator: true).push(
    bookOpenRoute<void>(book, (_) => ReaderScreen(book: book)),
  );
}

/// The route a book opens by: its cover, wherever it sits on screen, lifts
/// and swings open into [builder]'s page (see [KaBookOpenRoute]).
KaBookOpenRoute<T> bookOpenRoute<T>(Book book, WidgetBuilder builder) {
  return KaBookOpenRoute<T>(
    builder: builder,
    cover: BookCoverArt(book: book, frame: false),
    origin: () {
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      final screen = view == null ? null : view.physicalSize / view.devicePixelRatio;
      return KaBookOrigin.rectOf(book.id, screen: screen);
    },
  );
}

class _RootObserver extends NavigatorObserver {
  _RootObserver(this.dock);

  final ReaderDock dock;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is _BackGuardRoute) return;
    if (dock.state == ReaderDockState.expanded) {
      Log.i('dock', 'root push while expanded: minimizing', {
        'route': LogNavigatorObserver.describe(route),
      });
      // After this frame: the push is still being processed.
      scheduleMicrotask(dock.minimize);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _guardGone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _guardGone(route);

  void _guardGone(Route<dynamic> route) {
    final host = dock._host;
    if (route is! _BackGuardRoute || host == null) return;
    if (host._guard == route && !host._removingGuard) {
      // Something cleared the app's stack (popUntil first): the reader
      // can't sit over it unseen any more.
      Log.w('dock', 'guard removed from outside: minimizing');
      host._guard = null;
      scheduleMicrotask(dock.minimize);
    }
  }
}

/// Marks the dock's subtree (see [ReaderDock.isDocked]).
class _DockScope extends InheritedWidget {
  const _DockScope({required super.child});

  @override
  bool updateShouldNotify(_DockScope oldWidget) => false;
}

/// The layer the docked reader lives in. Wraps the app's navigator (in
/// `MaterialApp.builder`), so it sits above every route: expanded, the
/// reader covers the app; minimized, it stays mounted but offstage.
class ReaderDockHost extends StatefulWidget {
  const ReaderDockHost({super.key, required this.child, this.readerBuilder});

  final Widget child;

  /// Builds the docked page for a book; the reader by default (tests use
  /// a stand-in).
  final Widget Function(Book book)? readerBuilder;

  @override
  State<ReaderDockHost> createState() => _ReaderDockHostState();
}

class _ReaderDockHostState extends State<ReaderDockHost>
    with SingleTickerProviderStateMixin {
  final ReaderDock _dock = ReaderDock.instance;

  /// 1 = the reader in full view, 0 = slid away (minimized).
  late final AnimationController _shown = AnimationController(
    vsync: this,
    value: 1,
    duration: KaMotion.page,
    reverseDuration: KaMotion.slow,
  );

  GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  /// The docked navigator's floor. A route can't outlive its navigator, so
  /// each fresh navigator (each [_open]) gets its own: reusing a disposed one
  /// broke the second open of a book ("Cannot install a route after
  /// disposing it"), which froze the app after leaving the reader.
  _BaseRoute _base = _BaseRoute();
  _BackGuardRoute? _guard;
  bool _removingGuard = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _dock._host = this;
  }

  @override
  void dispose() {
    if (_dock._host == this) {
      _dock._host = null;
      _dock._book = null;
      _dock._session = null;
      _dock._state = ReaderDockState.idle;
    }
    _shown.dispose();
    super.dispose();
  }

  // ---- Commands ---------------------------------------------------------

  void _open(Book book) {
    Log.i('dock', 'open', {
      'book': Log.hash(book.id),
      'state': _dock._state.name,
      'generation': _generation + 1,
    });
    if (_dock._book?.id == book.id && _dock._state != ReaderDockState.idle) {
      _dock._book = book;
      _expand();
      return;
    }
    // A fresh navigator per book: the previous reader (if any) is disposed
    // at once, so two readers never speak over each other.
    setState(() {
      _generation++;
      _navKey = GlobalKey<NavigatorState>(debugLabel: 'dock$_generation');
      _base = _BaseRoute();
      _dock._book = book;
      _dock._session = null;
    });
    _shown.value = 1;
    _dock._set(ReaderDockState.expanded);
    _dock._notify();
    _pushGuard();
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) {
        Log.w('dock', 'reader push skipped', {
          'mounted': mounted,
          'generation': generation,
          'current': _generation,
        });
        return;
      }
      final nav = _navKey.currentState;
      if (nav == null) Log.w('dock', 'no docked navigator for the reader');
      final build = widget.readerBuilder ?? (b) => ReaderScreen(book: b);
      nav?.push(bookOpenRoute<void>(book, (_) => build(book)));
    });
  }

  void _minimize() {
    Log.i('dock', 'minimize', {'state': _dock._state.name});
    if (_dock._state != ReaderDockState.expanded) return;
    _removeGuard();
    FocusManager.instance.primaryFocus?.unfocus();
    _dock._set(ReaderDockState.minimized);
    if (KaMotion.reduced(context)) {
      _shown.value = 0;
    } else {
      unawaited(_shown.animateBack(0, curve: KaMotion.exit));
    }
    setState(() {});
  }

  void _expand() {
    Log.i('dock', 'expand', {
      'state': _dock._state.name,
      'hasBook': _dock._book != null,
    });
    if (_dock._book == null) return;
    if (_dock._state == ReaderDockState.expanded) return;
    _dock._set(ReaderDockState.expanded);
    _pushGuard();
    setState(() {});
    if (KaMotion.reduced(context)) {
      _shown.value = 1;
    } else {
      unawaited(_shown.animateTo(1, curve: KaMotion.emphasized));
    }
  }

  void _close() {
    Log.i('dock', 'close', {
      'state': _dock._state.name,
      'hasBook': _dock._book != null,
      'guard': _guard != null,
    });
    if (_dock._book == null) return;
    _removeGuard();
    setState(() {
      _generation++;
      _dock._book = null;
      _dock._session = null;
    });
    _dock._set(ReaderDockState.idle);
    _dock._notify();
  }

  /// The docked navigator popped back to its (empty) base: the reader was
  /// closed from inside (its close button, back, a swipe).
  void _readerClosed(int generation) {
    Log.i('dock', 'reader closed from inside', {
      'generation': generation,
      'current': _generation,
      'mounted': mounted,
    });
    if (!mounted || generation != _generation) return;
    _close();
  }

  // ---- The system back --------------------------------------------------

  /// While the reader is expanded, a guard route sits on the app's own
  /// navigator: the system back reaches it first (the app navigator is the
  /// one the platform talks to) and hands it to the docked navigator.
  void _pushGuard() {
    final root = rootNavigatorKey.currentState;
    if (root == null || _guard != null) {
      Log.w('dock', 'guard push skipped', {
        'root': root != null,
        'guard': _guard != null,
      });
      return;
    }
    Log.i('dock', 'guard push');
    final guard = _BackGuardRoute(onBack: _handleBack);
    _guard = guard;
    unawaited(root.push(guard));
  }

  void _removeGuard() {
    final guard = _guard;
    _guard = null;
    if (guard == null) return;
    final root = rootNavigatorKey.currentState;
    Log.i('dock', 'guard remove', {
      'root': root != null,
      'active': guard.isActive,
    });
    if (root == null || !guard.isActive) return;
    _removingGuard = true;
    try {
      root.removeRoute(guard);
    } finally {
      _removingGuard = false;
    }
  }

  void _handleBack() {
    final nav = _navKey.currentState;
    Log.i('dock', 'system back', {'navigator': nav != null});
    if (nav == null) return;
    unawaited(nav.maybePop());
  }

  @override
  Widget build(BuildContext context) {
    final book = _dock._book;
    final state = _dock._state;
    final generation = _generation;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (book != null)
          AnimatedBuilder(
            animation: _shown,
            builder: (context, child) {
              final t = _shown.value;
              final hidden = state == ReaderDockState.minimized && t == 0;
              return Offstage(
                offstage: hidden,
                child: IgnorePointer(
                  ignoring: state != ReaderDockState.expanded,
                  child: FractionalTranslation(
                    translation: Offset(0, 1 - t),
                    child: Opacity(
                      opacity: (0.4 + t * 0.6).clamp(0.0, 1.0),
                      child: child,
                    ),
                  ),
                ),
              );
            },
            child: _DockScope(
              child: HeroControllerScope.none(
                child: Navigator(
                  key: _navKey,
                  observers: [
                    LogNavigatorObserver('dock$generation'),
                    _DockObserver(
                      base: _base,
                      onClosed: () => _readerClosed(generation),
                    ),
                  ],
                  onGenerateInitialRoutes: (_, _) => [_base],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Notices the docked navigator falling back to its base route.
class _DockObserver extends NavigatorObserver {
  _DockObserver({required this.base, required this.onClosed});

  final Route<dynamic> base;
  final VoidCallback onClosed;

  void _check(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != base) return;
    if (route is TransitionRoute) {
      route.completed.then((_) => onClosed());
    } else {
      onClosed();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _check(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _check(route, previousRoute);
}

/// The docked navigator's empty floor: transparent, untouchable.
class _BaseRoute extends PageRoute<void> {
  _BaseRoute();

  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const IgnorePointer(child: SizedBox.expand());
}

/// An invisible route on the app's navigator that turns the system back
/// into a back for the docked reader (see `_pushGuard`).
class _BackGuardRoute extends PageRoute<void> {
  _BackGuardRoute({required this.onBack});

  final VoidCallback onBack;

  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onBack();
    },
    child: const IgnorePointer(child: SizedBox.expand()),
  );
}
