import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../models/app_settings.dart';

/// Resolves every icon in the app to the user's chosen [AppIconStyle].
///
/// Phosphor is a neutral, platform-agnostic set (so the app doesn't read as
/// "an Android app" on iOS/macOS/Windows); Material is the classic fallback.
/// Access it via `context.icons.<name>` and feed the result to an [Icon].
class AppIconSet {
  const AppIconSet(this.style);

  final AppIconStyle style;

  IconData _pick(IconData phosphor, IconData material) =>
      style == AppIconStyle.phosphor ? phosphor : material;

  IconData get add => _pick(PhosphorIconsRegular.plus, Icons.add_rounded);
  IconData get back =>
      _pick(PhosphorIconsRegular.arrowLeft, Icons.arrow_back_rounded);
  IconData get check => _pick(PhosphorIconsRegular.check, Icons.check_rounded);
  IconData get close => _pick(PhosphorIconsRegular.x, Icons.close_rounded);
  IconData get delete =>
      _pick(PhosphorIconsRegular.trash, Icons.delete_outline_rounded);
  IconData get rename => _pick(
    PhosphorIconsRegular.pencilSimple,
    Icons.drive_file_rename_outline_rounded,
  );
  IconData get edit =>
      _pick(PhosphorIconsRegular.pencilSimple, Icons.edit_outlined);
  IconData get error =>
      _pick(PhosphorIconsRegular.warningCircle, Icons.error_outline_rounded);
  IconData get focusCrosshair => _pick(
    PhosphorIconsRegular.crosshairSimple,
    Icons.filter_center_focus_rounded,
  );
  IconData get history => _pick(
    PhosphorIconsRegular.clockCounterClockwise,
    Icons.history_rounded,
  );
  IconData get chevronDown =>
      _pick(PhosphorIconsRegular.caretDown, Icons.keyboard_arrow_down_rounded);
  IconData get lockOpen =>
      _pick(PhosphorIconsRegular.lockSimpleOpen, Icons.lock_open_rounded);
  IconData get lock =>
      _pick(PhosphorIconsRegular.lockSimple, Icons.lock_rounded);
  IconData get book =>
      _pick(PhosphorIconsRegular.bookOpen, Icons.menu_book_rounded);
  IconData get bookmark =>
      _pick(PhosphorIconsRegular.bookmarkSimple, Icons.bookmark_outline_rounded);
  IconData get bookmarkFilled =>
      _pick(PhosphorIconsFill.bookmarkSimple, Icons.bookmark_rounded);
  IconData get locate =>
      _pick(PhosphorIconsRegular.navigationArrow, Icons.my_location_rounded);
  IconData get notes => _pick(PhosphorIconsRegular.note, Icons.notes_rounded);
  IconData get pause => _pick(PhosphorIconsRegular.pause, Icons.pause_rounded);
  IconData get play =>
      _pick(PhosphorIconsRegular.play, Icons.play_arrow_rounded);
  IconData get minus => _pick(PhosphorIconsRegular.minus, Icons.remove_rounded);
  IconData get skipBack =>
      _pick(PhosphorIconsRegular.skipBack, Icons.skip_previous_rounded);
  IconData get skipForward =>
      _pick(PhosphorIconsRegular.skipForward, Icons.skip_next_rounded);
  IconData get sleep => _pick(PhosphorIconsRegular.moon, Icons.bedtime_outlined);
  IconData get wellbeing =>
      _pick(PhosphorIconsRegular.person, Icons.self_improvement_rounded);
  IconData get tune =>
      _pick(PhosphorIconsRegular.slidersHorizontal, Icons.tune_rounded);
  IconData get warning =>
      _pick(PhosphorIconsRegular.warning, Icons.warning_amber_rounded);
  IconData get globe =>
      _pick(PhosphorIconsRegular.globe, Icons.language_rounded);

  // Settings category glyphs.
  IconData get chevronRight =>
      _pick(PhosphorIconsRegular.caretRight, Icons.chevron_right_rounded);
  IconData get catReading =>
      _pick(PhosphorIconsRegular.books, Icons.auto_stories_rounded);
  IconData get catSpeed =>
      _pick(PhosphorIconsRegular.gauge, Icons.speed_rounded);
  IconData get catReadability =>
      _pick(PhosphorIconsRegular.textAa, Icons.text_fields_rounded);
  IconData get catAppearance =>
      _pick(PhosphorIconsRegular.palette, Icons.palette_rounded);
  IconData get catPacing =>
      _pick(PhosphorIconsRegular.waveform, Icons.graphic_eq_rounded);
  IconData get catSound =>
      _pick(PhosphorIconsRegular.speakerHigh, Icons.volume_up_rounded);
  IconData get sort =>
      _pick(PhosphorIconsRegular.arrowsDownUp, Icons.sort_rounded);
  IconData get info =>
      _pick(PhosphorIconsRegular.info, Icons.info_outline_rounded);
}

/// Publishes the active [AppIconSet] to the tree; rebuilds icons when the
/// user flips the style in Settings.
class AppIconScope extends InheritedWidget {
  const AppIconScope({super.key, required this.icons, required super.child});

  final AppIconSet icons;

  static AppIconSet of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppIconScope>()?.icons ??
      const AppIconSet(AppIconStyle.phosphor);

  @override
  bool updateShouldNotify(AppIconScope oldWidget) =>
      oldWidget.icons.style != icons.style;
}

extension AppIconsContext on BuildContext {
  /// The active icon set, e.g. `Icon(context.icons.play)`.
  AppIconSet get icons => AppIconScope.of(this);
}
