import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/haptics.dart';
import '../../../core/nav/ka_route.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_toast.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_dialog.dart';
import '../../../core/widgets/ka_page.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/engines/elevenlabs/elevenlabs_models.dart';
import '../../audio/engines/elevenlabs/elevenlabs_providers.dart';

/// Opens "Your devices" (Studio Voices' soft device limit).
Future<void> openStudioDevices(BuildContext context) => Navigator.of(
  context,
).push(KaPageRoute<void>(builder: (_) => const StudioDevicesScreen()));

/// The devices using this purchase's Studio Voices, with a way to free a
/// slot. Only a device on the list may remove one (the server checks); a
/// device that was turned away sees the list and how to make room.
class StudioDevicesScreen extends ConsumerStatefulWidget {
  const StudioDevicesScreen({super.key});

  @override
  ConsumerState<StudioDevicesScreen> createState() =>
      _StudioDevicesScreenState();
}

class _StudioDevicesScreenState extends ConsumerState<StudioDevicesScreen> {
  ProDevices? _devices;
  bool _failed = false;
  String? _removing;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final d = await ref.read(elevenLabsClientProvider).devices();
      if (mounted) setState(() => (_devices = d, _failed = false));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _remove(ProDevice device) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showKaDialog(
      context,
      title: l10n.devicesRemoveTitle(device.name),
      message: l10n.devicesRemoveBody,
      confirmLabel: l10n.devicesRemove,
      destructive: true,
    );
    if (!ok || !mounted) return;
    Haptics.tap();
    setState(() => _removing = device.id);
    try {
      final d = await ref
          .read(elevenLabsClientProvider)
          .removeDevice(device.id);
      if (!mounted) return;
      setState(() => _devices = d);
      // A freed slot may let this device back in: try Studio Voices again.
      ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
      ref.read(elevenLabsHealthProvider).report(null);
      KaToast.show(context, message: l10n.devicesRemoved(device.name));
    } on ElevenLabsException catch (e) {
      if (!mounted) return;
      KaToast.show(
        context,
        message: e.code == 'device_not_allowed'
            ? l10n.devicesOnlyFromList
            : l10n.devicesLoadError,
      );
    } catch (_) {
      if (mounted) KaToast.show(context, message: l10n.devicesLoadError);
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final d = _devices;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dateFormat = DateFormat.yMMMd(locale);
    // Only a device on the list may remove one.
    final canRemove = d?.includesThisDevice ?? false;
    final full = d != null && !canRemove && d.devices.length >= d.max;

    final text = ka.ui(size: 13.5, color: ka.inkMuted).copyWith(height: 1.4);
    return Scaffold(
      backgroundColor: ka.canvas,
      body: KaPage(
        title: l10n.devicesTitle,
        children: [
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(l10n.devicesIntro(d?.max ?? 5), style: text),
          ),
          if (full)
            Padding(
              key: const ValueKey('devices-full'),
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                l10n.devicesFullBody(d.max),
                style: ka.ui(size: 13.5, weight: FontWeight.w600),
              ),
            ),
          if (_failed && d == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.devicesLoadError, style: text),
                  const SizedBox(height: 10),
                  KaButton(
                    label: l10n.vo4CloudRetry,
                    style: KaButtonStyle.tonal,
                    onPressed: () {
                      setState(() => _failed = false);
                      unawaited(_load());
                    },
                  ),
                ],
              ),
            )
          else if (d == null)
            const Padding(
              padding: EdgeInsets.all(KaSpace.xxxl),
              child: Center(child: CircularProgressIndicator.adaptive()),
            )
          else if (d.devices.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
              child: Text(l10n.devicesEmpty, style: text),
            )
          else
            KaGroup(
              children: [
                for (final device in d.devices)
                  KaListRow(
                    key: ValueKey('device-${device.id}'),
                    title: device.current
                        ? '${device.name} · ${l10n.devicesThisDevice}'
                        : device.name,
                    subtitle: device.lastSeenAt == null
                        ? null
                        : l10n.devicesLastUsed(
                            dateFormat.format(device.lastSeenAt!.toLocal()),
                          ),
                    trailing: canRemove
                        ? KaButton(
                            key: ValueKey('remove-${device.id}'),
                            label: l10n.devicesRemove,
                            style: KaButtonStyle.tonal,
                            onPressed: _removing == null
                                ? () => unawaited(_remove(device))
                                : null,
                          )
                        : null,
                  ),
              ],
            ),
          if (d != null && !canRemove && d.devices.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Text(l10n.devicesOnlyFromList, style: text),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
