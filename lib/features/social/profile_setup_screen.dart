import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import 'social_api.dart';
import 'social_models.dart';
import 'social_providers.dart';
import 'social_widgets.dart';
import 'username_field.dart';

/// Sign-up in one screen: name, @handle (with suggestions and a live
/// check), the "Share my activity" choice shown switched on so it is a
/// visible decision, and the 16+ confirmation.
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key, required this.profile});

  final SocialProfile profile;

  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  late final _name = TextEditingController(
    text: widget.profile.displayName ?? widget.profile.suggestedName ?? '',
  );
  late final _username = TextEditingController(
    text: widget.profile.username ?? '',
  );
  UsernameHint _hint = UsernameHint.empty;
  List<String> _suggestions = const [];
  bool _share = true;
  bool _adult = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _share = widget.profile.shareActivity;
    _adult = widget.profile.ageConfirmed;
    _loadSuggestions();
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _loadSuggestions() async {
    if (widget.profile.username != null) return;
    try {
      final s = await ref
          .read(socialApiProvider)
          .suggestUsernames(_name.text.trim());
      if (!mounted) return;
      setState(() => _suggestions = s);
      // One-tap sign-up: the best free handle is already filled in.
      if (_username.text.isEmpty && s.isNotEmpty) _username.text = s.first;
    } catch (_) {
      // Suggestions are a nicety.
    }
  }

  bool get _nameOk {
    final n = _name.text.trim().characters.length;
    return n >= 1 && n <= 40;
  }

  bool get _canSave =>
      !_saving &&
      _nameOk &&
      _adult &&
      (_hint == UsernameHint.available || _hint == UsernameHint.yours);

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(socialApiProvider)
          .completeSetup(
            displayName: _name.text.trim(),
            username: _username.text.trim(),
            shareActivity: _share,
          );
      Haptics.press();
      refreshSocial(ref);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      KaToast.show(context, message: socialErrorText(l10n, e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Text(
        context.upper(text),
        style: ka
            .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
            .copyWith(letterSpacing: 0.6),
      ),
    );
    return KaPage(
      title: l10n.socialSetupTitle,
      intro: l10n.socialSetupIntro,
      children: [
        label(l10n.socialDisplayName),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(60)],
          style: ka.ui(size: 16),
          decoration: socialFieldDecoration(
            ka,
            hint: l10n.socialDisplayNameHint,
          ),
          onChanged: (_) => setState(() {}),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            l10n.socialDisplayNameNote,
            style: ka.ui(size: 13, color: ka.inkMuted).copyWith(height: 1.35),
          ),
        ),
        label(l10n.socialUsername),
        UsernameField(
          controller: _username,
          suggestions: _suggestions,
          onChanged: (h) => setState(() => _hint = h),
        ),
        const SizedBox(height: 22),
        SocialCard(
          child: Column(
            children: [
              _SwitchRow(
                title: l10n.socialShareActivity,
                subtitle: l10n.socialShareActivitySetupDesc,
                value: _share,
                onChanged: (v) => setState(() => _share = v),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Container(height: 0.6, color: ka.hairline),
              ),
              _SwitchRow(
                title: l10n.socialAgeConfirm,
                subtitle: l10n.socialAgeConfirmDesc,
                value: _adult,
                onChanged: (v) => setState(() => _adult = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        KaButton(
          label: _saving ? l10n.socialSaving : l10n.socialSetupDone,
          large: true,
          expand: true,
          onPressed: _canSave ? _save : null,
        ),
        if (!_adult)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              l10n.socialAgeRequired,
              textAlign: TextAlign.center,
              style: ka.ui(size: 12.5, color: ka.inkMuted),
            ),
          ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return KaListRow(
      title: title,
      subtitle: subtitle,
      trailing: KaSwitch(
        value: value,
        onChanged: onChanged,
        semanticLabel: title,
      ),
      onTap: () => onChanged(!value),
    );
  }
}
