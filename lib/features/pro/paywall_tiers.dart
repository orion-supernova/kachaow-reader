import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_pro_tones.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'pro_actions.dart';
import 'pro_glyphs.dart';
import 'pro_store.dart';
import 'purchases_gateway.dart';

/// The two paid tiers the paywall sells.
enum PaywallTier { pro, ultra }

/// What the user holds today.
enum ProTierLevel { free, pro, ultra }

/// Whether the store's `ultra` entitlement is active. Read here, next to
/// `pro`, so the paywall has one place to ask; the tier plumbing may
/// override this provider with the store's own `ultra` entitlement. Until
/// then an active subscription to an Ultra product counts (Ultra buyers
/// hold `pro` too).
final ultraEntitlementProvider = Provider<bool>((ref) {
  // The store-confirmed tier (RevenueCat `ultra` entitlement), with the
  // product id as a fallback while the tier is still loading.
  if (ref.watch(proTierProvider).isUltra) return true;
  final e = ref.watch(proStoreProvider).entitlement;
  final id = e.productId ?? '';
  return e.active &&
      (id.startsWith(ProProductIds.ultraMonthly) ||
          id.startsWith(ProProductIds.ultraYearly));
});

/// The user's tier: free, Pro or Ultra.
final proTierLevelProvider = Provider<ProTierLevel>((ref) {
  if (ref.watch(ultraEntitlementProvider)) return ProTierLevel.ultra;
  return ref.watch(proStatusProvider) ? ProTierLevel.pro : ProTierLevel.free;
});

/// Ultra's own colour: a warm gold beside Ka-Chaow red, used only for
/// marks and glows (never for text, so contrast never depends on it).
const Color kUltraGold = KaProTones.ultraGold;

/// The plans of [tier], in the order the paywall lists them.
List<ProPlanKind> planKindsOf(PaywallTier tier) => switch (tier) {
  PaywallTier.pro => const [
    ProPlanKind.yearly,
    ProPlanKind.monthly,
    ProPlanKind.lifetime,
  ],
  PaywallTier.ultra => const [
    ProPlanKind.ultraYearly,
    ProPlanKind.ultraMonthly,
  ],
};

PaywallTier tierOf(ProPlanKind k) =>
    k.isUltra ? PaywallTier.ultra : PaywallTier.pro;

/// Whether the store offers any Ultra plan (Ultra hides when it doesn't).
bool ultraOffered(ProStoreState s) =>
    s.plan(ProPlanKind.ultraMonthly) != null ||
    s.plan(ProPlanKind.ultraYearly) != null;

String tierName(AppLocalizations l10n, PaywallTier t) => switch (t) {
  PaywallTier.pro => l10n.uxTierPro,
  PaywallTier.ultra => l10n.uxTierUltra,
};

