import 'package:flutter/material.dart';

import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';

/// The decoration of every text field outside search ([KaSearchField] has
/// its own), from the style ([KaSkin.fieldDecoration]): a line you write
/// on in Letterpress, a soft well in Lamplit. Pair it with [kaFieldText]
/// for the typed text.
InputDecoration kaFieldDecoration(
  KaTheme ka, {
  String? hint,
  int? hintMaxLines,
  String? prefixText,
  Widget? suffix,
  String? errorText,
  String? counterText,
}) => ka.skin.fieldDecoration(
  ka,
  KaFieldSpec(
    hint: hint,
    hintMaxLines: hintMaxLines,
    prefixText: prefixText,
    suffix: suffix,
    errorText: errorText,
    counterText: counterText,
  ),
);

/// The typed text in a field, in the style's voice.
TextStyle kaFieldText(KaTheme ka) => ka.skin.fieldText(ka);
