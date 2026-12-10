import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/notifications/notifications.dart';
import 'celebration.dart';
import 'celebration_screen.dart';

/// The app's root navigator, so a notification tap can open a screen from
/// outside the widget tree.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Sets up local notifications and routes taps on goal notifications to
/// their celebration — both while running and when a tap cold-starts the
/// app. Call once from main, after [runApp].
void installGoalNotifications(SharedPreferences prefs) {
  final n = AppNotifications.instance;
  unawaited(n.init());
  n.taps.listen((p) => openCelebrationFromPayload(prefs, p));
  unawaited(
    n.takeLaunchPayload().then((p) {
      if (p != null) openCelebrationFromPayload(prefs, p);
    }),
  );
}

/// Opens the celebration a notification [payload] points at, once the
/// navigator exists. Unknown payloads are ignored.
void openCelebrationFromPayload(
  SharedPreferences prefs,
  String payload, {
  GlobalKey<NavigatorState>? navigator,
  int attempts = 20,
}) {
  final key = Celebration.keyFromPayload(payload);
  if (key == null) return;
  Celebration? found;
  for (final c in CelebrationLedger(prefs).load().reversed) {
    if (c.key == key) {
      found = c;
      break;
    }
  }
  if (found == null) return;
  final nav = (navigator ?? rootNavigatorKey).currentState;
  if (nav == null) {
    // Cold start: the app's first frame isn't up yet.
    if (attempts > 0) {
      Timer(
        const Duration(milliseconds: 150),
        () => openCelebrationFromPayload(
          prefs,
          payload,
          navigator: navigator,
          attempts: attempts - 1,
        ),
      );
    }
    return;
  }
  unawaited(nav.push(celebrationRoute(found)));
}
