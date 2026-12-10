import 'package:flutter/material.dart';

import '../../models/app_settings.dart';
import '../theme/app_icons.dart';

/// Extra glyphs for the app shell (tab bar, Settings, Stats, dialogs),
/// resolved to the user's icon style like [AppIconSet].
///
/// Declared here rather than in `phosphor_glyphs.dart` (shared with other
/// areas) for the same reason that file exists: phosphor_flutter's Dart
/// layer no longer compiles, but its fonts are still bundled, so a code
/// point plus the family is all an [IconData] needs. Phosphor uses the same
/// code point in every weight, so the filled badge glyphs below are the
/// regular ones in the `PhosphorFill` family.
class ShellGlyphs {
  const ShellGlyphs(this.style);

  final AppIconStyle style;

  static const _r = 'PhosphorRegular';
  static const _f = 'PhosphorFill';
  static const _pkg = 'phosphor_flutter';

  IconData _pick(IconData phosphor, IconData material) =>
      style == AppIconStyle.phosphor ? phosphor : material;

  // Navigation.
  IconData get back => _pick(
    const IconData(
      0xe138,
      fontFamily: 'PhosphorRegular',
      fontPackage: 'phosphor_flutter',
      matchTextDirection: true,
    ),
    Icons.chevron_left_rounded,
  );

  // Settings category badges (white on a coloured tile, so filled).
  IconData get reading => _pick(
    const IconData(0xe0e6, fontFamily: _f, fontPackage: _pkg),
    Icons.auto_stories_rounded,
  );
  IconData get pages => _pick(
    const IconData(0xe0a8, fontFamily: _f, fontPackage: _pkg),
    Icons.article_rounded,
  );
  IconData get pacing => _pick(
    const IconData(0xe802, fontFamily: _f, fontPackage: _pkg),
    Icons.graphic_eq_rounded,
  );
  IconData get display => _pick(
    const IconData(0xe6c8, fontFamily: _f, fontPackage: _pkg),
    Icons.palette_rounded,
  );
  IconData get audio => _pick(
    const IconData(0xe2a6, fontFamily: _f, fontPackage: _pkg),
    Icons.headphones_rounded,
  );
  IconData get wellbeing => _pick(
    const IconData(0xe2da, fontFamily: _f, fontPackage: _pkg),
    Icons.spa_rounded,
  );
  IconData get about => _pick(
    const IconData(0xe2ce, fontFamily: _f, fontPackage: _pkg),
    Icons.info_rounded,
  );
  IconData get voice => _pick(
    const IconData(0xe44a, fontFamily: _f, fontPackage: _pkg),
    Icons.record_voice_over_rounded,
  );
  IconData get licenses => _pick(
    const IconData(0xe8f2, fontFamily: _f, fontPackage: _pkg),
    Icons.description_rounded,
  );

  // Stats.
  IconData get flame => _pick(
    const IconData(0xe624, fontFamily: _f, fontPackage: _pkg),
    Icons.local_fire_department,
  );
  IconData get flameOutline => _pick(
    const IconData(0xe624, fontFamily: _r, fontPackage: _pkg),
    Icons.local_fire_department_outlined,
  );
  IconData get trophy => _pick(
    const IconData(0xe67e, fontFamily: _f, fontPackage: _pkg),
    Icons.emoji_events_rounded,
  );
  IconData get clock => _pick(
    const IconData(0xe492, fontFamily: _f, fontPackage: _pkg),
    Icons.timer_rounded,
  );
  IconData get words => _pick(
    const IconData(0xe6ee, fontFamily: _f, fontPackage: _pkg),
    Icons.text_fields_rounded,
  );
  IconData get pace => _pick(
    const IconData(0xe2de, fontFamily: _f, fontPackage: _pkg),
    Icons.bolt_rounded,
  );
  IconData get finished => _pick(
    const IconData(0xe758, fontFamily: _f, fontPackage: _pkg),
    Icons.library_books_rounded,
  );
  IconData get target => _pick(
    const IconData(0xe47c, fontFamily: _r, fontPackage: _pkg),
    Icons.track_changes_rounded,
  );
  IconData get calendar => _pick(
    const IconData(0xe10a, fontFamily: _r, fontPackage: _pkg),
    Icons.calendar_today_rounded,
  );
  IconData get sparkle => _pick(
    const IconData(0xe6a2, fontFamily: _f, fontPackage: _pkg),
    Icons.auto_awesome_rounded,
  );
  IconData get check => _pick(
    const IconData(0xe182, fontFamily: _r, fontPackage: _pkg),
    Icons.check_rounded,
  );
}

extension ShellGlyphsContext on BuildContext {
  /// Shell glyphs in the active icon style.
  ShellGlyphs get glyphs => ShellGlyphs(icons.style);
}