/// The Pro / Ultra switch over the plans: the two tiers as words with
/// their seals, over a hairline; the pivot dot glides to sit under the
/// chosen one (Ultra's in its gold).
class PaywallTierSwitch extends StatelessWidget {
  const PaywallTierSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final PaywallTier value;
  final ValueChanged<PaywallTier> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final target = math.max(48.0, KaA11y.minTarget(context));
    final index = PaywallTier.values.indexOf(value);
    return Semantics(
      label: l10n.uxTierPicker,
      container: true,
      child: LayoutBuilder(
        builder: (context, c) {
          final half = c.maxWidth / 2;
          return SizedBox(
            height: target + KaRules.dot,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: KaRules.dot / 2,
                  child: const KaRule.hairline(),
                ),
                AnimatedPositioned(
                  duration: KaMotion.duration(context, KaMotion.slow),
                  curve: KaMotion.glide,
                  left: half * index + half / 2 - KaRules.dot / 2,
                  bottom: 0,
                  width: KaRules.dot,
                  height: KaRules.dot,
                  child: KaPivotDot(
                    color: value == PaywallTier.ultra
                        ? KaProTones.ultraGold
                        : ka.accent,
                  ),
                ),
                Positioned.fill(
                  bottom: KaRules.dot,
                  child: Row(
                    children: [
                      for (final t in PaywallTier.values)
                        Expanded(
                          child: KaPressable(
                            key: ValueKey('tier-${t.name}'),
                            onTap: () {
                              if (t == value) return;
                              Haptics.tick();
                              onChanged(t);
                            },
                            haptic: false,
                            pressedScale: 0.96,
                            selected: t == value,
                            semanticLabel: tierName(l10n, t),
                            hoverColor: Colors.transparent,
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  KaMark(
                                    t == PaywallTier.pro
                                        ? KaMarkKind.seal
                                        : KaMarkKind.ultraSeal,
                                    size: 18,
                                    filled: t == value,
                                    color: t == value ? ka.ink : ka.inkMuted,
                                  ),
                                  const SizedBox(width: KaSpace.s),
                                  Text(
                                    context.labelCase(tierName(l10n, t)),
                                    maxLines: 1,
                                    style: ka.label(
                                      size: 15,
                                      color: t == value ? ka.ink : ka.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One line of a tier's checklist.
typedef _Feat = (IconData glyph, String text, bool strong, KaMarkKind? mark);

/// What the chosen tier brings, as a ruled panel: the tier's name in
/// display type, its tagline as a margin note and the list of what it
/// unlocks, each with its glyph and dot. Cross-fades as the tier changes.
/// Ultra opens with "Everything in Pro" and lists only what it adds.
class PaywallTierSummary extends StatelessWidget {
  const PaywallTierSummary({super.key, required this.tier});

  final PaywallTier tier;

  /// Only what each tier really unlocks (see `isProFeatureGated` and the
  /// Ask tiers): reading modes, speed reading and every downloadable voice
  /// are free and never listed here.
  static List<_Feat> features(AppLocalizations l10n, PaywallTier t) =>
      switch (t) {
        PaywallTier.pro => [
          (KaGlyphs.headphonesFill, l10n.uxFeatStudioPreview, false, null),
          (KaGlyphs.fileTextFill, l10n.uxFeatAskDevice, false, KaMarkKind.ask),
          for (final f in proBenefitsHere())
            if (f != ProFeature.elevenLabsVoices)
              (
                proFeatureCopy(l10n, f).glyph,
                proFeatureCopy(l10n, f).title,
                false,
                proFeatureCopy(l10n, f).mark,
              ),
        ],
        PaywallTier.ultra => [
          (
            KaGlyphs.sealCheckFill,
            l10n.uxFeatEverythingInPro,
            true,
            KaMarkKind.seal,
          ),
          (KaGlyphs.speakerHighFill, l10n.uxFeatStudioHours, false, null),
          (KaGlyphs.fileTextFill, l10n.uxFeatAskCloud, false, KaMarkKind.ask),
        ],
      };

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final ultra = tier == PaywallTier.ultra;
    final mark = ultra ? KaProTones.ultraGold : ka.accent;
    final body = KaRuledPanel(
      key: ValueKey(tier),
      padding: const EdgeInsets.symmetric(vertical: KaSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The name and its tag wrap rather than overflow in a narrow
          // panel or at large text.
          Wrap(
            spacing: KaSpace.m,
            runSpacing: KaSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tierName(l10n, tier), style: ka.display(size: 28)),
              if (ultra)
                KaTag(label: l10n.uxUltraBadge, tone: KaTagTone.neutral),
            ],
          ),
          const SizedBox(height: KaSpace.xxs),
          Text(
            ultra ? l10n.uxTierUltraTagline : l10n.uxTierProTagline,
            style: ka.marginNote,
          ),
          const SizedBox(height: KaSpace.m),
          for (final (glyph, text, strong, drawn) in features(l10n, tier))
            Padding(
              padding: const EdgeInsets.only(bottom: KaSpace.m),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KaIconBadge(icon: glyph, mark: drawn, color: mark, size: 26),
                  const SizedBox(width: KaSpace.m),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: KaSpace.xxs),
                      child: Text(
                        text,
                        style: ka.ui(
                          size: 15,
                          weight: strong ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.base),
      switchInCurve: KaMotion.standard,
      switchOutCurve: KaMotion.exit,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      child: body,
    );
  }
}

/// Pro and Ultra side by side, row by row, set as a ruled table: a dot
/// where a tier includes something (in the tier's colour in the column
/// you're looking at), a ring where it doesn't, words where it differs.
class PaywallCompareTable extends StatelessWidget {
  const PaywallCompareTable({super.key, required this.highlight});

  /// The column the user is looking at.
  final PaywallTier highlight;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // A bool = included or not; a string = a value.
    final rows = <(String, Object, Object)>[
      (l10n.uxCmpStudio, l10n.uxCmpStudioPro, l10n.uxCmpStudioUltra),
      (l10n.uxCmpAsk, l10n.uxCmpOnDevice, l10n.uxCmpCloud),
      for (final f in proBenefitsHere())
        if (f != ProFeature.elevenLabsVoices)
          (proFeatureCopy(l10n, f).title, true, true),
    ];
    Color tone(PaywallTier t) =>
        t == PaywallTier.ultra ? KaProTones.ultraGold : ka.accent;
    Widget cell(Object v, PaywallTier col) {
      final on = col == highlight;
      if (v is bool) {
        return Semantics(
          label: v ? l10n.uxCmpIncluded : l10n.uxCmpNotIncluded,
          child: KaPivotDot(
            size: KaRules.dot,
            hollow: !v,
            color: !v ? ka.inkFaint : (on ? tone(col) : ka.ink),
          ),
        );
      }
      return Text(
        v as String,
        textAlign: TextAlign.center,
        style: on
            ? ka.serif(size: 13.5)
            : ka.serif(size: 13.5, color: ka.inkMuted),
      );
    }

    const colW = 84.0;
    Widget header(PaywallTier t) => SizedBox(
      width: colW,
      child: Column(
        children: [
          Text(
            context.labelCase(tierName(l10n, t)),
            textAlign: TextAlign.center,
            style: ka.label(
              size: 13,
              color: t == highlight ? ka.ink : ka.inkMuted,
            ),
          ),
          const SizedBox(height: KaSpace.xs),
          AnimatedOpacity(
            opacity: t == highlight ? 1 : 0,
            duration: KaMotion.duration(context, KaMotion.quick),
            child: KaPivotDot(size: 5, color: tone(t)),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: KaSpace.m),
          child: Semantics(
            header: true,
            child: Text(l10n.uxCompareTitle, style: ka.display(size: 24)),
          ),
        ),
        const KaRule.section(),
        const SizedBox(height: KaSpace.m),
        Row(
          children: [
            const Expanded(child: SizedBox()),
            header(PaywallTier.pro),
            header(PaywallTier.ultra),
          ],
        ),
        for (final (i, (label, pro, ultra)) in rows.indexed) ...[
          if (i > 0) const KaRule.hairline(),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
                      child: Text(label, style: ka.serif(size: 15)),
                    ),
                  ),
                  SizedBox(
                    width: colW,
                    child: Center(child: cell(pro, PaywallTier.pro)),
                  ),
                  SizedBox(
                    width: colW,
                    child: Center(child: cell(ultra, PaywallTier.ultra)),
                  ),
                ],
              ),
            ),
          ),
        ],
        const KaRule.hairline(),
        // The same promise as the Pro-only list: reading itself is free.
        Padding(
          padding: const EdgeInsets.only(top: KaSpace.m),
          child: KaMarginNote(l10n.ob4FreeStaysFree),
        ),
      ],
    );
  }
}
