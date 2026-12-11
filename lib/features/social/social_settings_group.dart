import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/nav/ka_route.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'account_screen.dart';
import 'invite_share.dart';
import 'social_auth.dart';
import 'social_config.dart';
import 'social_glyphs.dart';
import 'social_providers.dart';

/// Settings' "Account & friends" group: the way into sign-in, the profile,
/// privacy switches, blocked people and account deletion, plus a quick
/// "Invite friends" (QR code and share link) once signed in. Hidden where
/// accounts aren't available.
class SocialSettingsGroup extends ConsumerWidget {
  const SocialSettingsGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!SocialConfig.supported) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    final auth = ref.watch(socialAuthProvider);
    final profile = auth.signedIn
        ? ref.watch(socialProfileProvider).value
        : null;
    final subtitle = !auth.signedIn
        ? l10n.socialSettingsSignedOut
        : profile?.username != null
        ? '@${profile!.username}'
        : null;
    return KaGroup(
      header: l10n.socialSettingsHeader,
      dividerIndent: 60,
      children: [
        KaListRow(
          leading: KaIconBadge(
            icon: SocialGlyphs.userCircleFill,
            color: const Color(0xFF3B7A6B),
          ),
          title: l10n.socialAccount,
          subtitle: subtitle,
          onTap: () => Navigator.of(
            context,
          ).push(KaPageRoute<void>(builder: (_) => const AccountScreen())),
        ),
        if (profile?.inviteCode case final code?)
          KaListRow(
            leading: KaIconBadge(
              icon: context.qrIcon,
              color: const Color(0xFF8E5BA8),
            ),
            title: l10n.socialInviteFriends,
            onTap: () => showInviteSheet(context, code),
          ),
      ],
    );
  }
}
