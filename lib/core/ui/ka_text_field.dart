import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';

/// The decoration of every text field outside search ([KaSearchField] has
/// its own): a line you write on, as on a printed form. No fill, no box: a
/// hairline under the words that turns into an ink rule while you type,
/// the hint in italic serif, an error in the accent. Pair it with
/// [kaFieldText] for the typed text.
InputDecoration kaFieldDecoration(
  KaTheme ka, {
  String? hint,
  int? hintMaxLines,
  String? prefixText,
  Widget? suffix,
  String? errorText,
  String? counterText,
}) {
  UnderlineInputBorder line(Color c, double w) => UnderlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    hintText: hint,
    hintMaxLines: hintMaxLines,
    hintStyle: ka.serif(size: 16, color: ka.inkFaint, style: FontStyle.italic),
    prefixText: prefixText,
    prefixStyle: ka.serif(size: 16, color: ka.inkMuted),
    suffixIcon: suffix,
    errorText: errorText,
    errorStyle: ka.marginNote.copyWith(color: ka.accent, fontSize: 13),
    counterText: counterText,
    counterStyle: ka.tabular(ka.marginNoteSmall),
    filled: false,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: KaSpace.m),
    border: line(ka.hairline, KaRules.hairline),
    enabledBorder: line(ka.inkFaint.withValues(alpha: 0.6), KaRules.hairline),
    focusedBorder: line(ka.ink, KaRules.rule),
    errorBorder: line(ka.accent, KaRules.hairline),
    focusedErrorBorder: line(ka.accent, KaRules.rule),
  );
}

/// The typed text in a field: serif, in ink.
TextStyle kaFieldText(KaTheme ka) => ka.serif(size: 16.5);
