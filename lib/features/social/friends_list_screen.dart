import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import 'add_friend_sheet.dart';
import 'social_api.dart';
import 'social_glyphs.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';
import '../../core/theme/ka_pigments.dart';

/// Everyone you are friends with, requests you sent, and people you
/// blocked. Each friend opens a sheet: mute, remove, block, report.
class FriendsListScreen extends ConsumerWidget {
  const FriendsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final async = ref.watch(friendsProvider);
    final data = async.value;
    if (data == null) {
      return KaPage(
        title: l10n.socialYourFriends,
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

    Widget personRow(
      SocialPerson p, {
      String? subtitle,
      Widget? trailing,
      VoidCallback? onTap,
    }) => KaListRow(
      leading: SocialAvatar(name: p.name, seed: p.userId, size: 34),
      title: p.name,
      subtitle: subtitle ?? '@${p.username}',
      trailing: trailing,
      onTap: onTap,
    );

    return KaPage(
      title: l10n.socialYourFriends,
      intro: l10n.socialFriendCount(data.friends.length, data.friendCap),
      actions: [
        KaIconButton(
          icon: context.addFriendIcon,
          tooltip: l10n.socialAddFriend,
          onPressed: () => showAddFriendSheet(context),
        ),
      ],
      children: [
        if (data.friends.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 30, 16, 0),
            child: Text(
              l10n.socialEmptyNoFriendsBody,
              textAlign: TextAlign.center,
              style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
            ),
          )
        else
          KaGroup(
            dividerIndent: 64,
            children: [
              for (final f in data.friends)
                personRow(
                  f.person,
                  subtitle: f.muted
                      ? '@${f.person.username} · ${l10n.socialMuted}'
                      : null,
                  onTap: () => showFriendActions(context, f),
                ),
            ],
          ),
        if (data.outgoing.isNotEmpty)
          KaGroup(
            header: l10n.socialSentRequests,
            dividerIndent: 64,
            children: [
              for (final p in data.outgoing)
                personRow(
                  p,
                  trailing: _TextAction(
                    label: l10n.socialCancelRequest,
                    onTap: () async {
                      await ref.read(socialApiProvider).remove(p.userId);
                      ref.invalidate(friendsProvider);
                    },
                  ),
                ),
            ],
          ),
        if (data.blocked.isNotEmpty)
          KaGroup(
            header: l10n.socialBlocked,
            footer: l10n.socialBlockedFooter,
            dividerIndent: 64,
            children: [
              for (final p in data.blocked)
                personRow(
                  p,
                  trailing: _TextAction(
                    label: l10n.socialUnblock,
                    onTap: () async {
                      await ref.read(socialApiProvider).unblock(p.userId);
                      ref.invalidate(friendsProvider);
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});

  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      onTap: () async {
        Haptics.tap();
        try {
          await onTap();
        } catch (e) {
          if (context.mounted) {
            KaToast.show(
              context,
              message: socialErrorText(AppLocalizations.of(context)!, e),
            );
          }
        }
      },
      pressedScale: 0.95,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Text(
          label,
          style: ka.ui(size: 14, weight: FontWeight.w600, color: ka.accent),
        ),
      ),
    );
  }
}

/// Mute, remove, block or report one friend. None of them tells the other
/// person anything.
Future<void> showFriendActions(BuildContext context, FriendEntry friend) =>
    showKaSheet<void>(
      context,
      builder: (_) => _FriendActionsSheet(friend: friend),
    );

class _FriendActionsSheet extends ConsumerWidget {
  const _FriendActionsSheet({required this.friend});

  final FriendEntry friend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final p = friend.person;
    final api = ref.read(socialApiProvider);

    Future<void> run(Future<void> Function() action, String done) async {
      final nav = Navigator.of(context);
      try {
        await action();
        Haptics.tap();
        refreshSocial(ref);
        // The toast lives in the root overlay, so it outlasts the sheet.
        if (context.mounted) KaToast.show(context, message: done);
        nav.pop();
      } catch (e) {
        if (context.mounted) {
          KaToast.show(context, message: socialErrorText(l10n, e));
        }
      }
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SocialAvatar(name: p.name, seed: p.userId, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: ka.ui(size: 18, weight: FontWeight.w700),
                      ),
                      Text(
                        '@${p.username}',
                        style: ka.ui(size: 13.5, color: ka.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            KaGroup(
              margin: const EdgeInsets.only(top: 18),
              dividerIndent: 60,
              children: [
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.muteIcon,
                    color: KaPigments.slate,
                  ),
                  title: friend.muted ? l10n.socialUnmute : l10n.socialMute,
                  subtitle: friend.muted ? null : l10n.socialMuteDesc,
                  onTap: () => run(
                    () => api.setMuted(p.userId, !friend.muted),
                    friend.muted
                        ? l10n.socialUnmutedToast(p.name)
                        : l10n.socialMutedToast(p.name),
                  ),
                ),
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.icons.close,
                    color: KaPigments.ochre,
                  ),
                  title: l10n.socialRemoveFriend,
                  subtitle: l10n.socialRemoveDesc,
                  onTap: () async {
                    final ok = await showKaDialog(
                      context,
                      title: l10n.socialRemoveConfirmTitle(p.name),
                      message: l10n.socialRemoveDesc,
                      confirmLabel: l10n.socialRemoveFriend,
                      destructive: true,
                    );
                    if (ok) {
                      await run(
                        () => api.remove(p.userId),
                        l10n.socialRemovedToast(p.name),
                      );
                    }
                  },
                ),
              ],
            ),
            KaGroup(
              margin: const EdgeInsets.only(top: 14),
              dividerIndent: 60,
              children: [
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.blockIcon,
                    color: KaPigments.oxblood,
                  ),
                  title: l10n.socialBlock,
                  subtitle: l10n.socialBlockDesc,
                  destructive: true,
                  onTap: () async {
                    final ok = await showKaDialog(
                      context,
                      title: l10n.socialBlockConfirmTitle(p.name),
                      message: l10n.socialBlockDesc,
                      confirmLabel: l10n.socialBlock,
                      destructive: true,
                    );
                    if (ok) {
                      await run(
                        () => api.block(p.userId),
                        l10n.socialBlockedToast(p.name),
                      );
                    }
                  },
                ),
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.reportIcon,
                    color: KaPigments.oxblood,
                  ),
                  title: l10n.socialReport,
                  destructive: true,
                  onTap: () async {
                    final sent = await showReportSheet(context, p);
                    if (sent && context.mounted) Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Report a profile or a name (App Store rule 1.2). Returns true when sent.
Future<bool> showReportSheet(BuildContext context, SocialPerson person) async =>
    await showKaSheet<bool>(
      context,
      builder: (_) => _ReportSheet(person: person),
    ) ??
    false;

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.person});

