import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_pro_tones.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'pro_actions.dart';
import 'pro_config.dart';
import 'pro_glyphs.dart';
import 'paywall_tiers.dart';
import 'pro_store.dart';
import 'purchases_gateway.dart';

/// Presents the paywall full screen (the real [ProPaywall.presenter]).
/// Resolves to whether the user has Pro once it closes.
Future<bool> presentProPaywall(
  BuildContext context,
  ProFeature? feature,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  unawaited(container.read(proStoreProvider.notifier).init());
  await Navigator.of(
    context,
    rootNavigator: true,
  ).push(PaywallRoute(feature: feature));
  return container.read(proStatusProvider);
}

/// A full-screen route that rises from the bottom (a fade under reduced
/// motion).
class PaywallRoute extends PageRouteBuilder<bool> {
  PaywallRoute({ProFeature? feature})
    : super(
        fullscreenDialog: true,
        opaque: true,
        transitionDuration: KaMotion.page,
        reverseTransitionDuration: KaMotion.chromeIn,
        pageBuilder: (context, _, _) => PaywallView(
          feature: feature,
          onClose: (pro) => Navigator.of(context).pop(pro),
        ),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: KaMotion.emphasized,
            reverseCurve: KaMotion.exit,
          );
          if (MediaQuery.disableAnimationsOf(context)) {
            return FadeTransition(opacity: curved, child: child);
          }
          return SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      );
}

/// The Ka-Chaow Pro paywall: a dark hero with the flashing Ka-Chaow word,
/// the benefits, the three plans with store prices and trial terms, one
/// primary action, and Restore / Terms / Privacy. Opened from a feature it
/// leads with that feature.
///
/// Used full screen ([PaywallRoute]) and as the last onboarding step.
class PaywallView extends ConsumerStatefulWidget {
  const PaywallView({
    super.key,
    required this.onClose,
    this.feature,
    this.closeLabel,
  });

  final ProFeature? feature;

  /// Called with whether the user has Pro when the paywall is done.
  final ValueChanged<bool> onClose;

  /// Optional text for the close affordance (onboarding: "Not now").
  final String? closeLabel;

  @override
  ConsumerState<PaywallView> createState() => _PaywallViewState();
}

