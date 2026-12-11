import { authTables } from '@convex-dev/auth/server';
import { defineSchema, defineTable } from 'convex/server';
import { v } from 'convex/values';

/**
 * Tables, grouped by feature: Studio Voices (tts), then accounts and
 * social (friends + friend activity). Cloud sync will add its own group.
 *
 * House rules (this instance shares a small server with other apps):
 *  - every lookup goes through an index, never a full-table filter;
 *  - one row per user per table where possible (upsert, don't append);
 *  - every table that can grow has a retention rule in `maintenance.ts`;
 *  - relations use `v.id('table')`; deleting a parent deletes its children
 *    in the same mutation (Convex has no ON DELETE CASCADE).
 */
export default defineSchema({
  // ---- Studio Voices (tts) ----

  /**
   * Monthly credit meter and per-minute window, one row per quota key: the
   * purchase behind Pro (`sub:<RevenueCat id>` / `purchase:<RevenueCat id>`),
   * or `user:<app user id>` when none was found (see lib/tts/quota.ts).
   */
  ttsMeters: defineTable({
    key: v.string(),
    /** Plan and tier seen on the last request (alerts, support). */
    plan: v.union(v.literal('subscription'), v.literal('lifetime')),
    tier: v.union(v.literal('pro'), v.literal('ultra')),
    /** Calendar month (UTC) the counter belongs to, `YYYY-MM`. */
    period: v.string(),
    /** Units used in [period] (1 per Standard character, 2 Premium; 900 = 1 credit). */
    units: v.number(),
    /** Start of the current one-minute window (ms since epoch). */
    windowStart: v.number(),
    /** Requests started in that window. */
    windowCount: v.number(),
    updatedAt: v.number(),
  })
    .index('by_key', ['key'])
    .index('by_updatedAt', ['updatedAt']),

  /**
   * LEGACY (per-install character meter, before purchase keys). No longer
   * written; `maintenance.sweep` empties it. Drop from the schema once empty.
   */
  ttsUsage: defineTable({
    /** RevenueCat app user id. */
    appUserId: v.string(),
    /** Calendar month (UTC) the counter belongs to, `YYYY-MM`. */
    period: v.string(),
    /** Characters used in [period]. */
    chars: v.number(),
    /** Start of the current one-minute window (ms since epoch). */
    windowStart: v.number(),
    /** Requests started in that window. */
    windowCount: v.number(),
    updatedAt: v.number(),
  })
    .index('by_appUserId', ['appUserId'])
    // Lets the nightly sweep find idle rows without a table scan.
    .index('by_updatedAt', ['updatedAt']),

  /** Remembered RevenueCat entitlement answers (see lib/tts/entitlement.ts). */
  entitlementCache: defineTable({
    appUserId: v.string(),
    active: v.boolean(),
    /** ISO time the entitlement lapses; null for lifetime or inactive. */
    expiresAt: v.union(v.string(), v.null()),
    /** Unset on rows written before plans existed (treated as stale). */
    plan: v.optional(v.union(v.literal('subscription'), v.literal('lifetime'), v.null())),
    purchaseKey: v.optional(v.union(v.string(), v.null())),
    tier: v.optional(v.union(v.literal('pro'), v.literal('ultra'), v.null())),
    checkedAt: v.number(),
  })
    .index('by_appUserId', ['appUserId'])
    .index('by_checkedAt', ['checkedAt']),

  /**
   * Installs using a purchase's server features (soft device limit, see
   * lib/tts/devices.ts). Never the raw install id: a hash salted with the
   * purchase key. Deleted at `pruneAt` (30 days after last use / removal).
   */
  proDevices: defineTable({
    purchaseKey: v.string(),
    deviceHash: v.string(),
    /** Short model name the app sent ("iPhone16,1"). */
    name: v.string(),
    status: v.union(v.literal('active'), v.literal('removed'), v.literal('rejected')),
    firstSeenAt: v.number(),
    lastSeenAt: v.number(),
    removedAt: v.optional(v.number()),
    pruneAt: v.number(),
  })
    .index('by_purchaseKey_deviceHash', ['purchaseKey', 'deviceHash'])
    .index('by_pruneAt', ['pruneAt']),

  /** Cloud Ask questions per quota key per month (convex/cloud/asks.ts). */
  askMeters: defineTable({
    key: v.string(),
    period: v.string(),
    used: v.number(),
    updatedAt: v.number(),
  })
    .index('by_key', ['key'])
    .index('by_updatedAt', ['updatedAt']),

  /** Last time each abuse alert fired (one per kind and key per day). */
  abuseAlerts: defineTable({
    /** `<kind>:<hash prefix of the quota key>`. */
    alertKey: v.string(),
    sentAt: v.number(),
  })
    .index('by_alertKey', ['alertKey'])
    .index('by_sentAt', ['sentAt']),
  // ---- Accounts (Convex Auth) ----
  // The library's tables, with `users` widened by our profile fields and the
  // session tables given an expiry index for the nightly sweep. Sign-in is
  // native Apple / Google only (see auth.ts); no email or phone is stored.
  ...authTables,

  users: defineTable({
    // Convex Auth's own optional fields (kept so the library can write them).
    name: v.optional(v.string()),
    image: v.optional(v.string()),
    email: v.optional(v.string()),
    emailVerificationTime: v.optional(v.number()),
    phone: v.optional(v.string()),
    phoneVerificationTime: v.optional(v.number()),
    isAnonymous: v.optional(v.boolean()),

    /** 1–40 characters, emoji allowed, not unique. Unset until profile setup. */
    displayName: v.optional(v.string()),
    /** Live username (display form); the claim lives in `usernames`. */
    username: v.optional(v.string()),
    /** Last time the username changed (not the first claim): 30-day rule. */
    usernameChangedAt: v.optional(v.number()),
    /** RevenueCat app user id of the device that signed in last (server Pro checks later). */
    rcAppUserId: v.optional(v.string()),
    /** Friends see what this person reads now. Default on, chosen visibly at setup. */
    shareActivity: v.optional(v.boolean()),
    /** When the person confirmed they are 16 or older (social age gate). */
    ageConfirmedAt: v.optional(v.number()),
    /** Random code behind the invite link and QR code; can be reset. */
    inviteCode: v.optional(v.string()),
    createdAt: v.optional(v.number()),
    /** Set the moment deletion starts: the account is gone for everyone from then on. */
    deletedAt: v.optional(v.number()),
  })
    .index('email', ['email'])
    .index('phone', ['phone'])
    .index('by_rcAppUserId', ['rcAppUserId'])
    .index('by_inviteCode', ['inviteCode']),

  authSessions: defineTable({
    userId: v.id('users'),
    expirationTime: v.number(),
  })
    .index('userId', ['userId'])
    .index('by_expirationTime', ['expirationTime']),

  authRefreshTokens: defineTable({
    sessionId: v.id('authSessions'),
    expirationTime: v.number(),
    firstUsedTime: v.optional(v.number()),
    parentRefreshTokenId: v.optional(v.id('authRefreshTokens')),
  })
    .index('sessionId', ['sessionId'])
    .index('sessionIdAndParentRefreshTokenId', ['sessionId', 'parentRefreshTokenId'])
    .index('by_expirationTime', ['expirationTime']),

  // ---- Social ----

  /**
   * Username claims. One live row per user (heldUntil unset) and at most one
   * held row: an old name, kept 30 days so nobody can grab it to impersonate
   * its owner (who may take it back), or a deleted account's name.
   */
  usernames: defineTable({
    /** Unique key (lower-cased, Turkish I folded). */
    normalized: v.string(),
    /** As typed (case kept). */
    display: v.string(),
    /** Owner; unset once the owner's account is deleted (held until freed). */
    userId: v.optional(v.id('users')),
    heldUntil: v.optional(v.number()),
  })
    .index('by_normalized', ['normalized'])
    .index('by_userId', ['userId'])
    .index('by_heldUntil', ['heldUntil']),

  /** One row per pair; userA < userB (string order) so the pair is unique. */
  friendships: defineTable({
    userA: v.id('users'),
    userB: v.id('users'),
    status: v.union(v.literal('pending'), v.literal('accepted')),
    requestedBy: v.id('users'),
    createdAt: v.number(),
    acceptedAt: v.optional(v.number()),
    /** Muted by that side: their activity is hidden from them; nobody is told. */
    mutedByA: v.optional(v.boolean()),
    mutedByB: v.optional(v.boolean()),
  })
    .index('by_pair', ['userA', 'userB'])
    .index('by_userA_status', ['userA', 'status'])
    .index('by_userB_status', ['userB', 'status'])
    .index('by_status_createdAt', ['status', 'createdAt']),

  blocks: defineTable({
    blocker: v.id('users'),
    blocked: v.id('users'),
    createdAt: v.number(),
  })
    .index('by_blocker', ['blocker'])
    .index('by_blocked', ['blocked'])
    .index('by_pair', ['blocker', 'blocked']),

  /** One row per user, overwritten by every heartbeat; gone 24 h after the last. */
  activity: defineTable({
    userId: v.id('users'),
    state: v.union(v.literal('reading'), v.literal('listening')),
    bookTitle: v.string(),
    bookAuthor: v.string(),
    coverHash: v.optional(v.string()),
    startedAt: v.number(),
    lastBeatAt: v.number(),
    /** Set when the book was closed: the entry moves to "Earlier today". */
    endedAt: v.optional(v.number()),
    /** Whether the session reached the end of the book. */
    finished: v.optional(v.boolean()),
  })
    .index('by_userId', ['userId'])
    .index('by_lastBeatAt', ['lastBeatAt']),

  reports: defineTable({
    /** Unset once the reporter deletes their account. */
    reporter: v.optional(v.id('users')),
    target: v.optional(v.id('users')),
    /** The handle and name as they were when reported (names can change). */
    targetUsername: v.optional(v.string()),
    targetDisplayName: v.optional(v.string()),
    reason: v.union(
      v.literal('name'),
      v.literal('spam'),
      v.literal('harassment'),
      v.literal('impersonation'),
      v.literal('other'),
      // Book clubs: a post that gives away what happens later, or is off topic.
      v.literal('spoiler'),
      v.literal('offTopic'),
    ),
    details: v.optional(v.string()),
    /** Book clubs: the club (and post) reported. */
    clubId: v.optional(v.id('clubs')),
    postId: v.optional(v.id('clubPosts')),
    /** The post's text or the club's name as reported (posts can be deleted later). */
    excerpt: v.optional(v.string()),
    createdAt: v.number(),
    resolvedAt: v.optional(v.number()),
  })
    .index('by_target', ['target'])
    .index('by_reporter', ['reporter'])
    .index('by_resolvedAt', ['resolvedAt']),

  /** Fixed-window counters for abuse limits (username checks, searches, requests). */
  rateLimits: defineTable({
    /** `<bucket>:<subject>`, e.g. `usernameCheck:user:<id>`. */
    key: v.string(),
    windowStart: v.number(),
    count: v.number(),
    updatedAt: v.number(),
  })
    .index('by_key', ['key'])
    .index('by_updatedAt', ['updatedAt']),

  // ---- Book clubs (convex/clubs/, docs/book-clubs.md) ----

  /**
   * A small private group reading one book together. Found only through
   * its invite link or code: there is no directory and no search.
   */
  clubs: defineTable({
    /** 1–40 characters. */
    name: v.string(),
    emoji: v.optional(v.string()),
    ownerId: v.id('users'),
    /** Random, resettable: the link, QR code and typed code all carry it. */
    inviteCode: v.string(),
    /**
     * The current book: metadata only. Every member reads their own copy;
     * no book file ever goes through the server.
     */
    book: v.optional(
      v.object({
        title: v.string(),
        author: v.string(),
        language: v.optional(v.string()),
        /** `starter:<id>` | `gutenberg:<n>` | `wikisource:<page>` | `isbn:<n>`. */
        source: v.optional(v.string()),
        /** Which book posts and progress belong to (changes with the book). */
        key: v.string(),
        startedAt: v.number(),
      }),
    ),
    /** Earlier club books, newest last (at most 20 kept). */
    pastBooks: v.array(v.object({ title: v.string(), author: v.string(), endedAt: v.number() })),
    /** Active members, owner included. */
    memberCount: v.number(),
    createdAt: v.number(),
    /** Soft delete: gone for everyone at once, rows purged right after. */
    deletedAt: v.optional(v.number()),
  })
    .index('by_inviteCode', ['inviteCode'])
    .index('by_ownerId', ['ownerId'])
    .index('by_deletedAt', ['deletedAt']),

  clubMembers: defineTable({
    clubId: v.id('clubs'),
    userId: v.id('users'),
    role: v.union(v.literal('owner'), v.literal('moderator'), v.literal('member')),
    status: v.union(v.literal('active'), v.literal('removed')),
    /** 0–100 in the club's current book (unset: not started). */
    progressPct: v.optional(v.number()),
    /** Others see "Reading" without a number. */
    progressHidden: v.boolean(),
    progressAt: v.optional(v.number()),
    /** Finished the current book: no posts are hidden from them. */
    finishedAt: v.optional(v.number()),
    /** For the unread count: posts newer than this are new. */
    lastReadAt: v.optional(v.number()),
    /** For a removed member: the invite code they can't rejoin with. */
    removedCode: v.optional(v.string()),
    joinedAt: v.number(),
  })
    .index('by_club_status', ['clubId', 'status'])
    .index('by_user_status', ['userId', 'status'])
    .index('by_club_user', ['clubId', 'userId']),

  /** A discussion post, pinned to a place in the club book (the spoiler key). */
  clubPosts: defineTable({
    clubId: v.id('clubs'),
    /** Unset after the writer deletes their account. */
    authorId: v.optional(v.id('users')),
    /** The club book this post belongs to (`clubs.book.key`). */
    bookKey: v.string(),
    parentId: v.optional(v.id('clubPosts')),
    /** Up to 1,000 characters; emptied when the post is removed. */
    body: v.string(),
    /** Up to 280 characters quoted from the book. */
    quote: v.optional(v.string()),
    /** 0–100: the writer's place, or the parent's if that is later. */
    positionPct: v.number(),
    chapterIndex: v.optional(v.number()),
    chapterTitle: v.optional(v.string()),
    /** Removed but kept as a marker because others replied to it. */
    removedAt: v.optional(v.number()),
    removedByModerator: v.optional(v.boolean()),
    createdAt: v.number(),
  })
    .index('by_club_book_position', ['clubId', 'bookKey', 'positionPct'])
    .index('by_club_createdAt', ['clubId', 'createdAt'])
    .index('by_parent', ['parentId'])
    .index('by_authorId', ['authorId']),

  // ---- Issue reports ("Report an issue"; convex/reports/, lib/reports/) ----

  /**
   * A tester's report: their description, the app's redacted diagnostic
   * log and up to three screenshots. No account and no personal data: the
   * device is a hash of the install id, `meta` is version, OS, model,
   * locale, theme, reading mode and plan. Read with scripts/reports.sh.
   */
  issueReports: defineTable({
    /** The app's id for the report (a retried send is stored once). */
    reportId: v.string(),
    /** sha256 of the hashed install id the app sends, first 16 hex chars. */
    deviceHash: v.string(),
    description: v.string(),
    meta: v.record(v.string(), v.string()),
    /** Small logs stay in the document; larger ones go to file storage. */
    logsInline: v.optional(v.string()),
    logsStorageId: v.optional(v.id('_storage')),
    logBytes: v.number(),
    /** JPEG / PNG screenshots in file storage (at most three). */
    screenshotIds: v.array(v.id('_storage')),
    createdAt: v.number(),
  })
    .index('by_reportId', ['reportId'])
    .index('by_createdAt', ['createdAt']),
});
