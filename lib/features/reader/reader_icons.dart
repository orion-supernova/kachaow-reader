import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../models/app_settings.dart';

/// Phosphor glyphs the reader chrome needs beyond the shared [AppIconSet]
/// (same font and code points as `package:phosphor_flutter`, declared as
/// plain [IconData] for the reason given in `phosphor_glyphs.dart`).
abstract final class _Ph {
  static const _family = 'PhosphorRegular';
  static const _fill = 'PhosphorFill';
  static const _pkg = 'phosphor_flutter';

  static const cornersOut = IconData(
    0xe1d0,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const cornersIn = IconData(
    0xe1ce,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const textAa = IconData(
    0xe6ee,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const scroll = IconData(
    0xeb7a,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const bookOpenText = IconData(
    0xe8f2,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const listBullets = IconData(
    0xe2f2,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const playFill = IconData(
    0xe3d0,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const pauseFill = IconData(
    0xe39e,
    fontFamily: _fill,
    fontPackage: _pkg,
  );
  static const rewind = IconData(
    0xe038,
    fontFamily: _family,
    fontPackage: _pkg,
  );
  static const forward = IconData(
    0xe036,
    fontFamily: _family,
    fontPackage: _pkg,
  );
}

/// The reader chrome's own glyphs, resolved to the user's icon style.
class ReaderGlyphs {
  const ReaderGlyphs(this._phosphor);

  final bool _phosphor;

  IconData _pick(IconData p, IconData m) => _phosphor ? p : m;

  IconData get enterFullscreen =>
      _pick(_Ph.cornersOut, Icons.fullscreen_rounded);
  IconData get exitFullscreen =>
      _pick(_Ph.cornersIn, Icons.fullscreen_exit_rounded);
  IconData get appearance => _pick(_Ph.textAa, Icons.text_fields_rounded);
  IconData get layoutPages =>
      _pick(_Ph.bookOpenText, Icons.auto_stories_outlined);
  IconData get layoutScroll => _pick(_Ph.scroll, Icons.view_day_outlined);
  IconData get contents => _pick(_Ph.listBullets, Icons.toc_rounded);
  IconData get play => _pick(_Ph.playFill, Icons.play_arrow_rounded);
  IconData get pause => _pick(_Ph.pauseFill, Icons.pause_rounded);
  IconData get rewindSentence => _pick(_Ph.rewind, Icons.replay_rounded);
  IconData get skipSentence => _pick(_Ph.forward, Icons.redo_rounded);
}

extension ReaderGlyphsContext on BuildContext {
  /// The reader chrome's extra glyphs, in the active icon style.
  ReaderGlyphs get readerGlyphs =>
      ReaderGlyphs(icons.style == AppIconStyle.phosphor);
}
