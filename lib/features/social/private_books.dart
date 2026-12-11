import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';
import '../library/library_menu.dart';
import 'activity_reporter.dart';
import 'social_auth.dart';
import 'social_config.dart';
import 'social_providers.dart';

/// The book menu's "Keep this one private" / "Show to friends" entry.
/// Stored on the device only; a private book never sends a heartbeat.
const kPrivateBookAction = 'social_private';

/// The menu item for [bookId], or null while signed out.
LibraryMenuItem<String>? privateBookMenuItem(
  BuildContext context,
  String bookId,
) {
  if (!SocialConfig.supported) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(socialAuthProvider).signedIn) return null;
  final l10n = AppLocalizations.of(context)!;
  final private = container.read(socialPrivacyProvider).isPrivate(bookId);
  return LibraryMenuItem(
    value: kPrivateBookAction,
    icon: private ? context.icons.lockOpen : context.icons.lock,
    label: private ? l10n.socialShowBookToFriends : l10n.socialKeepBookPrivate,
  );
}

/// Flips [bookId]'s privacy and says so.
Future<void> togglePrivateBook(BuildContext context, String bookId) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final store = container.read(socialPrivacyProvider);
  final private = !store.isPrivate(bookId);
  await store.setPrivate(bookId, private);
  // If that book is open right now, friends stop seeing it at once.
  await container
      .read(friendActivityReporterProvider)
      .current
      ?.privacyChanged();
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context)!;
  KaToast.show(
    context,
    icon: private ? context.icons.lock : context.icons.lockOpen,
    message: private ? l10n.socialBookPrivateToast : l10n.socialBookSharedToast,
  );
}
