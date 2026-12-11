import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> make(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(p)],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a confirmed Pro reader starts as Pro before the store answers', () async {
    final c = await make({kProLastKnownKey: true});
    expect(c.read(proStatusProvider), isTrue);
  });

  test('fresh install starts free; store result is remembered', () async {
    final c = await make({});
    expect(c.read(proStatusProvider), isFalse);
    c.read(proStatusProvider.notifier).set(true);
    final c2 = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
      ],
    );
    addTearDown(c2.dispose);
    expect(c2.read(proStatusProvider), isTrue);
    c2.read(proStatusProvider.notifier).set(false);
    expect(
      (await SharedPreferences.getInstance()).getBool(kProLastKnownKey),
      isFalse,
    );
  });
}
