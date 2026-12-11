import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'logger.dart';

/// Why a tap is worth a log line.
enum TapReason {
  /// Within a short window after a navigation or dock change.
  afterNav,

  /// The third (or later) tap in a few seconds with nothing changing: the
  /// "every tap is ignored" freeze.
  dead,
}

/// A completed tap the tracker wants logged.
class TapEvent {
  const TapEvent(this.position, this.reason, this.streak);
  final Offset position;
  final TapReason reason;

  /// Taps in the current window with no change between them.
  final int streak;
}

/// The pure part of the dead-tap detector: turns pointer events into taps
/// (down and up, no travel past [slop], quicker than [maxTapDuration]) and
/// decides which to log: those within [navWindow] of a [noteChange], and
/// those that make [deadCount]+ taps within [deadWindow] with no change.
/// At most [maxPerMinute] taps are reported.
class TapTracker {
  TapTracker({
    DateTime Function()? clock,
    this.slop = 18,
    this.maxTapDuration = const Duration(milliseconds: 700),
    this.navWindow = const Duration(seconds: 3),
    this.deadCount = 3,
    this.deadWindow = const Duration(seconds: 5),
    this.maxPerMinute = 30,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final double slop;
  final Duration maxTapDuration;
  final Duration navWindow;
  final int deadCount;
  final Duration deadWindow;
  final int maxPerMinute;

  final Map<int, ({Offset at, DateTime time, bool moved})> _down = {};
  final ListQueue<DateTime> _taps = ListQueue();
  final ListQueue<DateTime> _reported = ListQueue();
  DateTime? _lastChange;

  /// A route, sheet or dock change: opens the after-nav window and ends any
  /// dead-tap streak.
  void noteChange() {
    _lastChange = _clock();
    _taps.clear();
  }

  /// Feeds one pointer event; answers a tap worth logging, else null.
  TapEvent? handle(PointerEvent e) {
    if (e is PointerDownEvent) {
      _down[e.pointer] = (at: e.position, time: _clock(), moved: false);
      return null;
    }
    if (e is PointerMoveEvent) {
      final d = _down[e.pointer];
      if (d != null && !d.moved && (e.position - d.at).distance > slop) {
        _down[e.pointer] = (at: d.at, time: d.time, moved: true);
      }
      return null;
    }
    if (e is PointerCancelEvent) {
      _down.remove(e.pointer);
      return null;
    }
    if (e is! PointerUpEvent) return null;
    final d = _down.remove(e.pointer);
    if (d == null || d.moved) return null;
    final now = _clock();
    if (now.difference(d.time) > maxTapDuration) return null;

    _taps.addLast(now);
    while (_taps.isNotEmpty && now.difference(_taps.first) > deadWindow) {
      _taps.removeFirst();
    }
    final last = _lastChange;
    final TapReason reason;
    if (last != null && now.difference(last) <= navWindow) {
      reason = TapReason.afterNav;
    } else if (_taps.length >= deadCount) {
      reason = TapReason.dead;
    } else {
      return null;
    }
    while (_reported.isNotEmpty &&
        now.difference(_reported.first) > const Duration(minutes: 1)) {
      _reported.removeFirst();
    }
    if (_reported.length >= maxPerMinute) return null;
    _reported.addLast(now);
    return TapEvent(d.at, reason, _taps.length);
  }
}

/// Render types that say nothing about who took a tap.
const _boring = {
  'RenderSemanticsAnnotations',
  'RenderRepaintBoundary',
  'RenderPadding',
  'RenderPositionedBox',
  'RenderConstrainedBox',
  'RenderDecoratedBox',
  'RenderFlex',
  'RenderStack',
  'RenderView',
  'RenderMouseRegion',
  'RenderCustomPaint',
  'RenderLimitedBox',
  'RenderClipRRect',
  'RenderClipRect',
  'RenderClipPath',
  'RenderPhysicalModel',
  'RenderPhysicalShape',
  'RenderOpacity',
  'RenderAnimatedOpacity',
  'RenderTransform',
  'RenderFittedBox',
  'RenderIndexedStack',
  'RenderMetaData',
  'RenderBlockSemantics',
  'RenderExcludeSemantics',
  'RenderMergeSemantics',
  'RenderFocusTrap',
  'RenderAnnotatedRegion',
  '_RenderTheaterMarker',
  '_RenderColoredBox',
  '_RenderLayoutBuilder',
  '_RenderInkFeatures',
  'RenderCustomMultiChildLayoutBox',
  'RenderFractionallySizedOverflowBox',
  'RenderSliverToBoxAdapter',
  'RenderSliverPadding',
  'RenderViewport',
  'RenderShrinkWrappingViewport',
};

/// Types worth flagging wherever they appear in a hit path.
const _flagged = [
  'AbsorbPointer',
  'IgnorePointer',
  'Offstage',
  'ModalBarrier',
  'Barrier',
  'Theater',
  'PointerListener',
];

/// The hit-test path in a few words: generics stripped, uninteresting
/// layout boxes skipped, repeats folded (`RenderPointerListener×3`), at
/// most [max] entries, leaf first. Flagged types deeper in the path are
/// appended after `…` so a swallowing layer is never cut off.
List<String> summarizeHitPath(Iterable<String> types, {int max = 6}) {
  final cleaned = <String>[];
  for (final raw in types) {
    final t = raw.replaceAll(RegExp(r'<.*>$'), '');
    if (_boring.contains(t)) continue;
    cleaned.add(t);
  }
  final folded = <(String, int)>[];
  for (final t in cleaned) {
    if (folded.isNotEmpty && folded.last.$1 == t) {
      folded[folded.length - 1] = (t, folded.last.$2 + 1);
    } else {
      folded.add((t, 1));
    }
  }
  String show((String, int) e) => e.$2 > 1 ? '${e.$1}×${e.$2}' : e.$1;
  final out = folded.take(max).map(show).toList();
  if (folded.length > max) {
    final extra = folded
        .skip(max)
        .where((e) => _flagged.any(e.$1.contains))
        .map(show)
        .toSet()
        .take(3);
    out
      ..add('…')
      ..addAll(extra);
  }
  return out;
}

/// The widgets above [target] that decide where taps go: navigators, the
/// routes (`route:_BackGuardRoute`), overlays, barriers and pointer
/// blockers that are switched on. Found by walking the element tree, which
/// only happens for the few taps that get logged.
List<String> describeTapOwners(RenderObject target, {int max = 8}) {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return const [];
  List<String>? found;
  void visit(Element e, List<String> chain) {
    if (found != null) return;
    final label = _ownerLabel(e);
    final next = label == null ? chain : [...chain, label];
    if (e is RenderObjectElement && identical(e.renderObject, target)) {
      found = next;
      return;
    }
    e.visitChildElements((c) => visit(c, next));
  }

  try {
    visit(root, const []);
  } catch (_) {
    return const [];
  }
  final chain = found ?? const [];
  return chain.length <= max ? chain : chain.sublist(chain.length - max);
}

String? _ownerLabel(Element e) {
  final w = e.widget;
  if (w is Navigator) {
    final key = w.key;
    return key is GlobalKey ? 'Navigator(${_keyLabel(key)})' : 'Navigator';
  }
  if (w is Overlay) return 'Overlay';
  if (w is ModalBarrier) return 'ModalBarrier';
  if (w is AbsorbPointer) return w.absorbing ? 'AbsorbPointer' : null;
  if (w is IgnorePointer) return w.ignoring ? 'IgnorePointer' : null;
  if (w is Offstage) return w.offstage ? 'Offstage' : null;
  final type = w.runtimeType.toString();
  if (type.startsWith('_ModalScope')) {
    try {
      final route = (w as dynamic).route as Route<dynamic>;
      return 'route:${_routeType(route)}';
    } catch (_) {
      return 'route';
    }
  }
  if (type == 'ReaderDockHost') return 'ReaderDockHost';
  return null;
}

String _keyLabel(GlobalKey key) {
  if (identical(key, TapProbe.rootNavigatorKey)) return 'root';
  final m = RegExp(r'#\w+ ([^\]]+)\]').firstMatch(key.toString());
  return m?.group(1)?.trim() ?? '?';
}

String _routeType(Route<dynamic> route) =>
    route.runtimeType.toString().replaceAll(RegExp(r'<.*>$'), '');

/// Glue between the pointer router and [TapTracker]: watches every pointer
/// event app-wide (a global route, so nothing can swallow it first) and
/// logs the taps the tracker picks with their hit-test path and owners.
class TapProbe {
  TapProbe._();

  static final TapProbe instance = TapProbe._();

  TapTracker tracker = TapTracker();

  /// The app navigator's key, named `root` in owner chains.
  static GlobalKey? rootNavigatorKey;

  /// Extra fields for every tap line (the reader dock's state).
  Map<String, Object?> Function()? contextFields;

  bool _installed = false;

  /// A navigation or dock change happened (see [TapTracker.noteChange]).
  static void noteChange() => instance.tracker.noteChange();

  void install() {
    if (_installed) return;
    _installed = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onEvent);
  }

  void _onEvent(PointerEvent e) {
    final tap = tracker.handle(e);
    if (tap == null) return;
    try {
      final result = HitTestResult();
      WidgetsBinding.instance.hitTestInView(result, e.position, e.viewId);
      final path = result.path.map((h) => h.target).toList();
      final leaf = path.whereType<RenderObject>().firstOrNull;
      final fields = <String, Object?>{
        'at': '${tap.position.dx.round()},${tap.position.dy.round()}',
        'streak': tap.streak,
        'path': summarizeHitPath(
          path.map((t) => t.runtimeType.toString()),
        ).join('>'),
        'owners': leaf == null ? '' : describeTapOwners(leaf).join('>'),
        ...?contextFields?.call(),
      };
      if (tap.reason == TapReason.dead) {
        Log.w('tap', 'dead', fields);
      } else {
        Log.i('tap', 'afterNav', fields);
      }
    } catch (error) {
      Log.d('tap', 'probe failed', {'error': error.runtimeType});
    }
  }
}
