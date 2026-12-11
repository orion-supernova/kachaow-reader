import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/device/install_identity.dart';
import '../social/social_auth.dart';
import 'club_models.dart';

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

/// Every book club call the app makes, typed. Paths match the server
/// modules in server/convex/convex/clubs/. Auth, token refresh and error
/// mapping are the social layer's ([SocialAuthController.authed]).
class ClubApi {
  ClubApi(this._auth, {this.deviceId});

  final SocialAuthController _auth;
  final Future<String?> Function()? deviceId;

  Future<Object?> _q(String path, [Map<String, Object?> args = const {}]) =>
      _auth.authed((c, t) => c.query(path, args, t));
  Future<Object?> _m(String path, [Map<String, Object?> args = const {}]) =>
      _auth.authed((c, t) => c.mutation(path, args, t));

  Future<String?> _deviceId() async {
    try {
      return await deviceId?.call();
    } catch (_) {
      return null;
    }
  }

  Future<ClubsSnapshot?> mine() async {
    final v = await _q('clubs/clubs:mine');
    return v is Map ? ClubsSnapshot.fromJson(_map(v)) : null;
  }

  Future<ClubPreview?> preview(String code) async {
    final v = await _q('clubs/clubs:preview', {'code': code});
    return v is Map ? ClubPreview.fromJson(_map(v)) : null;
  }

  /// The club page. [revealUpTo]: also send posts up to this position
  /// (the member chose to see further).
  Future<ClubPage?> page(String clubId, {double? revealUpTo}) async {
    final v = await _q('clubs/posts:page', {
      'clubId': clubId,
      'revealUpTo': ?revealUpTo,
    });
    return v is Map ? ClubPage.fromJson(_map(v)) : null;
  }

  /// Answers the new club's id and invite code.
  Future<({String clubId, String inviteCode})> create({
    required String name,
    ClubBook? book,
  }) async {
    final v = _map(
      await _m('clubs/clubs:create', {'name': name, 'book': ?book?.toArgs()}),
    );
    return (
      clubId: v['clubId'] as String? ?? '',
      inviteCode: v['inviteCode'] as String? ?? '',
    );
  }

  /// Answers the club's id.
  Future<String> join(String code) async {
    final v = _map(
      await _m('clubs/clubs:join', {
        'code': code,
        'deviceId': ?await _deviceId(),
      }),
    );
    return v['clubId'] as String? ?? '';
  }

  Future<void> leave(String clubId) =>
      _m('clubs/clubs:leave', {'clubId': clubId});

  Future<void> rename(String clubId, String name) =>
      _m('clubs/clubs:rename', {'clubId': clubId, 'name': name});

  Future<void> setBook(String clubId, ClubBook book) =>
      _m('clubs/clubs:setBook', {'clubId': clubId, 'book': book.toArgs()});

  Future<String?> resetInvite(String clubId) async =>
      _map(await _m('clubs/clubs:resetInvite', {'clubId': clubId}))['inviteCode']
          as String?;

  Future<void> setRole(String clubId, String userId, ClubRole role) =>
      _m('clubs/clubs:setRole', {
        'clubId': clubId,
        'userId': userId,
        'role': role == ClubRole.moderator ? 'moderator' : 'member',
      });

  Future<void> transferOwnership(String clubId, String userId) => _m(
    'clubs/clubs:transferOwnership',
    {'clubId': clubId, 'userId': userId},
  );

  Future<void> removeMember(String clubId, String userId) =>
      _m('clubs/clubs:removeMember', {'clubId': clubId, 'userId': userId});

  Future<void> deleteClub(String clubId) =>
      _m('clubs/clubs:deleteClub', {'clubId': clubId});

  Future<void> setProgress(
    String clubId,
    double pct, {
    bool finished = false,
  }) => _m('clubs/clubs:setProgress', {
    'clubId': clubId,
    'pct': pct,
    if (finished) 'finished': true,
  });

  Future<void> setProgressHidden(String clubId, bool hidden) => _m(
    'clubs/clubs:setProgressHidden',
    {'clubId': clubId, 'hidden': hidden},
  );

  Future<void> post({
    required String clubId,
    required String body,
    required double positionPct,
    int? chapterIndex,
    String? chapterTitle,
    String? parentId,
  }) => _m('clubs/posts:create', {
    'clubId': clubId,
    'body': body,
    'positionPct': positionPct,
    'chapterIndex': ?chapterIndex,
    'chapterTitle': ?chapterTitle,
    'parentId': ?parentId,
  });

  Future<void> removePost(String postId) =>
      _m('clubs/posts:remove', {'postId': postId});

  Future<void> markRead(String clubId) =>
      _m('clubs/posts:markRead', {'clubId': clubId});

  Future<void> report({
    required String clubId,
    String? postId,
    required ClubReportReason reason,
    String? details,
    bool alsoBlock = false,
  }) => _m('clubs/posts:report', {
    'clubId': clubId,
    'postId': ?postId,
    'reason': reason.name,
    if (details != null && details.trim().isNotEmpty) 'details': details,
    'alsoBlock': alsoBlock,
  });
}

final clubApiProvider = Provider<ClubApi>(
  (ref) => ClubApi(
    ref.read(socialAuthProvider.notifier),
    deviceId: () => ref.read(installIdentityProvider).id(),
  ),
);