class _PaywallViewState extends ConsumerState<PaywallView> {
  ProPlanKind? _selected;
  PaywallTier _tier = PaywallTier.pro;
  bool _celebrate = false;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    // The store may already be initialised at startup; init() is
    // idempotent. A previous failure is retried on open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = ref.read(proStoreProvider.notifier);
      final status = ref.read(proStoreProvider).status;
      unawaited(
        status == ProStoreStatus.error ? store.loadPlans() : store.init(),
      );
    });
  }

  /// The tier on show: Pro unless Ultra is offered and chosen (or the
  /// user already has Pro, when only the upgrade is left to sell).
  PaywallTier _tierFor(ProStoreState s) {
    if (!ultraOffered(s)) return PaywallTier.pro;
    if (_upgradeOnly(s)) return PaywallTier.ultra;
    return _tier;
  }

  /// A Pro subscriber looking at the paywall: only Ultra is left to buy.
  bool _upgradeOnly(ProStoreState s) =>
      s.isPro && ultraOffered(s) && !ref.read(ultraEntitlementProvider);

  ProPlan? _plan(ProStoreState s) {
    final tier = _tierFor(s);
    final want = _selected;
    if (want != null && tierOf(want) == tier) {
      final p = s.plan(want);
      if (p != null) return p;
    }
    for (final k in planKindsOf(tier)) {
      final p = s.plan(k);
      if (p != null) return p;
    }
    return s.plan(ProPlanKind.yearly) ??
        (s.plans.isEmpty ? null : s.plans.first);
  }

  void _close() {
    Haptics.tap();
    widget.onClose(ref.read(proStatusProvider));
  }

  Future<void> _buy(ProPlan plan) async {
    Haptics.press();
    final l10n = AppLocalizations.of(context)!;
    final outcome = await ref.read(proStoreProvider.notifier).purchase(plan);
    if (!mounted) return;
    void toast(String m) =>
        KaToast.show(context, message: m, icon: context.icons.info);
    switch (outcome.kind) {
      case PurchaseResultKind.success:
        Haptics.success();
        setState(() => _celebrate = true);
      case PurchaseResultKind.cancelled:
        break;
      case PurchaseResultKind.pending:
        toast(l10n.ob4PurchasePending);
      case PurchaseResultKind.alreadyOwned:
        toast(l10n.ob4PurchaseOwned);
        await _restore(quiet: true);
      case PurchaseResultKind.notAllowed:
        toast(l10n.ob4PurchaseNotAllowed);
      case PurchaseResultKind.network:
        toast(l10n.ob4PurchaseNetwork);
      case PurchaseResultKind.storeProblem:
      case PurchaseResultKind.unknown:
        toast(l10n.ob4PurchaseFailed);
    }
  }

  Future<void> _restore({bool quiet = false}) async {
    if (_restoring) return;
    Haptics.tap();
    final l10n = AppLocalizations.of(context)!;
    final store = ref.read(proStoreProvider);
    if (store.status == ProStoreStatus.unavailable) {
      KaToast.show(context, message: l10n.ob4StoreUnavailableShort);
      return;
    }
    setState(() => _restoring = true);
    final outcome = await ref.read(proStoreProvider.notifier).restore();
    if (!mounted) return;
    setState(() => _restoring = false);
    switch (outcome.kind) {
      case RestoreResultKind.restored:
        setState(() => _celebrate = true);
      case RestoreResultKind.nothingToRestore:
        if (!quiet) {
          KaToast.show(context, message: l10n.ob4RestoreNothing);
        }
      case RestoreResultKind.network:
        KaToast.show(context, message: l10n.ob4PurchaseNetwork);
      case RestoreResultKind.failed:
        KaToast.show(context, message: l10n.ob4RestoreFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final store = ref.watch(proStoreProvider);
    final ultraHeld = ref.watch(ultraEntitlementProvider);
    final tiers = ultraOffered(store);
    final upgrade = _upgradeOnly(store);
    // The welcome replaces the plans once there's nothing left to buy.
    final isPro = store.isPro && (!tiers || ultraHeld || !upgrade);
    final tier = _tierFor(store);
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final wide = size.width >= 760 && size.width > size.height * 0.95;

    final hero = _PaywallHero(
      feature: widget.feature,
      compact: size.height < 700 && !wide,
      wide: wide,
      tiers: tiers,
    );
    // With Ultra on offer, the two tiers are compared row by row; Pro
    // alone keeps its benefits list (led by the feature that opened it).
    final Widget benefits = tiers && !isPro && !_celebrate
        ? PaywallCompareTable(highlight: tier)
        : _Benefits(feature: widget.feature);
    final plans = isPro || _celebrate
        ? _ProWelcome(
            celebrate: _celebrate,
            entitlement: store.entitlement,
            onDone: _close,
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tiers && store.status == ProStoreStatus.ready) ...[
                if (!upgrade) ...[
                  PaywallTierSwitch(
                    value: tier,
                    onChanged: (t) => setState(() => _tier = t),
                  ),
                  const SizedBox(height: 14),
                ],
                PaywallTierSummary(tier: tier),
                const SizedBox(height: 16),
              ],
              _PlansSection(
                store: store,
                tier: tier,
                selected: _plan(store)?.kind,
                onSelect: (k) {
                  Haptics.tick();
                  setState(() => _selected = k);
                },
                onRetry: () => ref.read(proStoreProvider.notifier).loadPlans(),
              ),
            ],
          );
    final bar = isPro || _celebrate
        ? null
        : _PurchaseBar(
            store: store,
            plan: _plan(store),
            restoring: _restoring,
            onBuy: _buy,
            onRestore: _restore,
            onClose: _close,
            closeLabel: widget.closeLabel,
            compact: size.height < 700,
          );

    final closeButton = Positioned(
      top: mq.padding.top + 6,
      left: mq.padding.left + 10,
      child: _CloseButton(onTap: _close, label: widget.closeLabel),
    );

    return Material(
      color: ka.canvas,
      child: wide
          ? _wide(ka, mq, hero, benefits, plans, bar, closeButton)
          : _narrow(ka, mq, size, hero, benefits, plans, bar, closeButton),
    );
  }

  Widget _wide(
    KaTheme ka,
    MediaQueryData mq,
    Widget hero,
    Widget benefits,
    Widget plans,
    Widget? bar,
    Widget closeButton,
  ) {
    {
      // Tablet / desktop: the hero and benefits on the left, the plans and
      // the purchase bar on the right, in a centred frame.
      return ColoredBox(
        color: ka.canvas,
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: NightPanel(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        40 + mq.padding.left,
                        mq.padding.top + 64,
                        40,
                        mq.padding.bottom + 32,
                      ),
                      children: [hero, const SizedBox(height: 28), benefits],
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: SafeArea(
                    left: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          children: [
                            Expanded(
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  28,
                                  56,
                                  28,
                                  16,
                                ),
                                children: [plans],
                              ),
                            ),
                            ?bar,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            closeButton,
          ],
        ),
      );
    }
  }

  Widget _narrow(
    KaTheme ka,
    MediaQueryData mq,
    Size size,
    Widget hero,
    Widget benefits,
    Widget plans,
    Widget? bar,
    Widget closeButton,
  ) {
    // Phones: one scrolling column under a pinned purchase bar.
    final gutter = size.width < 360 ? 16.0 : 20.0;
    return ColoredBox(
      color: ka.canvas,
      child: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: NightPanel(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            gutter + mq.padding.left,
                            mq.padding.top + (size.height < 700 ? 52 : 58),
                            gutter + mq.padding.right,
                            size.height < 700 ? 20 : 26,
                          ),
                          child: hero,
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        gutter + mq.padding.left,
                        20,
                        gutter + mq.padding.right,
                        20,
                      ),
                      sliver: SliverList.list(
                        children: [
                          plans,
                          const SizedBox(height: 22),
                          benefits,
                          if (bar == null)
                            SizedBox(height: mq.padding.bottom + 12),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ?bar,
            ],
          ),
          closeButton,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

/// The dark stage behind the hero: night ink with a warm accent glow, the
/// same in every theme (Pro reads as the "lights down" edition).
class NightPanel extends StatelessWidget {
  const NightPanel({super.key, required this.child, this.bottomRadius = 0});

  final Widget child;
  final double bottomRadius;

  @override
  Widget build(BuildContext context) {
    // The panel is night in every theme, so what sits on it takes the ink
    // (dark) theme, in the app style the reader wears: a primary button is
    // a cream block here even when the app is on paper.
    final night = buildThemeData(
      KaTheme.obsidian.withStyle(KaTheme.of(context).style),
    );
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        bottom: Radius.circular(bottomRadius),
      ),
      child: CustomPaint(
        painter: const NightGlowPainter(),
        child: Theme(data: night, child: child),
      ),
    );
  }
}

