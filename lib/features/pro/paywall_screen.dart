import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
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
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (context, _, _) => PaywallView(
          feature: feature,
          onClose: (pro) => Navigator.of(context).pop(pro),
        ),
        transitionsBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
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
                        bottomRadius: 30,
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

  /// The panel is night in every theme, so what sits on it takes the ink
  /// (dark) theme: a primary button is a cream block here even when the
  /// app is on paper.
  static final ThemeData _night = buildThemeData(KaTheme.obsidian);

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        bottom: Radius.circular(bottomRadius),
      ),
      child: CustomPaint(
        painter: const NightGlowPainter(),
        child: Theme(data: _night, child: child),
      ),
    );
  }
}

class NightGlowPainter extends CustomPainter {
  const NightGlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF17151D), Color(0xFF0C0B10)],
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
            const Color(0xFFE23F3F).withValues(alpha: 0.30),
            const Color(0xFFE23F3F).withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Faint speed lines.
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.045)
      ..strokeWidth = 1;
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
    const ink = Color(0xFFF4EFE6);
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
          style: KaTheme.of(context)
              .ui(
                size: compact ? 14.5 : 15.5,
                color: ink.withValues(alpha: 0.72),
              )
              .copyWith(height: 1.4),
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
    final ka = KaTheme.of(context);
    const red = Color(0xFFE23F3F);
    final fg = onDark ? const Color(0xFFF4EFE6) : ka.ink;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 8 : 11,
        vertical: small ? 3 : 5,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        color: onDark
            ? Colors.white.withValues(alpha: 0.08)
            : red.withValues(alpha: 0.10),
        border: Border.all(
          color: onDark
              ? Colors.white.withValues(alpha: 0.12)
              : red.withValues(alpha: 0.25),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KaMark.seal(size: small ? 14 : 16, filled: true, color: red),
          SizedBox(width: small ? 4 : 6),
          Text(
            'KA-CHAOW PRO',
            style: ka
                .ui(size: small ? 10.5 : 12, weight: FontWeight.w700, color: fg)
                .copyWith(letterSpacing: 1.4),
          ),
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
    this.period = const Duration(milliseconds: 1100),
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
    const red = Color(0xFFE23F3F);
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
    width: 3,
    height: height,
    decoration: BoxDecoration(
      color: const Color(0xFFE23F3F),
      borderRadius: BorderRadius.circular(2),
    ),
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
    final style = TextStyle(
      fontFamily: 'Literata',
      fontSize: size,
      fontWeight: FontWeight.w500,
      color: color,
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

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap, this.label});

  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = label;
    const fg = Color(0xFFF4EFE6);
    return KaPressable(
      key: const ValueKey('paywall-close'),
      onTap: onTap,
      pressedScale: 0.9,
      tooltip: text ?? l10n.ob4Close,
      semanticLabel: text ?? l10n.ob4Close,
      child: KaTapTarget(
        child: ExcludeSemantics(
          child: Container(
            height: 34,
            padding: EdgeInsets.symmetric(horizontal: text == null ? 0 : 14),
            width: text == null ? 34 : null,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(17),
            ),
            alignment: Alignment.center,
            child: text == null
                ? KaMark.close(size: 15, color: fg)
                : Text(
                    text,
                    style: KaTheme.of(
                      context,
                    ).ui(size: 14, weight: FontWeight.w600, color: fg),
                  ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Benefits
// ---------------------------------------------------------------------------

class _Benefits extends StatelessWidget {
  const _Benefits({required this.feature});

  final ProFeature? feature;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final order = [
      ?feature,
      for (final f in proBenefitsHere())
        if (f != feature) f,
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final onDark = c.maxWidth > 0 && _onHero(context);
        final titleColor = onDark ? const Color(0xFFF4EFE6) : ka.ink;
        final bodyColor = onDark
            ? const Color(0xFFF4EFE6).withValues(alpha: 0.62)
            : ka.inkMuted;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                context.upper(l10n.ob4WhatYouGet),
                style: ka
                    .ui(size: 12, weight: FontWeight.w700, color: bodyColor)
                    .copyWith(letterSpacing: 1.1),
              ),
            ),
            for (final (i, f) in order.indexed)
              _BenefitRow(
                copy: proFeatureCopy(l10n, f),
                highlighted: i == 0 && feature != null,
                titleColor: titleColor,
                bodyColor: bodyColor,
              ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  Icon(
                    KaGlyphs.sealCheckFill,
                    size: 15,
                    color: const Color(0xFF3B9878),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.ob4FreeStaysFree,
                      style: ka.ui(size: 13, color: bodyColor),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static bool _onHero(BuildContext context) =>
      context.findAncestorWidgetOfExactType<NightPanel>() != null;
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({
    required this.copy,
    required this.highlighted,
    required this.titleColor,
    required this.bodyColor,
  });

  final ProFeatureCopy copy;
  final bool highlighted;
  final Color titleColor;
  final Color bodyColor;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      decoration: highlighted
          ? BoxDecoration(
              color: copy.hue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (highlighted) const SizedBox(width: 6),
          KaIconBadge(
            icon: copy.glyph,
            mark: copy.mark,
            color: copy.hue,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 1),
                Text(
                  copy.title,
                  style: ka.ui(
                    size: 15.5,
                    weight: FontWeight.w600,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  copy.body,
                  style: ka
                      .ui(size: 13, color: bodyColor)
                      .copyWith(height: 1.32),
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
            padding: const EdgeInsets.only(bottom: 10),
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
    final dark = ka.brightness == Brightness.dark;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final perMonth = monthlyEquivalent(plan, locale);
    final trial = plan.hasTrial ? plan.trial : null;
    // Ultra's plans wear its gold; Pro's the accent.
    final mark = plan.kind.isUltra ? kUltraGold : ka.accent;

    final details = <String>[
      if (perMonth != null) l10n.ob4PerMonthEquivalent(perMonth),
      if (plan.kind == ProPlanKind.lifetime) l10n.ob4LifetimeLine,
      if (plan.kind.isMonthly) l10n.ob4MonthlyLine,
    ];

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      decoration: BoxDecoration(
        color: selected
            ? Color.alphaBlend(
                mark.withValues(alpha: dark ? 0.12 : 0.06),
                ka.surfaceRaised,
              )
            : ka.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: selected ? mark : ka.ink.withValues(alpha: 0.08),
          width: selected ? 1.8 : 1,
        ),
        boxShadow: selected && !dark
            ? [
                BoxShadow(
                  color: mark.withValues(alpha: 0.14),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          _Radio(selected: selected, color: mark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      planTitle(l10n, plan.kind),
                      style: ka.ui(size: 16, weight: FontWeight.w700),
                    ),
                    if (trial != null)
                      _Tag(
                        text: trial.isFree
                            ? l10n.ob4TrialBadge(trial.days)
                            : l10n.ob4IntroBadge,
                        color: const Color(0xFF3B9878),
                      ),
                  ],
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    details.join(' · '),
                    style: ka
                        .ui(size: 12.5, color: ka.inkMuted)
                        .copyWith(height: 1.3),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                plan.priceString,
                style: ka
                    .ui(size: 17, weight: FontWeight.w700)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              Text(
                planPeriod(l10n, plan.kind),
                style: ka.ui(size: 12, color: ka.inkMuted),
              ),
            ],
          ),
        ],
      ),
    );

    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      label:
          '${plan.kind.isUltra ? '${l10n.uxTierUltra} ' : ''}'
          '${planTitle(l10n, plan.kind)}, ${plan.priceString} '
          '${planPeriod(l10n, plan.kind)}',
      child: KaPressable(
        key: ValueKey('plan-${plan.kind.name}'),
        onTap: onTap,
        pressedScale: 0.98,
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.only(top: savePercent > 0 ? 9 : 0),
              child: card,
            ),
            if (savePercent > 0)
              Positioned(
                top: 0,
                right: 16,
                child: _Tag(
                  text: l10n.ob4Save(savePercent),
                  color: ka.accent,
                  solid: true,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.selected, this.color});
  final bool selected;

  /// The fill when selected (the accent by default).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final fill = color ?? ka.accent;
    // White on the red, ink on the light gold.
    final check = fill.computeLuminance() > 0.35 ? ka.ink : Colors.white;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? fill : Colors.transparent,
        border: Border.all(
          color: selected ? fill : ka.inkFaint.withValues(alpha: 0.6),
          width: 1.6,
        ),
      ),
      child: selected
          ? Icon(Icons.check_rounded, size: 14, color: check)
          : null,
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color, this.solid = false});

  final String text;
  final Color color;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: solid ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      ),
      child: Text(
        text,
        style: ka
            .ui(
              size: 11,
              weight: FontWeight.w700,
              color: solid ? Colors.white : color,
            )
            .copyWith(letterSpacing: 0.2),
      ),
    );
  }
}

