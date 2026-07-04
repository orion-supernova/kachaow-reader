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
const Set<String> kSupportedExtensions = {'epub', 'pdf', 'docx', 'txt', 'md'};

/// Long-press delay for in-app context menus — noticeably quicker than the
/// framework's 500 ms default, so a held finger gets the menu fast without
/// colliding with taps or scroll drags.
const Duration kQuickLongPress = Duration(milliseconds: 280);
