import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';

/// What Ask may do for this reader:
///
///  * free: 5 questions a day, on the device's own models only;
///  * pro: no daily limit on the device's own models (fair use);
///  * ultra: also the cloud fallback, for devices without a model.
enum AskTier {
  free,
  pro,
  ultra;

  bool get unlimited => this != free;
  bool get cloud => this == ultra;
}

/// The reader's Ask tier, from the store-confirmed Pro/Ultra tier. Pro is
/// also checked directly so a fresh purchase unlocks Ask at once.
final askTierProvider = Provider<AskTier>((ref) {
  final tier = ref.watch(proTierProvider);
  if (tier.isUltra) return AskTier.ultra;
  if (tier.isPro || ref.watch(proStatusProvider)) return AskTier.pro;
  return AskTier.free;
});
