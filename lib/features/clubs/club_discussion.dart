import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../social/social_glyphs.dart';
import '../social/social_widgets.dart';
import 'club_api.dart';
import 'club_models.dart';
import 'club_providers.dart';
import 'club_widgets.dart';

/// The club's discussion: threads in reading order, then the posts further
/// ahead under a spoiler cover. The server has already left out every
/// post past the reader's place; the cover only shows how many there are.

/// Where a new post is pinned: the writer's place in the club book.
@immutable
class ClubComposeOrigin {
  const ClubComposeOrigin({
    required this.pct,
    this.chapterIndex,
    this.chapterTitle,
  });

  final double pct;
  final int? chapterIndex;
  final String? chapterTitle;

  String label(AppLocalizations l10n) {
    final p = pctLabel(l10n, pct);
    if (chapterTitle != null && chapterTitle!.isNotEmpty) {
      return '$chapterTitle · $p';
    }
    if (chapterIndex != null) return '${l10n.clubChapter(chapterIndex! + 1)} · $p';
    return p;
  }
}

/// Posts, replies and the spoiler cover, as a list of widgets for the
/// club page's column.
class ClubDiscussion extends StatelessWidget {
  const ClubDiscussion({
    super.key,
    required this.page,
    required this.onReply,
  });

  final ClubPage page;
  final void Function(ClubPost post) onReply;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final threads = threadsOf(page.posts);
    final children = <Widget>[];
    if (threads.isEmpty && page.ahead.isEmpty) {
      children.add(
        KaEmptyState(
          compact: true,
          icon: context.icons.notes,
          title: l10n.clubNoPostsTitle,
          message: l10n.clubNoPostsBody,
        ),
      );
    }
    for (final (i, t) in threads.indexed) {
      children.add(
        KaEntrance(
          index: i.clamp(0, 8),
          child: _ThreadCard(
            thread: t,
            page: page,
            onReply: onReply,
          ),
        ),
      );
    }
    for (final g in page.ahead) {
      children.add(AheadCover(clubId: page.club.id, group: g));
    }
    if (page.blockedHidden) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            l10n.clubBlockedHidden,
            textAlign: TextAlign.center,
            style: ka.ui(size: 12.5, color: ka.inkFaint),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in children)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
      ],
    );
  }
}

class _ThreadCard extends StatelessWidget {
  const _ThreadCard({
    required this.thread,
    required this.page,
    required this.onReply,
  });