/// Calm placeholders while the store answers: three soft cards breathing.
class _PlanSkeletons extends StatefulWidget {
  const _PlanSkeletons({super.key});

  @override
  State<_PlanSkeletons> createState() => _PlanSkeletonsState();
}

class _PlanSkeletonsState extends State<_PlanSkeletons>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.ob4LoadingPlans,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Column(
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                height: 70,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    ka.fill,
                    ka.ink.withValues(alpha: 0.10),
                    _c.value,
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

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
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(glyph, size: 20, color: ka.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: ka.ui(size: 16, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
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

    return KaGlass(
      opacity: 0.92,
      border: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: ka.ink.withValues(alpha: 0.07), width: 0.6),
          ),
        ),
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
                  style: ka
                      .ui(size: compact ? 10.5 : 11.5, color: ka.inkMuted)
                      .copyWith(height: compact ? 1.25 : 1.35),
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

/// Three soft dots pulsing in turn (the purchase in-flight indicator).
class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.ob4Working,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(
                    alpha:
                        0.35 +
                        0.65 *
                            (0.5 +
                                0.5 *
                                    math.sin(
                                      (_c.value - i * 0.18) * 2 * math.pi,
                                    )),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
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
  Widget build(BuildContext context) => Container(
    width: 3,
    height: 3,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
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
    final badge = Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF3B9878).withValues(alpha: 0.14),
      ),
      child: Icon(
        KaGlyphs.sealCheckFill,
        size: 34,
        color: const Color(0xFF3B9878),
      ),
    );
    return Container(
      key: const ValueKey('paywall-welcome'),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          if (reduce)
            badge
          else
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutBack,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: badge,
            ),
          const SizedBox(height: 14),
          Text(
            celebrate ? l10n.ob4WelcomePro : l10n.ob4AlreadyPro,
            textAlign: TextAlign.center,
            style: ka.display(size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.ob4WelcomeProBody,
            textAlign: TextAlign.center,
            style: ka.ui(size: 14.5, color: ka.inkMuted).copyWith(height: 1.4),
          ),
          const SizedBox(height: 18),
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
