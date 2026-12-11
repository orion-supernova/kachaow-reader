import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../classics/starter_books_sheet.dart';
import '../library/cover_art.dart';
import '../social/social_glyphs.dart';
import '../social/social_widgets.dart';
import 'club_api.dart';
import 'club_book.dart';
import 'club_book_access.dart';
import 'club_invite.dart';
import 'club_models.dart';
import 'club_providers.dart';
import 'club_screen.dart';
import 'club_widgets.dart';

/// "Book clubs" on the Friends tab: your clubs with their new posts, and
/// the two ways in (start one, or join with a code). No friends needed
/// first: a club grows through its own link and QR code.
class ClubsSection extends ConsumerWidget {
  const ClubsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final async = ref.watch(clubsProvider);
    final snap = async.value;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 7),
      child: Semantics(
        header: true,
        child: Text(
          l10n.clubsHeader.toUpperCase(),
          style: ka
              .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
              .copyWith(letterSpacing: 0.6),
        ),
      ),
    );

    Widget actions({required bool atCap}) => Row(
      children: [
        Expanded(
          child: KaButton(
            label: l10n.clubStart,
            icon: context.icons.add,
            style: KaButtonStyle.tonal,
            expand: true,
            onPressed: atCap
                ? () => KaToast.show(
                    context,
                    message: l10n.clubLimitBody(snap?.clubCap ?? 10),
                  )
                : () => showCreateClubSheet(context),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: KaButton(
            label: l10n.clubJoinWithCode,
            icon: context.linkIcon,
            style: KaButtonStyle.tonal,
            expand: true,
            onPressed: () => askForClubCode(context),
          ),
        ),
      ],
    );

    if (snap == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (async.hasError)
            ClubNotice(
              text: socialErrorText(l10n, async.error!),
              action: l10n.socialRetry,
              onAction: () => ref.invalidate(clubsProvider),
            )
          else
            const SizedBox(height: 60, child: Center(child: KaLoader())),
        ],
      );
    }

    if (snap.clubs.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SocialCard(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.clubsEmptyTitle,
                    style: ka.display(size: 22).copyWith(height: 1.2),
                  ),
                ),
                const SizedBox(height: 6),
                Text(l10n.clubsEmptyBody, style: ka.callout),
                const SizedBox(height: 16),
                actions(atCap: false),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SocialCard(
          child: Column(
            children: [
              for (final (i, c) in snap.clubs.indexed) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 70),
                    child: const KaRule.hairline(),
                  ),
                ClubRow(club: c),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        actions(atCap: snap.atCap),
      ],
    );
  }
}

/// One club: its mark, name, book, your place and new posts.
class ClubRow extends StatelessWidget {
  const ClubRow({super.key, required this.club});

