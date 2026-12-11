import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device/install_identity.dart';
import 'social_auth.dart';
import 'social_models.dart';

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

/// Every social call the app makes, typed. Paths match the server modules
/// in server/convex/convex/social/.
class SocialApi {
  SocialApi(this._auth, {this.deviceId});

  final SocialAuthController _auth;

  /// This install's id (per-device rate limits on the server).
  final Future<String?> Function()? deviceId;

  Future<String?> _deviceId() async {
    try {
      return await deviceId?.call();
    } catch (_) {
      return null;
    }
  }

  Future<Object?> _q(String path, [Map<String, Object?> args = const {}]) =>
      _auth.authed((c, t) => c.query(path, args, t));
  Future<Object?> _m(String path, [Map<String, Object?> args = const {}]) =>
      _auth.authed((c, t) => c.mutation(path, args, t));
  Future<Object?> _a(String path, [Map<String, Object?> args = const {}]) =>
      _auth.authed((c, t) => c.action(path, args, t));

  // ---- Profile ----

  Future<SocialProfile?> me() async {
    final v = await _q('social/profile:me');
    return v is Map ? SocialProfile.fromJson(_map(v)) : null;
  }

  Future<UsernameAvailability> checkUsername(
    String username, {
    String? deviceId,
  }) async => UsernameAvailability.fromJson(
    _map(
      await _m('social/profile:checkUsername', {
        'username': username,
        'deviceId': ?deviceId,
      }),
    ),
  );

  Future<List<String>> suggestUsernames(String displayName) async {
    final v = await _m('social/profile:suggestUsernames', {
      'displayName': displayName,
    });
    return [
      for (final s in (v as List? ?? const []))
        if (s is String) s,
    ];
  }

  Future<String> claimUsername(String username) async =>
      (_map(
            await _m('social/profile:claimUsername', {'username': username}),
          )['username']
          as String?) ??
      username;

  Future<void> completeSetup({
    required String displayName,
    required String username,
    required bool shareActivity,
  }) => _m('social/profile:completeSetup', {
    'displayName': displayName,
    'username': username,
    'shareActivity': shareActivity,
    'confirmAge': true,
  });

  Future<void> setDisplayName(String name) =>
      _m('social/profile:setDisplayName', {'displayName': name});

  Future<void> setShareActivity(bool on) =>
      _m('social/profile:setShareActivity', {'shareActivity': on});

  Future<void> linkPurchases(String rcAppUserId) =>
      _m('social/profile:linkPurchases', {'rcAppUserId': rcAppUserId});

  Future<String?> resetInviteCode() async =>
      _map(await _m('social/profile:resetInviteCode'))['inviteCode'] as String?;

  // ---- Friends ----

  Future<FriendsSnapshot?> friends() async {
    final v = await _q('social/friends:list');
    return v is Map ? FriendsSnapshot.fromJson(_map(v)) : null;
  }

  Future<FoundPerson?> findByUsername(String username) async {
    final v = await _m('social/friends:findByUsername', {'username': username});
    return v is Map ? FoundPerson.fromJson(_map(v)) : null;
  }

  Future<FoundPerson?> previewInvite(String code) async {
    final v = await _q('social/friends:previewInvite', {'code': code});
    return v is Map ? FoundPerson.fromJson(_map(v)) : null;
  }

  /// Sends a request (by handle or invite code). Answers the new relation.
  Future<SocialRelation> sendRequest({String? username, String? code}) async {
    final v = _map(
      await _m('social/friends:sendRequest', {
        'username': ?username,
        'code': ?code,
        if (code != null) 'deviceId': ?await _deviceId(),
      }),
    );
    return v['relation'] == 'friends'
        ? SocialRelation.friends
        : SocialRelation.requested;
  }

  Future<void> respond(String userId, {required bool accept}) =>
      _m('social/friends:respond', {'userId': userId, 'accept': accept});

  Future<void> remove(String userId) =>
      _m('social/friends:remove', {'userId': userId});

  Future<void> setMuted(String userId, bool muted) =>
      _m('social/friends:setMuted', {'userId': userId, 'muted': muted});

  Future<void> block(String userId) =>
      _m('social/friends:block', {'userId': userId});

  Future<void> unblock(String userId) =>
      _m('social/friends:unblock', {'userId': userId});

  Future<void> report(
    String userId,
    ReportReason reason, {
    String? details,
    bool alsoBlock = false,
  }) => _m('social/friends:report', {
    'userId': userId,
    'reason': reason.name,
    if (details != null && details.trim().isNotEmpty) 'details': details,
    'alsoBlock': alsoBlock,
  });

  // ---- Activity ----

  Future<ActivityFeed?> feed() async {
    final v = await _q('social/activity:feed');
    return v is Map ? ActivityFeed.fromJson(_map(v)) : null;
  }

  Future<void> beat({
    required ActivityState state,
    required String title,
    required String author,
  }) => _m('social/activity:beat', {
    'state': state.name,
    'bookTitle': title,
    'bookAuthor': author,
  });

  Future<void> endActivity({bool finished = false}) =>
      _m('social/activity:end', {'finished': finished});

  Future<void> clearActivity() => _m('social/activity:clear');

  // ---- Account ----

  Future<void> linkProvider(ProviderCredential c) => _a(
    'social/account:linkProvider',
    {'provider': c.provider, 'idToken': c.idToken, 'nonce': ?c.nonce},
  );

  Future<void> deleteAccount({String? appleAuthorizationCode}) => _a(
    'social/account:deleteAccount',
    {'appleAuthorizationCode': ?appleAuthorizationCode},
  );
}

final socialApiProvider = Provider<SocialApi>(
  (ref) => SocialApi(
    ref.read(socialAuthProvider.notifier),
    deviceId: () => ref.read(installIdentityProvider).id(),
  ),
);
