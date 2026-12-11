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

/// The reader's Ask tier.
///
/// TODO(tiers): a free/pro/ultra tier provider is landing in
/// lib/features/pro. Point this adapter at it (ultra → [AskTier.ultra])
/// and delete the Pro fallback below. Until then there is no Ultra, so
/// the cloud fallback stays hidden in the app.
final askTierProvider = Provider<AskTier>(
  (ref) => ref.watch(proStatusProvider) ? AskTier.pro : AskTier.free,
);
