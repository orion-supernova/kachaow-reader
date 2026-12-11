import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../models/app_settings.dart';

/// Phosphor glyphs for friends and accounts, as plain code points (see
/// core/theme/phosphor_glyphs.dart for why), with Material fallbacks for
/// the classic icon style.
abstract final class SocialGlyphs {
  static const _r = 'PhosphorRegular';
  static const _f = 'PhosphorFill';
  static const _pkg = 'phosphor_flutter';

  static const users = IconData(0xe4d6, fontFamily: _r, fontPackage: _pkg);
  static const usersFill = IconData(0xe4d6, fontFamily: _f, fontPackage: _pkg);
  static const userPlus = IconData(0xe4d0, fontFamily: _r, fontPackage: _pkg);
  static const userCircleFill = IconData(
    0xe4c4,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const qrCode = IconData(0xe3e6, fontFamily: _r, fontPackage: _pkg);
  static const link = IconData(0xe2e2, fontFamily: _r, fontPackage: _pkg);
  static const prohibit = IconData(0xe3de, fontFamily: _r, fontPackage: _pkg);
  static const flag = IconData(0xe244, fontFamily: _r, fontPackage: _pkg);
  static const bellSlash = IconData(0xe0d4, fontFamily: _r, fontPackage: _pkg);
  static const signOut = IconData(0xe42a, fontFamily: _r, fontPackage: _pkg);
  static const appleLogo = IconData(0xe516, fontFamily: _f, fontPackage: _pkg);
  static const googleLogo = IconData(0xe292, fontFamily: _r, fontPackage: _pkg);
}

extension SocialIcons on BuildContext {
  bool get _phosphor => icons.style == AppIconStyle.phosphor;

  IconData get navFriends =>
      _phosphor ? SocialGlyphs.users : Icons.people_outline_rounded;
  IconData get navFriendsActive =>
      _phosphor ? SocialGlyphs.usersFill : Icons.people_rounded;
  IconData get addFriendIcon =>
      _phosphor ? SocialGlyphs.userPlus : Icons.person_add_alt_rounded;
  IconData get qrIcon =>
      _phosphor ? SocialGlyphs.qrCode : Icons.qr_code_rounded;
  IconData get linkIcon => _phosphor ? SocialGlyphs.link : Icons.link_rounded;
  IconData get blockIcon => _phosphor ? SocialGlyphs.prohibit : Icons.block;
  IconData get reportIcon =>
      _phosphor ? SocialGlyphs.flag : Icons.outlined_flag_rounded;
  IconData get muteIcon =>
      _phosphor ? SocialGlyphs.bellSlash : Icons.notifications_off_outlined;
  IconData get signOutIcon =>
      _phosphor ? SocialGlyphs.signOut : Icons.logout_rounded;
}