class NightGlowPainter extends CustomPainter {
  const NightGlowPainter();

  /// The ink identity the night stage is printed in.
  static const KaTheme _night = KaTheme.obsidian;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_night.surface, _night.canvas],
        ).createShader(rect),
    );
    // A warm accent bloom behind the word.
    final c = Offset(size.width * 0.72, size.height * 0.28);
    final r = math.max(size.width, 320) * 0.75;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _night.accent.withValues(alpha: 0.30),
            _night.accent.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Faint ruled lines, like a page's ruling under the type.
    final line = Paint()
      ..color = _night.ink.withValues(alpha: 0.045)
      ..strokeWidth = KaRules.hairline;
    for (var i = 0; i < 7; i++) {
      final y = size.height * (0.18 + i * 0.1);
      final x0 = size.width * (0.1 + (i % 3) * 0.12);
      canvas.drawLine(Offset(x0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PaywallHero extends StatelessWidget {
  const _PaywallHero({
    required this.feature,
    required this.compact,
    required this.wide,
    this.tiers = false,
  });

  final ProFeature? feature;
  final bool compact;
  final bool wide;

  /// Pro and Ultra are both on offer.
  final bool tiers;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final f = feature;
    final headline = f == null
        ? l10n.ob4PaywallHeadline
        : proFeatureCopy(l10n, f).headline;
    final ink = KaTheme.obsidian.ink;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ProWordmark(onDark: true),
        // Short screens keep the plans above the fold: no flashing word.
        if (!compact) ...[
          const SizedBox(height: 22),
          SizedBox(
            height: wide ? 104 : 86,
            child: FlashWord(
              words: [l10n.ob4FlashRead, l10n.ob4FlashListen, l10n.ob4FlashFly],
              size: wide ? 62 : 52,
              color: ink,
            ),
          ),
        ],
        SizedBox(height: compact ? 14 : 18),
        Text(
          headline,
          style: KaTheme.of(context)
              .display(size: compact ? 26 : (wide ? 38 : 31))
              .copyWith(color: ink, letterSpacing: -0.5, height: 1.08),
        ),
        const SizedBox(height: 10),
        Text(
          tiers ? l10n.uxPaywallSubTiers : l10n.ob4PaywallSub,
          style: KaTheme.of(context).serif(
            size: compact ? 15 : 16.5,
            color: KaTheme.obsidian.inkMuted,
            style: FontStyle.italic,
          ),
        ),
      ],
    );
  }
}

