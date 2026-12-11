import 'package:flutter/foundation.dart';

import '../social/social_models.dart';

/// Typed views of what the club functions answer (server/convex/convex/
/// clubs/*.ts). Parsing is lenient, like the social models: a missing
/// field gets a safe default instead of crashing a screen.

String _s(Object? v, [String fallback = '']) => v is String ? v : fallback;
String? _sn(Object? v) => v is String && v.isNotEmpty ? v : null;
int _i(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
double? _d(Object? v) => v is num ? v.toDouble() : null;
bool _b(Object? v, [bool fallback = false]) => v is bool ? v : fallback;
DateTime? _t(Object? v) =>
    v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
Map<String, Object?> _m(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};
List<Map<String, Object?>> _list(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e.cast<String, Object?>(),
      ]
    : const [];

enum ClubRole { owner, moderator, member }

ClubRole _role(Object? v) => switch (v) {
  'owner' => ClubRole.owner,
  'moderator' => ClubRole.moderator,
  _ => ClubRole.member,
};

extension ClubRoleX on ClubRole {
  /// Owner and moderators rename, change the book, remove posts and members.
  bool get canManage => this == ClubRole.owner || this == ClubRole.moderator;
}

/// The club's book: metadata only. Every member reads their own copy.
@immutable
class ClubBook {
  const ClubBook({
    required this.title,
    required this.author,
    this.language,
    this.source,
    this.key = '',
  });

  factory ClubBook.fromJson(Map<String, Object?> j) => ClubBook(
    title: _s(j['title']),
    author: _s(j['author']),
    language: _sn(j['language']),
    source: _sn(j['source']),
    key: _s(j['key']),
  );

  final String title;
  final String author;

  /// ISO 639-1, when known.
  final String? language;

  /// Where a copy can be had: `starter:<id>`, `gutenberg:<n>`,
  /// `wikisource:<page>` or `isbn:<n>`.
  final String? source;

  /// Which club book posts and progress belong to (changes with the book).
  final String key;

  Map<String, Object?> toArgs() => {
    'title': title,
    'author': author,
    'language': ?language,
    'source': ?source,
  };
}

/// One line in "Your clubs" (`clubs/clubs:mine`).
@immutable
class ClubSummary {
  const ClubSummary({
    required this.id,
    required this.name,
    required this.role,
    this.emoji,
    this.memberCount = 1,
    this.book,
    this.progressPct,
    this.finished = false,
    this.unread = 0,
  });

  factory ClubSummary.fromJson(Map<String, Object?> j) => ClubSummary(
    id: _s(j['id']),
    name: _s(j['name']),
    emoji: _sn(j['emoji']),
    role: _role(j['role']),
    memberCount: _i(j['memberCount'], 1),
    book: j['book'] is Map ? ClubBook.fromJson(_m(j['book'])) : null,
    progressPct: _d(j['progressPct']),
    finished: _b(j['finished']),
    unread: _i(j['unread']),
  );

  final String id;
  final String name;
  final String? emoji;
  final ClubRole role;
  final int memberCount;
  final ClubBook? book;
  final double? progressPct;
  final bool finished;

  /// New posts you can safely read.
  final int unread;
}

@immutable
class ClubsSnapshot {
  const ClubsSnapshot({
    this.clubs = const [],
    this.clubCap = 10,
    this.memberCap = 30,
  });

  factory ClubsSnapshot.fromJson(Map<String, Object?> j) => ClubsSnapshot(
    clubs: [for (final c in _list(j['clubs'])) ClubSummary.fromJson(c)],
    clubCap: _i(j['clubCap'], 10),
    memberCap: _i(j['memberCap'], 30),
  );

  final List<ClubSummary> clubs;
  final int clubCap;
  final int memberCap;

  int get unread => clubs.fold(0, (sum, c) => sum + c.unread);
  bool get atCap => clubs.length >= clubCap;
}

/// The "Join this club?" card (`clubs/clubs:preview`).
@immutable
class ClubPreview {
  const ClubPreview({
    required this.clubId,
    required this.name,
    this.emoji,
    this.book,
    this.memberCount = 1,
    this.memberCap = 30,
    this.startedBy,
    this.member = false,
    this.removed = false,
    this.full = false,
  });

  factory ClubPreview.fromJson(Map<String, Object?> j) => ClubPreview(
    clubId: _s(j['clubId']),
    name: _s(j['name']),
    emoji: _sn(j['emoji']),
    book: j['book'] is Map ? ClubBook.fromJson(_m(j['book'])) : null,
    memberCount: _i(j['memberCount'], 1),
    memberCap: _i(j['memberCap'], 30),
    startedBy: _sn(j['startedBy']),
    member: _b(j['member']),
    removed: _b(j['removed']),
    full: _b(j['full']),
  );

  final String clubId;
  final String name;
  final String? emoji;
  final ClubBook? book;
  final int memberCount;
  final int memberCap;
  final String? startedBy;

  /// Already in it.
  final bool member;

  /// Removed by a moderator; this link no longer lets them back.
  final bool removed;
  final bool full;
}

@immutable
class ClubMember {
  const ClubMember({
    required this.person,
    required this.role,
    this.me = false,
    this.progressPct,
    this.progressHidden = false,
    this.finished = false,
  });

  factory ClubMember.fromJson(Map<String, Object?> j) => ClubMember(
    person: SocialPerson.fromJson(j),
    role: _role(j['role']),
    me: _b(j['me']),
    progressPct: _d(j['progressPct']),
    progressHidden: _b(j['progressHidden']),
    finished: _b(j['finished']),
  );

  final SocialPerson person;
  final ClubRole role;
  final bool me;

  /// Null when not started, or hidden from you.
  final double? progressPct;
  final bool progressHidden;
  final bool finished;
}

@immutable
class ClubPost {
  const ClubPost({
    required this.id,
    required this.body,
    required this.positionPct,
    required this.createdAt,
    this.parentId,
    this.author,
    this.mine = false,
    this.quote,
    this.chapterIndex,
    this.chapterTitle,
    this.removed = false,
    this.removedByModerator = false,
    this.ahead = false,
  });

  factory ClubPost.fromJson(Map<String, Object?> j) => ClubPost(
    id: _s(j['id']),
    parentId: _sn(j['parentId']),
    author: j['author'] is Map ? SocialPerson.fromJson(_m(j['author'])) : null,
    mine: _b(j['mine']),
    body: _s(j['body']),
    quote: _sn(j['quote']),
    positionPct: _d(j['positionPct']) ?? 0,
    chapterIndex: j['chapterIndex'] is num ? _i(j['chapterIndex']) : null,
    chapterTitle: _sn(j['chapterTitle']),
    createdAt: _t(j['createdAt']) ?? DateTime.now(),
    removed: _b(j['removed']),
    removedByModerator: _b(j['removedByModerator']),
    ahead: _b(j['ahead']),
  );

  final String id;
  final String? parentId;

  /// Null once the writer deleted their account.
  final SocialPerson? author;
  final bool mine;
  final String body;
  final String? quote;
  final double positionPct;
  final int? chapterIndex;
  final String? chapterTitle;
  final DateTime createdAt;
  final bool removed;
  final bool removedByModerator;

  /// Further on than you: shown only because you asked.
  final bool ahead;
}

/// Posts further on than the reader, as the server sends them: numbers,
/// never text (a chapter's title can spoil too).
@immutable
class AheadGroup {
  const AheadGroup({
    required this.fromPct,
    required this.toPct,
    required this.count,
    this.chapterIndex,
  });

  factory AheadGroup.fromJson(Map<String, Object?> j) => AheadGroup(
    chapterIndex: j['chapterIndex'] is num ? _i(j['chapterIndex']) : null,
    fromPct: _d(j['fromPct']) ?? 0,
    toPct: _d(j['toPct']) ?? 0,
    count: _i(j['count'], 1),
  );

  final int? chapterIndex;
  final double fromPct;
  final double toPct;
  final int count;
}

@immutable
class ClubInfo {
  const ClubInfo({
    required this.id,
    required this.name,
    required this.inviteCode,
    this.emoji,
    this.memberCount = 1,
    this.memberCap = 30,
    this.book,
    this.pastBooks = const [],
  });

  factory ClubInfo.fromJson(Map<String, Object?> j) => ClubInfo(
    id: _s(j['id']),
    name: _s(j['name']),
    emoji: _sn(j['emoji']),
    inviteCode: _s(j['inviteCode']),
    memberCount: _i(j['memberCount'], 1),
    memberCap: _i(j['memberCap'], 30),
    book: j['book'] is Map ? ClubBook.fromJson(_m(j['book'])) : null,
    pastBooks: [
      for (final b in _list(j['pastBooks'])) ClubBook.fromJson(b),
    ],
  );

  final String id;
  final String name;
  final String? emoji;
  final String inviteCode;
  final int memberCount;
  final int memberCap;
  final ClubBook? book;
  final List<ClubBook> pastBooks;
}

@immutable
class ClubMe {
  const ClubMe({
    required this.userId,
    required this.role,
    this.progressPct,
    this.progressHidden = false,
    this.finished = false,
  });

  factory ClubMe.fromJson(Map<String, Object?> j) => ClubMe(
    userId: _s(j['userId']),
    role: _role(j['role']),
    progressPct: _d(j['progressPct']),
    progressHidden: _b(j['progressHidden']),
    finished: _b(j['finished']),
  );

  final String userId;
  final ClubRole role;
  final double? progressPct;
  final bool progressHidden;
  final bool finished;
}

/// Everything the club page shows (`clubs/posts:page`).
@immutable
class ClubPage {
  const ClubPage({
    required this.club,
    required this.me,
    this.members = const [],
    this.posts = const [],
    this.ahead = const [],
    this.aheadTotal = 0,
    this.visibleUpTo = 0,
    this.blockedHidden = false,
  });

  factory ClubPage.fromJson(Map<String, Object?> j) => ClubPage(
    club: ClubInfo.fromJson(_m(j['club'])),
    me: ClubMe.fromJson(_m(j['me'])),
    members: [for (final m in _list(j['members'])) ClubMember.fromJson(m)],
    posts: [for (final p in _list(j['posts'])) ClubPost.fromJson(p)],
    ahead: [for (final a in _list(j['ahead'])) AheadGroup.fromJson(a)],
    aheadTotal: _i(j['aheadTotal']),
    visibleUpTo: _d(j['visibleUpTo']) ?? 0,
    blockedHidden: _b(j['blockedHidden']),
  );

  final ClubInfo club;
  final ClubMe me;
  final List<ClubMember> members;

  /// In reading order; replies point at their parent with [ClubPost.parentId].
  final List<ClubPost> posts;
  final List<AheadGroup> ahead;
  final int aheadTotal;
  final double visibleUpTo;
  final bool blockedHidden;
}

/// Why a post or club is reported (the server's `reports.reason`).
enum ClubReportReason { spoiler, offTopic, spam, harassment, other }

/// A top-level post and its replies, in reading order.
@immutable
class ClubThread {
  const ClubThread(this.post, this.replies);

  final ClubPost post;
  final List<ClubPost> replies;
}

/// Groups [posts] (already in reading order) into threads. A reply whose
/// parent isn't in the list stands on its own.
List<ClubThread> threadsOf(List<ClubPost> posts) {
  final ids = {for (final p in posts) p.id};
  final replies = <String, List<ClubPost>>{};
  final tops = <ClubPost>[];
  for (final p in posts) {
    final parent = p.parentId;
    if (parent != null && ids.contains(parent)) {
      (replies[parent] ??= []).add(p);
    } else {
      tops.add(p);
    }
  }
  return [for (final t in tops) ClubThread(t, replies[t.id] ?? const [])];
}
