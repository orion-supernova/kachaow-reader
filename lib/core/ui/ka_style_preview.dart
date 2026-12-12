import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../nav/ka_nav_bar.dart';
import '../theme/app_icons.dart';
import '../theme/ka_pigments.dart';
import '../theme/ka_skin.dart';
import '../theme/ka_style.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import '../theme/styles/styles.dart';
import '../widgets/ka_page.dart';
import 'ka_book.dart';
import 'ka_controls.dart';
import 'ka_ink.dart';
import 'ka_panel.dart';
import 'ka_surfaces.dart';

/// The name and one-line description of an app style, in the app
/// language. Every style is named here, implemented or not, so a style
/// that lands later needs no new copy.
(String name, String blurb) kaStyleNames(AppLocalizations l10n, KaStyle s) =>
    switch (s) {
      KaStyle.lamplit => (l10n.styleLamplit, l10n.styleLamplitBlurb),
      KaStyle.letterpress => (
        l10n.styleLetterpress,
        l10n.styleLetterpressBlurb,
      ),
      KaStyle.cutPaper => (l10n.styleCutPaper, l10n.styleCutPaperBlurb),
      KaStyle.aura => (l10n.styleAura, l10n.styleAuraBlurb),
      KaStyle.kachaow => (l10n.styleKachaow, l10n.styleKachaowBlurb),
      KaStyle.still => (l10n.styleStill, l10n.styleStillBlurb),
    };

/// A live miniature of the app in [style] (in the current colour theme):
/// a real page built from the real components — the page title, the
/// "You left off here" stage with a book on it, a group with a switch,
/// the tab bar — drawn at phone size and scaled down to fit. It is a
/// picture: it takes no touches and is hidden from assistive technology
/// (the choice around it carries the name).
class KaStylePreview extends StatelessWidget {
  const KaStylePreview({super.key, required this.style});

  final KaStyle style;

  /// The phone the miniature is drawn on (scaled to fit its box).
  static const Size stage = Size(360, 640);

  static final ValueListenable<double> _still = ValueNotifier<double>(0);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context).withStyle(KaStyles.of(style));
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final media = MediaQuery.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: TickerMode(
          enabled: false,
          child: FittedBox(
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            child: SizedBox.fromSize(
              size: stage,
              child: MediaQuery(
                data: media.copyWith(
                  size: stage,
                  padding: EdgeInsets.zero,
                  viewPadding: EdgeInsets.zero,
                  viewInsets: EdgeInsets.zero,
                  textScaler: TextScaler.noScaling,
                  disableAnimations: true,
                ),
                child: Theme(
                  data: buildThemeData(ka),
                  child: Builder(
                    builder: (context) => Stack(
                      children: [
                        Positioned.fill(
                          child: ka.skin.pageBackground(
                            context,
                            KaPageBackgroundSpec(
                              ambient: ka.accent,
                              scroll: _still,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            KaSpace.xxl,
                            KaSpace.xxxl,
                            KaSpace.xxl,
                            0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KaLargeTitle(title: l10n.uiNavLibrary),
                              const SizedBox(height: KaSpace.xl),
                              KaHeroPanel(
                                tone: KaPigments.sea,
                                eyebrow: l10n.homeLeftOffEyebrow,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 72,
                                      height: 108,
                                      child: KaBookObject(
                                        tilt: 0.14,
                                        lift: 1.4,
                                        cover: const ColoredBox(color: KaPigments.sea),
                                      ),
                                    ),
                                    const SizedBox(width: KaSpace.l),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const SizedBox(height: KaSpace.s),
                                          const KaDotProgress(value: 0.42),
                                          const SizedBox(height: KaSpace.l),
                                          KaButton(
                                            label: l10n.lib2Continue,
                                            onPressed: () {},
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              KaGroup(
                                margin: const EdgeInsets.only(top: KaSpace.xl),
                                children: [
                                  KaListRow(
                                    title: l10n.theme,
                                    trailing: KaSwitch(
                                      value: true,
                                      onChanged: (_) {},
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: KaNavBar(
                            items: [
                              KaNavItem(
                                icon: icons.navLibrary,
                                activeIcon: icons.navLibraryActive,
                                label: l10n.uiNavLibrary,
                              ),
                              KaNavItem(
                                icon: icons.navStats,
                                activeIcon: icons.navStatsActive,
                                label: l10n.uiNavStats,
                              ),
                              KaNavItem(
                                icon: icons.navSettings,
                                activeIcon: icons.navSettingsActive,
                                label: l10n.uiNavSettings,
                              ),
                            ],
                            selectedIndex: 0,
                            onSelected: (_) {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
