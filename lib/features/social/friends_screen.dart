import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../library/book_detail_screen.dart';
import '../library/cover_art.dart';
import '../library/cover_generator.dart';
import '../clubs/club_invite.dart';
import '../clubs/club_providers.dart';
import '../clubs/clubs_section.dart';
import 'account_screen.dart';
import 'add_friend_sheet.dart';
import 'friends_list_screen.dart';
import 'invite_links.dart';
import 'profile_setup_screen.dart';
import 'sign_in_panel.dart';
import 'social_api.dart';
import 'social_auth.dart';
import 'social_glyphs.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';

/// The Friends tab: who is reading or listening right now, and to what,
/// like a music app's friend activity. Requests waiting for you sit on top;
/// "Share my activity" at the bottom.
///
/// Updates by polling the feed every [pollEvery] while the tab is on
/// screen and the app is in front (see convex_client.dart for why), and
/// right away when the tab or the app comes back.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  static const pollEvery = Duration(seconds: 30);

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The shell pauses hidden tabs with TickerMode: our cue for visibility.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible != _visible) {
      _visible = visible;
      _schedule(refreshNow: visible);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _schedule(refreshNow: state == AppLifecycleState.resumed && _visible);
  }

  void _schedule({required bool refreshNow}) {
    _poll?.cancel();
    _poll = null;
    final inFront =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!_visible || !inFront) return;
    if (refreshNow) _refresh(all: false);
    _poll = Timer.periodic(FriendsScreen.pollEvery, (_) {
      if (ref.read(socialAuthProvider).signedIn) {
        ref.invalidate(activityFeedProvider);
        ref.invalidate(friendsProvider);
      }
    });
  }

  void _refresh({bool all = true}) {
    if (!ref.read(socialAuthProvider).signedIn) return;
    if (all) ref.invalidate(socialProfileProvider);
    ref.invalidate(activityFeedProvider);
    ref.invalidate(friendsProvider);
    ref.invalidate(clubsProvider);
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final auth = ref.watch(socialAuthProvider);
    if (auth.status == SocialAuthStatus.loading) {
      return KaPage(
        title: l10n.socialFriends,
        children: const [
          SizedBox(height: 80),
          Center(child: KaLoader()),
        ],
      );
    }
    if (!auth.signedIn) return const _SignedOutView();

    final profileAsync = ref.watch(socialProfileProvider);
    final profile = profileAsync.value;
    if (profile == null) {
      return KaPage(
        title: l10n.socialFriends,
        children: [
          const SizedBox(height: 60),
          if (profileAsync.hasError)
            _Notice(
              text: socialErrorText(l10n, profileAsync.error!),
              action: l10n.socialRetry,
              onAction: () => _refresh(),
            )
          else
            const Center(child: KaLoader()),
        ],
      );
    }
    if (!profile.setupComplete) return _FinishSetupView(profile: profile);
    return PendingInviteHandler(
      child: PendingClubInviteHandler(
        child: _ReadyView(profile: profile, onRefresh: _refresh),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: ka.ui(size: 15, color: ka.inkMuted).copyWith(height: 1.4),
        ),
        if (action != null) ...[
          const SizedBox(height: 14),
          KaButton(
            label: action!,
            style: KaButtonStyle.tonal,
            onPressed: onAction,
          ),
        ],
      ],
    );
  }
}