  final ClubThread thread;
  final ClubPage page;
  final void Function(ClubPost post) onReply;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SocialCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClubPostTile(post: thread.post, page: page, onReply: onReply),
          if (thread.replies.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 18, top: 2),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: ka.hairline, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final r in thread.replies)
                    ClubPostTile(
                      post: r,
                      page: page,
                      onReply: (_) => onReply(thread.post),
                      compact: true,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// "5m", "3h", then a short date.
String postTime(AppLocalizations l10n, DateTime t, [DateTime? now]) {
  final n = now ?? DateTime.now();
  if (n.difference(t).inHours < 24) return shortAgo(l10n, t, n);
  return DateFormat.MMMd(l10n.localeName).format(t);
}

/// One post: who, where in the book, when, the text, and its actions.
class ClubPostTile extends ConsumerWidget {
  const ClubPostTile({
    super.key,
    required this.post,
    required this.page,
    required this.onReply,
    this.compact = false,
  });

  final ClubPost post;
  final ClubPage page;
  final void Function(ClubPost post) onReply;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final author = post.author;
    final name = post.mine
        ? l10n.clubYou
        : (author?.name ?? l10n.clubFormerMember);
    final place = postPlaceLabel(l10n, post);
    final when = postTime(l10n, post.createdAt);
    final body = post.removed
        ? (post.removedByModerator
              ? l10n.clubRemovedByModerator
              : l10n.clubDeletedPost)
        : post.body;
    return Semantics(
      container: true,
      label: l10n.clubPostSemantics(name, place, when),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SocialAvatar(
                  name: author?.name ?? '?',
                  seed: author?.userId ?? post.id,
                  size: compact ? 26 : 32,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 14.5, weight: FontWeight.w600),
                        ),
                        Text(
                          '$place · $when',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.tabular(ka.ui(size: 12, color: ka.inkMuted)),
                        ),
                      ],
                    ),
                  ),
                ),
                if (post.ahead) ...[
                  KaTag(label: l10n.clubAheadOfYou),
                  const SizedBox(width: 4),
                ],
                if (!post.removed)
                  KaIconButton(
                    icon: context.icons.more,
                    tooltip: l10n.clubPostActions,
                    size: 36,
                    iconSize: 18,
                    onPressed: () => showPostActions(context, ref, page, post),
                  ),
              ],
            ),
            Padding(
              padding: EdgeInsets.only(
                left: compact ? 36 : 42,
                top: 4,
                right: 8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (post.quote != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.only(left: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: ka.accent, width: 2),
                        ),
                      ),
                      child: Text(
                        post.quote!,
                        style: ka
                            .display(size: 15, weight: FontWeight.w400)
                            .copyWith(fontStyle: FontStyle.italic, height: 1.4),
                      ),
                    ),
                  Text(
                    body,
                    style: post.removed
                        ? ka
                              .ui(size: 14, color: ka.inkFaint)
                              .copyWith(fontStyle: FontStyle.italic)
                        : ka.ui(size: 15).copyWith(height: 1.45),
                  ),
                  if (!compact && !post.removed)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: KaButton(
                        label: l10n.clubReply,
                        style: KaButtonStyle.plain,
                        onPressed: () => onReply(post),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Posts further on than the reader: how many and roughly where, under a
/// closed cover. "Show anyway" asks once, then the page asks the server
/// for them.
class AheadCover extends ConsumerWidget {
  const AheadCover({super.key, required this.clubId, required this.group});

  final String clubId;
  final AheadGroup group;

  Future<void> _reveal(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final place = aheadPlaceLabel(l10n, group);
    final ok = await showKaDialog(
      context,
      title: l10n.clubRevealTitle,
      message: l10n.clubRevealBody(place),
      confirmLabel: l10n.clubRevealConfirm,
    );
    if (!ok) return;
    Haptics.press();
    ref.read(clubRevealProvider(clubId).notifier).showUpTo(group.toPct);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final place = aheadPlaceLabel(l10n, group);
    return Semantics(
      container: true,
      label: l10n.clubAheadSemantics(group.count, place),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
        child: CustomPaint(
          painter: _CoverPainter(
            base: ka.surface,
            line: ka.ink.withValues(alpha: ka.isDark ? 0.05 : 0.035),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ka.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(context.icons.lock, size: 17, color: ka.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.clubAheadCount(group.count),
                          style: ka.ui(size: 14.5, weight: FontWeight.w600),
                        ),
                        Text(
                          place,
                          style: ka.ui(size: 12.5, color: ka.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                KaButton(
                  label: l10n.clubShowAnyway,
                  style: KaButtonStyle.plain,
                  onPressed: () => _reveal(context, ref),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A closed page: the card's surface ruled with faint diagonal lines.
class _CoverPainter extends CustomPainter {
  _CoverPainter({required this.base, required this.line});

  final Color base;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final p = Paint()
      ..color = line
      ..strokeWidth = 6;
    for (var x = -size.height; x < size.width; x += 16) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.base != base || old.line != line;
}

/// The composer: plain text up to 1,000 characters, pinned to [origin].
/// Answers true when posted.
Future<bool> showClubComposer(
  BuildContext context, {
  required String clubId,
  required ClubComposeOrigin origin,
  ClubPost? replyTo,
}) async =>
    await showKaSheet<bool>(
      context,
      builder: (_) =>
          _Composer(clubId: clubId, origin: origin, replyTo: replyTo),
    ) ??
    false;

class _Composer extends ConsumerStatefulWidget {
  const _Composer({
    required this.clubId,
    required this.origin,
    this.replyTo,
  });

  final String clubId;
  final ClubComposeOrigin origin;
  final ClubPost? replyTo;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  static const max = 1000;
  final _text = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(clubApiProvider)
          .post(
            clubId: widget.clubId,
            body: body,
            positionPct: widget.origin.pct,
            chapterIndex: widget.origin.chapterIndex,
            chapterTitle: widget.origin.chapterTitle,
            parentId: widget.replyTo?.id,
          );
      Haptics.press();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final reply = widget.replyTo;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: reply == null
                ? l10n.clubNewPost
                : l10n.clubReplyTo(
                    reply.mine
                        ? l10n.clubYou
                        : (reply.author?.name ?? l10n.clubFormerMember),
                  ),
            onClose: () => Navigator.of(context).pop(false),
            closeTooltip: l10n.socialClose,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(context.icons.bookmark, size: 15, color: ka.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.clubPostingAt(widget.origin.label(l10n)),
                        style: ka.ui(
                          size: 13,
                          weight: FontWeight.w600,
                          color: ka.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  reply == null ? l10n.clubPostingHint : l10n.clubReplyHint,
                  style: ka.ui(size: 12.5, color: ka.inkFaint).copyWith(height: 1.35),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _text,
                  autofocus: true,
                  minLines: 4,
                  maxLines: 10,
                  maxLength: max,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  textCapitalization: TextCapitalization.sentences,
                  style: ka.ui(size: 16).copyWith(height: 1.4),
                  onChanged: (_) => setState(() {}),
                  decoration: socialFieldDecoration(
                    ka,
                    hint: l10n.clubComposerHint,
                  ),
                ),
                const SizedBox(height: 8),
                KaButton(
                  label: l10n.clubPost,
                  large: true,
                  expand: true,
                  onPressed: _text.text.trim().isEmpty || _sending
                      ? null
                      : _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Delete (your own), remove (owner and moderators) or report a post.
Future<void> showPostActions(
  BuildContext context,
  WidgetRef ref,
  ClubPage page,
  ClubPost post,
) => showKaSheet<void>(
  context,
  builder: (_) => _PostActionsSheet(page: page, post: post),
);

class _PostActionsSheet extends ConsumerWidget {
  const _PostActionsSheet({required this.page, required this.post});

  final ClubPage page;
  final ClubPost post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final api = ref.read(clubApiProvider);
    final canRemove = post.mine || page.me.role.canManage;

    Future<void> remove() async {
      final ok = await showKaDialog(
        context,
        title: post.mine ? l10n.clubDeletePostTitle : l10n.clubRemovePostTitle,
        message: post.mine ? l10n.clubDeletePostBody : l10n.clubRemovePostBody,
        confirmLabel: post.mine ? l10n.delete : l10n.clubRemove,
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      final nav = Navigator.of(context);
      try {
        await api.removePost(post.id);
        Haptics.tap();
        refreshClubs(ref, page.club.id);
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
        child: KaGroup(
          margin: EdgeInsets.zero,
          dividerIndent: 60,
          children: [
            if (canRemove)
              KaListRow(
                leading: KaIconBadge(
                  icon: context.icons.delete,
                  color: const Color(0xFF9B2C2C),
                ),
                title: post.mine ? l10n.clubDeletePost : l10n.clubRemovePost,
                destructive: true,
                onTap: remove,
              ),
            if (!post.mine && post.author != null)
              KaListRow(
                leading: KaIconBadge(
                  icon: context.reportIcon,
                  color: const Color(0xFF9B2C2C),
                ),
                title: l10n.clubReportPost,
                destructive: true,
                onTap: () async {
                  final sent = await showClubReportSheet(
                    context,
                    clubId: page.club.id,
                    post: post,
                  );
                  if (sent && context.mounted) Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Report a post (with an option to block its writer) or, with no
/// [post], the whole club. Answers true when sent.
Future<bool> showClubReportSheet(
  BuildContext context, {
  required String clubId,
  ClubPost? post,
}) async =>
    await showKaSheet<bool>(
      context,
      builder: (_) => _ClubReportSheet(clubId: clubId, post: post),
    ) ??
    false;

class _ClubReportSheet extends ConsumerStatefulWidget {
  const _ClubReportSheet({required this.clubId, this.post});

  final String clubId;
  final ClubPost? post;

  @override
  ConsumerState<_ClubReportSheet> createState() => _ClubReportSheetState();
}

class _ClubReportSheetState extends ConsumerState<_ClubReportSheet> {
  ClubReportReason? _reason;
  bool _alsoBlock = false;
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
          .read(clubApiProvider)
          .report(
            clubId: widget.clubId,
            postId: widget.post?.id,
            reason: reason,
            details: _details.text,
            alsoBlock: widget.post != null && _alsoBlock,
          );
      refreshClubs(ref, widget.clubId);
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
    final post = widget.post;
    String label(ClubReportReason r) => switch (r) {
      ClubReportReason.spoiler => l10n.clubReportSpoiler,
      ClubReportReason.offTopic => l10n.clubReportOffTopic,
      ClubReportReason.spam => l10n.socialReportSpam,
      ClubReportReason.harassment => l10n.socialReportHarassment,
      ClubReportReason.other => l10n.socialReportOther,
    };
    final reasons = post == null
        ? const [
            ClubReportReason.spam,
            ClubReportReason.harassment,
            ClubReportReason.other,
          ]
        : ClubReportReason.values;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: post == null ? l10n.clubReportClub : l10n.clubReportPost,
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
                    for (final r in reasons)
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
                if (post != null)
                  KaGroup(
                    margin: const EdgeInsets.only(top: 4),
                    children: [
                      KaListRow(
                        title: l10n.clubAlsoBlock(
                          post.author?.name ?? l10n.clubFormerMember,
                        ),
                        trailing: KaSwitch(
                          value: _alsoBlock,
                          onChanged: (v) => setState(() => _alsoBlock = v),
                          semanticLabel: l10n.clubAlsoBlock(
                            post.author?.name ?? l10n.clubFormerMember,
                          ),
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
