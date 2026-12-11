import 'package:url_launcher/url_launcher.dart';

/// Launches [uri] in [mode]; returns whether something opened it. The
/// default is url_launcher's [launchUrl]; tests pass a fake.
typedef UrlLaunch = Future<bool> Function(Uri uri, LaunchMode mode);

Future<bool> _defaultLaunch(Uri uri, LaunchMode mode) =>
    launchUrl(uri, mode: mode);

/// Hosts whose pages belong to the OS rather than a browser: the App Store
/// and Google Play (subscription management, reviews). Opened inside the
/// app they would show a web page instead of handing off to the store.
const _storeHosts = {
  'apps.apple.com',
  'itunes.apple.com',
  'play.google.com',
  'market.android.com',
};

/// Whether [uri] should go to the OS (store app, mail app, …) instead of
/// an in-app browser: anything that isn't plain http(s), and the store
/// links in [_storeHosts].
bool opensExternally(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return true;
  return _storeHosts.contains(uri.host.toLowerCase());
}

/// Opens a web link (privacy policy, terms, help…) in the platform's
/// in-app browser — SFSafariViewController on iOS, a Custom Tab on
/// Android — so reading it never leaves the app. Falls back to the
/// external browser when there is no in-app browser (desktop) or it fails
/// to open. Store links and non-web schemes ([opensExternally]) always go
/// straight to the OS.
///
/// Returns whether anything opened the link. Never throws.
Future<bool> openLink(Uri uri, {UrlLaunch? launch}) async {
  final run = launch ?? _defaultLaunch;
  if (!opensExternally(uri)) {
    try {
      if (await run(uri, LaunchMode.inAppBrowserView)) return true;
    } catch (_) {
      // No in-app browser here (or it refused): try the external one.
    }
  }
  try {
    return await run(uri, LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
