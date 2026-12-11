import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/device/install_identity.dart';
import '../../core/log/logger.dart';
import '../../core/nav/ka_route.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../settings/contact_us.dart' show supportPlatformName;
import 'report_outbox.dart';
import 'report_payload.dart';
import 'screen_capture.dart';
import 'screenshot_compress.dart';

/// Opens "Report an issue". The screen the reader is on is captured first
/// (after [settle], so a closing menu is gone) and offered as a screenshot.
Future<void> openReportIssue(
  BuildContext context, {
  Duration settle = Duration.zero,
}) async {
  Log.i('report', 'open');
  if (settle > Duration.zero) await Future<void>.delayed(settle);
  final capture = await captureAppScreen();
  if (!context.mounted) return;
  await Navigator.of(context).push(
    KaPageRoute<void>(
      builder: (_) => ReportIssueScreen(screenCapture: capture),
    ),
  );
}

/// The app's diagnostic log for a report, newest part first to go.
Future<String> exportLogsForReport() =>
    Log.instance.export(maxBytes: ReportLimits.maxLogBytes);

/// Version, OS, model, locale, theme, reading mode and plan.
Future<ReportMeta> collectReportMeta(
  WidgetRef ref,
  BuildContext context,
) async {
  final s = ref.read(settingsProvider);
  final locale = Localizations.localeOf(context).toLanguageTag();
  final textScale = MediaQuery.textScalerOf(context).scale(1);
  final tier = ref.read(proTierProvider);
  String model;
  try {
    model = await ref.read(installIdentityProvider).deviceName();
  } catch (_) {
    model = 'unknown';
  }
  return ReportMeta(
    appVersion: kAppVersion,
    build: kAppBuild,
    platform: supportPlatformName(),
    osVersion: Platform.operatingSystemVersion,
    deviceModel: model,
    locale: locale,
    theme: s.themeId.name,
    readingMode: s.readingMode == ReaderMode.kaChaow
        ? 'kaChaow.${s.kaChaowStyle.name}'
        : s.readingMode.name,
    plan: tier.name,
    textScale: textScale,
  );
}

/// "Report an issue": a description, up to three screenshots, the
/// diagnostic log (on by default, with a preview of what goes) and the
/// device details. Sending queues the report, so it goes out later when
/// the device is offline.
class ReportIssueScreen extends ConsumerStatefulWidget {
  const ReportIssueScreen({super.key, this.screenCapture});

  /// The screen the reader came from, ready to attach.
  final Uint8List? screenCapture;

