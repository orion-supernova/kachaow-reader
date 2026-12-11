import 'package:flutter/material.dart';
import 'phosphor_glyphs.dart';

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

  IconData get add => _pick(PhosphorRegular.plus, Icons.add_rounded);
  IconData get back =>
      _pick(PhosphorRegular.arrowLeft, Icons.arrow_back_rounded);
  IconData get check => _pick(PhosphorRegular.check, Icons.check_rounded);
  IconData get close => _pick(PhosphorRegular.x, Icons.close_rounded);
  IconData get delete =>
      _pick(PhosphorRegular.trash, Icons.delete_outline_rounded);
  IconData get rename => _pick(
    PhosphorRegular.pencilSimple,
    Icons.drive_file_rename_outline_rounded,
  );
  IconData get edit => _pick(PhosphorRegular.pencilSimple, Icons.edit_outlined);
  IconData get error =>
      _pick(PhosphorRegular.warningCircle, Icons.error_outline_rounded);
  IconData get focusCrosshair =>
      _pick(PhosphorRegular.crosshairSimple, Icons.filter_center_focus_rounded);
  IconData get history =>
      _pick(PhosphorRegular.clockCounterClockwise, Icons.history_rounded);
  IconData get chevronDown =>
      _pick(PhosphorRegular.caretDown, Icons.keyboard_arrow_down_rounded);
  IconData get chevronUp =>
      _pick(PhosphorRegular.caretUp, Icons.keyboard_arrow_up_rounded);
  IconData get lockOpen =>
      _pick(PhosphorRegular.lockSimpleOpen, Icons.lock_open_rounded);
  IconData get lock => _pick(PhosphorRegular.lockSimple, Icons.lock_rounded);
  IconData get book => _pick(PhosphorRegular.bookOpen, Icons.menu_book_rounded);
  IconData get bookmark =>
      _pick(PhosphorRegular.bookmarkSimple, Icons.bookmark_outline_rounded);
  IconData get bookmarkFilled =>
      _pick(PhosphorFill.bookmarkSimple, Icons.bookmark_rounded);
  IconData get locate =>
      _pick(PhosphorRegular.navigationArrow, Icons.my_location_rounded);
  IconData get notes => _pick(PhosphorRegular.note, Icons.notes_rounded);
  IconData get highlighter =>
      _pick(PhosphorRegular.highlighter, Icons.border_color_outlined);
  IconData get underline =>
      _pick(PhosphorRegular.textUnderline, Icons.format_underlined_rounded);
  IconData get noteEdit =>
      _pick(PhosphorRegular.notePencil, Icons.edit_note_rounded);
  IconData get copy => _pick(PhosphorRegular.copy, Icons.copy_rounded);
  IconData get lookUp =>
      _pick(PhosphorRegular.bookOpenText, Icons.menu_book_outlined);
  IconData get translate =>
      _pick(PhosphorRegular.translate, Icons.translate_rounded);
  IconData get share => _pick(PhosphorRegular.export, Icons.ios_share_rounded);
  IconData get pause => _pick(PhosphorRegular.pause, Icons.pause_rounded);
  IconData get play => _pick(PhosphorRegular.play, Icons.play_arrow_rounded);
  IconData get minus => _pick(PhosphorRegular.minus, Icons.remove_rounded);
  IconData get skipBack =>
      _pick(PhosphorRegular.skipBack, Icons.skip_previous_rounded);
  IconData get skipForward =>
      _pick(PhosphorRegular.skipForward, Icons.skip_next_rounded);
  IconData get sleep => _pick(PhosphorRegular.moon, Icons.bedtime_outlined);
  IconData get brightnessLow =>
      _pick(PhosphorRegular.sunDim, Icons.brightness_low_rounded);
  IconData get brightnessHigh =>
      _pick(PhosphorRegular.sun, Icons.brightness_high_rounded);
  IconData get warmLight =>
      _pick(PhosphorRegular.moon, Icons.nightlight_outlined);
  IconData get wellbeing =>
      _pick(PhosphorRegular.person, Icons.self_improvement_rounded);
  IconData get tune =>
      _pick(PhosphorRegular.slidersHorizontal, Icons.tune_rounded);
  IconData get warning =>
      _pick(PhosphorRegular.warning, Icons.warning_amber_rounded);
  IconData get globe => _pick(PhosphorRegular.globe, Icons.language_rounded);

  // Settings category glyphs.
  IconData get chevronRight =>
      _pick(PhosphorRegular.caretRight, Icons.chevron_right_rounded);
  IconData get catReading =>
      _pick(PhosphorRegular.books, Icons.auto_stories_rounded);
  IconData get catSpeed => _pick(PhosphorRegular.gauge, Icons.speed_rounded);
  IconData get catReadability =>
      _pick(PhosphorRegular.textAa, Icons.text_fields_rounded);
  IconData get catAppearance =>
      _pick(PhosphorRegular.palette, Icons.palette_rounded);
  IconData get catPacing =>
      _pick(PhosphorRegular.waveform, Icons.graphic_eq_rounded);
  IconData get catSound =>
      _pick(PhosphorRegular.speakerHigh, Icons.volume_up_rounded);
  IconData get sort => _pick(PhosphorRegular.arrowsDownUp, Icons.sort_rounded);
  IconData get info => _pick(PhosphorRegular.info, Icons.info_outline_rounded);

  // Reader menu glyphs.
  IconData get search =>
      _pick(PhosphorRegular.magnifyingGlass, Icons.search_rounded);
  IconData get contents =>
      _pick(PhosphorRegular.listBullets, Icons.toc_rounded);
  IconData get more =>
      _pick(PhosphorRegular.dotsThree, Icons.more_horiz_rounded);
  IconData get lineGuide =>
      _pick(PhosphorRegular.rows, Icons.view_stream_rounded);
  IconData get readPages =>
      _pick(PhosphorRegular.bookOpenText, Icons.menu_book_rounded);
  IconData get catPages =>
      _pick(PhosphorRegular.article, Icons.article_outlined);
  IconData get download =>
      _pick(PhosphorRegular.downloadSimple, Icons.download_rounded);
  IconData get retry =>
      _pick(PhosphorRegular.arrowClockwise, Icons.refresh_rounded);
  IconData get stop => _pick(PhosphorRegular.stop, Icons.stop_rounded);

  // Top-level navigation: an outline glyph at rest, filled when selected.
  IconData get navLibrary =>
      _pick(PhosphorRegular.books, Icons.auto_stories_outlined);
  IconData get navLibraryActive =>
      _pick(PhosphorFill.books, Icons.auto_stories_rounded);
  IconData get navStats =>
      _pick(PhosphorRegular.chartBar, Icons.bar_chart_outlined);
  IconData get navStatsActive =>
      _pick(PhosphorFill.chartBar, Icons.bar_chart_rounded);
  IconData get navSettings =>
      _pick(PhosphorRegular.slidersHorizontal, Icons.tune_outlined);
  IconData get navSettingsActive =>
      _pick(PhosphorFill.slidersHorizontal, Icons.tune_rounded);

  // ---- Friends and accounts ------------------------------------------------

  static const _phR = 'PhosphorRegular';
  static const _phF = 'PhosphorFill';
  static const _phPkg = 'phosphor_flutter';
  static const _users = IconData(0xe4d6, fontFamily: _phR, fontPackage: _phPkg);
  static const _usersFill = IconData(
    0xe4d6,
    fontFamily: _phF,
    fontPackage: _phPkg,
  );
  static const _userPlus = IconData(
    0xe4d0,
    fontFamily: _phR,
    fontPackage: _phPkg,
  );
  static const _qr = IconData(0xe3e6, fontFamily: _phR, fontPackage: _phPkg);
  static const _link = IconData(0xe2e2, fontFamily: _phR, fontPackage: _phPkg);
  static const _prohibit = IconData(
    0xe3de,
    fontFamily: _phR,
    fontPackage: _phPkg,
  );
  static const _flag = IconData(0xe244, fontFamily: _phR, fontPackage: _phPkg);
  static const _bellSlash = IconData(
    0xe0d4,
    fontFamily: _phR,
    fontPackage: _phPkg,
  );
  static const _signOut = IconData(
    0xe42a,
    fontFamily: _phR,
    fontPackage: _phPkg,
  );

  IconData get friends => _pick(_users, Icons.people_outline_rounded);
  IconData get friendsFilled => _pick(_usersFill, Icons.people_rounded);
  IconData get addFriend => _pick(_userPlus, Icons.person_add_alt_rounded);
  IconData get qrCode => _pick(_qr, Icons.qr_code_rounded);
  IconData get link => _pick(_link, Icons.link_rounded);
  IconData get block => _pick(_prohibit, Icons.block);
  IconData get report => _pick(_flag, Icons.outlined_flag_rounded);
  IconData get mute => _pick(_bellSlash, Icons.notifications_off_outlined);
  IconData get signOut => _pick(_signOut, Icons.logout_rounded);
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
