import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Pigments: the fixed colours the app prints with that are not part of a
/// theme — generated book jackets, celebration confetti, the Line Guide's
/// tints, the reader's lamp and the selection capsule. They are the same in
/// every theme (or carry their own light/dark pair), so they live here, in
/// one place, rather than as literals in feature code. Theme colours
/// (canvas, ink, accent…) stay on `KaTheme`.
abstract final class KaPigments {
  // ---- Neutrals for blending ----------------------------------------------

  /// Pure white: the neutral of a multiply blend (a lamp turned off), the
  /// sheen on a folded corner.
  static const Color white = Color(0xFFFFFFFF);

  /// Pure black: the neutral of a screen blend, and the night a dimmer
  /// pulls the page toward.
  static const Color black = Color(0xFF000000);

  // ---- Jackets -------------------------------------------------------------

  /// Hand-picked jacket colourways: printed-jacket colours rather than
  /// random hues, so any shelf of generated covers looks curated. The order
  /// is part of every generated cover's identity (a title hashes to an
  /// index): append, never reorder.
  static const List<CoverPalette> jackets = [
    CoverPalette(Color(0xFF1E2A3A), Color(0xFF151E2B), Color(0xFFF1E6CF), Color(0xFFC9A45C)), // midnight & brass
    CoverPalette(Color(0xFF2F4A3A), Color(0xFF223629), Color(0xFFF3EBD8), Color(0xFFE0B36A)), // forest
    CoverPalette(Color(0xFFC4673F), Color(0xFFAE5733), Color(0xFFFFF4E6), Color(0xFF2B1C14)), // terracotta
    CoverPalette(Color(0xFFE3B24C), Color(0xFFD29B33), Color(0xFF2A2117), Color(0xFF8C2F1E)), // ochre
    CoverPalette(Color(0xFF6E1F25), Color(0xFF56161C), Color(0xFFF6E7D7), Color(0xFFE7A87C)), // oxblood
    CoverPalette(Color(0xFFBCC6AA), Color(0xFFA8B593), Color(0xFF223022), Color(0xFF7A4B2A)), // sage
    CoverPalette(Color(0xFF4A3456), Color(0xFF392845), Color(0xFFF4E3EC), Color(0xFFF0A0A8)), // dusk plum
    CoverPalette(Color(0xFF1F5E63), Color(0xFF174B50), Color(0xFFEAF4EF), Color(0xFFF2B880)), // deep teal
    CoverPalette(Color(0xFFEEE6D7), Color(0xFFE0D5C1), Color(0xFF1F1B16), Color(0xFFC93030)), // bone & red
    CoverPalette(Color(0xFF2C4C8C), Color(0xFF213C72), Color(0xFFF4EFE4), Color(0xFFF5C451)), // ink blue
    CoverPalette(Color(0xFFECC6B8), Color(0xFFDFB2A2), Color(0xFF3A1F1C), Color(0xFF8E3B46)), // blush
    CoverPalette(Color(0xFF2A2A2C), Color(0xFF1E1E20), Color(0xFFF0ECE4), Color(0xFFF07F3C)), // charcoal & tangerine
    CoverPalette(Color(0xFF6B6A3A), Color(0xFF57562E), Color(0xFFF6F0DC), Color(0xFFE9C46A)), // olive
    CoverPalette(Color(0xFFAAC7D7), Color(0xFF94B6C9), Color(0xFF1C2B36), Color(0xFFB5452F)), // sky
  ];

  // ---- Named inks ----------------------------------------------------------

  /// The inks a printer keeps beside the black, used for meaning rather
  /// than surface: a row's category dot, a monogram's ring, an onboarding
  /// chapter's tone, a warning.

  /// Warm ochre: reading, Pro, the reading goal.
  static const Color ochre = Color(0xFFC49230);

  /// Sea green: success, guided reading, availability.
  static const Color sea = Color(0xFF3B9878);

  /// Deep teal: friends, clubs, a first book.
  static const Color teal = Color(0xFF3B7A6B);

  /// Ink blue: links, sharing.
  static const Color blue = Color(0xFF4A79CF);

  /// Cornflower: rhythm.
  static const Color cornflower = Color(0xFF4F7BC8);

