import 'package:flutter/widgets.dart';

/// Phosphor glyphs for the paywall, Pro settings and onboarding.
///
/// Declared as plain code points for the same reason as
/// `core/theme/phosphor_glyphs.dart`: phosphor_flutter's Dart layer no
/// longer compiles on current Flutter, but its fonts are still bundled.
/// Phosphor uses one code point per glyph across weights: `name` is the
/// regular weight, `nameFill` the filled one. All const, so release
/// builds can tree-shake the icon fonts.
abstract final class KaGlyphs {
  static const _r = 'PhosphorRegular';
  static const _f = 'PhosphorFill';
  static const _pkg = 'phosphor_flutter';

  static const crown = IconData(0xe614, fontFamily: _r, fontPackage: _pkg);
  static const crownFill = IconData(0xe614, fontFamily: _f, fontPackage: _pkg);
  static const sparkle = IconData(0xe6a2, fontFamily: _r, fontPackage: _pkg);
  static const sparkleFill = IconData(
    0xe6a2,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const star = IconData(0xe46a, fontFamily: _r, fontPackage: _pkg);
  static const starFill = IconData(0xe46a, fontFamily: _f, fontPackage: _pkg);
  static const lightning = IconData(0xe2de, fontFamily: _r, fontPackage: _pkg);
  static const lightningFill = IconData(
    0xe2de,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const waveform = IconData(0xe802, fontFamily: _r, fontPackage: _pkg);
  static const waveformFill = IconData(
    0xe802,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const headphones = IconData(0xe2a6, fontFamily: _r, fontPackage: _pkg);
  static const headphonesFill = IconData(
    0xe2a6,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const speakerHigh = IconData(
    0xe44a,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const speakerHighFill = IconData(
    0xe44a,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const bookOpen = IconData(0xe0e6, fontFamily: _r, fontPackage: _pkg);
  static const bookOpenFill = IconData(
    0xe0e6,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const bookOpenText = IconData(
    0xe8f2,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const bookOpenTextFill = IconData(
    0xe8f2,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const handTap = IconData(0xec90, fontFamily: _r, fontPackage: _pkg);
  static const handTapFill = IconData(
    0xec90,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const handPointing = IconData(
    0xe29a,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const handPointingFill = IconData(
    0xe29a,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const handSwipeLeft = IconData(
    0xec94,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const handSwipeLeftFill = IconData(
    0xec94,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const cursorClick = IconData(
    0xe7c8,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const cursorClickFill = IconData(
    0xe7c8,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const bell = IconData(0xe0ce, fontFamily: _r, fontPackage: _pkg);
  static const bellFill = IconData(0xe0ce, fontFamily: _f, fontPackage: _pkg);
  static const bellRinging = IconData(
    0xe5e8,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const bellRingingFill = IconData(
    0xe5e8,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const target = IconData(0xe47c, fontFamily: _r, fontPackage: _pkg);
  static const targetFill = IconData(0xe47c, fontFamily: _f, fontPackage: _pkg);
  static const timer = IconData(0xe492, fontFamily: _r, fontPackage: _pkg);
  static const timerFill = IconData(0xe492, fontFamily: _f, fontPackage: _pkg);
  static const gauge = IconData(0xe628, fontFamily: _r, fontPackage: _pkg);
  static const gaugeFill = IconData(0xe628, fontFamily: _f, fontPackage: _pkg);
  static const palette = IconData(0xe6c8, fontFamily: _r, fontPackage: _pkg);
  static const paletteFill = IconData(
    0xe6c8,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const translate = IconData(0xe4a2, fontFamily: _r, fontPackage: _pkg);
  static const translateFill = IconData(
    0xe4a2,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const globe = IconData(0xe288, fontFamily: _r, fontPackage: _pkg);
  static const globeFill = IconData(0xe288, fontFamily: _f, fontPackage: _pkg);
  static const moon = IconData(0xe330, fontFamily: _r, fontPackage: _pkg);
  static const moonFill = IconData(0xe330, fontFamily: _f, fontPackage: _pkg);
  static const sun = IconData(0xe472, fontFamily: _r, fontPackage: _pkg);
  static const sunFill = IconData(0xe472, fontFamily: _f, fontPackage: _pkg);
  static const check = IconData(0xe182, fontFamily: _r, fontPackage: _pkg);
  static const checkFill = IconData(0xe182, fontFamily: _f, fontPackage: _pkg);
  static const checkCircle = IconData(
    0xe184,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const checkCircleFill = IconData(
    0xe184,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const x = IconData(0xe4f6, fontFamily: _r, fontPackage: _pkg);
  static const xFill = IconData(0xe4f6, fontFamily: _f, fontPackage: _pkg);
  static const lockSimple = IconData(0xe308, fontFamily: _r, fontPackage: _pkg);
  static const lockSimpleFill = IconData(
    0xe308,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const infinity = IconData(0xe634, fontFamily: _r, fontPackage: _pkg);
  static const infinityFill = IconData(
    0xe634,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const gift = IconData(0xe276, fontFamily: _r, fontPackage: _pkg);
  static const giftFill = IconData(0xe276, fontFamily: _f, fontPackage: _pkg);
  static const sealCheck = IconData(0xe606, fontFamily: _r, fontPackage: _pkg);
  static const sealCheckFill = IconData(
    0xe606,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const highlighter = IconData(
    0xec76,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const highlighterFill = IconData(
    0xec76,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const export = IconData(0xeaf0, fontFamily: _r, fontPackage: _pkg);
  static const exportFill = IconData(0xeaf0, fontFamily: _f, fontPackage: _pkg);
  static const chartBar = IconData(0xe150, fontFamily: _r, fontPackage: _pkg);
  static const chartBarFill = IconData(
    0xe150,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const chartLineUp = IconData(
    0xe156,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const chartLineUpFill = IconData(
    0xe156,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const folders = IconData(0xe260, fontFamily: _r, fontPackage: _pkg);
  static const foldersFill = IconData(
    0xe260,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const books = IconData(0xe758, fontFamily: _r, fontPackage: _pkg);
  static const booksFill = IconData(0xe758, fontFamily: _f, fontPackage: _pkg);
  static const fileArrowUp = IconData(
    0xe61e,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const fileArrowUpFill = IconData(
    0xe61e,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const arrowRight = IconData(
    0xe06c,
    fontFamily: _r,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const arrowRightFill = IconData(
    0xe06c,
    fontFamily: _f,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const arrowLeft = IconData(
    0xe058,
    fontFamily: _r,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const arrowLeftFill = IconData(
    0xe058,
    fontFamily: _f,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const arrowCounterClockwise = IconData(
    0xe038,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const arrowCounterClockwiseFill = IconData(
    0xe038,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const shieldCheck = IconData(
    0xe40c,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const shieldCheckFill = IconData(
    0xe40c,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const textAa = IconData(0xe6ee, fontFamily: _r, fontPackage: _pkg);
  static const textAaFill = IconData(0xe6ee, fontFamily: _f, fontPackage: _pkg);
  static const eye = IconData(0xe220, fontFamily: _r, fontPackage: _pkg);
  static const eyeFill = IconData(0xe220, fontFamily: _f, fontPackage: _pkg);
  static const flame = IconData(0xe624, fontFamily: _r, fontPackage: _pkg);
  static const flameFill = IconData(0xe624, fontFamily: _f, fontPackage: _pkg);
  static const cloud = IconData(0xe1aa, fontFamily: _r, fontPackage: _pkg);
  static const cloudFill = IconData(0xe1aa, fontFamily: _f, fontPackage: _pkg);
  static const key = IconData(0xe2d6, fontFamily: _r, fontPackage: _pkg);
  static const keyFill = IconData(0xe2d6, fontFamily: _f, fontPackage: _pkg);
  static const play = IconData(0xe3d0, fontFamily: _r, fontPackage: _pkg);
  static const playFill = IconData(0xe3d0, fontFamily: _f, fontPackage: _pkg);
  static const pause = IconData(0xe39e, fontFamily: _r, fontPackage: _pkg);
  static const pauseFill = IconData(0xe39e, fontFamily: _f, fontPackage: _pkg);
  static const caretLeft = IconData(
    0xe138,
    fontFamily: _r,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const caretLeftFill = IconData(
    0xe138,
    fontFamily: _f,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const caretRight = IconData(
    0xe13a,
    fontFamily: _r,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const caretRightFill = IconData(
    0xe13a,
    fontFamily: _f,
    fontPackage: _pkg,
    matchTextDirection: true,
  );
  static const envelopeSimple = IconData(
    0xe218,
    fontFamily: _r,
    fontPackage: _pkg,
  );
  static const envelopeSimpleFill = IconData(
    0xe218,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const fileText = IconData(0xe23a, fontFamily: _r, fontPackage: _pkg);
  static const fileTextFill = IconData(
    0xe23a,
    fontFamily: _f,
    fontPackage: _pkg,
  );
  static const wrench = IconData(0xe5d4, fontFamily: _r, fontPackage: _pkg);
  static const wrenchFill = IconData(0xe5d4, fontFamily: _f, fontPackage: _pkg);
}