  final SocialPerson person;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  ReportReason? _reason;
  bool _alsoBlock = true;
  bool _sending = false;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    setState(() => _sending = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(socialApiProvider)
          .report(
            widget.person.userId,
            reason,
            details: _details.text,
            alsoBlock: _alsoBlock,
          );
      refreshSocial(ref);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      KaToast.show(context, message: l10n.socialReportSent);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    String label(ReportReason r) => switch (r) {
      ReportReason.name => l10n.socialReportName,
      ReportReason.spam => l10n.socialReportSpam,
      ReportReason.harassment => l10n.socialReportHarassment,
      ReportReason.impersonation => l10n.socialReportImpersonation,
      ReportReason.other => l10n.socialReportOther,
    };
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.socialReportTitle(widget.person.name),
            onClose: () => Navigator.of(context).pop(false),
            closeTooltip: l10n.socialClose,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KaGroup(
                  margin: EdgeInsets.zero,
                  children: [
                    for (final r in ReportReason.values)
                      KaListRow(
                        title: label(r),
                        trailing: _reason == r
                            ? Icon(
                                context.icons.check,
                                size: 18,
                                color: ka.accent,
                              )
                            : null,
                        chevron: false,
                        onTap: () => setState(() => _reason = r),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _details,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  style: ka.ui(size: 15),
                  decoration: socialFieldDecoration(
                    ka,
                    hint: l10n.socialReportDetailsHint,
                  ),
                ),
                KaGroup(
                  margin: const EdgeInsets.only(top: 4),
                  children: [
                    KaListRow(
                      title: l10n.socialReportAlsoBlock,
                      trailing: KaSwitch(
                        value: _alsoBlock,
                        onChanged: (v) => setState(() => _alsoBlock = v),
                        semanticLabel: l10n.socialReportAlsoBlock,
                      ),
                      onTap: () => setState(() => _alsoBlock = !_alsoBlock),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                KaButton(
                  label: l10n.socialReportSend,
                  large: true,
                  expand: true,
                  destructive: true,
                  onPressed: _reason == null || _sending ? null : _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
