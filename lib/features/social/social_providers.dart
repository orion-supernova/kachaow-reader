import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../providers.dart';
import '../pro/pro_store.dart';
import 'social_api.dart';
import 'social_auth.dart';
import 'social_models.dart';

/// Social reads never auto-retry: a signed-out or offline answer is shown
/// calmly and the screens refresh on their own schedule.
Duration? _noRetry(int _, Object _) => null;

/// The signed-in person's profile; null when signed out.
final socialProfileProvider = FutureProvider<SocialProfile?>((ref) async {
  final auth = ref.watch(socialAuthProvider);
  if (!auth.signedIn) return null;
  final profile = await ref.read(socialApiProvider).me();
  if (profile != null) unawaited(_linkPurchasesOnce(ref, profile.userId));
  return profile;
}, retry: _noRetry);

String? _linkedFor;

/// Remembers this device's RevenueCat id on the account (once per session),
/// so the server can check Pro for the account later.
Future<void> _linkPurchasesOnce(Ref ref, String userId) async {
  if (_linkedFor == userId) return;
  try {
    final id = await ref.read(purchasesGatewayProvider).appUserId();
    if (id == null || id.isEmpty) return;
    await ref.read(socialApiProvider).linkPurchases(id);
    _linkedFor = userId;
  } catch (_) {
    // Next session tries again.
  }
}

final friendsProvider = FutureProvider<FriendsSnapshot?>((ref) async {
  final auth = ref.watch(socialAuthProvider);
  if (!auth.signedIn) return null;
  return ref.read(socialApiProvider).friends();
}, retry: _noRetry);

final activityFeedProvider = FutureProvider<ActivityFeed?>((ref) async {
  final auth = ref.watch(socialAuthProvider);
  if (!auth.signedIn) return null;
  return ref.read(socialApiProvider).feed();
}, retry: _noRetry);

/// Re-reads everything social (after a change, or pull to refresh).
void refreshSocial(WidgetRef ref) {
  ref.invalidate(socialProfileProvider);
  ref.invalidate(friendsProvider);
  ref.invalidate(activityFeedProvider);
}

/// On-device privacy choices that never need the server: books kept
/// private, and a stable id for this install (rate limits per device).
class SocialPrivacyStore {
  SocialPrivacyStore(this._prefs);

  final SharedPreferences _prefs;
  static const _privateBooksKey = 'social_private_books';
  static const _deviceIdKey = 'social_device_id';

  Set<String> get privateBooks =>
      (_prefs.getStringList(_privateBooksKey) ?? const []).toSet();

  bool isPrivate(String bookId) => privateBooks.contains(bookId);

  Future<void> setPrivate(String bookId, bool private) {
    final next = privateBooks;
    if (private) {
      next.add(bookId);
    } else {
      next.remove(bookId);
    }
    return _prefs.setStringList(_privateBooksKey, next.toList()..sort());
  }

  String get deviceId {
    final existing = _prefs.getString(_deviceIdKey);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    unawaited(_prefs.setString(_deviceIdKey, id));
    return id;
  }
}

final socialPrivacyProvider = Provider<SocialPrivacyStore>(
  (ref) => SocialPrivacyStore(ref.watch(sharedPrefsProvider)),
);
