import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/home_tab.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../l10n/app_localizations.dart';
import '../clubs/club_links.dart';
import '../clubs/club_providers.dart' show pendingClubInviteProvider;
import 'social_api.dart';
import 'social_config.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';

/// The invite code in a link, or null when it isn't one of ours:
/// `kachaow://add/<code>` (the app's scheme) or the web form
/// `https://<backend>/v1/add/<code>` that the QR code and shared link use.
String? inviteCodeFromUri(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  String? code;
  if (uri.scheme == SocialConfig.linkScheme && uri.host == 'add') {
    code = segments.isEmpty ? null : segments.first;
  } else if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      Uri.parse(SocialConfig.backendUrl).host == uri.host &&
      segments.length == 3 &&
      segments[0] == 'v1' &&
      segments[1] == 'add') {
    code = segments[2];
  }
  if (code == null) return null;
  code = code.toLowerCase();
  return RegExp(r'^[a-z0-9]{6,32}$').hasMatch(code) ? code : null;
}

/// An invite that arrived before the person could act on it (signed out,
/// or profile not set up yet). The Friends tab picks it up when ready.
class PendingInvite extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? code) => state = code;
}

final pendingInviteProvider = NotifierProvider<PendingInvite, String?>(
  PendingInvite.new,
);

/// Listens for invite links (friends and book clubs) while the app runs
/// and routes them to the Friends tab. Wraps the home shell, like the incoming-files listener.
class InviteLinkListener extends ConsumerStatefulWidget {
  const InviteLinkListener({super.key, required this.child, this.links});

  final Widget child;

  /// Injectable for tests; defaults to the platform's links.
  final Stream<Uri>? links;

  @override
  ConsumerState<InviteLinkListener> createState() => _InviteLinkListenerState();
}

class _InviteLinkListenerState extends ConsumerState<InviteLinkListener> {
  StreamSubscription<Uri>? _sub;

  @override
  void initState() {
    super.initState();
    if (!SocialConfig.supported && widget.links == null) return;
    try {
      _sub = (widget.links ?? AppLinks().uriLinkStream).listen(
        _onLink,
        onError: (_) {},
      );
    } catch (_) {
      // No plugin on this platform.
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _onLink(Uri uri) {
    final clubCode = clubCodeFromUri(uri);
    if (clubCode != null) {
      ref.read(homeTabProvider.notifier).select(HomeTab.friends);
      ref.read(pendingClubInviteProvider.notifier).set(clubCode);
      return;
    }
    final code = inviteCodeFromUri(uri);
    if (code == null) return;
    ref.read(homeTabProvider.notifier).select(HomeTab.friends);
    ref.read(pendingInviteProvider.notifier).set(code);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shows the pending invite once the person is signed in and set up.
/// Mounted inside the Friends tab's ready state.
class PendingInviteHandler extends ConsumerStatefulWidget {
  const PendingInviteHandler({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PendingInviteHandler> createState() =>
      _PendingInviteHandlerState();
}

class _PendingInviteHandlerState extends ConsumerState<PendingInviteHandler> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
  }

  void _maybeShow() {
    if (!mounted) return;
    final code = ref.read(pendingInviteProvider);
    if (code == null) return;
    ref.read(pendingInviteProvider.notifier).set(null);
    showKaSheet<void>(context, builder: (_) => _InviteSheet(code: code));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pendingInviteProvider, (_, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShow());
      }
    });
    return widget.child;
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.code});

  final String code;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  late final Future<FoundPerson?> _preview = ref
      .read(socialApiProvider)
      .previewInvite(widget.code);
  bool _busy = false;

  Future<void> _add(FoundPerson p) async {
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      final relation = await ref
          .read(socialApiProvider)
          .sendRequest(code: widget.code);
      Haptics.press();
      ref.invalidate(friendsProvider);
      ref.invalidate(activityFeedProvider);
      if (!mounted) return;
      KaToast.show(
        context,
        message: relation == SocialRelation.friends
            ? l10n.socialNowFriends(p.person.name)
            : l10n.socialRequestSent(p.person.name),
      );
      Navigator.of(context).pop();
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
        child: FutureBuilder<FoundPerson?>(
          future: _preview,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 160,
                child: Center(child: KaLoader()),
              );
            }
            final found = snap.data;
            if (snap.hasError) {
              return SizedBox(
                height: 160,
                child: Center(
                  child: Text(
                    socialErrorText(l10n, snap.error!),
                    textAlign: TextAlign.center,
                    style: ka.ui(size: 15, color: ka.inkMuted),
                  ),
                ),
              );
            }
            if (found == null) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Text(
                    l10n.socialInviteExpired,
                    textAlign: TextAlign.center,
                    style: ka.ui(size: 17, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.socialInviteExpiredBody,
                    textAlign: TextAlign.center,
                    style: ka.ui(size: 14, color: ka.inkMuted),
                  ),
                  const SizedBox(height: 18),
                  KaButton(
                    label: l10n.socialClose,
                    style: KaButtonStyle.tonal,
                    expand: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              );
            }
            final p = found.person;
            final done =
                found.relation == SocialRelation.friends ||
                found.relation == SocialRelation.requested ||
                found.relation == SocialRelation.self;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SocialAvatar(name: p.name, seed: p.userId, size: 64),
                const SizedBox(height: 12),
                Text(p.name, style: ka.ui(size: 20, weight: FontWeight.w700)),
                Text(
                  '@${p.username}',
                  style: ka.ui(size: 14, color: ka.inkMuted),
                ),
                const SizedBox(height: 14),
                Text(
                  switch (found.relation) {
                    SocialRelation.friends => l10n.socialAlreadyFriends,
                    SocialRelation.requested => l10n.socialRequested,
                    SocialRelation.self => l10n.socialThatsYou,
                    _ => l10n.socialInviteBody,
                  },
                  textAlign: TextAlign.center,
                  style: ka
                      .ui(size: 14, color: ka.inkMuted)
                      .copyWith(height: 1.4),
                ),
                const SizedBox(height: 20),
                if (done)
                  KaButton(
                    label: l10n.socialClose,
                    style: KaButtonStyle.tonal,
                    expand: true,
                    onPressed: () => Navigator.of(context).pop(),
                  )
                else
                  KaButton(
                    label: found.relation == SocialRelation.incoming
                        ? l10n.socialAccept
                        : l10n.socialAddNamed(p.name),
                    large: true,
                    expand: true,
                    onPressed: _busy ? null : () => _add(found),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
