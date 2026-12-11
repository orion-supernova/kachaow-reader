import 'package:flutter/widgets.dart';

/// Locale-aware letter case. Dart's `toUpperCase()` ignores the locale, so
/// Turkish "i" becomes "I" instead of "İ" (and "ı" is fine, but "İ" lowers
/// to "i̇"). Turkish and Azerbaijani pair the dotted and dotless i
/// differently: i ↔ İ, ı ↔ I.

/// Languages that use the Turkic dotted/dotless i pairs.
const Set<String> _dottedILanguages = {'tr', 'az'};

bool _usesDottedI(String? languageCode) =>
    languageCode != null &&
    _dottedILanguages.contains(
      languageCode.toLowerCase().split(RegExp('[-_]')).first,
    );

/// [text] in capitals by the rules of [languageCode] ("tr", "en"…).
String upperCaseFor(String text, String? languageCode) {
  if (!_usesDottedI(languageCode)) return text.toUpperCase();
  return text.replaceAll('i', 'İ').toUpperCase();
}

/// [text] in lower case by the rules of [languageCode].
String lowerCaseFor(String text, String? languageCode) {
  if (!_usesDottedI(languageCode)) return text.toLowerCase();
  return text.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
}

/// Whether [text] has letters only Turkish (or Azerbaijani) uses, so a
/// name like "Ömer Seyfettin Şimşek" can be capitalized correctly even
/// when the app runs in English.
bool looksTurkish(String text) => text.contains(RegExp('[ıİğĞşŞ]'));

extension LetterCaseContext on BuildContext {
  /// The app's language code, if any.
  String? get _languageCode => Localizations.maybeLocaleOf(this)?.languageCode;

  /// [text] in capitals for the app's language: section headers, eyebrows
  /// and other small caps of localized text.
  String upper(String text) => upperCaseFor(text, _languageCode);
}
