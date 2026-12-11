import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/links/open_link.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../library/import_flow.dart' show awaitWithImportCard;
import '../settings/settings_widgets.dart';
import 'export_actions.dart';
import 'export_folder.dart';
import 'readwise.dart';
import '../../core/theme/ka_tokens.dart';

/// Where Readwise hands out personal access tokens.
final Uri kReadwiseTokenPage = Uri.parse('https://readwise.io/access_token');

/// Settings › Highlights export: connect Readwise (paste an access token,
/// checked before it is kept in the keychain) and choose the Obsidian
/// folder notes are written into.
class ExportSettingsScreen extends ConsumerStatefulWidget {
  const ExportSettingsScreen({super.key});

  @override
  ConsumerState<ExportSettingsScreen> createState() =>
      _ExportSettingsScreenState();
}

class _ExportSettingsScreenState extends ConsumerState<ExportSettingsScreen> {
  bool? _readwiseConnected;
  String? _folder;
  bool _folderLoaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final token = await ref.read(readwiseTokenStoreProvider).read();
    final folder = await ref.read(exportFolderProvider).name();
    if (!mounted) return;
    setState(() {
      _readwiseConnected = token != null;
      _folder = folder;
      _folderLoaded = true;
    });
  }

  void _toast(String message, {bool ok = true}) => KaToast.show(
    context,
    message: message,
    icon: ok ? context.icons.check : context.icons.warning,
  );

  Future<void> _addToken() async {
    final l10n = AppLocalizations.of(context)!;
    final token = await showKaInputDialog(
      context,
      title: l10n.hxReadwiseAddToken,
      hint: l10n.hxReadwiseTokenHint,
      confirmLabel: l10n.hxConnect,
    );
    if (token == null || !mounted) return;
    final clean = token.replaceAll(RegExp(r'\s+'), '');
    bool valid;
    try {
      valid = await awaitWithImportCard(
        context,
        ref.read(readwiseClientProvider).verify(clean),
        label: l10n.hxReadwiseVerifying,
        grace: KaMotion.progressGrace,
      );
    } on ReadwiseException catch (e) {
      if (mounted) _toast(readwiseFailureText(l10n, e.failure), ok: false);
      return;
    }
    if (!mounted) return;
    if (!valid) {
      _toast(l10n.hxReadwiseTokenInvalid, ok: false);
      return;
    }
    try {
      await ref.read(readwiseTokenStoreProvider).write(clean);
    } catch (_) {
      if (mounted) _toast(l10n.hxReadwiseSaveFailed, ok: false);
      return;
    }
    if (!mounted) return;
    setState(() => _readwiseConnected = true);
    _toast(l10n.hxReadwiseTokenSaved);
  }

  Future<void> _disconnect() async {
    final l10n = AppLocalizations.of(context)!;
    await ref.read(readwiseTokenStoreProvider).delete();
    // A different account next time should receive every highlight.
    await ref.read(readwiseLedgerProvider).clearAll();
    if (!mounted) return;
    setState(() => _readwiseConnected = false);
    _toast(l10n.hxReadwiseDisconnected);
  }

  Future<void> _pickFolder() async {
    final name = await ref.read(exportFolderProvider).pick();
    if (name == null || !mounted) return;
    setState(() => _folder = name);
  }

  Future<void> _forgetFolder() async {
    await ref.read(exportFolderProvider).clear();
    if (!mounted) return;
    setState(() => _folder = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final connected = _readwiseConnected;
    return KaPage(
      title: l10n.hxSettingsTitle,
      intro: l10n.hxSettingsIntro,
      children: [
        SettingsSection(
          title: 'Readwise',
          footer: l10n.hxReadwiseHelp,
          children: [
            SettingRow(
              label: l10n.hxReadwiseStatus,
              child: Text(
                connected == null
                    ? ''
                    : connected
                    ? l10n.hxReadwiseConnected
                    : l10n.hxReadwiseNotConnectedShort,
                style: KaTheme.of(
                  context,
                ).ui(size: 15, color: KaTheme.of(context).inkMuted),
              ),
            ),
            if (connected == true)
              SettingNavRow(
                key: const ValueKey('hx-readwise-disconnect'),
                label: l10n.hxReadwiseDisconnect,
                onTap: _disconnect,
              )
            else ...[
              SettingNavRow(
                key: const ValueKey('hx-readwise-add'),
                label: l10n.hxReadwiseAddToken,
                onTap: _addToken,
              ),
              SettingNavRow(
                label: l10n.hxReadwiseGetToken,
                onTap: () => unawaited(openLink(kReadwiseTokenPage)),
              ),
            ],
          ],
        ),
        SettingsSection(
          title: 'Obsidian',
          footer: ExportFolder.supported
              ? l10n.hxObsidianHelp
              : l10n.hxObsidianUnsupported,
          children: [
            if (ExportFolder.supported) ...[
              SettingNavRow(
                key: const ValueKey('hx-obsidian-folder'),
                label: _folder == null
                    ? l10n.hxObsidianChoose
                    : l10n.hxObsidianChange,
                value: _folderLoaded
                    ? (_folder ?? l10n.hxObsidianNoFolderSet)
                    : null,
                onTap: _pickFolder,
              ),
              if (_folder != null)
                SettingNavRow(
                  label: l10n.hxObsidianForget,
                  onTap: _forgetFolder,
                ),
            ] else
              SettingRow(
                label: l10n.hxObsidianFolder,
                child: Text(
                  l10n.hxObsidianShareFallback,
                  style: KaTheme.of(
                    context,
                  ).ui(size: 15, color: KaTheme.of(context).inkMuted),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
