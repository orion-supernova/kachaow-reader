import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'convex_client.dart';
import 'social_auth.dart';

/// A person's monogram ([KaMonogram]): two-letter initials in ink inside
/// a ring of their own pigment, the same everywhere (picked from their id).
class SocialAvatar extends StatelessWidget {
  const SocialAvatar({
    super.key,
    required this.name,
    required this.seed,
    this.size = 40,
    this.highlight = false,
  });

  final String name;
  final String seed;
  final double size;

  /// You: a heavier ring with the pivot dot at its foot.
  final bool highlight;

  static String initialsOf(String name, {String? languageCode}) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return '?';
    final chars = words.first.characters;
    // "ilker" → "İL" for a Turkish name; English rules otherwise.
    final lang = looksTurkish(name) ? 'tr' : languageCode;
    if (words.length == 1) {
      return upperCaseFor(chars.take(2).toString(), lang);
    }
    return upperCaseFor(chars.first + words.last.characters.first, lang);
  }

  @override
  Widget build(BuildContext context) => KaMonogram(
    text: initialsOf(
      name,
      languageCode: Localizations.maybeLocaleOf(context)?.languageCode,
    ),
    seed: seed,
    size: size,
    highlight: highlight,
  );
}

/// The app's text field: a line you write on ([kaFieldDecoration]).
InputDecoration socialFieldDecoration(
  KaTheme ka, {
  String? hint,
  String? prefixText,
  Widget? suffix,
}) => kaFieldDecoration(ka, hint: hint, prefixText: prefixText, suffix: suffix);

/// Usernames are typed as `@handle`: no spaces, no capital-letter
/// autocorrect games.
final usernameInputFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.deny(RegExp(r'\s')),
  LengthLimitingTextInputFormatter(24),
];

/// Friendly copy for anything a social call can throw.
String socialErrorText(AppLocalizations l10n, Object error) {
  if (error is SignInCancelled) return '';
  if (error is ConvexException) {
    if (error.kind == ConvexErrorKind.network) return l10n.socialErrOffline;
    if (error.kind == ConvexErrorKind.unauthenticated) {
      return l10n.socialErrSignedOut;
    }
    return switch (error.code) {
      'not_signed_in' => l10n.socialErrSignedOut,
      'account_deleted' => l10n.socialErrSignedOut,
      'username_taken' => l10n.socialUsernameTaken,
      'username_cooldown' => _cooldownText(l10n, error.data?['retryAt']),
      'invalid_username' => usernameReasonText(
        l10n,
        error.data?['reason'] as String?,
      ),
      'not_found' => l10n.socialErrNotFound,
      'friend_limit' => l10n.socialErrFriendLimit,
      'their_friend_limit' => l10n.socialErrTheirFriendLimit,
      'rate_limited' => l10n.socialErrRateLimited,
      'already_linked' => l10n.socialErrAlreadyLinked,
      'not_configured' => l10n.socialErrNotConfigured,
      'invalid_token' => l10n.socialErrSignIn,
      'age_not_confirmed' => l10n.socialAgeRequired,
      'club_full' => l10n.clubErrFull,
      'club_limit' => l10n.clubErrLimit,
      'removed_from_club' => l10n.clubRemovedBody,
      'no_book' => l10n.clubNoBookYet,
      'moderator_limit' => l10n.clubErrModeratorLimit,
      'text_not_allowed' => l10n.clubErrTextNotAllowed,
      'invalid_argument' => l10n.clubErrInvalid,
      _ => l10n.socialErrGeneric,
    };
  }
  return l10n.socialErrGeneric;
}

/// "You can change your username again on Jan 10, 2027." (the server's
/// `retryAt`), or the general 30-day rule when the date is missing.
String _cooldownText(AppLocalizations l10n, Object? retryAt) {
  if (retryAt is! num) return l10n.socialErrCooldown;
  final at = DateTime.fromMillisecondsSinceEpoch(retryAt.toInt());
  return l10n.socialErrCooldownUntil(
    DateFormat.yMMMd(l10n.localeName).format(at),
  );
}

/// Copy for a username rule (the server's reason codes).
String usernameReasonText(AppLocalizations l10n, String? reason) =>
    switch (reason) {
      'too_short' => l10n.socialUsernameTooShort,
      'too_long' => l10n.socialUsernameTooLong,
      'invalid_chars' => l10n.socialUsernameChars,
      'dot_edge' => l10n.socialUsernameDotEdge,
      'dot_double' => l10n.socialUsernameDotDouble,
      'reserved' => l10n.socialUsernameReserved,
      'not_allowed' => l10n.socialUsernameNotAllowed,
      _ => l10n.socialUsernameChars,
    };

/// A short relative time: "now", "5m", "2h".
String shortAgo(AppLocalizations l10n, DateTime t, [DateTime? now]) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return l10n.socialAgoNow;
  if (d.inHours < 1) return l10n.socialAgoMinutes(d.inMinutes);
  return l10n.socialAgoHours(d.inHours);
}

/// A block of rows on the page: no card, a section rule above and a
/// hairline below ([KaRuledPanel]), so social lists read like the rest of
/// the book.
class SocialCard extends StatelessWidget {
  const SocialCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) =>
      KaRuledPanel(padding: padding ?? EdgeInsets.zero, child: child);
}