/// The paywall hero's "KA-CHAOW PRO" capsule: the seal + wordmark. (Feature
/// markers use `ProBadge` from pro_badge.dart.)
class ProWordmark extends StatelessWidget {
  const ProWordmark({super.key, this.onDark = false, this.small = false});

  final bool onDark;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final ka = onDark ? KaTheme.obsidian : KaTheme.of(context);
    // The seal and the name set in small capitals on the page, a rule
    // under them: an imprint, not a pill.
    return IntrinsicWidth(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              KaMark.seal(
                size: small ? 14 : 17,
                filled: true,
                color: ka.accent,
              ),
              SizedBox(width: small ? KaSpace.xs : KaSpace.s),
              Text(
                'Ka-Chaow Pro',
                style: ka.label(size: small ? 11 : 13, color: ka.ink),
              ),
            ],
          ),
          SizedBox(height: small ? KaSpace.xxs : KaSpace.xs),
          KaRule.hairline(color: ka.ink.withValues(alpha: 0.35)),
        ],
      ),
    );
  }
}

/// Words flashed one at a time, centred on their red pivot letter with
/// the focus ticks above and below — the Ka-Chaow reading mode in
/// miniature. Holds still under reduced motion.
class FlashWord extends StatefulWidget {
  const FlashWord({
    super.key,
    required this.words,
    required this.size,
    required this.color,
    this.period = KaMotion.flashWord,
    this.ticks = true,
  });

  final List<String> words;
  final double size;
  final Color color;
  final Duration period;
  final bool ticks;

  @override
  State<FlashWord> createState() => _FlashWordState();
}

class _FlashWordState extends State<FlashWord> {
  Timer? _timer;
  int _i = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    _timer = null;
    if (!MediaQuery.disableAnimationsOf(context) && widget.words.length > 1) {
      _timer = Timer.periodic(widget.period, (_) {
        if (mounted) setState(() => _i = (_i + 1) % widget.words.length);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.words[_i % widget.words.length];
    final red = KaTheme.of(context).accent;
    return Semantics(
      label: widget.words.join(', '),
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.ticks) ...[
              Align(
                alignment: Alignment.topCenter,
                child: _Tick(height: widget.size * 0.16),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: _Tick(height: widget.size * 0.16),
              ),
            ],
            OrpWordLine(
              word: word,
              size: widget.size,
              color: widget.color,
              pivotColor: red,
            ),
          ],
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: KaRules.heavy,
    height: height,
    color: KaTheme.of(context).accent,
  );
}

/// One word laid out around its optimal recognition point: the pivot
/// letter sits exactly on the centre line.
class OrpWordLine extends StatelessWidget {
  const OrpWordLine({
    super.key,
    required this.word,
    required this.size,
    required this.color,
    required this.pivotColor,
  });

  final String word;
  final double size;
  final Color color;
  final Color pivotColor;

  static int pivotIndex(String w) {
    final n = w.characters.length;
    if (n <= 1) return 0;
    if (n <= 5) return 1;
    if (n <= 9) return 2;
    if (n <= 13) return 3;
    return 4;
  }

