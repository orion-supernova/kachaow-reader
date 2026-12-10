import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/engines/system_voice_catalog.dart';
import '../../audio/engines/voice_tier.dart';
import 'voice_tier_kit.dart';

/// The device-voice tier (free): the automatic pick, Personal Voice, the
/// installed voices ranked by quality (best few first, the rest behind
/// "Show all"), and how to get better ones.
class SystemSection extends ConsumerStatefulWidget {
  const SystemSection({
    super.key,
    required this.samples,
    required this.selected,
    required this.localeCode,
    required this.onSelect,
    required this.onPreview,
  });

  final VoiceSamplePlayer samples;
  final String selected;
  final String localeCode;
  final ValueChanged<String> onSelect;

  /// Speaks the preview line with a device voice (id).
  final Future<void> Function(String voiceId) onPreview;

  @override
  ConsumerState<SystemSection> createState() => _SystemSectionState();
}

class _SystemSectionState extends ConsumerState<SystemSection> {
  static const _collapsedCount = 5;

  Future<List<SystemVoiceInfo>>? _voices;
  Future<PersonalVoiceStatus>? _personal;
  String? _voicesLocale;
  bool _showAll = false;
  SystemVoiceCatalog? _catalog;

  @override
  void initState() {
    super.initState();
    _catalog = ref.read(systemVoiceCatalogProvider);
    _catalog!.addListener(_reload);
    _personal = _catalog!.personalVoiceStatus();
  }

  @override
  void dispose() {
    _catalog?.removeListener(_reload);
    super.dispose();
  }

  /// Voices were downloaded/authorized meanwhile: list them again.
  void _reload() {
    if (!mounted) return;
    setState(() {
      _voices = null;
      _personal = _catalog!.personalVoiceStatus();
    });
  }

  Future<List<SystemVoiceInfo>> _load() {
    if (_voices == null || _voicesLocale != widget.localeCode) {
      _voicesLocale = widget.localeCode;
      _voices = _catalog!.voices(widget.localeCode);
    }
    return _voices!;
  }

  bool get _apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TierHeader(
          title: l10n.vo4TierSystem,
          description: l10n.vo4TierSystemDesc,
          pro: false,
          top: 26,
        ),
        FutureBuilder<List<SystemVoiceInfo>>(
          future: _load(),
          builder: (context, snap) {
            final voices = snap.data;
            return KaGroup(
              margin: EdgeInsets.zero,
              children: [
                _autoRow(l10n),
                if (voices == null)
                  const SizedBox(
                    height: 56,
                    child: Center(child: KaLoader(size: 6)),
                  )
                else
                  ..._voiceRows(l10n, voices),
              ],
            );
          },
        ),
        FutureBuilder<List<SystemVoiceInfo>>(
          future: _load(),
          builder: (context, voices) => FutureBuilder<PersonalVoiceStatus>(
            future: _personal,
            builder: (context, snap) => _guidance(
              l10n,
              snap.data,
              hasPersonal: voices.data?.any((v) => v.isPersonal) ?? false,
            ),
          ),
        ),
      ],
    );
  }

  Widget _autoRow(AppLocalizations l10n) => VoiceRow(
    name: l10n.voiceAuto,
    subtitle: l10n.voiceAutoDesc,
    selected: widget.selected == 'auto',
    onTap: () => widget.onSelect('auto'),
  );

  List<Widget> _voiceRows(AppLocalizations l10n, List<SystemVoiceInfo> all) {
    final selectedId = VoiceSelection.parse(widget.selected);
    var shown = all;
    if (!_showAll && all.length > _collapsedCount) {
      shown = all.take(_collapsedCount).toList();
      // Never hide the voice that is selected.
      final sel = all.where(
        (v) => selectedId.tier == VoiceTier.system && selectedId.id == v.id,
      );
      if (sel.isNotEmpty && !shown.contains(sel.first)) {
        shown = [...shown, sel.first];
      }
    }
    return [
      for (final v in shown) _deviceRow(l10n, v),
      if (all.length > _collapsedCount)
        KaListRow(
          title: _showAll
              ? l10n.vo4ShowFewerVoices
              : l10n.vo4ShowAllVoices(all.length),
          chevron: false,
          trailing: RotatedBox(
            quarterTurns: _showAll ? 2 : 0,
            child: Icon(
              context.icons.chevronDown,
              size: 16,
              color: KaTheme.of(context).inkMuted,
            ),
          ),
          onTap: () {
            Haptics.tap();
            setState(() => _showAll = !_showAll);
          },
        ),
    ];
  }

  Widget _deviceRow(AppLocalizations l10n, SystemVoiceInfo v) {
    final key = '${VoicePrefix.system}${v.id}';
    final pill = v.isPersonal
        ? l10n.vo4QualityPersonal
        : switch (v.quality) {
            'premium' => l10n.qualityPremium,
            'enhanced' => l10n.qualityEnhanced,
            _ => null,
          };
    return VoiceRow(
      name: v.name,
      pill: pill,
      selected: widget.selected == key,
      onTap: () {
        widget.onSelect(key);
        unawaited(widget.onPreview(v.id));
      },
      sampleState: widget.samples.isPlaying(key) ? true : null,
      onSample: () {
        if (widget.samples.isPlaying(key)) {
          unawaited(widget.samples.stop());
          return;
        }
        Haptics.tap();
        unawaited(widget.onPreview(v.id));
      },
    );
  }

  /// "Get better voices" + Personal Voice, in one quiet card.
  Widget _guidance(
    AppLocalizations l10n,
    PersonalVoiceStatus? personal, {
    required bool hasPersonal,
  }) {
    final ka = KaTheme.of(context);
    final catalog = _catalog!;
    // Nothing to say once the Personal Voice is in the list above.
    final showPersonal =
        personal != null &&
        personal != PersonalVoiceStatus.unsupported &&
        !(personal == PersonalVoiceStatus.authorized && hasPersonal);
    return KaGroup(
      margin: const EdgeInsets.only(top: 12),
      dividerIndent: 58,
      children: [
        if (showPersonal)
          VoiceInfoRow(
            icon: context.icons.lock,
            title: l10n.vo4PersonalVoiceTitle,
            body: switch (personal) {
              PersonalVoiceStatus.denied => l10n.vo4PersonalVoiceDenied,
              PersonalVoiceStatus.authorized => l10n.vo4PersonalVoiceNone,
              _ => l10n.vo4PersonalVoiceDesc,
            },
            action: personal == PersonalVoiceStatus.notDetermined
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: KaButton(
                      label: l10n.vo4PersonalVoiceAllow,
                      style: KaButtonStyle.tonal,
                      onPressed: () async {
                        Haptics.tap();
                        await catalog.requestPersonalVoice();
                      },
                    ),
                  )
                : personal == PersonalVoiceStatus.denied
                ? _openSettingsButton(l10n, catalog)
                : null,
          ),
        VoiceInfoRow(
          icon: context.icons.download,
          tone: ka.inkMuted,
          title: l10n.vo4BetterVoicesTitle,
          body: _apple ? l10n.vo4BetterVoicesIos : l10n.vo4BetterVoicesAndroid,
          action: _openSettingsButton(l10n, catalog),
        ),
      ],
    );
  }

  Widget _openSettingsButton(AppLocalizations l10n, SystemVoiceCatalog c) =>
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: KaButton(
          label: l10n.vo4OpenSettings,
          style: KaButtonStyle.tonal,
          onPressed: () {
            Haptics.tap();
            unawaited(c.openVoiceSettings());
          },
        ),
      );
}