class _SignedOutView extends StatelessWidget {
  const _SignedOutView();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    Widget point(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: ka.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: ka.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: ka.ui(size: 15.5, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: ka
                      .ui(size: 13.5, color: ka.inkMuted)
                      .copyWith(height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return KaPage(
      title: l10n.socialFriends,
      intro: l10n.socialSignedOutIntro,
      children: [
        const SizedBox(height: 18),
        SocialCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              point(
                context.icons.book,
                l10n.socialPointNowTitle,
                l10n.socialPointNowBody,
              ),
              point(
                context.addFriendIcon,
                l10n.socialPointAddTitle,
                l10n.socialPointAddBody,
              ),
              point(
                context.icons.lock,
                l10n.socialPointPrivacyTitle,
                l10n.socialPointPrivacyBody,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SocialSignInButtons(),
      ],
    );
  }
}

class _FinishSetupView extends StatelessWidget {
  const _FinishSetupView({required this.profile});

  final SocialProfile profile;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaPage(
      title: l10n.socialFriends,
      intro: l10n.socialFinishSetupIntro,
      children: [
        const SizedBox(height: 22),
        KaButton(
          label: l10n.socialFinishSetup,
          large: true,
          expand: true,
          onPressed: () => Navigator.of(context).push(
            KaPageRoute<void>(
              builder: (_) => ProfileSetupScreen(profile: profile),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReadyView extends ConsumerWidget {
  const _ReadyView({required this.profile, required this.onRefresh});

  final SocialProfile profile;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final feedAsync = ref.watch(activityFeedProvider);
    final friendsAsync = ref.watch(friendsProvider);
    final feed = feedAsync.value;
    final friends = friendsAsync.value;
    final incoming = friends?.incoming ?? const <SocialPerson>[];

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 7),
      child: Text(
        context.upper(text),
        style: ka
            .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
            .copyWith(letterSpacing: 0.6),
      ),
    );

    final children = <Widget>[];

    if (incoming.isNotEmpty) {
      children
        ..add(header(l10n.socialRequests))
        ..add(
          SocialCard(
            child: Column(
              children: [
                for (final (i, p) in incoming.indexed) ...[
                  if (i > 0) _Divider(indent: 66),
                  _RequestRow(person: p),
                ],
              ],
            ),
          ),
        );
    }

    if (feed == null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: feedAsync.hasError
              ? _Notice(
                  text: socialErrorText(l10n, feedAsync.error!),
                  action: l10n.socialRetry,
                  onAction: onRefresh,
                )
              : const Center(child: KaLoader()),
        ),
      );
    } else if (feed.isEmpty) {
      final noFriends = friends != null && friends.friends.isEmpty;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 40, 8, 8),
          child: Column(
            children: [
              Icon(context.navFriends, size: 34, color: ka.inkFaint),
              const SizedBox(height: 14),
              Text(
                noFriends ? l10n.socialEmptyNoFriends : l10n.socialEmptyQuiet,
                textAlign: TextAlign.center,
                style: ka.ui(size: 17, weight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                noFriends
                    ? l10n.socialEmptyNoFriendsBody
                    : l10n.socialEmptyQuietBody,
                textAlign: TextAlign.center,
                style: ka
                    .ui(size: 14, color: ka.inkMuted)
                    .copyWith(height: 1.4),
              ),
              if (noFriends) ...[
                const SizedBox(height: 18),
                KaButton(
                  label: l10n.socialAddFriend,
                  icon: context.addFriendIcon,
                  onPressed: () => showAddFriendSheet(context),
                ),
              ],
            ],
          ),
        ),
      );
    } else {
      if (feed.now.isNotEmpty) {
        children
          ..add(header(l10n.socialNow))
          ..add(_FeedCard(items: feed.now));
      }
      if (feed.earlier.isNotEmpty) {
        children
          ..add(header(l10n.socialEarlierToday))
          ..add(_FeedCard(items: feed.earlier));
      }
    }

    // Book clubs: no friends needed first.
    children
      ..add(const ClubsSection())
      ..add(const SizedBox(height: 22))
      ..add(_ShareActivityCard(profile: profile))
      ..add(const SizedBox(height: 10))
      ..add(
        SocialCard(
          child: Column(
            children: [
              KaListRow(
                title: l10n.socialYourFriends,
                value: friends == null ? null : '${friends.friends.length}',
                onTap: () => Navigator.of(context).push(
                  KaPageRoute<void>(builder: (_) => const FriendsListScreen()),
                ),
              ),
              _Divider(),
              KaListRow(
                title: l10n.socialAccount,
                subtitle: '@${profile.username}',
                onTap: () => Navigator.of(context).push(
                  KaPageRoute<void>(builder: (_) => const AccountScreen()),
                ),
              ),
            ],
          ),
        ),
      );

    return RefreshIndicator.adaptive(
      onRefresh: () async {
        onRefresh();
        await ref.read(activityFeedProvider.future).catchError((_) => null);
      },
      child: KaPage(
        title: l10n.socialFriends,
        actions: [
          KaIconButton(
            icon: context.addFriendIcon,
            tooltip: l10n.socialAddFriend,
            onPressed: () => showAddFriendSheet(context),
          ),
        ],
        children: children,
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({this.indent = 16});

  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: indent),
    child: Container(height: 0.6, color: KaTheme.of(context).hairline),
  );
}

class _RequestRow extends ConsumerStatefulWidget {
  const _RequestRow({required this.person});

  final SocialPerson person;

  @override
  ConsumerState<_RequestRow> createState() => _RequestRowState();
}

class _RequestRowState extends ConsumerState<_RequestRow> {
  bool _busy = false;

  Future<void> _respond(bool accept) async {
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(socialApiProvider)
          .respond(widget.person.userId, accept: accept);
      Haptics.tap();
      if (accept && mounted) {
        KaToast.show(
          context,
          message: l10n.socialNowFriends(widget.person.name),
        );
      }
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
    ref.invalidate(friendsProvider);
    ref.invalidate(activityFeedProvider);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final p = widget.person;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          SocialAvatar(name: p.name, seed: p.userId),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 15, weight: FontWeight.w600),
                ),
                Text(
                  '@${p.username} · ${l10n.socialWantsToBeFriends}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 12.5, color: ka.inkMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          KaIconButton(
            icon: context.icons.close,
            glyph: const KaMark.close(size: 17),
            tooltip: l10n.socialDecline,
            onPressed: _busy ? null : () => _respond(false),
          ),
          KaIconButton(
            icon: context.icons.check,
            tooltip: l10n.socialAccept,
            filled: true,
            onPressed: _busy ? null : () => _respond(true),
          ),
        ],
      ),
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.items});

  final List<FeedItem> items;

  @override
  Widget build(BuildContext context) {
    return SocialCard(
      child: Column(
        children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0) const _Divider(indent: 66),
            FeedRow(item: item),
          ],
        ],
      ),
    );
  }
}

