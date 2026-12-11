import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';

/// Where "Contact us" writes to.
const String kSupportEmail = 'info@walhallaa.com';

/// The platform's display name for the support subject ("iOS", "Android"…).
String supportPlatformName({TargetPlatform? platform, bool isWeb = kIsWeb}) {
  if (isWeb) return 'Web';
  return switch (platform ?? defaultTargetPlatform) {
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.android => 'Android',
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}

/// The support mail's subject: "Ka-Chaow Reader 1.0.28 – iOS".
String supportSubject({String version = kAppVersion, String? platform}) =>
    '$kAppName $version – ${platform ?? supportPlatformName()}';

/// Query parameters percent-encoded the way mail apps expect: `%20` for a
/// space, not the `+` that [Uri.queryParameters] would write (Mail shows
/// that literally).
String? encodeQueryParameters(Map<String, String> params) {
  if (params.isEmpty) return null;
  return params.entries
      .map(
        (e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
      )
      .join('&');
}

/// The `mailto:` link for a new support mail.
Uri supportMailUri({String version = kAppVersion, String? platform}) => Uri(
  scheme: 'mailto',
  path: kSupportEmail,
  query: encodeQueryParameters({
    'subject': supportSubject(version: version, platform: platform),
  }),
);

/// Opens a new mail to [kSupportEmail]. Without a mail app, copies the
/// address and says so. Every support / feedback entry goes through here.
Future<void> contactSupport(
  BuildContext context, {
  Future<bool> Function(Uri uri)? launcher,
}) async {
  final uri = supportMailUri();
  var opened = false;
  try {
    opened = await (launcher ?? _launchMail)(uri);
  } catch (_) {
    opened = false;
  }
  if (opened || !context.mounted) return;
  await Clipboard.setData(const ClipboardData(text: kSupportEmail));
  if (!context.mounted) return;
  KaToast.show(
    context,
    message: AppLocalizations.of(context)!.contactUsCopied(kSupportEmail),
    icon: context.icons.copy,
  );
}

Future<bool> _launchMail(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);
