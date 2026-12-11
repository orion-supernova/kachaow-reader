import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'profile_setup_screen.dart';
import 'social_auth.dart';
import 'social_config.dart';
import 'social_glyphs.dart';
import 'social_providers.dart';
import 'social_widgets.dart';

/// Signs in with [provider] (`apple` / `google`), then walks into profile
/// setup when the account is new. Returns true when signed in.
Future<bool> runSocialSignIn(
  BuildContext context,
  WidgetRef ref,
  String provider,
) async {
  final l10n = AppLocalizations.of(context)!;
  final methods = ref.read(socialSignInMethodsProvider);
  try {
    final credential = provider == 'apple'
        ? await methods.apple()
        : await methods.google();
    await ref.read(socialAuthProvider.notifier).signInWith(credential);
  } catch (e) {
    final text = socialErrorText(l10n, e);
    if (text.isNotEmpty && context.mounted) {
      KaToast.show(context, message: text);
    }
    return false;
  }
  Haptics.press();
  ref.invalidate(socialProfileProvider);
  final profile = await ref
      .read(socialProfileProvider.future)
      .catchError((_) => null);
  if (!context.mounted) return true;
  if (profile != null && !profile.setupComplete) {
    await Navigator.of(context).push(
      KaPageRoute<void>(builder: (_) => ProfileSetupScreen(profile: profile)),
    );
  }
  return true;
}

/// "Continue with Apple / Google", with a calm note that it's optional.
class SocialSignInButtons extends ConsumerStatefulWidget {
  const SocialSignInButtons({super.key});

  @override
  ConsumerState<SocialSignInButtons> createState() =>
      _SocialSignInButtonsState();
}

class _SocialSignInButtonsState extends ConsumerState<SocialSignInButtons> {
  String? _busy;

  Future<void> _go(String provider) async {
    if (_busy != null) return;
    setState(() => _busy = provider);
    await runSocialSignIn(context, ref, provider);
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (SocialConfig.appleAvailable)
          KaButton(
            label: _busy == 'apple'
                ? l10n.socialSigningIn
                : l10n.socialContinueApple,
            icon: SocialGlyphs.appleLogo,
            style: KaButtonStyle.ink,
            large: true,
            expand: true,
            onPressed: _busy == null ? () => _go('apple') : null,
          ),
        if (SocialConfig.appleAvailable && SocialConfig.googleAvailable)
          const SizedBox(height: 10),
        if (SocialConfig.googleAvailable)
          KaButton(
            label: _busy == 'google'
                ? l10n.socialSigningIn
                : l10n.socialContinueGoogle,
            icon: SocialGlyphs.googleLogo,
            style: KaButtonStyle.tonal,
            large: true,
            expand: true,
            onPressed: _busy == null ? () => _go('google') : null,
          ),
        const SizedBox(height: 12),
        Text(
          l10n.socialSignInOptional,
          textAlign: TextAlign.center,
          style: ka.ui(size: 12.5, color: ka.inkMuted).copyWith(height: 1.4),
        ),
      ],
    );
  }
}
