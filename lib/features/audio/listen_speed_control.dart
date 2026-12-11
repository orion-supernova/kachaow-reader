import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'listening_speed.dart';

/// Listen mode's speed control: the listening speed as a large "1.0×"
/// between round steppers, a slider beneath (when there's room) and a quiet
/// line under the figure — "Suggested" when the voice is at its suggested
/// speed, otherwise a tap back to it. Speeds are remembered per voice
/// ([ListeningSpeeds]) and never touch the reading WPM.
///
/// Shared by the Listen transport card and the voice sheet.
class ListenSpeedControl extends ConsumerWidget {
  const ListenSpeedControl({
    super.key,
    this.showSlider = true,
    this.figureSize = 34,
  });

  /// The slider under the steppers (short screens drop it).
  final bool showSlider;

  /// Size of the big speed figure.
  final double figureSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = ref.watch(settingsProvider.select((s) => s.localeCode));
    final voice = ref.watch(listenVoiceProvider);
    final speed = ref.watch(listenSpeedProvider);
    final profile = voice.profile;
    final speeds = ref.read(listeningSpeedsProvider.notifier);
    String fmt(double v) => formatListenSpeed(v, locale);

    void set(double v) {
      final next = profile.clamp(v);
      if (next == speed) return;
      Haptics.tick();
      speeds.set(voice, next);
    }

    final suggested = profile.isSuggested(speed);
    final atMax = speed >= profile.max - 1e-9;
    final atMin = speed <= profile.min + 1e-9;
    // The voice has a ceiling of its own (an on-device model), and we're
    // at it: say why "faster" stops here.
    final capped = atMax && profile.max < kListenSpeedMax - 1e-9;
    final muted = ka.ui(size: 12, weight: FontWeight.w600, color: ka.inkMuted);

    final Widget caption = suggested
        ? Text(
            l10n.listenSpeedSuggested,
            key: const ValueKey('listen-speed-suggested'),
            style: muted.copyWith(color: ka.accent),
          )
        : KaPressable(
            key: const ValueKey('listen-speed-reset'),
            onTap: () => set(profile.suggested),
            pressedScale: 0.96,
            borderRadius: BorderRadius.circular(10),
            semanticLabel: l10n.listenSpeedBackToSuggested(
              fmt(profile.suggested),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                l10n.listenSpeedBackToSuggested(fmt(profile.suggested)),
                style: muted,
                textAlign: TextAlign.center,
              ),
            ),
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            KaIconButton(
              icon: context.icons.minus,
              tooltip: l10n.rc2Slower,
              size: 38,
              iconSize: 17,
              onPressed: atMin ? null : () => set(speed - kListenSpeedStep),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Large text shrinks the figure to the room between the
                  // steppers rather than spilling under them.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      label: l10n.listenSpeedTitle,
                      value: fmt(speed),
                      liveRegion: true,
                      excludeSemantics: true,
                      child: Text(
                        fmt(speed),
                        key: const ValueKey('listen-speed-value'),
                        style: ka
                            .ui(size: figureSize, weight: FontWeight.w700)
                            .copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              letterSpacing: -0.8,
                              height: 1.1,
                            ),
                      ),
                    ),
                  ),
                  caption,
                ],
              ),
            ),
            KaIconButton(
              icon: context.icons.add,
              tooltip: l10n.rc2Faster,
              size: 38,
              iconSize: 17,
              onPressed: atMax ? null : () => set(speed + kListenSpeedStep),
            ),
          ],
        ),
        if (capped)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Text(
              l10n.listenSpeedVoiceMax(fmt(profile.max)),
              textAlign: TextAlign.center,
              style: ka.ui(
                size: 12,
                weight: FontWeight.w500,
                color: ka.inkMuted,
              ),
            ),
          ),
        if (showSlider)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: KaSlider(
              value: speed.clamp(profile.min, profile.max),
              min: profile.min,
              max: profile.max,
              divisions: math.max(
                1,
                ((profile.max - profile.min) / kListenSpeedStep).round(),
              ),
              semanticLabel: l10n.listenSpeedTitle,
              semanticValue: fmt(speed),
              semanticFormat: fmt,
              onChanged: set,
            ),
          ),
      ],
    );
  }
}
