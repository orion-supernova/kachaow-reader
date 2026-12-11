import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../recaps/recap_providers.dart';
import '../social/convex_client.dart';
import '../social/social_glyphs.dart';
import '../social/social_widgets.dart';
import 'club_api.dart';
import 'club_book.dart';
import 'club_book_access.dart';
import 'club_discussion.dart';
import 'club_invite.dart';
import 'club_models.dart';
import 'club_providers.dart';
import 'club_settings_screen.dart';
import 'club_widgets.dart';

/// A club's home: the book everyone is reading (and your copy of it),
/// where everyone is, and the discussion up to your place. Lit by the
/// book's own colour, like the library hero.
///
/// Refreshes when it opens, when the app comes back, every [pollEvery]
/// while on screen, and after anything you do here. [origin] opens the
/// composer at that place (from the reader's "Discuss this page").
class ClubScreen extends ConsumerStatefulWidget {
  const ClubScreen({super.key, required this.clubId, this.origin});

  final String clubId;
  final ClubComposeOrigin? origin;

  static const pollEvery = Duration(seconds: 45);

  @override
  ConsumerState<ClubScreen> createState() => _ClubScreenState();
}

class _ClubScreenState extends ConsumerState<ClubScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  bool _synced = false;
  bool _markedRead = false;
  bool _composerShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(ClubScreen.pollEvery, (_) => _refresh());
    ref.listenManual(clubPageProvider(widget.clubId), (_, next) {
      final page = next.value;
      if (page == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_afterLoad(page));
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    ref.invalidate(clubPageProvider(widget.clubId));
  }

  /// Once per visit, after the first load: tell the club where you are
  /// (from your own copy) and mark what you've seen as read.
  Future<void> _afterLoad(ClubPage page) async {
    final book = page.club.book;
    if (!_synced && book != null) {
      _synced = true;
      final sent = await ref
          .read(clubProgressSyncProvider)
          .syncFromLibrary(
            widget.clubId,
            book,
            known: page.me.progressPct,
            knownFinished: page.me.finished,
          );
      if (sent && mounted) _refresh();
    }
    if (!_markedRead) {
      _markedRead = true;
      try {
        await ref.read(clubApiProvider).markRead(widget.clubId);
        ref.invalidate(clubsProvider);
      } catch (_) {}
    }
    final origin = widget.origin;
    if (origin != null && !_composerShown && mounted) {
      _composerShown = true;
      await _compose(page, origin: origin);
    }
  }

  /// Your place for a new post: your own copy's, else what the club knows.
  ClubComposeOrigin _originFor(ClubPage page) {
    final book = page.club.book;
    if (book != null) {
      final local = localClubBookIn(
        ref.read(booksProvider).value ?? const [],
        ref.read(clubBookLinksProvider),
        widget.clubId,
        book,
      );
      if (local != null) {
        final reach = ref.read(recapReachProvider(local.id));
        return ClubComposeOrigin(pct: progressPctOf(local, reachToken: reach));
      }
    }
    return ClubComposeOrigin(pct: page.me.progressPct ?? 0);
  }

  Future<void> _compose(
    ClubPage page, {
    ClubComposeOrigin? origin,
    ClubPost? replyTo,
  }) async {
    if (page.club.book == null) {
      KaToast.show(
        context,
        message: AppLocalizations.of(context)!.clubNoBookYet,
      );
      return;
    }
    final posted = await showClubComposer(
      context,
      clubId: widget.clubId,
      origin: origin ?? _originFor(page),
      replyTo: replyTo,
    );
    if (posted && mounted) {
      refreshClubs(ref, widget.clubId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(clubPageProvider(widget.clubId));
    final page = async.value;

    if (page == null) {
      final error = async.error;
      final gone =
          error is ConvexException && error.code == 'not_found';
      return KaPage(
        title: l10n.clubTitle,
        children: [
          const SizedBox(height: 40),
          if (gone)
            KaEmptyState(
              icon: context.navFriends,
              title: l10n.clubGoneTitle,
              message: l10n.clubGoneBody,
            )
          else if (error != null)
            ClubNotice(
              text: socialErrorText(l10n, error),
              action: l10n.socialRetry,
              onAction: _refresh,
            )
          else
            const Center(child: KaLoader()),
        ],
      );
    }

    final club = page.club;
    final book = club.book;
    final children = <Widget>[];

    if (book != null) {
      children.add(
        KaEntrance(
          child: ClubBookCard(
            clubId: club.id,
            book: book,
            progressPct: page.me.finished ? 100 : page.me.progressPct,
          ),
        ),
      );
    } else {
      children.add(
        KaEmptyState(
          compact: true,
          icon: context.icons.book,
          title: l10n.clubNoBookTitle,
          message: page.me.role.canManage
              ? l10n.clubNoBookManager
              : l10n.clubNoBookMember,
          action: page.me.role.canManage
              ? KaButton(
                  label: l10n.clubPickBook,
                  onPressed: () => changeClubBook(context, ref, club.id),
                )
              : null,
        ),
      );
    }

    children
      ..add(const SizedBox(height: 26))
      ..add(
        KaSectionHeader(
          title: l10n.clubWhereEveryoneIs,
          detail: l10n.clubMembers(club.memberCount),
          actionLabel: l10n.clubInvite,
          onAction: () => showClubInviteSheet(
            context,
            clubName: club.name,
            code: club.inviteCode,
          ),
        ),
      )
      ..add(const SizedBox(height: 10))
      ..add(
        SocialCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: page.members.length <= 1
              ? Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.clubJustYou,
                        style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
                      ),
                    ),
                    const SizedBox(width: 8),
                    KaButton(
                      label: l10n.clubInvite,
                      icon: context.qrIcon,
                      style: KaButtonStyle.tonal,
                      onPressed: () => showClubInviteSheet(
                        context,
                        clubName: club.name,
                        code: club.inviteCode,
                      ),
                    ),
                  ],
                )
              : ClubProgressBar(members: page.members),
        ),
      )
      ..add(const SizedBox(height: 26))
      ..add(
        KaSectionHeader(
          title: l10n.clubDiscussion,
          detail: page.me.finished
              ? l10n.clubYouFinished
              : l10n.clubUpTo(pctLabel(l10n, page.visibleUpTo)),
        ),
      )
      ..add(const SizedBox(height: 6))
      ..add(
        Text(
          l10n.clubSpoilerNote,
          style: ka.ui(size: 12.5, color: ka.inkFaint).copyWith(height: 1.35),
        ),
      )
      ..add(const SizedBox(height: 12))
      ..add(
        ClubDiscussion(
          page: page,
          onReply: (post) => _compose(page, replyTo: post),
        ),
      );

    if (book != null) {
      children
        ..add(const SizedBox(height: 8))
        ..add(
          KaButton(
            label: l10n.clubWritePost,
            icon: context.icons.noteEdit,
            large: true,
            expand: true,
            onPressed: () => _compose(page),
          ),
        );
    }

    return RefreshIndicator.adaptive(
      onRefresh: () async {
        _refresh();
        await ref
            .read(clubPageProvider(widget.clubId).future)
            .catchError((_) => null);
      },
      child: KaPage(
        title: club.emoji == null ? club.name : '${club.emoji} ${club.name}',
        ambient: clubTone(book, ka),
        actions: [
          KaIconButton(
            icon: context.qrIcon,
            tooltip: l10n.clubInvite,
            onPressed: () => showClubInviteSheet(
              context,
              clubName: club.name,
              code: club.inviteCode,
            ),
          ),
          KaIconButton(
            icon: context.icons.tune,
            tooltip: l10n.clubSettings,
            onPressed: () => Navigator.of(context).push(
              KaPageRoute<void>(
                builder: (_) => ClubSettingsScreen(clubId: club.id),
              ),
            ),
          ),
        ],
        children: children,
      ),
    );
  }
}
