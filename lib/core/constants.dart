import 'package:flutter/widgets.dart';

/// The ORP pivot red — the single saturated accent across the whole app.
const Color kOrpRed = Color(0xFFE53E3E);

/// Layout breakpoint: below this logical width the app uses the mobile
/// (full-screen, gesture-first) layout; at or above it, the desktop
/// sidebar layout.
const double kDesktopBreakpoint = 840;

/// Horizontal position of the fixed ORP axis, as a fraction of the
/// reader viewport width. Slightly left of center so long words have
/// room to extend rightward.
const double kOrpAxisFraction = 0.42;

/// Supported import formats, keyed by lowercase file extension.
const Set<String> kSupportedExtensions = {
  'epub', 'pdf', 'docx', 'txt', 'md', //
  'html', 'htm', 'xhtml', //
  'markdown', 'docm', 'dotx', 'dotm', 'rtf', 'odt', 'ott', 'fodt', //
  'fb2', 'fbz', 'zip', 'mobi', 'azw', 'azw3', 'prc', 'pdb', //
};

/// Long-press delay for in-app context menus — noticeably quicker than the
/// framework's 500 ms default, so a held finger gets the menu fast without
/// colliding with taps or scroll drags.
const Duration kQuickLongPress = Duration(milliseconds: 280);

/// The app's display name, as shown in the window title and About.
const String kAppName = 'Ka-Chaow Reader';

/// The marketing version shown in Settings → About. `package_info_plus` isn't
/// a dependency (and an offline reader shouldn't grow one for a label), so
/// this mirrors pubspec.yaml's `version:` — bump the two together.
const String kAppVersion = '1.0.36';

/// The build number (pubspec.yaml's `+N`), for issue reports. deploy.sh
/// bumps it with the version.
const String kAppBuild = '36';
