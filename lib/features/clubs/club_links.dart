import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/app_localizations.dart';
import '../social/social_config.dart';

/// Club invites ride the same rails as friend invites: a random code,
/// carried by a link (`https://<backend>/v1/club/<code>`, whose page opens
/// `kachaow://club/<code>`), a QR code of that link, or typed by hand.

final _codeShape = RegExp(r'^[a-z0-9]{6,32}$');

/// A code as someone typed it: spaces, dashes and capitals are forgiven.
/// Null when it can't be a code. A whole pasted link works too.
String? normalizeClubCode(String typed) {
  final trimmed = typed.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme) return clubCodeFromUri(uri);
  final clean = trimmed.replaceAll(RegExp(r'[\s\-]'), '').toLowerCase();
  return _codeShape.hasMatch(clean) ? clean : null;
}

/// The code in a club link, or null when it isn't one of ours.
String? clubCodeFromUri(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String? code;
  if (uri.scheme == SocialConfig.linkScheme && uri.host == 'club') {
    code = segments.isEmpty ? null : segments.first;
  } else if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      Uri.parse(SocialConfig.backendUrl).host == uri.host &&
      segments.length == 3 &&
      segments[0] == 'v1' &&
      segments[1] == 'club') {
    code = segments[2];
  }
  if (code == null) return null;
  code = code.toLowerCase();
  return _codeShape.hasMatch(code) ? code : null;
}

/// The code in groups of five, easier to read aloud: `abcde-fghij`.
String formatClubCode(String code) {
  final parts = <String>[];
  for (var i = 0; i < code.length; i += 5) {
    parts.add(code.substring(i, (i + 5).clamp(0, code.length)));
  }
  return parts.join('-');
}

/// The share sheet with the club's invite link and code.
Future<void> shareClubInvite(
  BuildContext context, {
  required String clubName,
  required String code,
  Rect? origin,
}) async {
  final l10n = AppLocalizations.of(context)!;
  await SharePlus.instance.share(
    ShareParams(
      text: l10n.clubShareText(
        clubName,
        SocialConfig.clubInviteUrl(code),
        formatClubCode(code),
      ),
      sharePositionOrigin: origin,
    ),
  );
}
