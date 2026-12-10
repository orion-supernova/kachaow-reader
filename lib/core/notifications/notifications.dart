import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's one door to local notifications: set-up, the permission
/// prompt, showing a notification and hearing about taps.
///
/// Shared by every feature that notifies (reading goals today, onboarding
/// may ask for permission up front), so the system prompt is requested in
/// exactly one place:
///
///  * [requestPermission] is idempotent — concurrent calls share one
///    request, and once the reader has been asked it never prompts again
///    (it only reports the current state).
///  * [show] and friends are silent no-ops until [init] has run, and on
///    platforms without local notifications, so widget tests and desktop
///    builds need no plugin.
///
/// Tests swap [instance] for a fake.
abstract class AppNotifications {
  static AppNotifications instance = _PluginNotifications();

  /// Sets the plugin up and starts listening for taps. Call once, early
  /// (main); repeated calls are ignored.
  Future<void> init();

  /// Whether notifications may currently be shown. Never prompts.
  Future<bool> isAllowed();

  /// Asks the system for permission if the reader was never asked, else
  /// reports the current state. Safe to call from anywhere, any number of
  /// times.
  Future<bool> requestPermission();

  /// Whether the system prompt has been shown before (by anyone).
  Future<bool> hasAsked();

  Future<void> show({
    required int id,
    required String title,
    required String body,
    required AppNotificationChannel channel,
    String? payload,
  });

  /// Payloads of notifications the reader tapped while the app was running.
  Stream<String> get taps;

  /// The payload of the notification that launched the app from cold, if
  /// any. Consumed: a second call returns null.
  Future<String?> takeLaunchPayload();
}

/// An Android notification channel (ignored elsewhere). Names are shown in
/// the system settings, so they're localised by the caller.
@immutable
class AppNotificationChannel {
  const AppNotificationChannel({
    required this.id,
    required this.name,
    required this.description,
  });

  final String id;
  final String name;
  final String description;
}

/// SharedPreferences key: the permission prompt has been shown.
const kNotificationsAskedPrefKey = 'notifications.permissionAsked';

class _PluginNotifications implements AppNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  bool _ready = false;
  Future<void>? _initializing;
  Future<bool>? _requesting;
  bool _launchTaken = false;

  static bool get _supported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  @override
  Future<void> init() => _initializing ??= _init();

  Future<void> _init() async {
    if (!_supported) return;
    try {
      // No permission prompt at start-up: [requestPermission] asks at a
      // moment that explains itself (setting a goal, onboarding).
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_goal'),
          iOS: darwin,
          macOS: darwin,
        ),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload;
          if (p != null && p.isNotEmpty) _taps.add(p);
        },
      );
      _ready = true;
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
  }

  @override
  Future<bool> hasAsked() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kNotificationsAskedPrefKey) ?? false;
  }

  @override
  Future<bool> isAllowed() async {
    if (!_ready) return false;
    try {
      if (Platform.isAndroid) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.areNotificationsEnabled() ??
            false;
      }
      if (Platform.isIOS) {
        final o = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return o?.isEnabled ?? false;
      }
      if (Platform.isMacOS) {
        final o = await _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return o?.isEnabled ?? false;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<bool> requestPermission() =>
      _requesting ??= _request().whenComplete(() => _requesting = null);

  Future<bool> _request() async {
    await init();
    if (!_ready) return false;
    if (await isAllowed()) return true;
    final prefs = await SharedPreferences.getInstance();
    // Asked before and still not allowed: the reader said no (or turned
    // it off in system settings). Don't nag.
    if (prefs.getBool(kNotificationsAskedPrefKey) ?? false) return false;
    await prefs.setBool(kNotificationsAskedPrefKey, true);
    try {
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
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      }
      if (Platform.isMacOS) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      }
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }
    return false;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required AppNotificationChannel channel,
    String? payload,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            color: const Color(0xFFC93030),
            category: AndroidNotificationCategory.status,
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            presentBanner: true,
            presentList: true,
          ),
          macOS: const DarwinNotificationDetails(presentAlert: true),
        ),
      );
    } catch (e) {
      debugPrint('Notification failed: $e');
    }
  }

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<String?> takeLaunchPayload() async {
    if (_launchTaken) return null;
    _launchTaken = true;
    await init();
    if (!_ready) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp ?? false) {
        return details!.notificationResponse?.payload;
      }
    } catch (_) {}
    return null;
  }
}
