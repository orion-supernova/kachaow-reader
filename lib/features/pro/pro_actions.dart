import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';
import 'pro_config.dart';
import 'pro_glyphs.dart';
import 'purchases_gateway.dart';

/// Opens [url] in the browser / store app. Returns false (after telling
/// the user) when nothing could open it.
Future<bool> openProLink(BuildContext context, String url) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    ok = false;
  }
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
  });

  final String title;
  final String body;

  /// The paywall headline when the paywall opens from this feature.
  final String headline;
  final IconData glyph;
  final Color hue;
}

ProFeatureCopy proFeatureCopy(AppLocalizations l10n, ProFeature f) =>
    switch (f) {
      ProFeature.advancedVoices => ProFeatureCopy(
        title: l10n.ob4BenefitAdvancedVoices,
        body: l10n.ob4BenefitAdvancedVoicesBody,
        headline: l10n.ob4HeadlineAdvancedVoices,
        glyph: KaGlyphs.waveformFill,
        hue: const Color(0xFF8C60C8),
      ),
      ProFeature.elevenLabsVoices => ProFeatureCopy(
        title: l10n.ob4BenefitElevenLabs,
        body: l10n.ob4BenefitElevenLabsBody,
        headline: l10n.ob4HeadlineElevenLabs,
        glyph: KaGlyphs.headphonesFill,
        hue: const Color(0xFF4A79CF),
      ),
      ProFeature.annotationExport => ProFeatureCopy(
        title: l10n.ob4BenefitExport,
        body: l10n.ob4BenefitExportBody,
        headline: l10n.ob4HeadlineExport,
        glyph: KaGlyphs.highlighterFill,
        hue: const Color(0xFFC49230),
      ),
      ProFeature.advancedStats => ProFeatureCopy(
        title: l10n.ob4BenefitStats,
        body: l10n.ob4BenefitStatsBody,
        headline: l10n.ob4HeadlineStats,
        glyph: KaGlyphs.chartLineUpFill,
        hue: const Color(0xFF3B9878),
      ),
      ProFeature.premiumTypography => ProFeatureCopy(
        title: l10n.ob4BenefitType,
        body: l10n.ob4BenefitTypeBody,
        headline: l10n.ob4HeadlineType,
        glyph: KaGlyphs.textAaFill,
        hue: const Color(0xFFE0703F),
      ),
      ProFeature.unlimitedCollections => ProFeatureCopy(
        title: l10n.ob4BenefitCollections,
        body: l10n.ob4BenefitCollectionsBody(kFreeCollectionLimit),
        headline: l10n.ob4HeadlineCollections,
        glyph: KaGlyphs.foldersFill,
        hue: const Color(0xFFD2577E),
      ),
      ProFeature.liveActivity => ProFeatureCopy(
        title: l10n.ob4BenefitLive,
        body: l10n.ob4BenefitLiveBody,
        headline: l10n.ob4HeadlineLive,
        glyph: KaGlyphs.speakerHighFill,
        hue: const Color(0xFF7A828D),
      ),
    };

/// The order benefits are listed in (the opening feature goes first).
const kProBenefitOrder = [
  ProFeature.advancedVoices,
  ProFeature.elevenLabsVoices,
  ProFeature.annotationExport,
  ProFeature.advancedStats,
  ProFeature.premiumTypography,
  ProFeature.unlimitedCollections,
  ProFeature.liveActivity,
];
