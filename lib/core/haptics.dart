import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// The app's haptic vocabulary — four intents, used consistently:
///
///  * [tap] — light: opening things (a book, a screen, an import).
///  * [tick] — selection: discrete value changes (segments, switches,
///    slider detents, WPM steps, menu picks).
///  * [press] — medium: significant moments (play/pause, long-press menus,
///    adding a bookmark).
///  * [success] — heavy: rare, earned moments (a purchase, a finished book).
///
/// No-ops on platforms without a vibration motor.
abstract final class Haptics {
  static bool get _supported => !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  static void tap() {
    if (_supported) HapticFeedback.lightImpact();
  }

  static void tick() {
    if (_supported) HapticFeedback.selectionClick();
  }

  static void press() {
    if (_supported) HapticFeedback.mediumImpact();
  }

  /// heavy: a completed purchase, a finished book — rare, earned moments.
  static void success() {
    if (_supported) HapticFeedback.heavyImpact();
  }
}
