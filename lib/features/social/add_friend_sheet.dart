import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'social_api.dart';
import 'social_config.dart';
import 'social_glyphs.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';
import 'username_rules.dart';

/// "Add a friend": by exact @username, or by sharing your invite link or
/// showing its QR code. No contact-book scanning and no browsing.
Future<void> showAddFriendSheet(BuildContext context) =>
    showKaSheet<void>(context, builder: (_) => const _AddFriendSheet());

class _AddFriendSheet extends ConsumerStatefulWidget {
  const _AddFriendSheet();

  @override
  ConsumerState<_AddFriendSheet> createState() => _AddFriendSheetState();
}

class _AddFriendSheetState extends ConsumerState<_AddFriendSheet> {
  final _handle = TextEditingController();
  bool _searching = false;
  bool _showQr = false;
  FoundPerson? _found;
  String? _message;

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final l10n = AppLocalizations.of(context)!;
    final text = _handle.text.trim();
    if (UsernameRules.shapeProblem(text) != null) {
      setState(() {
        _found = null;
        _message = l10n.socialErrNotFound;
      });
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
      _found = null;
    });
    try {
      final found = await ref.read(socialApiProvider).findByUsername(text);
      if (!mounted) return;
      setState(() {
        _found = found;
        _message = found == null ? l10n.socialErrNotFound : null;
      });
    } catch (e) {
      if (mounted) setState(() => _message = socialErrorText(l10n, e));
    }
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _add(FoundPerson p) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final relation = await ref
          .read(socialApiProvider)
          .sendRequest(username: p.person.username);
      Haptics.press();
      ref.invalidate(friendsProvider);
      if (!mounted) return;
      setState(
        () => _found = FoundPerson(person: p.person, relation: relation),
      );
      KaToast.show(
        context,
        message: relation == SocialRelation.friends
            ? l10n.socialNowFriends(p.person.name)
            : l10n.socialRequestSent(p.person.name),
      );
    } catch (e) {
      if (mounted) KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  Future<void> _shareLink(String code, Rect? origin) async {
    final l10n = AppLocalizations.of(context)!;
    await SharePlus.instance.share(
      ShareParams(
        text: l10n.socialInviteShareText(SocialConfig.inviteUrl(code)),
        sharePositionOrigin: origin,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final profile = ref.watch(socialProfileProvider).value;
    final code = profile?.inviteCode;
    final found = _found;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        0,
        0,
        0,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.socialAddFriend,
            onClose: () => Navigator.of(context).pop(),
            closeTooltip: l10n.socialClose,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _handle,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.visiblePassword,
                        textInputAction: TextInputAction.search,
                        inputFormatters: usernameInputFormatters,
                        style: ka.ui(size: 16),
                        decoration: socialFieldDecoration(
                          ka,
                          hint: l10n.socialUsernameHint,
                          prefixText: '@',
                        ),
                        onSubmitted: (_) => _search(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    KaButton(
                      label: l10n.socialFind,
                      onPressed: _searching ? null : _search,
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(
                    _message ?? l10n.socialFindNote,
                    style: ka
                        .ui(size: 13, color: ka.inkMuted)
                        .copyWith(height: 1.35),
                  ),
                ),
                if (found != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: ka.surface,
                      borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
                    ),
                    child: Row(
                      children: [
                        SocialAvatar(
                          name: found.person.name,
                          seed: found.person.userId,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                found.person.name,
                                style: ka.ui(size: 15, weight: FontWeight.w600),
                              ),
                              Text(
                                '@${found.person.username}',
                                style: ka.ui(size: 12.5, color: ka.inkMuted),
                              ),
                            ],
                          ),
                        ),
                        switch (found.relation) {
                          SocialRelation.none => KaButton(
                            label: l10n.socialAdd,
                            onPressed: () => _add(found),
                          ),
                          SocialRelation.incoming => KaButton(
                            label: l10n.socialAccept,
                            onPressed: () => _add(found),
                          ),
                          SocialRelation.requested => Text(
                            l10n.socialRequested,
                            style: ka.ui(size: 13.5, color: ka.inkMuted),
                          ),
                          SocialRelation.friends => Text(
                            l10n.socialAlreadyFriends,
                            style: ka.ui(size: 13.5, color: ka.inkMuted),
                          ),
                          SocialRelation.self => Text(
                            l10n.socialThatsYou,
                            style: ka.ui(size: 13.5, color: ka.inkMuted),
                          ),
                        },
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (code != null)
            KaGroup(
              header: l10n.socialInviteHeader,
              footer: l10n.socialInviteFooter,
              margin: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              dividerIndent: 60,
              children: [
                Builder(
                  builder: (rowContext) => KaListRow(
                    leading: KaIconBadge(
                      icon: rowContext.linkIcon,
                      color: const Color(0xFF4A79CF),
                    ),
                    title: l10n.socialShareInvite,
                    onTap: () {
                      final box = rowContext.findRenderObject() as RenderBox?;
                      final origin = box == null
                          ? null
                          : box.localToGlobal(Offset.zero) & box.size;
                      _shareLink(code, origin);
                    },
                  ),
                ),
                KaListRow(
                  leading: KaIconBadge(
                    icon: context.qrIcon,
                    color: const Color(0xFF8E5BA8),
                  ),
                  title: _showQr ? l10n.socialHideQr : l10n.socialShowQr,
                  onTap: () => setState(() => _showQr = !_showQr),
                ),
              ],
            ),
          if (code != null && _showQr)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: QrImageView(
                    data: SocialConfig.inviteUrl(code),
                    size: 200,
                    padding: EdgeInsets.zero,
                    semanticsLabel: l10n.socialShowQr,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF1A1714),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF1A1714),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
