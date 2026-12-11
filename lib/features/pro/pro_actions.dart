import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/links/open_link.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_marks.dart' show KaMarkKind;
import '../../l10n/app_localizations.dart';
import 'pro_config.dart';
import 'pro_glyphs.dart';
import 'purchases_gateway.dart';
import '../../core/theme/ka_pigments.dart';

/// Runs [apply] for a typography choice (a font, page theme or preset).
/// A free choice, or any choice for a Pro user, applies at once. A Pro
/// choice for a free user opens the paywall for
/// [ProFeature.premiumTypography] instead, and applies only if the user
/// comes back with Pro.
void applyTypographyChoice(
  BuildContext context,
  WidgetRef ref, {
  required bool proChoice,
  required VoidCallback apply,
}) {
  if (!proChoice || canUseProFeature(ref, ProFeature.premiumTypography)) {
    apply();
    return;
  }
  ProPaywall.ensure(context, ref, ProFeature.premiumTypography).then((ok) {
    if (ok && context.mounted) apply();
  });
}

/// Opens [url]: legal pages in the in-app browser, store pages (manage
/// subscription) in the store app — see [openLink]. Returns false (after
/// telling the user) when nothing could open it.
Future<bool> openProLink(
  BuildContext context,
  String url, {
  UrlLaunch? launch,
}) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null && await openLink(uri, launch: launch);
  if (!ok && context.mounted) {
    KaToast.show(
      context,
      message: AppLocalizations.of(context)!.ob4LinkFailed,
      icon: context.icons.warning,
    );
  }
  return ok;
}

/// Where "Manage subscription" goes: the store's own page for the
/// subscription when RevenueCat knows it, else the platform's
/// subscription list (Play deep-links to the one product).
String manageSubscriptionUrl(ProEntitlement entitlement) {
  final known = entitlement.managementUrl;
  if (known != null && known.isNotEmpty) return known;
  final android = !kIsWeb && Platform.isAndroid;
  if (entitlement.store == ProStore.playStore || android) {
    return ProLinks.googleManage(entitlement.productId);
  }
  return ProLinks.appleManage;
}

/// The store's name for the trial / renewal fine print.
String storeSettingsName(AppLocalizations l10n) {
  if (!kIsWeb && Platform.isAndroid) return l10n.ob4StoreGoogle;
  if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
    return l10n.ob4StoreApple;
  }
  return l10n.ob4StoreGeneric;
}

/// Copy for a Pro feature: the paywall's headline when opened from it,
/// and its row in the benefit list.
class ProFeatureCopy {
  const ProFeatureCopy({
    required this.title,
    required this.body,
    required this.headline,
    required this.glyph,
    required this.hue,
    this.mark,
  });

  final String title;
  final String body;

  /// The paywall headline when the paywall opens from this feature.
  final String headline;
  final IconData glyph;
  final Color hue;

  /// One of the app's own marks, drawn in place of [glyph] wherever the
  /// feature shows (the recaps the assistant writes carry Ask's mark).
  final KaMarkKind? mark;
}

ProFeatureCopy proFeatureCopy(AppLocalizations l10n, ProFeature f) =>
    switch (f) {
      ProFeature.elevenLabsVoices => ProFeatureCopy(
        title: l10n.ob4BenefitElevenLabs,
        body: l10n.ob4BenefitElevenLabsBody,
        headline: l10n.ob4HeadlineElevenLabs,
        glyph: KaGlyphs.headphonesFill,
        hue: KaPigments.violet,
      ),
      ProFeature.annotationExport => ProFeatureCopy(
        title: l10n.ob4BenefitExport,
        body: l10n.ob4BenefitExportBody,
        headline: l10n.ob4HeadlineExport,
        glyph: KaGlyphs.highlighterFill,
        hue: KaPigments.ochre,
      ),
      ProFeature.advancedStats => ProFeatureCopy(
        title: l10n.ob4BenefitStats,
        body: l10n.ob4BenefitStatsBody,
        headline: l10n.ob4HeadlineStats,
        glyph: KaGlyphs.chartLineUpFill,
        hue: KaPigments.sea,
      ),
      ProFeature.premiumTypography => ProFeatureCopy(
        title: l10n.ob4BenefitType,
        body: l10n.ob4BenefitTypeBody,
        headline: l10n.ob4HeadlineType,
        glyph: KaGlyphs.textAaFill,
        hue: KaPigments.persimmon,
      ),
      ProFeature.unlimitedCollections => ProFeatureCopy(
        title: l10n.ob4BenefitCollections,
        body: l10n.ob4BenefitCollectionsBody(kFreeCollectionLimit),
        headline: l10n.ob4HeadlineCollections,
        glyph: KaGlyphs.foldersFill,
        hue: KaPigments.rose,
      ),
      ProFeature.recaps => ProFeatureCopy(
        title: l10n.recapBenefit,
        body: l10n.recapBenefitBody,
        headline: l10n.recapBenefitHeadline,
        glyph: KaGlyphs.bookOpenTextFill,
        mark: KaMarkKind.ask,
        hue: KaPigments.cornflower,
      ),
    };

/// The order benefits are listed in (the opening feature goes first).
/// Every gated [ProFeature] appears exactly once; the downloadable voices
/// are free and are not a benefit here.
const kProBenefitOrder = [
  ProFeature.elevenLabsVoices,
  ProFeature.annotationExport,
  ProFeature.advancedStats,
  ProFeature.premiumTypography,
  ProFeature.unlimitedCollections,
  ProFeature.recaps,
];

/// [kProBenefitOrder] as this platform lists it: recaps run only on iOS
/// (Apple Intelligence), so other platforms don't advertise them. The
/// lock-screen and notification player is free everywhere, so it isn't a
/// benefit at all.
List<ProFeature> proBenefitsHere() {
  final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  return [
    for (final f in kProBenefitOrder)
      if (f != ProFeature.recaps || ios) f,
  ];
}
