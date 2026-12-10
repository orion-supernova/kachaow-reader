import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_nav_bar.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/window/live_resize.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../pro/pro_glyphs.dart';
import '../pro/pro_store.dart';
import '../reader/reader_screen.dart';
import 'onboarding_flow.dart';
import 'onboarding_state.dart';

/// The app's first screen: decides between the onboarding flow (a new
/// user) and the library ([home]), and starts the store in the
/// background. Existing users are never forced through onboarding; they
/// get a small one-time card offering the tour instead.
class AppStartGate extends ConsumerStatefulWidget {
  const AppStartGate({super.key, required this.home});

  final Widget home;

  @override
  ConsumerState<AppStartGate> createState() => _AppStartGateState();
}

class _AppStartGateState extends ConsumerState<AppStartGate> {
  StartupRoute? _override;

  @override
  void initState() {
    super.initState();
    // Purchases: configure the store and mirror the entitlement. Never
    // blocks the first frame; without a key it settles on "unavailable".
    unawaited(ref.read(proStoreProvider.notifier).init());
  }

  Future<void> _onboardingDone(OnboardingResult result) async {
    setState(() => _override = StartupRoute.home);
    final id = result.bookId;
    if (id == null) return;
    final book = await ref.read(libraryRepositoryProvider).getBook(id);
    if (book == null || !mounted) return;
    unawaited(
      Navigator.of(
        context,
      ).push(KaPageRoute(builder: (_) => ReaderScreen(book: book))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final route =
        _override ??
        ref
            .watch(startupRouteProvider)
            .when(
              data: (r) => r,
              loading: () => StartupRoute.pending,
              error: (_, _) => StartupRoute.home,
            ) ??
        StartupRoute.pending;
    final offerAnswered = ref.watch(
      onboardingStatusProvider.select((s) => s.offerAnswered),
    );
    final Widget child = switch (route) {
      StartupRoute.pending => ColoredBox(
        key: const ValueKey('gate-pending'),
        color: ka.canvas,
      ),
      StartupRoute.onboarding => OnboardingFlow(
        key: const ValueKey('gate-onboarding'),
        mode: OnboardingMode.firstRun,
        onFinished: _onboardingDone,
      ),
      StartupRoute.home || StartupRoute.homeWithOffer => Stack(
        key: const ValueKey('gate-home'),
        children: [
          Positioned.fill(child: widget.home),
          if (route == StartupRoute.homeWithOffer && !offerAnswered)
            const TourOfferCard(),
        ],
      ),
    };
    return AnimatedSwitcher(
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 360,
      ),
      child: child,
    );
  }
}

/// The gentle offer to existing users: a small floating card above the
/// tab bar, "New: a quick tour", with Take the tour / Not now. Answered
/// once, then gone for good (Settings keeps "Replay the tour").
class TourOfferCard extends ConsumerStatefulWidget {
  const TourOfferCard({super.key});

  @override
  ConsumerState<TourOfferCard> createState() => _TourOfferCardState();
}

class _TourOfferCardState extends ConsumerState<TourOfferCard> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    // Let the library settle first, then rise in.
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _shown = true);
    });
  }

  void _answer({required bool take}) {
    Haptics.tap();
    unawaited(ref.read(onboardingStatusProvider.notifier).answerOffer());
    if (take) {
      unawaited(openOnboardingReplay(context, OnboardingMode.tour));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final mq = MediaQuery.of(context);
    final desktop = isDesktopLayout(context);
    final bottom = desktop
        ? 24.0 + mq.padding.bottom
        : KaNavBar.clearance(context) + 4;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final card = KaGlass(
      borderRadius: BorderRadius.circular(22),
      opacity: 0.94,
      shadow: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KaIconBadge(
                  icon: KaGlyphs.sparkleFill,
                  color: ka.accent,
                  size: 34,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.ob4OfferTitle,
                        style: ka.ui(size: 15.5, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.ob4OfferBody,
                        style: ka
                            .ui(size: 13, color: ka.inkMuted)
                            .copyWith(height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                KaButton(
                  key: const ValueKey('offer-dismiss'),
                  label: l10n.ob4NotNow,
                  style: KaButtonStyle.plain,
                  onPressed: () => _answer(take: false),
                ),
                const SizedBox(width: 6),
                KaButton(
                  key: const ValueKey('offer-take'),
                  label: l10n.ob4OfferCta,
                  onPressed: () => _answer(take: true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return Positioned(
      left: desktop ? null : 12 + mq.padding.left,
      right: 12 + mq.padding.right + (desktop ? 12 : 0),
      bottom: bottom,
      width: desktop ? 380 : null,
      child: AnimatedSlide(
        offset: _shown ? Offset.zero : const Offset(0, 0.4),
        duration: Duration(milliseconds: reduce ? 0 : 420),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: _shown ? 1 : 0,
          duration: Duration(milliseconds: reduce ? 0 : 260),
          child: IgnorePointer(ignoring: !_shown, child: card),
        ),
      ),
    );
  }
}
