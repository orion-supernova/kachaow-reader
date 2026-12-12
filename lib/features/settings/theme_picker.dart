import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';

/// The identity picker: one miniature of each theme, painted with that
/// theme's own tokens (canvas, a card, a title in Fraunces, body lines and
/// the accent pivot), so the choice is made by looking, not by name.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key, required this.value, required this.onChanged});

  final KaThemeId value;
  final ValueChanged<KaThemeId> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final options = [
      (KaThemeId.atelier, l10n.atelier),
      (KaThemeId.obsidian, l10n.obsidian),
      (KaThemeId.velocity, l10n.velocity),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (id, name)) in options.indexed) ...[
          if (i > 0) const SizedBox(width: KaSpace.m),
          Expanded(
            child: _ThemeTile(
              id: id,
              name: name,
              selected: id == value,
              onTap: id == value
                  ? null
                  : () {
                      Haptics.tick();
                      onChanged(id);
                    },
            ),
          ),
        ],
      ],
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.id,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final KaThemeId id;
  final String name;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // The same picture-choice frame as the reader's turn-style picker:
    // ink frame and the pivot dot under the name when chosen.
    return KaChoiceFrame(
      selected: selected,
      onTap: onTap,
      semanticLabel: name,
      label: name,
      child: AspectRatio(
        aspectRatio: 0.8,
        // The theme in the style the app is wearing.
        child: _Miniature(
          t: KaTheme.forId(id).withStyle(KaTheme.of(context).style),
        ),
      ),
    );
  }
}

/// A tiny page in identity [t]: title, the flashed word with its pivot,
/// a few lines of text and a raised card.
class _Miniature extends StatelessWidget {
  const _Miniature({required this.t});

  final KaTheme t;

  @override
  Widget build(BuildContext context) {
    Widget line(double f, {double alpha = 0.22}) => FractionallySizedBox(
      widthFactor: f,
      alignment: Alignment.centerLeft,
      child: Container(
        height: 3.5,
        margin: const EdgeInsets.only(top: 5),
        decoration: BoxDecoration(
          color: t.ink.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        color: t.canvas,
        padding: const EdgeInsets.all(KaSpace.m),
        // Drawn at a fixed design size and scaled, so it holds on a
        // 320pt phone as well as a wide window.
        child: FittedBox(
          child: SizedBox(
            width: 92,
            height: 112,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Aa',
                  textScaler: TextScaler.noScaling,
                  style:
                      (t.velocityChrome
                              ? t.mono(size: 20)
                              : t.display(size: 20))
                          .copyWith(color: t.ink, height: 1),
                ),
                line(0.9, alpha: 0.28),
                line(0.7),
                const Spacer(),
                // The flashed word on its reading card, pivot in accent.
                Container(
                  height: 26,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: t.surfaceRaised,
                    borderRadius: BorderRadius.circular(7),
                    border: t.letterpressRules
                        ? Border.all(color: t.hairline, width: 0.8)
                        : null,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: 3,
                        child: Container(
                          width: 1.5,
                          height: 4,
                          color: t.accent,
                        ),
                      ),
                      Positioned(
                        bottom: 3,
                        child: Container(
                          width: 1.5,
                          height: 4,
                          color: t.accent,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _bar(t.ink.withValues(alpha: 0.7), 10),
                          const SizedBox(width: 2),
                          Container(
                            width: 4,
                            height: 7,
                            decoration: BoxDecoration(
                              color: t.accent,
                              borderRadius: BorderRadius.circular(1.5),
                            ),
                          ),
                          const SizedBox(width: 2),
                          _bar(t.ink.withValues(alpha: 0.7), 14),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _bar(Color c, double w) => Container(
    width: w,
    height: 5,
    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
  );
}