/// One friend: avatar, name, "Reading now · Title", author, the book's
/// generated cover, and how long ago for earlier entries.
class FeedRow extends ConsumerWidget {
  const FeedRow({super.key, required this.item});

  final FeedItem item;

  String _line(AppLocalizations l10n) {
    if (item.live) {
      return item.state == ActivityState.listening
          ? l10n.socialListeningNow
          : l10n.socialReadingNow;
    }
    if (item.finished) return l10n.socialFinished;
    return item.state == ActivityState.listening
        ? l10n.socialListenedMinutes(item.minutes)
        : l10n.socialReadMinutes(item.minutes);
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final books = ref.read(booksProvider).value ?? const <Book>[];
    String norm(String s) => s.trim().toLowerCase();
    final match = books
        .where(
          (b) =>
              norm(b.title) == norm(item.bookTitle) &&
              (item.bookAuthor.isEmpty ||
                  b.author.isEmpty ||
                  norm(b.author) == norm(item.bookAuthor)),
        )
        .firstOrNull;
    if (match != null) {
      await Navigator.of(context).push(
        KaPageRoute<void>(builder: (_) => BookDetailScreen(bookId: match.id)),
      );
      return;
    }
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context)!;
    KaToast.show(context, message: l10n.socialNotInLibrary(item.bookTitle));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final muted = ka.ui(size: 12.5, color: ka.inkMuted);
    return KaPressable(
      onTap: () => _open(context, ref),
      pressedScale: 1,
      pressedOpacity: 0.6,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Row(
          children: [
            SocialAvatar(name: item.friend.name, seed: item.friend.userId),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.friend.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(size: 15, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 1),
                  Text.rich(
                    TextSpan(
                      children: [
                        if (item.live)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: ka.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                        TextSpan(text: '${_line(l10n)} · '),
                        TextSpan(
                          text: item.bookTitle,
                          style: ka.ui(
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: ka.ink,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                  if (item.bookAuthor.isNotEmpty)
                    Text(
                      item.bookAuthor,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 12, color: ka.inkFaint),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 30,
              height: 44,
              child: BookCoverFrame(
                radius: 3,
                child: GeneratedCover(
                  title: item.bookTitle,
                  author: item.bookAuthor,
                ),
              ),
            ),
            SizedBox(
              width: 30,
              child: item.live
                  ? null
                  : Text(
                      shortAgo(l10n, item.lastBeatAt),
                      textAlign: TextAlign.right,
                      style: ka.ui(size: 12, color: ka.inkFaint),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareActivityCard extends ConsumerStatefulWidget {
  const _ShareActivityCard({required this.profile});

  final SocialProfile profile;

  @override
  ConsumerState<_ShareActivityCard> createState() => _ShareActivityCardState();
}

class _ShareActivityCardState extends ConsumerState<_ShareActivityCard> {
  bool? _pending;

  Future<void> _set(bool v) async {
    setState(() => _pending = v);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref.read(socialApiProvider).setShareActivity(v);
      ref.invalidate(socialProfileProvider);
      await ref.read(socialProfileProvider.future).catchError((_) => null);
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
    if (mounted) setState(() => _pending = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final value = _pending ?? widget.profile.shareActivity;
    return SocialCard(
      child: KaListRow(
        leading: KaIconBadge(
          icon: context.navFriendsActive,
          color: const Color(0xFF3B7A6B),
        ),
        title: l10n.socialShareActivity,
        subtitle: l10n.socialShareActivityDesc,
        trailing: KaSwitch(
          value: value,
          onChanged: _set,
          semanticLabel: l10n.socialShareActivity,
        ),
        onTap: () => _set(!value),
      ),
    );
  }
}
