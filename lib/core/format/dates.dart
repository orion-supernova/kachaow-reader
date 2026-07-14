import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// Locale-aware short date ("12 Jul 2026" / "12 Tem 2026") — the one way a
/// date is rendered app-wide, replacing per-file month-name tables.
String formatShortDate(BuildContext context, DateTime date) {
  final locale = Localizations.localeOf(context).toString();
  return DateFormat('d MMM y', locale).format(date);
}
