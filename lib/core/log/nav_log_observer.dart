import 'package:flutter/material.dart';

import 'logger.dart';
import 'tap_probe.dart';

/// Logs every push, pop, remove and replace on a navigator (`nav=root`,
/// `nav=dock`), and sheets, dialogs and popups opening and closing as
/// `sheet` lines. Each change also opens the tap probe's after-navigation
/// window (see [TapProbe]).
class LogNavigatorObserver extends NavigatorObserver {
  LogNavigatorObserver(this.name);

  /// Which navigator this watches.
  final String name;

  /// `KaPageRoute`, `sheet:ModalBottomSheetRoute`, `_BackGuardRoute`,
  /// with the route's name when it has one.
  static String describe(Route<dynamic>? route) {
    if (route == null) return '-';
    final type = route.runtimeType.toString().replaceAll(RegExp(r'<.*>$'), '');
    final named = route.settings.name;
    final base = named == null || named.isEmpty ? type : '$type($named)';
    final kind = kindOf(route);
    return kind == null ? base : '$kind:$base';
  }

  /// `sheet`, `dialog` or `popup` for overlay-like routes, else null.
  static String? kindOf(Route<dynamic> route) {
    if (route is ModalBottomSheetRoute) return 'sheet';
    if (route is RawDialogRoute || route is DialogRoute) return 'dialog';
    if (route is PopupRoute) return 'popup';
    return null;
  }

  void _log(String op, Route<dynamic>? route, Route<dynamic>? other) {
    TapProbe.noteChange();
    Log.i('nav', op, {
      'nav': name,
      'route': describe(route),
      'prev': describe(other),
    });
    if (route != null && kindOf(route) != null) {
      Log.i('sheet', op == 'push' ? 'open' : 'close', {
        'nav': name,
        'route': describe(route),
      });
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('push', route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('pop', route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _log('remove', route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    TapProbe.noteChange();
    Log.i('nav', 'replace', {
      'nav': name,
      'route': describe(newRoute),
      'old': describe(oldRoute),
    });
  }
}
