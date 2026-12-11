import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'social_config.dart';
import 'social_glyphs.dart';
import '../../core/theme/ka_pigments.dart';
import '../../core/theme/ka_brand_colors.dart';

/// Your invite link, two ways: the system share sheet, or a QR code a
/// friend scans off your screen. Shared by the add-friend sheet and
/// Settings › Account so both behave the same.

/// Opens the share sheet with the invite link for [code]. [origin] anchors
/// the iPad popover.
Future<void> shareInviteLink(
  BuildContext context,
  String code, {
  Rect? origin,
}) async {
  final l10n = AppLocalizations.of(context)!;
  await SharePlus.instance.share(
    ShareParams(
      text: l10n.socialInviteShareText(SocialConfig.inviteUrl(code)),
      sharePositionOrigin: origin,
    ),
  );
}

/// The invite link as a QR code on a white card (scanners want dark on
/// light, whatever the app theme).
class InviteQrCode extends StatelessWidget {
  const InviteQrCode({
    super.key,
    required this.code,
    this.size = 200,
    this.url,
    this.semanticsLabel,
  });

  final String code;
  final double size;

  /// The link to encode; the friend invite link for [code] by default
  /// (book clubs pass their own).
  final String? url;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(KaSpace.m + 2),
      // A printed card: square shoulders, white so it always scans.
      decoration: BoxDecoration(
        color: KaBrandColors.qrPaper,
        borderRadius: BorderRadius.circular(KaRadius.button),
      ),
      child: QrImageView(
        data: url ?? SocialConfig.inviteUrl(code),
        size: size,
        padding: EdgeInsets.zero,
        semanticsLabel: semanticsLabel ?? l10n.socialShowQr,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: KaBrandColors.qrInk,
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: KaBrandColors.qrInk,
        ),
      ),
    );
  }
}

/// The "Invite link" group: share the link, show or hide its QR code
/// (drawn under the group), and any [extra] rows (Account adds "Make a new
/// invite link").
class InviteLinkGroup extends StatefulWidget {
  const InviteLinkGroup({
    super.key,
    required this.code,
    this.footer,
    this.margin = const EdgeInsets.only(top: 22),
    this.extra = const [],
  });

  final String code;
  final String? footer;
  final EdgeInsets margin;
  final List<Widget> extra;

  @override
  State<InviteLinkGroup> createState() => _InviteLinkGroupState();
}

class _InviteLinkGroupState extends State<InviteLinkGroup> {
  bool _showQr = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaGroup(
          header: l10n.socialInviteHeader,
          footer: widget.footer,
          margin: widget.margin,
          dividerIndent: 60,
          children: [
            Builder(
              builder: (rowContext) => KaListRow(
                leading: KaIconBadge(
                  icon: rowContext.linkIcon,
                  color: KaPigments.blue,
                ),
                title: l10n.socialShareInvite,
                onTap: () {
                  final box = rowContext.findRenderObject() as RenderBox?;
                  final origin = box == null
                      ? null
                      : box.localToGlobal(Offset.zero) & box.size;
                  shareInviteLink(context, widget.code, origin: origin);
                },
              ),
            ),
            KaListRow(
              leading: KaIconBadge(
                icon: context.qrIcon,
                color: KaPigments.plum,
              ),
              title: _showQr ? l10n.socialHideQr : l10n.socialShowQr,
              onTap: () => setState(() => _showQr = !_showQr),
            ),
            ...widget.extra,
          ],
        ),
        if (_showQr)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Center(child: InviteQrCode(code: widget.code)),
          ),
      ],
    );
  }
}

/// A sheet with the QR code up front and a share button under it: the
/// quick way to invite someone sitting next to you.
Future<void> showInviteSheet(BuildContext context, String code) =>
    showKaSheet<void>(context, builder: (_) => _InviteSheet(code: code));

class _InviteSheet extends StatelessWidget {
  const _InviteSheet({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.socialInviteFriends,
              onClose: () => Navigator.of(context).pop(),
              closeTooltip: l10n.socialClose,
            ),
            const SizedBox(height: 8),
            Center(child: InviteQrCode(code: code, size: 220)),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 14, 28, 18),
              child: Text(
                l10n.socialInviteScanHint,
                textAlign: TextAlign.center,
                style: ka
                    .ui(size: 14, color: ka.inkMuted)
                    .copyWith(height: 1.4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Builder(
                builder: (b) => KaButton(
                  label: l10n.socialShareInvite,
                  large: true,
                  expand: true,
                  onPressed: () {
                    final box = b.findRenderObject() as RenderBox?;
                    shareInviteLink(
                      context,
                      code,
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
