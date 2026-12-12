import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/styles/styles.dart';
import '../../core/ui/ka_style_preview.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';

/// The app style picker: a live miniature of the app in each style (in
/// the reader's own colour theme), side by side, the chosen one marked.
/// Choosing one changes the whole app at once, the new style opening out
/// of the miniature that was touched ([KaStyleShift]). The chosen style's
/// one-line description sits under the row.
///
/// It lists whatever styles exist ([KaStyles.available]); a new style
/// appears here without a change to this file.
class StylePicker extends StatelessWidget {
  const StylePicker({super.key, required this.value, required this.onChanged});

  final KaStyle value;
  final ValueChanged<KaStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final styles = KaStyles.available;
    final (_, blurb) = kaStyleNames(l10n, value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            // Two and a bit to a phone's width, so the row says "there is
            // more" when there are more than fit.
            final tile = (c.maxWidth - KaSpace.m * 2) / 2.35;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, s) in styles.indexed) ...[
                    if (i > 0) const SizedBox(width: KaSpace.m),
                    SizedBox(
                      width: tile.clamp(110.0, 170.0).toDouble(),
                      child: _StyleTile(
                        style: s,
                        selected: s == value,
                        onChoose: (origin) {
                          if (s == value) return;
                          Haptics.tick();
                          KaStyleShift.prepare(context, origin: origin);
                          onChanged(s);
                        },
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        const SizedBox(height: KaSpace.m),
        AnimatedSwitcher(
          duration: KaMotion.duration(context, KaMotion.quick),
          child: Text(blurb, key: ValueKey(value), style: ka.marginNote),
        ),
      ],
    );
  }
}

class _StyleTile extends StatelessWidget {
  const _StyleTile({
    required this.style,
    required this.selected,
    required this.onChoose,
  });

  final KaStyle style;
  final bool selected;
  final ValueChanged<Offset> onChoose;

  @override
  Widget build(BuildContext context) {
    final (name, _) = kaStyleNames(AppLocalizations.of(context)!, style);
    return Builder(
      builder: (context) => KaChoiceFrame(
        selected: selected,
        semanticLabel: name,
        label: name,
        onTap: () {
          final box = context.findRenderObject() as RenderBox?;
          final origin = box == null
              ? Offset.zero
              : box.localToGlobal(box.size.center(Offset.zero));
          onChoose(origin);
        },
        child: AspectRatio(
          aspectRatio: KaStylePreview.stage.aspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(KaRadius.xs),
            child: KaStylePreview(style: style),
          ),
        ),
      ),
    );
  }
}