  /// Plum: invitations, social settings.
  static const Color plum = Color(0xFF8E5BA8);

  /// Violet: listening.
  static const Color violet = Color(0xFF8C60C8);

  /// Persimmon: the look of the page, themes.
  static const Color persimmon = Color(0xFFE0703F);

  /// Terracotta.
  static const Color terracotta = Color(0xFFC4673F);

  /// Rose: reminders, wellbeing.
  static const Color rose = Color(0xFFD2577E);

  /// Slate: neutral categories.
  static const Color slate = Color(0xFF6B7280);

  /// Oxblood: blocking, leaving, deleting.
  static const Color oxblood = Color(0xFF9B2C2C);

  /// Claret, pine and umber: the deeper monogram inks.
  static const Color claret = Color(0xFF6E1F25);
  static const Color pine = Color(0xFF1F5E63);
  static const Color umber = Color(0xFF7A4B2A);

  /// Monogram rings, in order (a person's id picks one, stably): append,
  /// never reorder.
  static const List<Color> monograms = [
    terracotta,
    teal,
    blue,
    plum,
    ochre,
    claret,
    pine,
    umber,
  ];

  // ---- Category dots -------------------------------------------------------

  /// A row's category dot ([KaIconBadge]) for a "do it again" action
  /// (replace a book with a new copy).
  static const Color dotRenew = Color(0xFF4A79CF);

  /// A row's category dot for "keep both" / copy actions.
  static const Color dotCopy = Color(0xFF3B9878);

  // ---- Celebration ---------------------------------------------------------

  /// Confetti beside the theme's accent: a warm gold, a sage and a rose —
  /// festive, but of the house palette.
  static const Color confettiGold = Color(0xFFE2A93B);
  static const Color confettiSage = Color(0xFF7FA98F);
  static const Color confettiRose = Color(0xFFE88A7D);

  // ---- Line Guide tints ----------------------------------------------------
  // Light-paper values are deep enough for an underline to read on cream;
  // dark-paper ones are lifted so they glow rather than mud on night.

  static const Color guideYellowLight = Color(0xFFF0B90B);
  static const Color guideYellowDark = Color(0xFFE9C25A);
  static const Color guideBlueLight = Color(0xFF3E86E0);
  static const Color guideBlueDark = Color(0xFF79AEF2);
  static const Color guideGreenLight = Color(0xFF3FA866);
  static const Color guideGreenDark = Color(0xFF7CCB97);
  static const Color guideRoseLight = Color(0xFFE0607F);
  static const Color guideRoseDark = Color(0xFFF293AE);
  static const Color guideNeutralLight = Color(0xFF7D838D);
  static const Color guideNeutralDark = Color(0xFFB4BAC4);

  // ---- The reader's lamp and page --------------------------------------------

  /// The amber the warm light tints toward (a low-colour-temperature white).
  static const Color warmAmber = Color(0xFFFFA64D);

  /// The modulation pictures get on a dark page: about 86% brightness.
  static const Color figureDarkModulate = Color(0xFFDBDBDB);

  /// A page's section ornament before the theme gives it one: mid grey at
  /// half strength.
  static const Color ornament = Color(0x80808080);

  /// The shade under a full-screen picture's caption (black at 80%).
  static const Color captionShade = Color(0xCC000000);

  /// The shade in a paged spread's gutter before the theme gives it one.
  static const Color gutterShade = Color(0x1F000000);

  // ---- Selection capsule ---------------------------------------------------
  // A deep ink surface in every theme, so it reads as a tool floating over
  // the page rather than part of it.

  static const Color capsuleOnLight = Color(0xFF26211C);
  static const Color capsuleOnDark = Color(0xFF2E2E37);
  static const Color capsuleText = Color(0xFFF7F3EC);
}

/// One jacket colourway: a paper colour (with a slightly deeper lower
/// tone), the ink the type is set in, and a spot colour for ornaments.
@immutable
class CoverPalette {
  const CoverPalette(this.paper, this.paperLow, this.ink, this.spot);

  final Color paper;
  final Color paperLow;
  final Color ink;
  final Color spot;
}
