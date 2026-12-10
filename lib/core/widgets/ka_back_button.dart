import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../ui/ka_ui.dart';
import 'ka_shell_glyphs.dart';

/// The app's back button: a round, softly filled chevron (44pt target) that
/// pops the current route. Works as an AppBar `leading` or in a [KaPage]
/// bar. The press haptic comes from [KaIconButton].
class KaBackButton extends StatelessWidget {
  const KaBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    return KaIconButton(
      tooltip: AppLocalizations.of(context)!.back,
      icon: context.glyphs.back,
      iconSize: 20,
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }
}
