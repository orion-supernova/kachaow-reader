import 'package:flutter/foundation.dart';

/// Typed views of what the social functions answer (see server/convex/
/// convex/social/*.ts). Parsing is lenient: a missing field gets a safe
/// default instead of crashing a screen.

String _s(Object? v, [String fallback = '']) => v is String ? v : fallback;
int _i(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
bool _b(Object? v, [bool fallback = false]) => v is bool ? v : fallback;
DateTime? _t(Object? v) =>
    v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
List<Map<String, Object?>> _list(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e.cast<String, Object?>(),
      ]
    : const [];

/// The signed-in person's own profile (`social/profile:me`).
@immutable
class SocialProfile {
  const SocialProfile({
    required this.userId,
    this.displayName,
    this.suggestedName,
    this.username,
    this.usernameChangeAt,
    this.heldUsername,
    this.heldUntil,
    this.shareActivity = true,
    this.ageConfirmed = false,
    this.setupComplete = false,
    this.inviteCode,
    this.providers = const [],
  });

  factory SocialProfile.fromJson(Map<String, Object?> j) {
    final held = j['heldUsername'];
    return SocialProfile(
      userId: _s(j['userId']),
      displayName: j['displayName'] as String?,
      suggestedName: j['suggestedName'] as String?,
      username: j['username'] as String?,
      usernameChangeAt: _t(j['usernameChangeAt']),
      heldUsername: held is Map ? held['username'] as String? : null,
      heldUntil: held is Map ? _t(held['heldUntil']) : null,
      shareActivity: _b(j['shareActivity'], true),
      ageConfirmed: _b(j['ageConfirmed']),
      setupComplete: _b(j['setupComplete']),
      inviteCode: j['inviteCode'] as String?,
      providers: [
        for (final p in (j['providers'] as List? ?? const []))
          if (p is String) p,
      ],
    );
  }

  final String userId;
  final String? displayName;

  /// What Apple / Google shared, to prefill setup.
  final String? suggestedName;
  final String? username;

  /// When the username may change again; null means now.
  final DateTime? usernameChangeAt;

  /// The previous username, held for this person for 30 days.
  final String? heldUsername;
  final DateTime? heldUntil;
  final bool shareActivity;
  final bool ageConfirmed;
  final bool setupComplete;
  final String? inviteCode;

  /// Linked sign-in providers: `apple`, `google`.
  final List<String> providers;

  String get name => displayName ?? username ?? '';
}

/// Someone as friends and requests show them.
@immutable
class SocialPerson {
  const SocialPerson({
    required this.userId,
    required this.displayName,
    required this.username,
  });

  factory SocialPerson.fromJson(Map<String, Object?> j) => SocialPerson(
    userId: _s(j['userId']),
    displayName: _s(j['displayName']),
    username: _s(j['username']),
  );

  final String userId;
  final String displayName;
  final String username;

  String get name => displayName.isNotEmpty ? displayName : username;

  @override
  bool operator ==(Object other) =>
      other is SocialPerson && other.userId == userId;

  @override
  int get hashCode => userId.hashCode;
}

@immutable
class FriendEntry {
  const FriendEntry({required this.person, this.muted = false});

  factory FriendEntry.fromJson(Map<String, Object?> j) =>
      FriendEntry(person: SocialPerson.fromJson(j), muted: _b(j['muted']));

  final SocialPerson person;
  final bool muted;
}

/// `social/friends:list`.
@immutable
class FriendsSnapshot {
  const FriendsSnapshot({
    this.friends = const [],
    this.incoming = const [],
    this.outgoing = const [],
    this.blocked = const [],
    this.friendCap = 200,
  });

  factory FriendsSnapshot.fromJson(Map<String, Object?> j) => FriendsSnapshot(
    friends: [for (final f in _list(j['friends'])) FriendEntry.fromJson(f)],
    incoming: [for (final f in _list(j['incoming'])) SocialPerson.fromJson(f)],
    outgoing: [for (final f in _list(j['outgoing'])) SocialPerson.fromJson(f)],
    blocked: [for (final f in _list(j['blocked'])) SocialPerson.fromJson(f)],
    friendCap: _i(j['friendCap'], 200),
  );

  final List<FriendEntry> friends;
  final List<SocialPerson> incoming;
  final List<SocialPerson> outgoing;
  final List<SocialPerson> blocked;
  final int friendCap;
}

/// What a lookup (by handle or invite code) found.
enum SocialRelation { none, friends, requested, incoming, self }

SocialRelation _relation(Object? v) => switch (v) {
  'friends' => SocialRelation.friends,
  'requested' => SocialRelation.requested,
  'incoming' => SocialRelation.incoming,
  'self' => SocialRelation.self,
  _ => SocialRelation.none,
};

@immutable
class FoundPerson {
  const FoundPerson({required this.person, required this.relation});

  factory FoundPerson.fromJson(Map<String, Object?> j) => FoundPerson(
    person: SocialPerson.fromJson(j),
    relation: _relation(j['relation']),
  );

  final SocialPerson person;
  final SocialRelation relation;
}

enum ActivityState { reading, listening }

/// One friend's line in the Friends tab.
@immutable
class FeedItem {
  const FeedItem({
    required this.friend,
    required this.state,
    required this.bookTitle,
    required this.bookAuthor,
    required this.live,
    required this.lastBeatAt,
    required this.minutes,
    this.finished = false,
  });

  factory FeedItem.fromJson(Map<String, Object?> j) => FeedItem(
    friend: SocialPerson.fromJson(
      (j['friend'] as Map? ?? const {}).cast<String, Object?>(),
    ),
    state: j['state'] == 'listening'
        ? ActivityState.listening
        : ActivityState.reading,
    bookTitle: _s(j['bookTitle']),
    bookAuthor: _s(j['bookAuthor']),
    live: _b(j['live']),
    lastBeatAt: _t(j['lastBeatAt']) ?? DateTime.now(),
    minutes: _i(j['minutes'], 1),
    finished: _b(j['finished']),
  );

  final SocialPerson friend;
  final ActivityState state;
  final String bookTitle;
  final String bookAuthor;
  final bool live;
  final DateTime lastBeatAt;
  final int minutes;
  final bool finished;
}

@immutable
class ActivityFeed {
  const ActivityFeed({this.now = const [], this.earlier = const []});

  factory ActivityFeed.fromJson(Map<String, Object?> j) => ActivityFeed(
    now: [for (final f in _list(j['now'])) FeedItem.fromJson(f)],
    earlier: [for (final f in _list(j['earlier'])) FeedItem.fromJson(f)],
  );

  final List<FeedItem> now;
  final List<FeedItem> earlier;

  bool get isEmpty => now.isEmpty && earlier.isEmpty;
}

/// The live username hint.
enum UsernameStatus { available, yours, taken, invalid }

@immutable
class UsernameAvailability {
  const UsernameAvailability(this.status, {this.reason});

  factory UsernameAvailability.fromJson(Map<String, Object?> j) =>
      UsernameAvailability(switch (j['status']) {
        'available' => UsernameStatus.available,
        'yours' => UsernameStatus.yours,
        'taken' => UsernameStatus.taken,
        _ => UsernameStatus.invalid,
      }, reason: j['reason'] as String?);

  final UsernameStatus status;

  /// For [UsernameStatus.invalid]: the rule it breaks (see username_rules).
  final String? reason;

  bool get canClaim =>
      status == UsernameStatus.available || status == UsernameStatus.yours;
}

enum ReportReason { name, spam, harassment, impersonation, other }