  @override
  ConsumerState<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends ConsumerState<ReportIssueScreen> {
  final _text = TextEditingController();
  final _shots = ReportScreenshots();
  final String _reportId = const Uuid().v4();
  bool _includeLogs = true;
  bool _captureAdded = false;
  bool _picking = false;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _canSend => !_sending && _text.text.trim().isNotEmpty;

  void _addCapture() {
    final shot = widget.screenCapture;
    if (shot == null || _captureAdded) return;
    if (!_shots.add(shot)) return _toastLimit();
    setState(() => _captureAdded = true);
  }

  void _toastLimit() => KaToast.show(
    context,
    message: AppLocalizations.of(context)!.rptScreenshotLimit,
    icon: context.icons.info,
  );

  Future<void> _pickPhotos() async {
    if (_shots.isFull) return _toastLimit();
    final l10n = AppLocalizations.of(context)!;
    setState(() => _picking = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        withData: true,
        // Compatible representation on iOS: JPEG rather than HEIC.
        compressionQuality: 90,
      );
      if (picked == null || !mounted) return;
      var failed = false;
      var overLimit = false;
      for (final f in picked.files) {
        if (_shots.isFull) {
          overLimit = true;
          break;
        }
        final bytes =
            f.bytes ??
            (f.path == null ? null : await File(f.path!).readAsBytes());
        final jpeg = bytes == null ? null : await compressScreenshot(bytes);
        if (!mounted) return;
        if (jpeg == null) {
          failed = true;
          continue;
        }
        setState(() => _shots.add(jpeg));
      }
      if (!mounted) return;
      if (failed) {
        KaToast.show(
          context,
          message: l10n.rptScreenshotFailed,
          icon: context.icons.warning,
        );
      } else if (overLimit) {
        _toastLimit();
      }
    } catch (error) {
      Log.w('report', 'photo pick failed', {'error': error.runtimeType});
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.rptScreenshotFailed,
          icon: context.icons.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _remove(int index) {
    setState(() {
      final removed = _shots.items[index];
      _shots.removeAt(index);
      if (identical(removed, widget.screenCapture)) _captureAdded = false;
    });
  }

  Future<void> _preview() async {
    final meta = await collectReportMeta(ref, context);
    final logs = _includeLogs ? await exportLogsForReport() : null;
    if (!mounted) return;
    await Navigator.of(context).push(
      KaPageRoute<void>(
        builder: (_) => ReportPreviewScreen(meta: meta, logs: logs),
      ),
    );
  }

  Future<void> _shareLogs() async {
    final logs = await exportLogsForReport();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/kachaow-logs.txt');
    await file.writeAsString(logs, flush: true);
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/plain')],
        subject: '$kAppName $kAppVersion ($kAppBuild) logs',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _copyLogs() async {
    final logs = await exportLogsForReport();
    await Clipboard.setData(ClipboardData(text: logs));
    if (!mounted) return;
    KaToast.show(
      context,
      message: AppLocalizations.of(context)!.rptLogsCopied,
      icon: context.icons.copy,
    );
  }

  Future<void> _send() async {
    if (!_canSend) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _sending = true);
    try {
      final meta = await collectReportMeta(ref, context);
      final installId = await ref.read(installIdentityProvider).id();
      final logs = _includeLogs ? await exportLogsForReport() : null;
      final payload = buildReportPayload(
        reportId: _reportId,
        deviceId: reportDeviceId(installId),
        description: _text.text,
        meta: meta,
        logs: logs,
        screenshots: _shots.items,
      );
      Log.i('report', 'send', {
        'report': Log.hash(_reportId),
        'logs': _includeLogs,
        'screenshots': _shots.length,
      });
      final outcome = await ref.read(reportOutboxProvider).submit(payload);
      if (!mounted) return;
      final (message, icon) = switch (outcome) {
        ReportOutcome.sent => (l10n.rptSent, context.icons.check),
        ReportOutcome.queued => (l10n.rptQueued, context.icons.info),
        ReportOutcome.rejected => (l10n.rptRejected, context.icons.warning),
      };
      KaToast.show(
        context,
        message: message,
        icon: icon,
        duration: const Duration(seconds: 6),
      );
      if (outcome != ReportOutcome.rejected) Navigator.of(context).maybePop();
    } catch (error, stack) {
      Log.e('report', 'send crashed', error: error, stack: stack);
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.rptRejected,
          icon: context.icons.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final capture = widget.screenCapture;
    return KaPage(
      title: l10n.rptTitle,
      intro: l10n.rptIntro,
      children: [
        KaGroup(
          header: l10n.rptDescriptionHeader,
          children: [
            Padding(
              padding: const EdgeInsets.all(KaSpace.m),
              child: TextField(
                key: const ValueKey('report-description'),
                controller: _text,
                minLines: 5,
                maxLines: 12,
                maxLength: ReportLimits.maxDescriptionChars,
                textCapitalization: TextCapitalization.sentences,
                keyboardType: TextInputType.multiline,
                style: kaFieldText(KaTheme.of(context)),
                decoration: kaFieldDecoration(
                  KaTheme.of(context),
                  hint: l10n.rptDescriptionHint,
                  hintMaxLines: 4,
                ),
              ),
            ),
          ],
        ),
        KaGroup(
          header: l10n.rptScreenshotsHeader,
          footer: l10n.rptScreenshotsFooter,
          children: [
            if (_shots.length > 0)
              Padding(
                padding: const EdgeInsets.all(KaSpace.m),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (var i = 0; i < _shots.length; i++)
                      _Thumbnail(
                        key: ValueKey('report-shot-$i'),
                        bytes: _shots.items[i],
                        label: l10n.rptScreenshotLabel(i + 1),
                        removeLabel: l10n.rptRemoveScreenshot(i + 1),
                        onRemove: () => _remove(i),
                      ),
                  ],
                ),
              ),
            if (capture != null && !_captureAdded && !_shots.isFull)
              KaListRow(
                key: const ValueKey('report-add-capture'),
                title: l10n.rptAddThisScreen,
                subtitle: l10n.rptAddThisScreenDesc,
                trailing: Icon(icons.add, semanticLabel: l10n.rptAddThisScreen),
                onTap: _addCapture,
              ),
            if (!_shots.isFull)
              KaListRow(
                key: const ValueKey('report-pick-photos'),
                title: l10n.rptChoosePhotos,
                trailing: Icon(icons.add, semanticLabel: l10n.rptChoosePhotos),
                onTap: _picking ? null : _pickPhotos,
              ),
            if (_shots.isFull) KaListRow(title: l10n.rptScreenshotLimit),
          ],
        ),
        KaGroup(
          header: l10n.rptDiagnosticsHeader,
          footer: l10n.rptLogsFooter,
          children: [
            KaListRow(
              key: const ValueKey('report-attach-logs'),
              title: l10n.rptAttachLogs,
              subtitle: l10n.rptAttachLogsDesc,
              trailing: KaSwitch(
                value: _includeLogs,
                semanticLabel: l10n.rptAttachLogs,
                onChanged: (v) => setState(() => _includeLogs = v),
              ),
              onTap: () => setState(() => _includeLogs = !_includeLogs),
            ),
            KaListRow(
              key: const ValueKey('report-preview'),
              title: l10n.rptPreview,
              onTap: _preview,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: KaButton(
            key: const ValueKey('report-send'),
            label: _sending ? l10n.rptSending : l10n.rptSend,
            large: true,
            expand: true,
            onPressed: _canSend ? _send : null,
          ),
        ),
        KaGroup(
          header: l10n.rptOtherWays,
          children: [
            KaListRow(
              key: const ValueKey('report-share-logs'),
              title: l10n.rptShareLogs,
              subtitle: l10n.rptShareLogsDesc,
              trailing: Icon(icons.share, semanticLabel: l10n.rptShareLogs),
              onTap: _shareLogs,
            ),
            KaListRow(
              key: const ValueKey('report-copy-logs'),
              title: l10n.rptCopyLogs,
              trailing: Icon(icons.copy, semanticLabel: l10n.rptCopyLogs),
              onTap: _copyLogs,
            ),
          ],
        ),
      ],
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    super.key,
    required this.bytes,
    required this.label,
    required this.removeLabel,
    required this.onRemove,
  });

  final Uint8List bytes;
  final String label;
  final String removeLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: label,
      image: true,
      child: SizedBox(
        width: 96,
        height: 160,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // A print pinned to the page: square shoulders, a hairline
            // frame.
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(KaRadius.button),
                border: Border.all(
                  color: KaTheme.of(context).hairline,
                  width: KaRules.rule,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(KaRadius.button),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: KaTheme.of(context).canvas.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                ),
                child: KaCloseButton(
                  tooltip: removeLabel,
                  size: 13,
                  onPressed: onRemove,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "View what will be sent": the device details and the log, as they go.
class ReportPreviewScreen extends StatelessWidget {
  const ReportPreviewScreen({super.key, required this.meta, this.logs});

  final ReportMeta meta;
  final String? logs;

  /// Most characters of the log drawn on screen (the rest is sent too).
  static const shownChars = 60000;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final logs = this.logs;
    final trimmed = logs != null && logs.length > shownChars;
    final shown = logs == null
        ? null
        : (trimmed ? logs.substring(logs.length - shownChars) : logs);
    return KaPage(
      title: l10n.rptPreviewTitle,
      intro: l10n.rptPreviewIntro,
      children: [
        KaGroup(
          header: l10n.rptPreviewDetails,
          children: [
            for (final e in meta.toJson().entries)
              KaListRow(title: e.key, value: e.value),
          ],
        ),
        KaGroup(
          header: l10n.rptPreviewLogs,
          footer: trimmed
              ? l10n.rptPreviewTrimmed(formatBytes(logs.length))
              : null,
          children: [
            Padding(
              padding: const EdgeInsets.all(KaSpace.m),
              child: shown == null
                  ? Text(
                      l10n.rptPreviewNoLogs,
                      style: ka.serif(size: 15, style: FontStyle.italic),
                    )
                  : SelectableText(
                      shown.isEmpty ? '—' : shown,
                      style: ka
                          .ui(size: 11.5, color: ka.inkMuted)
                          .copyWith(fontFamily: 'Space Mono', height: 1.35),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
