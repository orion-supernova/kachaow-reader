import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../l10n/app_localizations.dart';
import '../social/invite_share.dart';
import '../social/social_config.dart';
import '../social/social_widgets.dart';
import 'club_api.dart';
import 'club_links.dart';
import 'club_models.dart';
import 'club_providers.dart';
import 'club_screen.dart';
import 'club_widgets.dart';

/// Inviting and joining. The same three ways as friend invites: the link
/// (share sheet), its QR code (someone next to you scans it) and the code
/// itself, typed by hand.

/// The invite sheet: the QR code up front, the code to read aloud, and
/// a share button.
Future<void> showClubInviteSheet(
  BuildContext context, {
  required String clubName,
  required String code,
}) => showKaSheet<void>(
  context,
  builder: (_) => _ClubInviteSheet(clubName: clubName, code: code),
);

class _ClubInviteSheet extends StatelessWidget {
  const _ClubInviteSheet({required this.clubName, required this.code});

  final String clubName;
  final String code;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final pretty = formatClubCode(code);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.clubInviteTitle,
              onClose: () => Navigator.of(context).pop(),
              closeTooltip: l10n.socialClose,
            ),
            const SizedBox(height: 8),
            Center(
              child: InviteQrCode(
                code: code,
                size: 210,
                url: SocialConfig.clubInviteUrl(code),
                semanticsLabel: l10n.clubQrLabel(clubName),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 14, 28, 6),
              child: Text(
                l10n.clubInviteHint,
                textAlign: TextAlign.center,
                style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
              ),
            ),
            Center(
              child: KaPressable(
                semanticLabel: l10n.clubCopyCode(pretty),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: pretty));
                  Haptics.tap();
                  if (context.mounted) {
                    KaToast.show(context, message: l10n.clubCodeCopied);
                  }
                },
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pretty,
                          style: ka
                              .tabular(ka.ui(size: 22, weight: FontWeight.w700))
                              .copyWith(letterSpacing: 1.5),
                        ),
                        const SizedBox(width: 10),
                        Icon(context.icons.copy, size: 18, color: ka.inkMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Builder(
                builder: (b) => KaButton(
                  label: l10n.clubShareLink,
                  icon: context.icons.share,
                  large: true,
                  expand: true,
                  onPressed: () {
                    final box = b.findRenderObject() as RenderBox?;
                    shareClubInvite(
                      context,
                      clubName: clubName,
                      code: code,
                      origin: box == null
                          ? null
                          : box.localToGlobal(Offset.zero) & box.size,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Join with a code": asks for the code, then shows the club's card.
Future<void> askForClubCode(BuildContext context) async {
  final l10n = AppLocalizations.of(context)!;
  final typed = await showKaInputDialog(
    context,
    title: l10n.clubJoinWithCode,
    hint: l10n.clubCodeHint,
    confirmLabel: l10n.clubContinue,
  );
  if (typed == null || !context.mounted) return;
  final code = normalizeClubCode(typed);
  if (code == null) {
    KaToast.show(context, message: l10n.clubCodeInvalid);
    return;
  }
  await showJoinClubSheet(context, code);
}

/// The "Join this club?" card for [code].
Future<void> showJoinClubSheet(BuildContext context, String code) =>
    showKaSheet<void>(context, builder: (_) => JoinClubSheet(code: code));

class JoinClubSheet extends ConsumerStatefulWidget {
  const JoinClubSheet({super.key, required this.code});

  final String code;

  @override
  ConsumerState<JoinClubSheet> createState() => _JoinClubSheetState();
}

class _JoinClubSheetState extends ConsumerState<JoinClubSheet> {
  late Future<ClubPreview?> _preview = _load();
  bool _busy = false;

  Future<ClubPreview?> _load() =>
      ref.read(clubApiProvider).preview(widget.code);

  void _open(String clubId) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(KaPageRoute<void>(builder: (_) => ClubScreen(clubId: clubId)));
  }

  Future<void> _join() async {
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      final clubId = await ref.read(clubApiProvider).join(widget.code);
      Haptics.success();
      ref.invalidate(clubsProvider);
      if (!mounted) return;
      KaToast.show(context, message: l10n.clubJoinedToast);
      _open(clubId);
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
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        child: FutureBuilder<ClubPreview?>(
          future: _preview,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 180,
                child: Center(child: KaLoader()),
              );
            }
            if (snap.hasError) {
              return ClubNotice(
                text: socialErrorText(l10n, snap.error!),
                action: l10n.socialRetry,
                onAction: () => setState(() => _preview = _load()),
              );
            }
            final club = snap.data;
            if (club == null) {
              return KaEmptyState(
                compact: true,
                icon: context.icons.info,
                title: l10n.clubInviteExpired,
                message: l10n.clubInviteExpiredBody,
                action: KaButton(
                  label: l10n.socialClose,
                  style: KaButtonStyle.tonal,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              );
            }
            final book = club.book;
            final String? blocker = club.removed
                ? l10n.clubRemovedBody
                : (club.full && !club.member)
                ? l10n.clubFullBody(club.memberCap)
                : null;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClubBadge(
                  name: club.name,
                  emoji: club.emoji,
                  book: book,
                  size: 64,
                ),
                const SizedBox(height: 14),
                Semantics(
                  header: true,
                  child: Text(
                    club.name,
                    textAlign: TextAlign.center,
                    style: ka.title1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (book != null)
                      book.author.isEmpty
                          ? l10n.clubReadingTitle(book.title)
                          : l10n.clubReadingTitleBy(book.title, book.author),
                    l10n.clubMembers(club.memberCount),
                    if (club.startedBy != null)
                      l10n.clubStartedBy(club.startedBy!),
                  ].join(' · '),
                  textAlign: TextAlign.center,
                  style: ka.callout,
                ),
                const SizedBox(height: 14),
                Text(
                  blocker ??
                      (club.member ? l10n.clubAlreadyMember : l10n.clubJoinBody),
                  textAlign: TextAlign.center,
                  style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
                ),
                const SizedBox(height: 20),
                if (club.member)
                  KaButton(
                    label: l10n.clubOpen,
                    large: true,
                    expand: true,
                    onPressed: () => _open(club.clubId),
                  )
                else if (blocker != null)
                  KaButton(
                    label: l10n.socialClose,
                    style: KaButtonStyle.tonal,
                    expand: true,
                    onPressed: () => Navigator.of(context).pop(),
                  )
                else
                  KaButton(
                    label: l10n.clubJoin,
                    large: true,
                    expand: true,
                    onPressed: _busy ? null : _join,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Shows the pending club invite once the person is signed in and set up.
/// Mounted inside the Friends tab's ready state, next to the friend one.
class PendingClubInviteHandler extends ConsumerStatefulWidget {
  const PendingClubInviteHandler({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PendingClubInviteHandler> createState() =>
      _PendingClubInviteHandlerState();
}

class _PendingClubInviteHandlerState
    extends ConsumerState<PendingClubInviteHandler> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  void _maybeShow() {
    if (!mounted) return;
    final code = ref.read(pendingClubInviteProvider);
    if (code == null) return;
    ref.read(pendingClubInviteProvider.notifier).set(null);
    showJoinClubSheet(context, code);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pendingClubInviteProvider, (_, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
      }
    });
    return widget.child;
  }
}