  @override
  Widget build(BuildContext context) {
    final chars = word.characters.toList();
    final p = math.min(pivotIndex(word), math.max(0, chars.length - 1));
    final style = KaTheme.of(context)
        .serif(size: size, color: color)
        .copyWith(
          fontWeight: FontWeight.w500,
          height: 1.0,
          letterSpacing: -0.5,
        );
    return Row(
      children: [
        Expanded(
          child: Text(
            chars.take(p).join(),
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.visible,
            softWrap: false,
            style: style,
          ),
        ),
        Text(
          chars.isEmpty ? '' : chars[p],
          style: style.copyWith(color: pivotColor),
        ),
        Expanded(
          child: Text(
            chars.skip(p + 1).join(),
            textAlign: TextAlign.left,
            maxLines: 1,
            overflow: TextOverflow.visible,
            softWrap: false,
            style: style,
          ),
        ),
      ],
    );
  }
}

/// The paywall's way out: the close mark (or the word, in onboarding's
/// "Not now") in the night panel's ink, on a disc of the night so it
/// stays legible once the plans scroll under it.
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap, this.label});

  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const night = KaTheme.obsidian;
    final text = label;
    final button = KaCloseButton(
      key: const ValueKey('paywall-close'),
      onPressed: onTap,
      tooltip: text ?? l10n.ob4Close,
      word: text,
      color: night.ink,
    );
    final disc = BoxDecoration(
      color: night.canvas.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(KaRadius.pill),
    );
    if (text != null) return DecoratedBox(decoration: disc, child: button);
    // A small disc behind the mark; the full target stays around it.
    return Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: 32,
            child: DecoratedBox(decoration: disc),
          ),
        ),
        button,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Benefits
// ---------------------------------------------------------------------------

/// What Pro brings, set as a ruled list: each benefit's glyph with its
/// dot, a title and a line. The feature that opened the paywall leads,
/// marked with the pivot dot. On the night panel it takes the ink theme.
class _Benefits extends StatelessWidget {
  const _Benefits({required this.feature});

