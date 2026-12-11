import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../settings/contact_us.dart';
import 'friends_list_screen.dart';
import 'invite_share.dart';
import 'sign_in_panel.dart';
import 'social_api.dart';
import 'social_auth.dart';
import 'social_config.dart';
import 'social_glyphs.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';
import 'username_field.dart';

/// Account & privacy: your name and @username, what friends see, linked
/// sign-in methods, the invite link, blocked people, help, sign out and
/// delete account (App Store 5.1.1(v), GDPR, KVKK).
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final auth = ref.watch(socialAuthProvider);
    if (!auth.signedIn) {
      return KaPage(
        title: l10n.socialAccount,
        intro: l10n.socialSignedOutIntro,
        children: const [SizedBox(height: 24), SocialSignInButtons()],
      );
    }
    final async = ref.watch(socialProfileProvider);
    final p = async.value;
    if (p == null) {
      return KaPage(
        title: l10n.socialAccount,
        children: [
          const SizedBox(height: 60),
          if (async.hasError)
            Text(
              socialErrorText(l10n, async.error!),
              textAlign: TextAlign.center,
              style: ka.ui(size: 15, color: ka.inkMuted),
            )
          else
            const Center(child: KaLoader()),
        ],
      );
    }
    final api = ref.read(socialApiProvider);

    Future<void> guarded(Future<void> Function() f, [String? done]) async {
      try {
        await f();
        Haptics.tap();
        ref.invalidate(socialProfileProvider);
        if (done != null && context.mounted) {
          KaToast.show(context, message: done);
        }
      } catch (e) {
        if (context.mounted) {
          KaToast.show(context, message: socialErrorText(l10n, e));
        }
      }
    }

    final linkable = [
      if (SocialConfig.appleAvailable && !p.providers.contains('apple'))
        'apple',
      if (SocialConfig.googleAvailable && !p.providers.contains('google'))
        'google',
    ];

    final resetInvite = KaListRow(
      title: l10n.socialResetInvite,
      onTap: () async {
        final ok = await showKaDialog(
          context,
          title: l10n.socialResetInvite,
          message: l10n.socialResetInviteFooter,
          confirmLabel: l10n.socialResetInviteConfirm,
        );
        if (ok) {
          await guarded(() async {
            await api.resetInviteCode();
          }, l10n.socialResetInviteDone);
        }
      },
    );

    return KaPage(
      title: l10n.socialAccount,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            SocialAvatar(name: p.name, seed: p.userId, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name, style: ka.ui(size: 20, weight: FontWeight.w700)),
                  Text(
                    '@${p.username ?? ''}',
                    style: ka.ui(size: 14, color: ka.inkMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        KaGroup(
          header: l10n.socialProfile,
          children: [
            KaListRow(
              title: l10n.socialDisplayName,
              value: p.displayName,
              onTap: () async {
                final name = await showKaInputDialog(
                  context,
                  title: l10n.socialDisplayName,
                  initial: p.displayName ?? '',
                  hint: l10n.socialDisplayNameHint,
                );
                if (name == null || name.trim().isEmpty) return;
                await guarded(() => api.setDisplayName(name.trim()));
              },
            ),
            KaListRow(
              title: l10n.socialUsername,
              value: '@${p.username ?? ''}',
              onTap: () => Navigator.of(context).push(
                KaPageRoute<void>(
                  builder: (_) => _ChangeUsernameScreen(profile: p),
                ),
              ),
            ),
          ],
        ),
        KaGroup(
          header: l10n.socialPrivacy,
          footer: l10n.socialPrivacyFooter,
          children: [
            KaListRow(
              title: l10n.socialShareActivity,
              subtitle: l10n.socialShareActivityDesc,
              trailing: KaSwitch(
                value: p.shareActivity,
                onChanged: (v) => guarded(() => api.setShareActivity(v)),
                semanticLabel: l10n.socialShareActivity,
              ),
              onTap: () =>
                  guarded(() => api.setShareActivity(!p.shareActivity)),
            ),
            KaListRow(
              title: l10n.socialBlocked,
              onTap: () => Navigator.of(context).push(
                KaPageRoute<void>(builder: (_) => const FriendsListScreen()),
              ),
            ),
          ],
        ),
        KaGroup(
          header: l10n.socialSignInMethods,
          footer: linkable.isEmpty ? null : l10n.socialLinkFooter,
          children: [
            for (final provider in p.providers)
              KaListRow(
                leading: Icon(
                  provider == 'apple'
                      ? SocialGlyphs.appleLogo
                      : SocialGlyphs.googleLogo,
                  size: 20,
                  color: ka.ink,
                ),
                title: provider == 'apple' ? 'Apple' : 'Google',
                value: l10n.socialLinked,
              ),
            for (final provider in linkable)
              KaListRow(
                leading: Icon(
                  provider == 'apple'
                      ? SocialGlyphs.appleLogo
                      : SocialGlyphs.googleLogo,
                  size: 20,
                  color: ka.inkMuted,
                ),
                title: provider == 'apple'
                    ? l10n.socialLinkApple
                    : l10n.socialLinkGoogle,
                onTap: () => guarded(() async {
                  final methods = ref.read(socialSignInMethodsProvider);
                  final c = provider == 'apple'
                      ? await methods.apple()
                      : await methods.google();
                  await api.linkProvider(c);
                }, l10n.socialLinkedToast),
              ),
          ],
        ),
        if (p.inviteCode case final code?)
          InviteLinkGroup(
            code: code,
            footer:
                '${l10n.socialInviteFooter} ${l10n.socialResetInviteFooter}',
            extra: [resetInvite],
          )
        else
          KaGroup(
            header: l10n.socialInviteHeader,
            footer: l10n.socialResetInviteFooter,
            children: [resetInvite],
          ),
        KaGroup(
          header: l10n.socialHelp,
          children: [
            KaListRow(
              title: l10n.contactUs,
              subtitle: l10n.socialContactDesc,
              onTap: () => contactSupport(context),
            ),
          ],
        ),
        KaGroup(
          children: [
            KaListRow(
              leading: Icon(context.signOutIcon, size: 20, color: ka.ink),
              title: l10n.socialSignOut,
              onTap: () async {
                final ok = await showKaDialog(
                  context,
                  title: l10n.socialSignOutConfirmTitle,
                  message: l10n.socialSignOutConfirmBody,
                  confirmLabel: l10n.socialSignOut,
                );
                if (!ok) return;
                await ref.read(socialAuthProvider.notifier).signOut();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
            KaListRow(
              leading: Icon(context.icons.delete, size: 20, color: ka.accent),
              title: l10n.socialDeleteAccount,
              destructive: true,
              onTap: () => _deleteAccount(context, ref, p),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _deleteAccount(
  BuildContext context,
  WidgetRef ref,
  SocialProfile p,
) async {
  final l10n = AppLocalizations.of(context)!;
  final ok = await showKaDialog(
    context,
    title: l10n.socialDeleteConfirmTitle,
    message: l10n.socialDeleteConfirmBody,
    confirmLabel: l10n.socialDeleteAccount,
    destructive: true,
  );
  if (!ok || !context.mounted) return;

  // Apple asks apps to revoke the Sign in with Apple grant on deletion: a
  // quick re-confirmation with Apple hands us a fresh code for that.
  String? appleCode;
  if (p.providers.contains('apple') && SocialConfig.appleAvailable) {
    try {
      appleCode = (await ref.read(socialSignInMethodsProvider).apple())
          .authorizationCode;
    } on SignInCancelled {
      if (context.mounted) {
        KaToast.show(context, message: l10n.socialDeleteNeedsApple);
      }
      return;
    } catch (_) {
      // Apple unreachable: delete anyway, the grant can be removed in
      // Settings › Apple ID.
    }
  }
  try {
    await ref
        .read(socialApiProvider)
        .deleteAccount(appleAuthorizationCode: appleCode);
  } catch (e) {
    if (context.mounted) {
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
    return;
  }
  await ref.read(socialAuthProvider.notifier).forget();
  if (!context.mounted) return;
  KaToast.show(context, message: l10n.socialDeletedToast);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

class _ChangeUsernameScreen extends ConsumerStatefulWidget {
  const _ChangeUsernameScreen({required this.profile});

  final SocialProfile profile;

  @override
  ConsumerState<_ChangeUsernameScreen> createState() =>
      _ChangeUsernameScreenState();
}

class _ChangeUsernameScreenState extends ConsumerState<_ChangeUsernameScreen> {
  late final _controller = TextEditingController(
    text: widget.profile.username ?? '',
  );
  UsernameHint _hint = UsernameHint.empty;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _isTakeBack =>
      widget.profile.heldUsername != null &&
      _controller.text.trim().toLowerCase() ==
          widget.profile.heldUsername!.toLowerCase();

  Future<void> _save() async {
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref.read(socialApiProvider).claimUsername(_controller.text.trim());
      Haptics.press();
      refreshSocial(ref);
      if (!mounted) return;
      KaToast.show(context, message: l10n.socialUsernameSaved);
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final p = widget.profile;
    String date(DateTime d) =>
        MaterialLocalizations.of(context).formatMediumDate(d);
    final locked = p.usernameChangeAt != null && !_isTakeBack;
    final canSave = !_saving && !locked && _hint == UsernameHint.available;
    return KaPage(
      title: l10n.socialUsername,
      intro: l10n.socialUsernameChangeIntro,
      children: [
        const SizedBox(height: 18),
        UsernameField(
          controller: _controller,
          autofocus: true,
          onChanged: (h) => setState(() => _hint = h),
        ),
        if (p.heldUsername != null && p.heldUntil != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text(
              l10n.socialUsernameHeld(p.heldUsername!, date(p.heldUntil!)),
              style: ka.ui(size: 13, color: ka.inkMuted).copyWith(height: 1.35),
            ),
          ),
        if (locked)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text(
              l10n.socialUsernameNextChange(date(p.usernameChangeAt!)),
              style: ka.ui(size: 13, color: ka.accent).copyWith(height: 1.35),
            ),
          ),
        const SizedBox(height: 24),
        KaButton(
          label: _saving ? l10n.socialSaving : l10n.socialSave,
          large: true,
          expand: true,
          onPressed: canSave ? _save : null,
        ),
      ],
    );
  }
}
