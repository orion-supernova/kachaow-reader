import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../social/social_glyphs.dart';
import '../social/social_widgets.dart';
import 'club_api.dart';
import 'club_book.dart';
import 'club_book_access.dart';
import 'club_discussion.dart' show showClubReportSheet;
import 'club_invite.dart';
import 'club_links.dart';
import 'club_models.dart';
import 'club_nudges.dart';
import 'club_providers.dart';
import 'club_widgets.dart';
import '../../core/theme/ka_pigments.dart';

/// Picks a new club book from the library and, after a word about what
/// changes, starts it for everyone. Owner and moderators only.
Future<void> changeClubBook(
  BuildContext context,
  WidgetRef ref,
  String clubId, {
  ClubBook? current,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final picked = await pickLibraryBook(context, title: l10n.clubPickBook);
  if (picked == null || !context.mounted) return;
  if (current != null) {
    final ok = await showKaDialog(
      context,
      title: l10n.clubChangeBookTitle(picked.title),
      message: l10n.clubChangeBookBody(current.title),
      confirmLabel: l10n.clubChangeBookConfirm,
    );
    if (!ok || !context.mounted) return;
  }
  try {
    await ref.read(clubApiProvider).setBook(clubId, clubBookFrom(picked));
    Haptics.press();
    ref.invalidate(clubRevealProvider(clubId));
    refreshClubs(ref, clubId);
  } catch (e) {
    if (context.mounted) {
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }
}

/// A club's settings: its name and book, the invite link, your own copy
/// and progress, members and roles, and leaving or deleting it.
class ClubSettingsScreen extends ConsumerStatefulWidget {
  const ClubSettingsScreen({super.key, required this.clubId});

  final String clubId;

  @override
  ConsumerState<ClubSettingsScreen> createState() => _ClubSettingsScreenState();
}

class _ClubSettingsScreenState extends ConsumerState<ClubSettingsScreen> {
  bool? _hiddenPending;
  late bool _nudges = ref.read(clubNudgesProvider).enabled;

  ClubApi get _api => ref.read(clubApiProvider);

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await action();
      Haptics.tap();
      refreshClubs(ref, widget.clubId);
      if (done != null && mounted) KaToast.show(context, message: done);
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  Future<void> _rename(ClubInfo club) async {
    final l10n = AppLocalizations.of(context)!;
    final name = await showKaInputDialog(
      context,
      title: l10n.clubRename,
      initial: club.name,
      hint: l10n.clubNameHint,
      confirmLabel: l10n.clubSave,
    );
    if (name == null || name == club.name) return;
    await _run(() => _api.rename(club.id, name));
  }

  Future<void> _resetLink(ClubInfo club) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showKaDialog(
      context,
      title: l10n.clubResetLinkTitle,
      message: l10n.clubResetLinkBody,
      confirmLabel: l10n.clubResetLink,
    );
    if (!ok) return;
    await _run(() => _api.resetInvite(club.id), done: l10n.clubResetLinkDone);
  }

  Future<void> _leave(ClubPage page) async {
    final l10n = AppLocalizations.of(context)!;
    final owner = page.me.role == ClubRole.owner;
    final ok = await showKaDialog(
      context,
      title: l10n.clubLeaveTitle(page.club.name),
      message: owner && page.members.length > 1
          ? l10n.clubLeaveOwnerBody
          : page.members.length <= 1
          ? l10n.clubLeaveLastBody
          : l10n.clubLeaveBody,
      confirmLabel: l10n.clubLeave,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    try {
      await _api.leave(page.club.id);
      await ref.read(clubBookLinksProvider).forget(page.club.id);
      ref.invalidate(clubsProvider);
      if (!mounted) return;
      KaToast.show(context, message: l10n.clubLeftToast(page.club.name));
      nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  Future<void> _delete(ClubPage page) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showKaDialog(
      context,
      title: l10n.clubDeleteTitle(page.club.name),
      message: l10n.clubDeleteBody,
      confirmLabel: l10n.clubDelete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    try {
      await _api.deleteClub(page.club.id);
      await ref.read(clubBookLinksProvider).forget(page.club.id);
      ref.invalidate(clubsProvider);
      if (!mounted) return;
      KaToast.show(context, message: l10n.clubDeletedToast(page.club.name));
      nav.popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  Future<void> _setHidden(String clubId, bool hidden) async {
    setState(() => _hiddenPending = hidden);
    await _run(() => _api.setProgressHidden(clubId, hidden));
    if (mounted) setState(() => _hiddenPending = null);
  }

  Future<void> _setNudges(bool on) async {
    final l10n = AppLocalizations.of(context)!;
    final result = await ref.read(clubNudgesProvider).setEnabled(on);
    if (!mounted) return;
    setState(() => _nudges = result);
    if (on && !result) {
      KaToast.show(context, message: l10n.clubNudgesDenied);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(clubPageProvider(widget.clubId));
    final page = async.value;
    if (page == null) {
      return KaPage(
        title: l10n.clubSettings,
        children: [
          const SizedBox(height: 60),
          if (async.hasError)
            ClubNotice(
              text: socialErrorText(l10n, async.error!),
              action: l10n.socialRetry,
              onAction: () => ref.invalidate(clubPageProvider(widget.clubId)),
            )
          else
            const Center(child: KaLoader()),
        ],
      );
    }
    final club = page.club;
    final role = page.me.role;
    final manager = role.canManage;
    final owner = role == ClubRole.owner;
    final book = club.book;
    final local = book == null
        ? null
        : localClubBookIn(
            ref.watch(booksProvider).value ?? const <Book>[],
            ref.read(clubBookLinksProvider),
            club.id,
            book,
          );
    final hidden = _hiddenPending ?? page.me.progressHidden;

    return KaPage(
      title: l10n.clubSettings,
      children: [
        KaGroup(
          header: l10n.clubSectionClub,
          footer: manager ? l10n.clubBookFooter : null,
          margin: const EdgeInsets.only(top: 8),
          children: [
            KaListRow(
              title: l10n.clubName,
              value: club.name,
              chevron: manager,
              onTap: manager ? () => _rename(club) : null,
            ),
            KaListRow(
              title: l10n.clubBook,
              value: book?.title ?? l10n.clubNoBookShort,
              chevron: manager,
              onTap: manager
                  ? () => changeClubBook(context, ref, club.id, current: book)
                  : null,
            ),
          ],
        ),
        KaGroup(
          header: l10n.clubSectionInvite,
          footer: l10n.clubInviteFooter,
          dividerIndent: 60,
          children: [
            KaListRow(
              leading: KaIconBadge(
                icon: context.qrIcon,
                color: KaPigments.plum,
              ),
              title: l10n.clubInvite,
              value: formatClubCode(club.inviteCode),
              onTap: () => showClubInviteSheet(
                context,
                clubName: club.name,
                code: club.inviteCode,
              ),
            ),
            if (owner)
              KaListRow(
                leading: KaIconBadge(
                  icon: context.icons.retry,
                  color: KaPigments.ochre,
                ),
                title: l10n.clubResetLink,
                onTap: () => _resetLink(club),
              ),
          ],
        ),
        KaGroup(
          header: l10n.clubSectionYou,
          children: [
            if (book != null)
              KaListRow(
                title: l10n.clubYourCopy,
                value: local?.title ?? l10n.clubNotInLibrary,
                onTap: () async {
                  final picked = await pickLibraryBook(
                    context,
                    title: l10n.clubWhichIsClubBook,
                  );
                  if (picked == null) return;
                  await ref
                      .read(clubBookLinksProvider)
                      .link(club.id, book.key, picked.id);
                  if (mounted) setState(() {});
                  refreshClubs(ref, club.id);
                },
              ),
            KaListRow(
              title: l10n.clubShowProgress,
              subtitle: l10n.clubShowProgressDesc,
              trailing: KaSwitch(
                value: !hidden,
                onChanged: (v) => _setHidden(club.id, !v),
                semanticLabel: l10n.clubShowProgress,
              ),
              onTap: () => _setHidden(club.id, !hidden),
            ),
            KaListRow(
              title: l10n.clubNudges,
              subtitle: l10n.clubNudgesDesc,
              trailing: KaSwitch(
                value: _nudges,
                onChanged: _setNudges,
                semanticLabel: l10n.clubNudges,
              ),
              onTap: () => _setNudges(!_nudges),
            ),
          ],
        ),
        KaGroup(
          header: l10n.clubMembersHeader(club.memberCount, club.memberCap),
          footer: owner ? l10n.clubRolesFooter : null,
          dividerIndent: 66,
          children: [
            for (final m in page.members)
              _MemberRow(
                member: m,
                onTap: _canActOn(role, m)
                    ? () => showKaSheet<void>(
                        context,
                        builder: (_) => _MemberActionsSheet(
                          clubId: club.id,
                          member: m,
                          myRole: role,
                        ),
                      )
                    : null,
              ),
          ],
        ),
        KaGroup(
          margin: const EdgeInsets.only(top: 28),
          children: [
            if (!owner)
              KaListRow(
                title: l10n.clubReportClub,
                destructive: true,
                onTap: () => showClubReportSheet(context, clubId: club.id),
              ),
            KaListRow(
              title: l10n.clubLeave,
              destructive: true,
              onTap: () => _leave(page),
            ),
            if (owner)
              KaListRow(
                title: l10n.clubDelete,
                destructive: true,
                onTap: () => _delete(page),
              ),
          ],
        ),
      ],
    );
  }

  static bool _canActOn(ClubRole me, ClubMember m) {
    if (m.me) return false;
    if (me == ClubRole.owner) return true;
    return me == ClubRole.moderator && m.role == ClubRole.member;
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, this.onTap});

  final ClubMember member;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final m = member;
    final role = switch (m.role) {
      ClubRole.owner => l10n.clubRoleOwner,
      ClubRole.moderator => l10n.clubRoleModerator,
      ClubRole.member => null,
    };
    final progress = m.finished
        ? l10n.clubFinished
        : m.progressHidden && !m.me
        ? l10n.clubReading
        : m.progressPct == null
        ? l10n.clubNotStarted
        : pctLabel(l10n, m.progressPct!);
    return KaListRow(
      leading: SocialAvatar(
        name: m.person.name,
        seed: m.person.userId,
        size: 36,
      ),
      title: m.me ? l10n.clubYouNamed(m.person.name) : m.person.name,
      subtitle: [?role, '@${m.person.username}'].join(' · '),
      value: progress,
      chevron: onTap != null,
      onTap: onTap,
    );
  }
}

class _MemberActionsSheet extends ConsumerWidget {
  const _MemberActionsSheet({
    required this.clubId,
    required this.member,
    required this.myRole,
  });

  final String clubId;
  final ClubMember member;
  final ClubRole myRole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final api = ref.read(clubApiProvider);
    final p = member.person;
    final owner = myRole == ClubRole.owner;

    Future<void> run(Future<void> Function() action, String done) async {
      final nav = Navigator.of(context);
      try {
        await action();
        Haptics.tap();
        refreshClubs(ref, clubId);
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
                if (owner && member.role == ClubRole.member)
                  KaListRow(
                    leading: KaIconBadge(
                      icon: context.icons.check,
                      color: KaPigments.teal,
                    ),
                    title: l10n.clubMakeModerator,
                    subtitle: l10n.clubMakeModeratorDesc,
                    onTap: () => run(
                      () => api.setRole(clubId, p.userId, ClubRole.moderator),
                      l10n.clubNowModerator(p.name),
                    ),
                  ),
                if (owner && member.role == ClubRole.moderator)
                  KaListRow(
                    leading: KaIconBadge(
                      icon: context.icons.close,
                      color: KaPigments.slate,
                    ),
                    title: l10n.clubRemoveModerator,
                    onTap: () => run(
                      () => api.setRole(clubId, p.userId, ClubRole.member),
                      l10n.clubNoLongerModerator(p.name),
                    ),
                  ),
                if (owner)
                  KaListRow(
                    leading: KaIconBadge(
                      icon: context.navFriendsActive,
                      color: KaPigments.blue,
                    ),
                    title: l10n.clubMakeOwner,
                    onTap: () async {
                      final ok = await showKaDialog(
                        context,
                        title: l10n.clubMakeOwnerTitle(p.name),
                        message: l10n.clubMakeOwnerBody,
                        confirmLabel: l10n.clubMakeOwner,
                      );
                      if (ok) {
                        await run(
                          () => api.transferOwnership(clubId, p.userId),
                          l10n.clubNowOwner(p.name),
                        );
                      }
                    },
                  ),
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.blockIcon,
                    color: KaPigments.oxblood,
                  ),
                  title: l10n.clubRemoveMember,
                  subtitle: l10n.clubRemoveMemberDesc,
                  destructive: true,
                  onTap: () async {
                    final ok = await showKaDialog(
                      context,
                      title: l10n.clubRemoveMemberTitle(p.name),
                      message: l10n.clubRemoveMemberDesc,
                      confirmLabel: l10n.clubRemove,
                      destructive: true,
                    );
                    if (ok) {
                      await run(
                        () => api.removeMember(clubId, p.userId),
                        l10n.clubRemovedToast(p.name),
                      );
                    }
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