  final ProFeature? feature;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final order = [
      ?feature,
      for (final f in proBenefitsHere())
        if (f != feature) f,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaGroup(
          header: l10n.ob4WhatYouGet,
          margin: EdgeInsets.zero,
          dividerIndent: 46,
          children: [
            for (final (i, f) in order.indexed)
              _BenefitRow(
                copy: proFeatureCopy(l10n, f),
                highlighted: i == 0 && feature != null,
              ),
          ],
        ),
        const SizedBox(height: KaSpace.m),
        KaMarginNote(l10n.ob4FreeStaysFree),
      ],
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.copy, required this.highlighted});

  final ProFeatureCopy copy;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KaSpace.m),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KaIconBadge(
            icon: copy.glyph,
            mark: copy.mark,
            color: highlighted ? ka.accent : copy.hue,
          ),
          const SizedBox(width: KaSpace.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (highlighted) ...[
                      const KaPivotDot(size: 6),
                      const SizedBox(width: KaSpace.s),
                    ],
                    Flexible(
                      child: Text(
                        copy.title,
                        style: ka.ui(
                          size: 16,
                          weight: highlighted
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: KaSpace.xxs),
                Text(
                  copy.body,
                  style: ka.serif(size: 14.5, color: ka.inkMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Plans
// ---------------------------------------------------------------------------

class _PlansSection extends StatelessWidget {
  const _PlansSection({
    required this.store,
    required this.tier,
    required this.selected,
    required this.onSelect,
    required this.onRetry,
  });

  final ProStoreState store;
  final PaywallTier tier;
  final ProPlanKind? selected;
  final ValueChanged<ProPlanKind> onSelect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    switch (store.status) {
      case ProStoreStatus.idle:
      case ProStoreStatus.loading:
        return const _PlanSkeletons(key: ValueKey('paywall-loading'));
      case ProStoreStatus.unavailable:
        return _StoreNotice(
          key: const ValueKey('paywall-unavailable'),
          glyph: KaGlyphs.cloud,
          title: l10n.ob4StoreUnavailableTitle,
          body: l10n.ob4StoreUnavailableBody,
        );
      case ProStoreStatus.error:
        return _StoreNotice(
          key: const ValueKey('paywall-error'),
          glyph: KaGlyphs.cloud,
          title: l10n.ob4StoreErrorTitle,
          body: l10n.ob4StoreErrorBody,
          action: KaButton(
            label: l10n.ob4Retry,
            style: KaButtonStyle.tonal,
            onPressed: onRetry,
          ),
        );
      case ProStoreStatus.ready:
        if (store.plans.isEmpty) {
          return _StoreNotice(
            key: const ValueKey('paywall-empty'),
            glyph: KaGlyphs.cloud,
            title: l10n.ob4StoreErrorTitle,
            body: l10n.ob4StoreEmptyBody,
            action: KaButton(
              label: l10n.ob4Retry,
              style: KaButtonStyle.tonal,
              onPressed: onRetry,
            ),
          );
        }
    }
    final ultra = tier == PaywallTier.ultra;
    final monthly = store.plan(
      ultra ? ProPlanKind.ultraMonthly : ProPlanKind.monthly,
    );
    final yearly = store.plan(
      ultra ? ProPlanKind.ultraYearly : ProPlanKind.yearly,
    );
    final save = yearlySavingsPercent(monthly, yearly);
    final ordered = [for (final k in planKindsOf(tier)) ?store.plan(k)];
    return Column(
      key: const ValueKey('paywall-plans'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in ordered)
          Padding(
            padding: const EdgeInsets.only(bottom: KaSpace.xs),
            child: _PlanCard(
              plan: p,
              selected: p.kind == selected,
              savePercent: p.kind.isYearly ? save : 0,
              onTap: () => onSelect(p.kind),
            ),
          ),
      ],
    );
  }
}

String planTitle(AppLocalizations l10n, ProPlanKind k) => switch (k) {
  ProPlanKind.monthly || ProPlanKind.ultraMonthly => l10n.ob4PlanMonthly,
  ProPlanKind.yearly || ProPlanKind.ultraYearly => l10n.ob4PlanYearly,
  ProPlanKind.lifetime => l10n.ob4PlanLifetime,
};

/// "per month" / "per year" / "once".
String planPeriod(AppLocalizations l10n, ProPlanKind k) => switch (k) {
  ProPlanKind.monthly || ProPlanKind.ultraMonthly => l10n.ob4PerMonth,
  ProPlanKind.yearly || ProPlanKind.ultraYearly => l10n.ob4PerYear,
  ProPlanKind.lifetime => l10n.ob4Once,
};

/// The yearly price spread over twelve months, in the store's currency.
String? monthlyEquivalent(ProPlan p, String locale) {
  if (!p.kind.isYearly || p.price <= 0) return null;
  try {
    return NumberFormat.simpleCurrency(
      locale: locale,
      name: p.currencyCode,
    ).format((p.price / 12 * 100).floorToDouble() / 100);
  } catch (_) {
    return null;
  }
}

/// One plan, set as a ruled panel: its name in small capitals led by the
/// dot (filled when chosen, a ring otherwise; Ultra's in its gold), the
/// saving or trial as a tag at the end of that line, then the price in
/// display figures with its period and what it works out to.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.selected,
    required this.savePercent,
    required this.onTap,
  });

  final ProPlan plan;
  final bool selected;
  final int savePercent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final perMonth = monthlyEquivalent(plan, locale);
    final trial = plan.hasTrial ? plan.trial : null;

    final details = <String>[
      if (perMonth != null) l10n.ob4PerMonthEquivalent(perMonth),
      if (plan.kind == ProPlanKind.lifetime) l10n.ob4LifetimeLine,
      if (plan.kind.isMonthly) l10n.ob4MonthlyLine,
    ];
    final trialTag = trial == null
        ? null
        : KaTag(
            label: trial.isFree
                ? l10n.ob4TrialBadge(trial.days)
                : l10n.ob4IntroBadge,
            tone: KaTagTone.neutral,
          );

    return KaRuledPanel(
      key: ValueKey('plan-${plan.kind.name}'),
      eyebrow: planTitle(l10n, plan.kind),
      mark: savePercent > 0 ? KaTag(label: l10n.ob4Save(savePercent)) : null,
      selected: selected,
      accent: plan.kind.isUltra ? KaProTones.ultraGold : null,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(KaSpace.l, KaSpace.s, 0, KaSpace.m),
      semanticLabel:
          '${plan.kind.isUltra ? '${l10n.uxTierUltra} ' : ''}'
          '${planTitle(l10n, plan.kind)}, ${plan.priceString} '
          '${planPeriod(l10n, plan.kind)}',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (trialTag != null) ...[
                    trialTag,
                    const SizedBox(height: KaSpace.xs),
                  ],
                  if (details.isNotEmpty)
                    Text(details.join(' · '), style: ka.marginNote),
                ],
              ),
            ),
            const SizedBox(width: KaSpace.m),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  plan.priceString,
                  style: ka.tabular(
                    ka.displayNumeral(
                      26,
                      color: selected ? ka.ink : ka.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(height: KaSpace.xxs),
                KaSmallCaps(planPeriod(l10n, plan.kind), size: 11),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Calm placeholders while the store answers: three ruled panels with
/// their figures still shimmering.
class _PlanSkeletons extends StatelessWidget {
  const _PlanSkeletons({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.ob4LoadingPlans,
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            const KaRuledPanel(
              padding: EdgeInsets.symmetric(vertical: KaSpace.l),
              child: Row(
                children: [
                  KaSkeleton(width: 110, height: 14, radius: KaRadius.button),
                  Spacer(),
                  KaSkeleton(width: 70, height: 26, radius: KaRadius.button),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The store isn't answering (or has nothing to sell): a ruled notice
/// with its glyph, a display line, the reason and, where it helps, a way
/// to try again.
class _StoreNotice extends StatelessWidget {
  const _StoreNotice({
    super.key,
    required this.glyph,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData glyph;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaRuledPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(glyph, size: 20, color: ka.inkMuted),
              const SizedBox(width: KaSpace.m),
              Expanded(child: Text(title, style: ka.display(size: 20))),
            ],
          ),
          const SizedBox(height: KaSpace.s),
          Text(body, style: ka.serif(size: 15, color: ka.inkMuted)),
          if (action != null) ...[
            const SizedBox(height: KaSpace.m),
            Align(alignment: AlignmentDirectional.centerStart, child: action!),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Purchase bar
// ---------------------------------------------------------------------------

/// The pinned bottom of the paywall: the primary action, the exact price
/// and trial terms right under it (App Store 3.1.2, Play subscriptions
/// policy), and Restore / Terms / Privacy.
class _PurchaseBar extends StatelessWidget {
  const _PurchaseBar({
    required this.store,
    required this.plan,
    required this.restoring,
    required this.onBuy,
    required this.onRestore,
    required this.onClose,
    this.closeLabel,
    this.compact = false,
  });

  /// Short screens: tighter fine print so a plan stays above the fold.
  final bool compact;
  final ProStoreState store;
  final ProPlan? plan;
  final bool restoring;
  final ValueChanged<ProPlan> onBuy;
  final VoidCallback onRestore;
  final VoidCallback onClose;
  final String? closeLabel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final mq = MediaQuery.of(context);
    final p = plan;
    final ready = store.status == ProStoreStatus.ready && p != null;
    final unavailable = store.status == ProStoreStatus.unavailable;

    final String cta;
    if (!ready) {
      cta = unavailable ? l10n.ob4ContinueFree : l10n.ob4CtaSubscribe;
    } else if (p.hasTrial && p.trial!.isFree) {
      cta = l10n.ob4CtaTrial(p.trial!.days);
    } else if (p.kind == ProPlanKind.lifetime) {
      cta = l10n.ob4CtaLifetime;
    } else {
      cta = l10n.ob4CtaSubscribe;
    }

    final terms = ready ? planTerms(l10n, p) : null;

    // A band of the page ruled off at its top: the plans scroll under it.
    return KaPaper(
      vignette: false,
      child: KaBand(
        edge: KaBandEdge.top,
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20 + mq.padding.left,
            12,
            20 + mq.padding.right,
            math.max(10, mq.padding.bottom),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _BusyButton(
                key: const ValueKey('paywall-cta'),
                label: cta,
                busy: store.busy && !restoring,
                onPressed: unavailable
                    ? onClose
                    : (ready && !store.busy ? () => onBuy(p) : null),
              ),
              if (terms != null) ...[
                const SizedBox(height: 8),
                Text(
                  terms,
                  key: const ValueKey('paywall-terms'),
                  textAlign: TextAlign.center,
                  style: ka.finePrint.copyWith(height: compact ? 1.25 : 1.35),
                ),
              ],
              SizedBox(height: compact ? 0 : 4),
              // One line on every phone: the row scales down rather
              // than wrapping "Privacy Policy" onto a lonely second line.
              // With larger text the links wrap instead, so the text size
              // the reader chose is kept.
              _LinkRow(
                children: [
                  _LinkButton(
                    key: const ValueKey('paywall-restore'),
                    label: restoring ? l10n.ob4Restoring : l10n.ob4Restore,
                    onTap: restoring ? null : onRestore,
                    compact: compact,
                  ),
                  _Dot(color: ka.inkFaint),
                  _LinkButton(
                    label: l10n.ob4Terms,
                    onTap: () => openProLink(context, ProLinks.terms),
                    compact: compact,
                  ),
                  _Dot(color: ka.inkFaint),
                  _LinkButton(
                    label: l10n.ob4Privacy,
                    onTap: () => openProLink(context, ProLinks.privacy),
                    compact: compact,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The trial / renewal fine print for [p].
String planTerms(AppLocalizations l10n, ProPlan p) {
  final store = storeSettingsName(l10n);
  if (p.kind == ProPlanKind.lifetime) {
    return l10n.ob4TermsLifetime(p.priceString);
  }
  final period = planPeriod(l10n, p.kind);
  final t = p.hasTrial ? p.trial! : null;
  if (t != null && t.isFree) {
    return l10n.ob4TermsTrial(t.days, p.priceString, period, store);
  }
  if (t != null) {
    return l10n.ob4TermsIntro(
      t.priceString!,
      t.days,
      p.priceString,
      period,
      store,
    );
  }
  return l10n.ob4TermsRenew(p.priceString, period, store);
}

class _BusyButton extends StatelessWidget {
  const _BusyButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        KaButton(
          label: busy ? '' : label,
          large: true,
          expand: true,
          onPressed: busy ? () {} : onPressed,
        ),
        if (busy) const IgnorePointer(child: _Dots()),
      ],
    );
  }
}

/// The purchase in flight: the pivot dot breathing, reversed out of the
/// primary button's ink.
class _Dots extends StatelessWidget {
  const _Dots();

  @override
  Widget build(BuildContext context) => KaDotPulse(
    color: KaTheme.of(context).canvas,
    semanticLabel: AppLocalizations.of(context)!.ob4Working,
  );
}

/// Restore · Terms · Privacy: one line scaled to fit at the default text
/// size, wrapping (centred) once the reader has asked for larger text.
class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(10) > 10.5) {
      return Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({
    super.key,
    required this.label,
    required this.onTap,
    this.compact = false,
  });

  final bool compact;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.96,
      semanticLabel: label,
      child: KaTapTarget(
        width: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: 8,
          ),
          child: ExcludeSemantics(
            child: Text(
              label,
              style: ka.ui(
                size: compact ? 11.5 : 12.5,
                weight: FontWeight.w600,
                color: ka.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => KaPivotDot(size: 3, color: color);
}

// ---------------------------------------------------------------------------
// Already Pro / just purchased
// ---------------------------------------------------------------------------

class _ProWelcome extends StatelessWidget {
  const _ProWelcome({
    required this.celebrate,
    required this.entitlement,
    required this.onDone,
  });

  final bool celebrate;
  final ProEntitlement entitlement;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    // The seal, pressed: you have it now.
    final seal = KaMark.seal(size: 56, filled: true, color: ka.ink);
    return KaRuledPanel(
      key: const ValueKey('paywall-welcome'),
      padding: const EdgeInsets.symmetric(vertical: KaSpace.xxl),
      child: Column(
        children: [
          if (reduce)
            seal
          else
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: KaMotion.slow,
              curve: KaMotion.pop,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: seal,
            ),
          const SizedBox(height: KaSpace.l),
          Text(
            celebrate ? l10n.ob4WelcomePro : l10n.ob4AlreadyPro,
            textAlign: TextAlign.center,
            style: ka.display(size: 26),
          ),
          const SizedBox(height: KaSpace.s),
          Text(
            l10n.ob4WelcomeProBody,
            textAlign: TextAlign.center,
            style: ka.serif(size: 15.5, color: ka.inkMuted),
          ),
          const SizedBox(height: KaSpace.xl),
          KaButton(
            key: const ValueKey('paywall-done'),
            label: l10n.ob4Done,
            large: true,
            expand: true,
            onPressed: onDone,
          ),
        ],
      ),
    );
  }
}
