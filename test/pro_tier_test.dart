import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/features/pro/purchases_gateway.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_purchases.dart';

void main() {
  test('the tier follows the entitlements', () {
    expect(const ProStoreState().tier, ProTier.free);
    expect(
      const ProStoreState(entitlement: FakePurchasesGateway.activeYearly).tier,
      ProTier.pro,
    );
    const ultra = ProEntitlement(
      active: true,
      ultra: true,
      productId: UltraProductIds.monthly,
    );
    expect(const ProStoreState(entitlement: ultra).tier, ProTier.ultra);
    expect(
      const ProStoreState(debugOverride: true).tier,
      ProTier.pro,
      reason: 'the developer switch means Pro',
    );
    expect(
      const ProStoreState(entitlement: ultra, debugOverride: false).tier,
      ProTier.free,
    );
  });

  test('the store mirrors the tier into proTierProvider, remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gateway = FakePurchasesGateway(
      entitlementAtStart: const ProEntitlement(active: true, ultra: true),
    );
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        purchasesGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(c.dispose);
    expect(c.read(proTierProvider), ProTier.free);
    await c.read(proStoreProvider.notifier).init();
    expect(c.read(proStatusProvider), isTrue);
    expect(c.read(proTierProvider), ProTier.ultra);

    // Next launch, before the store answers.
    final c2 = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(c2.dispose);
    expect(c2.read(proTierProvider), ProTier.ultra);
  });
}
