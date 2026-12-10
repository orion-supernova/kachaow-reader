import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../l10n/app_localizations.dart';
import '../../providers.dart';

/// The daily reading reminder: one local notification a day at a chosen
/// time, nudging toward the daily goal. Asked for during onboarding (after
/// the goal is set, so the ask has a reason) and never before.
abstract class GoalReminderScheduler {
  /// Whether this platform can show scheduled local notifications.
  bool get isSupported;

  /// Asks the OS for permission. True when granted.
  Future<bool> requestPermission();

  /// Schedules (or reschedules) the daily reminder.
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
  });

  Future<void> cancel();
}

/// The persisted reminder choice.
@immutable
class ReminderPrefs {
  const ReminderPrefs({required this.enabled, this.hour = 20, this.minute = 0});

  static const off = ReminderPrefs(enabled: false);

  final bool enabled;
  final int hour;
  final int minute;

  String encode() =>
      jsonEncode({'enabled': enabled, 'hour': hour, 'minute': minute});

  static ReminderPrefs decode(String? raw) {
    if (raw == null) return off;
    try {
      final m = jsonDecode(raw) as Map<String, Object?>;
      return ReminderPrefs(
        enabled: m['enabled'] == true,
        hour: (m['hour'] as num?)?.toInt().clamp(0, 23) ?? 20,
        minute: (m['minute'] as num?)?.toInt().clamp(0, 59) ?? 0,
      );
    } catch (_) {
      return off;
    }
  }
}

const kReminderPrefsKey = 'onboarding.reminder';

/// The notification id of the daily reminder.
const int kGoalReminderId = 4401;

final goalReminderSchedulerProvider = Provider<GoalReminderScheduler>(
  (ref) => LocalGoalReminderScheduler(),
);

/// The reminder choice, persisted, and the scheduling that follows it.
class ReminderNotifier extends Notifier<ReminderPrefs> {
  @override
  ReminderPrefs build() => ReminderPrefs.decode(
    ref.read(sharedPrefsProvider).getString(kReminderPrefsKey),
  );

  /// Turns the reminder on at [hour]:[minute]: asks for permission, then
  /// schedules. Returns false (and stays off) when permission is denied.
  Future<bool> enable(int hour, int minute) async {
    final scheduler = ref.read(goalReminderSchedulerProvider);
    if (!scheduler.isSupported) return false;
    final granted = await scheduler.requestPermission();
    if (!granted) {
      await _save(ReminderPrefs(enabled: false, hour: hour, minute: minute));
      return false;
    }
    await _save(ReminderPrefs(enabled: true, hour: hour, minute: minute));
    await reschedule();
    return true;
  }

  Future<void> disable() async {
    await _save(
      ReminderPrefs(enabled: false, hour: state.hour, minute: state.minute),
    );
    try {
      await ref.read(goalReminderSchedulerProvider).cancel();
    } catch (_) {}
  }

  /// Re-schedules with the current goal and language (after either
  /// changes). No-op when off.
  Future<void> reschedule() async {
    if (!state.enabled) return;
    final settings = ref.read(settingsProvider);
    final l10n = lookupAppLocalizations(Locale(settings.localeCode));
    try {
      await ref
          .read(goalReminderSchedulerProvider)
          .scheduleDaily(
            hour: state.hour,
            minute: state.minute,
            title: l10n.ob4ReminderNoteTitle,
            body: l10n.ob4ReminderNoteBody(settings.dailyGoalMinutes),
          );
    } catch (e) {
      debugPrint('Reminder scheduling failed: $e');
    }
  }

  Future<void> _save(ReminderPrefs p) async {
    state = p;
    await ref
        .read(sharedPrefsProvider)
        .setString(kReminderPrefsKey, p.encode());
  }
}

final reminderProvider = NotifierProvider<ReminderNotifier, ReminderPrefs>(
  ReminderNotifier.new,
);

/// flutter_local_notifications on iOS, Android and macOS.
class LocalGoalReminderScheduler implements GoalReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  @override
  bool get isSupported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Unknown zone: UTC offsets still schedule correctly until DST.
    }
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: darwin,
        macOS: darwin,
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    try {
      await _init();
      if (Platform.isAndroid) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
      }
      if (Platform.isIOS) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, badge: false, sound: true) ??
            false;
      }
      return await _plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: false, sound: true) ??
          false;
    } catch (e) {
      debugPrint('Notification permission failed: $e');
      return false;
    }
  }

  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    await _init();
    final now = tz.TZDateTime.now(tz.local);
    var at = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    await _plugin.cancel(id: kGoalReminderId);
    await _plugin.zonedSchedule(
      id: kGoalReminderId,
      title: title,
      body: body,
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_goal',
          'Daily reading goal',
          channelDescription: 'A daily nudge toward your reading goal',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancel() async {
    if (!isSupported) return;
    await _init();
    await _plugin.cancel(id: kGoalReminderId);
  }
}