  final ClubSummary club;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final book = club.book;
    final line = book == null
        ? l10n.clubNoBookShort
        : club.finished
        ? '${book.title} · ${l10n.clubFinished}'
        : club.progressPct == null
        ? book.title
        : '${book.title} · ${pctLabel(l10n, club.progressPct!)}';
    final semantic = [
      club.name,
      line,
      l10n.clubMembers(club.memberCount),
      if (club.unread > 0) l10n.clubNewPosts(club.unread),
    ].join(', ');
    return KaPressable(
      semanticLabel: semantic,
      pressedScale: 1,
      pressedOpacity: 0.6,
      onTap: () {
        Haptics.tap();
        Navigator.of(
          context,
        ).push(KaPageRoute<void>(builder: (_) => ClubScreen(clubId: club.id)));
      },
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              ClubBadge(name: club.name, emoji: club.emoji, book: book),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      club.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 15.5, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 12.5, color: ka.inkMuted),
                    ),
                    Text(
                      l10n.clubMembers(club.memberCount),
                      style: ka.ui(size: 12, color: ka.inkFaint),
                    ),
                  ],
                ),
              ),
              if (club.unread > 0) ...[
                const SizedBox(width: 8),
                UnreadDot(count: club.unread),
              ],
              const SizedBox(width: 6),
              Icon(context.icons.chevronRight, size: 16, color: ka.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// Start a club: a name and (optionally) the book, from your library.
Future<void> showCreateClubSheet(BuildContext context) =>
    showKaSheet<void>(context, builder: (_) => const CreateClubSheet());

class CreateClubSheet extends ConsumerStatefulWidget {
  const CreateClubSheet({super.key});

  @override
  ConsumerState<CreateClubSheet> createState() => _CreateClubSheetState();
}

class _CreateClubSheetState extends ConsumerState<CreateClubSheet> {
  final _name = TextEditingController();
  Book? _picked;
  bool _busy = false;

  /// What you picked, else the book you're reading now (the likeliest
  /// pick), even when the library loads after the sheet opened.
  Book? get _book => _picked ?? _lastOpened();

  Book? _lastOpened() {
    final books = [...(ref.read(booksProvider).value ?? const <Book>[])]
      ..removeWhere((b) => b.lastOpenedAt == null)
      ..sort((a, b) => b.lastOpenedAt!.compareTo(a.lastOpenedAt!));
    return books.firstOrNull;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    final book = _book;
    try {
      final created = await ref
          .read(clubApiProvider)
          .create(name: name, book: book == null ? null : clubBookFrom(book));
      Haptics.success();
      ref.invalidate(clubsProvider);
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      await nav.push(
        KaPageRoute<void>(builder: (_) => ClubScreen(clubId: created.clubId)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final book = _book;
    final hasBooks = (ref.watch(booksProvider).value ?? const []).isNotEmpty;
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.clubStart,
            onClose: () => Navigator.of(context).pop(),
            closeTooltip: l10n.socialClose,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.clubStartIntro,
                  style: ka
                      .ui(size: 14, color: ka.inkMuted)
                      .copyWith(height: 1.4),
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.clubName,
                  style: ka.ui(size: 13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(40)],
                  style: ka.ui(size: 16),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _create(),
                  decoration: socialFieldDecoration(
                    ka,
                    hint: l10n.clubNameHint,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.clubBook,
                  style: ka.ui(size: 13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                KaPressable(
                  semanticLabel: book == null
                      ? l10n.clubPickBook
                      : l10n.clubChosenBook(book.title),
                  onTap: () async {
                    final picked = await pickLibraryBook(
                      context,
                      title: l10n.clubPickBook,
                    );
                    if (picked != null) setState(() => _picked = picked);
                  },
                  child: ExcludeSemantics(
                    child: KaRuledPanel(
                      padding: const EdgeInsets.symmetric(vertical: KaSpace.m),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34,
                            height: 50,
                            child: book == null
                                ? Icon(context.icons.book, color: ka.inkFaint)
                                : BookCoverArt(book: book, radius: 3),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  book?.title ?? l10n.clubPickBook,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: ka.ui(
                                    size: 15,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  book == null
                                      ? l10n.clubPickBookLater
                                      : (book.author.isEmpty
                                            ? l10n.clubChangeAnyTime
                                            : book.author),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ka.ui(size: 12.5, color: ka.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            context.icons.chevronRight,
                            size: 16,
                            color: ka.inkFaint,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!hasBooks) ...[
                  const SizedBox(height: 8),
                  KaButton(
                    label: l10n.clubBrowseClassics,
                    style: KaButtonStyle.plain,
                    onPressed: () => openFreeClassics(context),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  l10n.clubOwnCopyNote,
                  style: ka
                      .ui(size: 12.5, color: ka.inkFaint)
                      .copyWith(height: 1.35),
                ),
                const SizedBox(height: 18),
                KaButton(
                  label: l10n.clubCreate,
                  large: true,
                  expand: true,
                  onPressed: _name.text.trim().isEmpty || _busy
                      ? null
                      : _create,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
