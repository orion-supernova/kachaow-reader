import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/notifications/notifications.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../social/social_auth.dart';
import 'club_providers.dart';

/// Book club nudges without remote push: when the app goes to the
/// background with club posts you can safely read and haven't opened, one
/// local notification is set for a little later ("Your club posted about
/// chapters you've read."). Opening the app first cancels it. At most one
/// a day, never a word of what a post says, and never a prompt for
/// permission unless the reader turns nudges on in a club's settings.

/// The notification id of the club nudge.
const int kClubNudgeId = 4402;

/// Whether a nudge should be set when the app goes to the background.
@visibleForTesting
bool shouldScheduleClubNudge({
  required bool enabled,
  required int unread,
  required DateTime now,
  DateTime? lastFiredAt,
}) {
  if (!enabled || unread <= 0) return false;
  if (lastFiredAt == null) return true;
  return now.difference(lastFiredAt) >= ClubNudges.minGap;
}

/// The seam to the system, so the timing logic is testable.
abstract class ClubNudgeScheduler {
  Future<bool> isAllowed();
  Future<bool> requestPermission();
  Future<void> scheduleAt(DateTime at, {required String title, required String body});
  Future<void> cancel();
}

class LocalClubNudgeScheduler implements ClubNudgeScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool get _supported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  Future<bool> _init() async {
    if (!_supported) return false;
    if (_ready) return true;
    tzdata.initializeTimeZones();
    await AppNotifications.instance.init();
    _ready = true;
    return true;
  }

  @override
  Future<bool> isAllowed() async =>
      await _init() && await AppNotifications.instance.isAllowed();

  @override
  Future<bool> requestPermission() async =>
      await _init() && await AppNotifications.instance.requestPermission();

  @override
  Future<void> scheduleAt(
    DateTime at, {
    required String title,
    required String body,
  }) async {
    if (!await _init()) return;
    await _plugin.zonedSchedule(
      id: kClubNudgeId,
      title: title,
      body: body,
      // An absolute moment: UTC needs no local zone lookup.
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      payload: 'clubs',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'club_posts',
          title,
          channelDescription: body,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: const DarwinNotificationDetails(),
        macOS: const DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel() async {
    if (!await _init()) return;
    await _plugin.cancel(id: kClubNudgeId);
  }
}

final clubNudgeSchedulerProvider = Provider<ClubNudgeScheduler>(
  (ref) => LocalClubNudgeScheduler(),
);

class ClubNudges {
  ClubNudges(this._ref, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _now;

  /// Quiet time between nudges.
  static const minGap = Duration(hours: 20);

  /// How long after leaving the app the nudge comes.
  static const delay = Duration(hours: 2);

  static const _enabledKey = 'clubs.nudges.enabled';
  static const _scheduledKey = 'clubs.nudges.scheduledFor';
  static const _firedKey = 'clubs.nudges.lastFiredAt';

  ClubNudgeScheduler get _scheduler => _ref.read(clubNudgeSchedulerProvider);

  bool get enabled =>
      _ref.read(sharedPrefsProvider).getBool(_enabledKey) ?? true;

  /// Turns nudges on (asking for permission, once) or off. Answers whether
  /// they are on afterwards.
  Future<bool> setEnabled(bool on) async {
    final prefs = _ref.read(sharedPrefsProvider);
    if (!on) {
      await prefs.setBool(_enabledKey, false);
      await _cancelPending();
      return false;
    }
    final allowed = await _scheduler.requestPermission();
    await prefs.setBool(_enabledKey, allowed);
    return allowed;
  }

  DateTime? _read(String key) {
    final v = _ref.read(sharedPrefsProvider).getInt(key);
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  /// The app came back: a nudge that hasn't fired yet is cancelled; one
  /// that fired is remembered (for the daily limit). Club badges refresh.
  Future<void> appResumed() async {
    await _cancelPending();
    if (_ref.read(socialAuthProvider).signedIn) {
      _ref.invalidate(clubsProvider);
      preloadClubs(_ref);
    }
  }

  Future<void> _cancelPending() async {
    final prefs = _ref.read(sharedPrefsProvider);
    final scheduled = _read(_scheduledKey);
    if (scheduled == null) return;
    if (!_now().isBefore(scheduled)) {
      await prefs.setInt(_firedKey, scheduled.millisecondsSinceEpoch);
    } else {
      try {
        await _scheduler.cancel();
      } catch (_) {}
    }
    await prefs.remove(_scheduledKey);
  }

  void appOpened() => preloadClubs(_ref);

  /// The app went to the background: set one nudge if there are new posts
  /// you can safely read.
  Future<void> appPaused() async {
    if (!_ref.read(socialAuthProvider).signedIn) return;
    final unread = _ref.read(clubsProvider).value?.unread ?? 0;
    final now = _now();
    if (!shouldScheduleClubNudge(
      enabled: enabled,
      unread: unread,
      now: now,
      lastFiredAt: _read(_firedKey),
    )) {
      return;
    }
    if (_read(_scheduledKey) != null) return;
    try {
      if (!await _scheduler.isAllowed()) return;
      final l10n = lookupAppLocalizations(
        Locale(_ref.read(settingsProvider).localeCode),
      );
      final at = now.add(delay);
      await _scheduler.scheduleAt(
        at,
        title: l10n.clubNudgeTitle,
        body: l10n.clubNudgeBody,
      );
      await _ref
          .read(sharedPrefsProvider)
          .setInt(_scheduledKey, at.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('Club nudge not set: $e');
    }
  }
}

final clubNudgesProvider = Provider<ClubNudges>(ClubNudges.new);

/// Hands app lifecycle changes to [ClubNudges]. Wraps the home shell.
class ClubNudgeWatcher extends ConsumerStatefulWidget {
  const ClubNudgeWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ClubNudgeWatcher> createState() => _ClubNudgeWatcherState();
}

class _ClubNudgeWatcherState extends ConsumerState<ClubNudgeWatcher>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The app opened: fetch club updates for the badges.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(clubNudgesProvider).appOpened();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final nudges = ref.read(clubNudgesProvider);
    if (state == AppLifecycleState.paused) unawaited(nudges.appPaused());
    if (state == AppLifecycleState.resumed) unawaited(nudges.appResumed());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
