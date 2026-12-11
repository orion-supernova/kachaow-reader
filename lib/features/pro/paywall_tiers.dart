import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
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
const Color kUltraGold = Color(0xFFE2A84B);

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

/// The Pro / Ultra switch over the plans: a large two-way capsule; Ultra's
/// side carries a gold spark.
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
    const h = 50.0;
    return Semantics(
      label: l10n.uxTierPicker,
      container: true,
      child: Container(
        height: h,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: ka.fill,
          borderRadius: BorderRadius.circular(h / 2),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            final half = c.maxWidth / 2;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: KaMotion.duration(context, KaMotion.slow),
                  curve: KaMotion.emphasized,
                  left: value == PaywallTier.pro ? 0 : half,
                  top: 0,
                  bottom: 0,
                  width: half,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ka.surfaceRaised,
                      borderRadius: BorderRadius.circular(h / 2),
                      border: value == PaywallTier.ultra
                          ? Border.all(
                              color: kUltraGold.withValues(alpha: 0.7),
                              width: 1.2,
                            )
                          : null,
                      boxShadow: KaShadows.card(ka),
                    ),
                  ),
                ),
                Row(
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
                                const SizedBox(width: 7),
                                Text(
                                  tierName(l10n, t),
                                  maxLines: 1,
                                  style: ka.ui(
                                    size: 16,
                                    weight: t == value
                                        ? FontWeight.w700
                                        : FontWeight.w600,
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
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One line of a tier's checklist.
typedef _Feat = (IconData glyph, String text, bool strong, KaMarkKind? mark);

/// What the chosen tier brings: a tagline and a checklist, cross-fading
/// as the tier changes. Ultra opens with "Everything in Pro" and lists
/// only what it adds.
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
          (KaGlyphs.sealCheckFill, l10n.uxFeatEverythingInPro, true, KaMarkKind.seal),
          (KaGlyphs.speakerHighFill, l10n.uxFeatStudioHours, false, null),
          (KaGlyphs.fileTextFill, l10n.uxFeatAskCloud, false, KaMarkKind.ask),
        ],
      };

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final ultra = tier == PaywallTier.ultra;
    final mark = ultra ? kUltraGold : ka.accent;
    final body = Container(
      key: ValueKey(tier),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.lg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              mark.withValues(alpha: ka.isDark ? 0.14 : 0.08),
              ka.surface,
            ),
            ka.surface,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                tierName(l10n, tier),
                style: ka.title1.copyWith(fontSize: 24),
              ),
              if (ultra) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: kUltraGold.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(KaRadius.pill),
                  ),
                  child: Text(
                    l10n.uxUltraBadge,
                    style: ka.ui(size: 11.5, weight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            ultra ? l10n.uxTierUltraTagline : l10n.uxTierProTagline,
            style: ka.callout,
          ),
          const SizedBox(height: 12),
          for (final (glyph, text, strong, drawn) in features(l10n, tier))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: mark.withValues(alpha: ka.isDark ? 0.2 : 0.13),
                      shape: BoxShape.circle,
                    ),
                    child: drawn != null
                        ? Center(child: KaMark(drawn, size: 16, color: mark))
                        : Icon(glyph, size: 14, color: mark),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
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

/// Pro and Ultra side by side, row by row.
class PaywallCompareTable extends StatelessWidget {
  const PaywallCompareTable({super.key, required this.highlight});

  /// The column the user is looking at.
  final PaywallTier highlight;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // null = a check / a dash; a string = a value.
    final rows = <(String, Object, Object)>[
      (l10n.uxCmpStudio, l10n.uxCmpStudioPro, l10n.uxCmpStudioUltra),
      (l10n.uxCmpAsk, l10n.uxCmpOnDevice, l10n.uxCmpCloud),
      for (final f in proBenefitsHere())
        if (f != ProFeature.elevenLabsVoices)
          (proFeatureCopy(l10n, f).title, true, true),
    ];
    Widget cell(Object v, PaywallTier col) {
      final on = col == highlight;
      if (v is bool) {
        return Semantics(
          label: v ? l10n.uxCmpIncluded : l10n.uxCmpNotIncluded,
          child: Icon(
            v ? KaGlyphs.checkCircleFill : KaGlyphs.x,
            size: v ? 18 : 14,
            color: v
                ? (col == PaywallTier.ultra ? kUltraGold : ka.accent)
                : ka.inkFaint,
          ),
        );
      }
      return Text(
        v as String,
        textAlign: TextAlign.center,
        style: ka.ui(
          size: 12.5,
          weight: on ? FontWeight.w700 : FontWeight.w500,
          color: on ? ka.ink : ka.inkMuted,
        ),
      );
    }

    const colW = 84.0;
    Widget header(PaywallTier t) => SizedBox(
      width: colW,
      child: Text(
        tierName(l10n, t),
        textAlign: TextAlign.center,
        style: ka.ui(
          size: 13.5,
          weight: FontWeight.w700,
          color: t == highlight ? ka.ink : ka.inkMuted,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(l10n.uxCompareTitle, style: ka.title2),
        ),
        Container(
          decoration: BoxDecoration(
            color: ka.surface,
            borderRadius: BorderRadius.circular(KaRadius.lg),
          ),
          child: Stack(
            children: [
              // The highlighted column, washed.
              Positioned(
                top: 6,
                bottom: 6,
                right: highlight == PaywallTier.ultra ? 8 : 8 + colW,
                width: colW,
                child: AnimatedContainer(
                  duration: KaMotion.duration(context, KaMotion.base),
                  decoration: BoxDecoration(
                    color:
                        (highlight == PaywallTier.ultra
                                ? kUltraGold
                                : ka.accent)
                            .withValues(alpha: ka.isDark ? 0.1 : 0.07),
                    borderRadius: BorderRadius.circular(KaRadius.md),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Expanded(child: SizedBox()),
                        header(PaywallTier.pro),
                        header(PaywallTier.ultra),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final (i, (label, pro, ultra)) in rows.indexed)
                      Container(
                        constraints: const BoxConstraints(minHeight: 42),
                        decoration: BoxDecoration(
                          border: i == 0
                              ? null
                              : Border(
                                  top: BorderSide(
                                    color: ka.hairline.withValues(alpha: 0.6),
                                    width: 0.6,
                                  ),
                                ),
                        ),
                        child: MergeSemantics(
                          child: Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    label,
                                    style: ka.ui(
                                      size: 14,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: colW,
                                child: Center(
                                  child: cell(pro, PaywallTier.pro),
                                ),
                              ),
                              SizedBox(
                                width: colW,
                                child: Center(
                                  child: cell(ultra, PaywallTier.ultra),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // The same promise as the Pro-only list: reading itself is free.
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  KaGlyphs.sealCheckFill,
                  size: 15,
                  color: Color(0xFF3B9878),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.ob4FreeStaysFree,
                  style: ka.ui(size: 13, color: ka.inkMuted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
