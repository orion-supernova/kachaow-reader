import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_pigments.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../audio/engines/elevenlabs/elevenlabs_auth.dart';
import '../onboarding/onboarding_state.dart';
import '../settings/voice_tiers/studio_devices_screen.dart';
import 'paywall_screen.dart';
import 'pro_actions.dart';
import 'pro_badge.dart';
import 'pro_config.dart';
import 'pro_glyphs.dart';
import 'pro_store.dart';
import 'purchases_gateway.dart';

/// The Ka-Chaow Pro panel atop Settings: a ruled panel with the seal (a
/// ring while you don't have Pro, pressed once you do), the name in
/// display type and a line under it. Free: "Try Pro" opens the plans.
/// Pro: the status and plan; a tap opens [ProManageScreen] (status,
/// restore, manage subscription).
class ProSettingsCard extends ConsumerWidget {
  const ProSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final store = ref.watch(proStoreProvider);
    final pro = store.isPro;
    return Padding(
      padding: const EdgeInsets.only(top: KaSpace.l),
      child: KaPressable(
        key: const ValueKey('settings-pro-card'),
        // Free: straight to the plans (they list every feature, restore
        // and terms). Pro: status and subscription management.
        onTap: pro
            ? () => Navigator.of(
                context,
              ).push(KaPageRoute(builder: (_) => const ProManageScreen()))
            : () => ProPaywall.presenter(context, null),
        onLongPress: ref.watch(proDevMenuEnabledProvider)
            ? () => showProDeveloperSheet(context)
            : null,
        pressedScale: 0.99,
        pressedOpacity: 0.7,
        semanticLabel: pro ? l10n.ob4ProActive : l10n.ob4ProCardTitle,
        child: KaRuledPanel(
          padding: const EdgeInsets.symmetric(vertical: KaSpace.l),
          child: Row(
            children: [
              KaMark.seal(size: 34, filled: pro, color: ka.ink),
              const SizedBox(width: KaSpace.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pro ? l10n.ob4ProActive : l10n.ob4ProCardTitle,
                      style: ka.display(size: 21),
                    ),
                    const SizedBox(height: KaSpace.xxs),
                    Text(
                      pro
                          ? proStatusLine(l10n, store, context)
                          : l10n.ob4ProCardBody,
                      style: ka.marginNote,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KaSpace.m),
              // Buying Pro swaps the call to action for a quiet arrow with
              // a short cross-fade rather than a jump. It gives way (the
              // label shortens) before the row overflows at large text.
              Flexible(
                child: AnimatedSwitcher(
                  duration: KaMotion.duration(context, KaMotion.base),
                  child: !pro
                      ? KaButton(
                          key: const ValueKey('settings-pro-try'),
                          label: l10n.ob4ProCardCta,
                          style: KaButtonStyle.tonal,
                          onPressed: () => ProPaywall.presenter(context, null),
                        )
                      : Icon(
                          KaGlyphs.caretRight,
                          key: const ValueKey('settings-pro-caret'),
                          size: 16,
                          color: ka.inkMuted,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Yearly · renews 12 Mar 2027", "Lifetime", "Trial · ends …".
String proStatusLine(
  AppLocalizations l10n,
  ProStoreState store,
  BuildContext context,
) {
  final e = store.entitlement;
  if (store.debugOverride == true && !e.active) return l10n.ob4ProDebugLine;
  if (e.isLifetime) return l10n.ob4PlanLifetime;
  final plan = switch (e.productId) {
    final id? when id.startsWith(ProProductIds.yearly) => l10n.ob4PlanYearly,
    final id? when id.startsWith(ProProductIds.monthly) => l10n.ob4PlanMonthly,
    _ => l10n.ob4ProCardTitle,
  };
  final at = e.expiresAt;
  if (at == null) return plan;
  final date = DateFormat.yMMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(at.toLocal());
  if (e.isTrial) return l10n.ob4TrialEnds(plan, date);
  return e.willRenew ? l10n.ob4Renews(plan, date) : l10n.ob4Expires(plan, date);
}

/// Settings → Ka-Chaow Pro: status, plans, restore and manage.
class ProManageScreen extends ConsumerStatefulWidget {
  const ProManageScreen({super.key});

  @override
  ConsumerState<ProManageScreen> createState() => _ProManageScreenState();
}

class _ProManageScreenState extends ConsumerState<ProManageScreen> {
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(proStoreProvider.notifier).init());
  }

  Future<void> _restore() async {
    final l10n = AppLocalizations.of(context)!;
    if (ref.read(proStoreProvider).status == ProStoreStatus.unavailable) {
      KaToast.show(context, message: l10n.ob4StoreUnavailableShort);
      return;
    }
    setState(() => _restoring = true);
    final outcome = await ref.read(proStoreProvider.notifier).restore();
    if (!mounted) return;
    setState(() => _restoring = false);
    KaToast.show(
      context,
      message: switch (outcome.kind) {
        RestoreResultKind.restored => l10n.ob4RestoreDone,
        RestoreResultKind.nothingToRestore => l10n.ob4RestoreNothing,
        RestoreResultKind.network => l10n.ob4PurchaseNetwork,
        RestoreResultKind.failed => l10n.ob4RestoreFailed,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final store = ref.watch(proStoreProvider);
    final pro = store.isPro;
    final e = store.entitlement;
    final subscribed = e.active && !e.isLifetime;
    return Scaffold(
      backgroundColor: ka.canvas,
      body: KaPage(
        title: l10n.ob4ProCardTitle,
        children: [
          const SizedBox(height: 12),
          GestureDetector(
            onLongPress: ref.watch(proDevMenuEnabledProvider)
                ? () => showProDeveloperSheet(context)
                : null,
            child: KaRuledPanel(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.l),
              child: Row(
                children: [
                  KaMark.seal(size: 34, filled: pro, color: ka.ink),
                  const SizedBox(width: KaSpace.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pro ? l10n.ob4ProActive : l10n.ob4ProInactive,
                          key: const ValueKey('pro-status'),
                          style: ka.display(size: 21),
                        ),
                        const SizedBox(height: KaSpace.xxs),
                        Text(
                          pro
                              ? proStatusLine(l10n, store, context)
                              : l10n.ob4ProCardBody,
                          style: ka.marginNote,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!pro)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: KaButton(
                key: const ValueKey('pro-see-plans'),
                label: l10n.ob4SeePlans,
                large: true,
                expand: true,
                onPressed: () => ProPaywall.presenter(context, null),
              ),
            ),
          KaGroup(
            children: [
              if (subscribed)
                KaListRow(
                  key: const ValueKey('pro-manage'),
                  leading: KaIconBadge(
                    icon: KaGlyphs.wrenchFill,
                    color: KaPigments.blue,
                  ),
                  title: l10n.ob4Manage,
                  subtitle: l10n.ob4ManageLine,
                  onTap: () => openProLink(context, manageSubscriptionUrl(e)),
                ),
              KaListRow(
                key: const ValueKey('pro-restore'),
                leading: KaIconBadge(
                  icon: KaGlyphs.arrowCounterClockwiseFill,
                  color: KaPigments.sea,
                ),
                title: _restoring ? l10n.ob4Restoring : l10n.ob4Restore,
                subtitle: l10n.ob4RestoreLine,
                onTap: _restoring ? null : _restore,
              ),
              // Studio Voices' soft device limit: see and free device slots.
              if (pro && TtsProxyConfig.enabled)
                KaListRow(
                  key: const ValueKey('pro-devices'),
                  leading: KaIconBadge(
                    icon: KaGlyphs.headphonesFill,
                    color: KaPigments.violet,
                  ),
                  title: l10n.devicesTitle,
                  onTap: () => openStudioDevices(context),
                ),
            ],
          ),
          KaGroup(
            header: l10n.ob4WhatYouGet,
            dividerIndent: 60,
            children: [
              for (final f in proBenefitsHere())
                KaListRow(
                  leading: KaIconBadge(
                    icon: proFeatureCopy(l10n, f).glyph,
                    mark: proFeatureCopy(l10n, f).mark,
                    color: proFeatureCopy(l10n, f).hue,
                  ),
                  title: proFeatureCopy(l10n, f).title,
                  subtitle: proFeatureCopy(l10n, f).body,
                  // The shared Pro badge: unlocked (a small reward) for Pro,
                  // locked for free.
                  trailing: const ProBadge(),
                ),
            ],
          ),
          KaGroup(
            children: [
              KaListRow(
                title: l10n.ob4Terms,
                onTap: () => openProLink(context, ProLinks.terms),
              ),
              KaListRow(
                title: l10n.ob4Privacy,
                onTap: () => openProLink(context, ProLinks.privacy),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// The hidden developer menu: force Pro on / off for testing, reset
/// onboarding, open the paywall. Only in debug builds or with
/// `--dart-define=KA_DEV_MENU=true`; reached by long-pressing the Pro card.
Future<void> showProDeveloperSheet(BuildContext context) {
  Haptics.press();
  return showKaSheet<void>(
    context,
    builder: (context) => const _DeveloperSheet(),
  );
}

class _DeveloperSheet extends ConsumerWidget {
  const _DeveloperSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final store = ref.watch(proStoreProvider);
    final override = store.debugOverride;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            KaSheetHeader(
              title: l10n.ob4DevTitle,
              onClose: () => Navigator.of(context).maybePop(),
              closeTooltip: l10n.ob4Close,
            ),
            Text(
              l10n.ob4DevStore(store.status.name),
              style: ka.ui(size: 13, color: ka.inkMuted),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.ob4DevProDebug,
              style: ka.ui(size: 15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            KaSegmented<int>(
              value: override == null ? 0 : (override ? 1 : 2),
              options: [
                (0, l10n.ob4DevFollowStore),
                (1, l10n.ob4DevForcePro),
                (2, l10n.ob4DevForceFree),
              ],
              onChanged: (v) => ref
                  .read(proStoreProvider.notifier)
                  .setDebugOverride(switch (v) {
                    1 => true,
                    2 => false,
                    _ => null,
                  }),
            ),
            const SizedBox(height: 16),
            KaButton(
              label: l10n.ob4DevShowPaywall,
              style: KaButtonStyle.tonal,
              expand: true,
              onPressed: () => presentProPaywall(context, null),
            ),
            const SizedBox(height: 8),
            KaButton(
              label: l10n.ob4DevResetOnboarding,
              style: KaButtonStyle.tonal,
              expand: true,
              destructive: true,
              onPressed: () async {
                await ref.read(onboardingStatusProvider.notifier).reset();
                if (context.mounted) {
                  KaToast.show(context, message: l10n.ob4DevResetDone);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
