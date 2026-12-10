import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/legacy_key_cleanup.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store implements SecretStore {
  final deleted = <String>[];
  bool fail = false;

  @override
  Future<void> delete(String key) async {
    if (fail) throw StateError('locked');
    deleted.add(key);
  }
}

void main() {
  test(
    'the bring-your-own ElevenLabs key is deleted once on upgrade',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _Store();
      await purgeLegacyElevenLabsKey(prefs, store: store);
      expect(store.deleted, ['elevenlabs_api_key']);
      expect(prefs.getBool(kLegacyElevenLabsKeyPurgedPref), isTrue);
      await purgeLegacyElevenLabsKey(prefs, store: store);
      expect(store.deleted, hasLength(1), reason: 'only once');
    },
  );

  test('a locked keychain is retried on the next launch', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _Store()..fail = true;
    await purgeLegacyElevenLabsKey(prefs, store: store);
    expect(prefs.getBool(kLegacyElevenLabsKeyPurgedPref), isNull);
    store.fail = false;
    await purgeLegacyElevenLabsKey(prefs, store: store);
    expect(store.deleted, ['elevenlabs_api_key']);
  });
}
