import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import '../ui/ka_book.dart';

/// Marks where a book's cover sits on screen, so opening that book can
/// start from it: the cover lifts and swings open into the reader, and
/// closing the reader folds it back into the same place.
///
/// Wrap every on-screen cover that opens a book (the home spread, shelf
/// and grid books, the detail hero) in one, keyed by the book's id. A
/// press records which one was touched, so the book opens from the cover
/// under the finger even when the same book shows twice.
class KaBookOrigin extends StatefulWidget {
  const KaBookOrigin({super.key, required this.bookId, required this.child});

  final String bookId;
  final Widget child;

  static final Map<String, Set<_KaBookOriginState>> _live = {};
  static _KaBookOriginState? _pressed;
  static DateTime? _pressedAt;

  /// The global rect of [bookId]'s cover: the one just pressed, else the
  /// largest one that is on screen and in a visible tab. Null when the
  /// book isn't on screen.
  static Rect? rectOf(String bookId, {Size? screen}) {
    final pressed = _pressed;
    final at = _pressedAt;
    if (pressed != null &&
        pressed.mounted &&
        pressed.widget.bookId == bookId &&
        at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 3)) {
      final r = pressed._rect(screen);
      if (r != null) return r;
    }
    Rect? best;
    for (final s in _live[bookId] ?? const <_KaBookOriginState>{}) {
      final r = s._rect(screen);
      if (r == null) continue;
      if (best == null || r.width * r.height > best.width * best.height) {
        best = r;
      }
    }
    return best;
  }

  @override
  State<KaBookOrigin> createState() => _KaBookOriginState();
}

class _KaBookOriginState extends State<KaBookOrigin> {
  String? _id;

  void _register() {
    _id = widget.bookId;
    KaBookOrigin._live.putIfAbsent(_id!, () => {}).add(this);
  }

  void _unregister() {
    final id = _id;
    if (id == null) return;
    final set = KaBookOrigin._live[id];
    set?.remove(this);
    if (set != null && set.isEmpty) KaBookOrigin._live.remove(id);
    if (KaBookOrigin._pressed == this) KaBookOrigin._pressed = null;
  }

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(KaBookOrigin old) {
    super.didUpdateWidget(old);
    if (old.bookId != widget.bookId) {
      _unregister();
      _register();
    }
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  Rect? _rect(Size? screen) {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (r.isEmpty) return null;
    if (screen != null && !r.overlaps(Offset.zero & screen)) return null;
    return r;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) {
      KaBookOrigin._pressed = this;
      KaBookOrigin._pressedAt = DateTime.now();
    },
    child: widget.child,
  );
}

/// "Open the book": the route the reader arrives by. The cover lifts from
/// where it sat ([origin]), grows toward the screen and swings open on its
/// spine; behind it the first page spreads out to fill the screen. Closing
/// runs it backward — the page gathers into the book and the cover folds
/// shut where the book lives. Under reduce motion, or with no origin on
/// screen, it is a plain fade.
///
/// The animation runs only while the book opens or closes; nothing moves
/// while you read.
class KaBookOpenRoute<T> extends PageRoute<T> {
  KaBookOpenRoute({
    required this.builder,
    required this.cover,
    required this.origin,
    super.settings,
  });

  final WidgetBuilder builder;

  /// The book's cover art (no frame: the route draws the book object).
  final Widget cover;

  /// Where the cover sits now (resolved again when closing, since the
  /// page behind may have scrolled or changed).
  final Rect? Function() origin;

  Rect? _openedFrom;
  Rect? _closingFrom;
  bool _resolved = false;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 620);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 460);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The shape of the tree must not change while the route lives (the
    // reader below would be rebuilt from scratch), so the choice between
    // the book opening and a plain fade is made once.
    final reduce = KaMotion.reduced(context);
    if (!reduce && !_resolved) {
      _resolved = true;
      _openedFrom = origin();
    }
    final from0 = _openedFrom;
    if (reduce || from0 == null) {
      return FadeTransition(opacity: animation, child: child);
    }
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, page) {
        final closing = animation.status == AnimationStatus.reverse;
        final Rect from;
        if (closing) {
          from = _closingFrom ??= origin() ?? from0;
        } else {
          _closingFrom = null;
          from = from0;
        }
        return _OpenBook(
          t: animation.value,
          from: from,
          screen: MediaQuery.sizeOf(context),
          cover: cover,
          page: page!,
        );
      },
    );
  }
}

/// One frame of the opening: the page growing from the cover's rect to the
/// screen, the cover swinging open on its spine in front of it.
class _OpenBook extends StatelessWidget {
  const _OpenBook({
    required this.t,
    required this.from,
    required this.screen,
    required this.cover,
    required this.page,
  });

  final double t;
  final Rect from;
  final Size screen;
  final Widget cover;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final full = Offset.zero & screen;
    // 0 – 0.3: the book lifts a little toward the middle of the screen.
    final lift = Curves.easeOutCubic.transform((t / 0.3).clamp(0.0, 1.0));
    final lifted = Rect.fromCenter(
      center: Offset.lerp(from.center, full.center, 0.12 * lift)!,
      width: from.width * (1 + 0.12 * lift),
      height: from.height * (1 + 0.12 * lift),
    );
    // 0.18 – 1: the page spreads from the book to the whole screen.
    final spread = KaMotion.emphasized.transform(
      ((t - 0.18) / 0.82).clamp(0.0, 1.0),
    );
    final pageRect = Rect.lerp(lifted, full, spread)!;
    // 0.12 – 0.62: the cover swings open on its spine.
    final swing = Curves.easeInOutCubic.transform(
      ((t - 0.12) / 0.5).clamp(0.0, 1.0),
    );
    final angle = swing * math.pi * 0.62;
    // The cover rides the page's spine edge as it grows.
    final coverRect = Rect.fromLTWH(
      pageRect.left,
      pageRect.top + (pageRect.height - lifted.height) * 0.5 * spread,
      lifted.width,
      lifted.height,
    );
    final radius = KaRadius.cover * (1 - spread);
    return Stack(
      children: [
        // The page behind the cover: the reader itself, clipped to the
        // growing leaf, fading up from paper.
        Positioned.fromRect(
          rect: pageRect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: ka.readerCanvas),
                Opacity(
                  opacity: ((spread - 0.15) / 0.6).clamp(0.0, 1.0),
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: screen.width,
                    maxWidth: screen.width,
                    minHeight: screen.height,
                    maxHeight: screen.height,
                    // A window onto the reader where it will stand: the
                    // page stays put while the leaf grows over it.
                    child: Transform.translate(
                      offset: -pageRect.topLeft,
                      child: page,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // The cover, swinging open; gone once it is edge-on.
        if (angle < math.pi / 2)
          Positioned.fromRect(
            rect: coverRect,
            child: IgnorePointer(
              child: Transform(
                alignment: Alignment.centerLeft,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0014)
                  ..rotateY(-angle),
                child: Opacity(
                  opacity: (1 - swing * swing * 0.4).clamp(0.0, 1.0),
                  child: KaBookObject(
                    cover: cover,
                    lift: 1.4 + lift * 0.4,
                    pages: false,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
