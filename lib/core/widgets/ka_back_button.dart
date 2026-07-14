import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../haptics.dart';
import '../theme/app_icons.dart';

/// The app's back button: the active icon set's arrow with a light haptic.
/// Drop-in `leading` for any AppBar.
class KaBackButton extends StatelessWidget {
  const KaBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: AppLocalizations.of(context)!.back,
      icon: Icon(context.icons.back),
      onPressed: () {
        Haptics.tap();
        Navigator.of(context).maybePop();
      },
    );
  }
}
