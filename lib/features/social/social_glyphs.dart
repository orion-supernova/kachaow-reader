import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';

/// Phosphor glyphs for friends and accounts, as plain code points (see
/// core/theme/phosphor_glyphs.dart for why): the brand logos the sign-in
/// buttons draw.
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

/// The friends and account glyphs, in the user's icon style (they live
/// in the app's icon registry, [AppIconSet]).
extension SocialIcons on BuildContext {
  IconData get navFriends => icons.friends;
  IconData get navFriendsActive => icons.friendsFilled;
  IconData get addFriendIcon => icons.addFriend;
  IconData get qrIcon => icons.qrCode;
  IconData get linkIcon => icons.link;
  IconData get blockIcon => icons.block;
  IconData get reportIcon => icons.report;
  IconData get muteIcon => icons.mute;
  IconData get signOutIcon => icons.signOut;
}
