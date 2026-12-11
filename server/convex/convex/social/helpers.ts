/**
 * Shared pieces of the social functions: who is calling, typed errors the
 * app can show, friendship pairs and rate limits.
 */
import { getAuthUserId } from '@convex-dev/auth/server';
import { ConvexError } from 'convex/values';

import type { Doc, Id } from '../_generated/dataModel';
import type { MutationCtx, QueryCtx } from '../_generated/server';

/**
 * Error codes the app maps to friendly copy. Thrown as
 * `ConvexError({code})`, which reaches the client as `errorData`.
 */
export type SocialErrorCode =
  | 'not_signed_in'
  | 'account_deleted'
  | 'age_not_confirmed'
  | 'invalid_username'
  | 'username_taken'
  | 'username_cooldown'
  | 'not_found'
  | 'not_allowed'
  | 'friend_limit'
  | 'their_friend_limit'
  | 'rate_limited'
  | 'invalid_argument'
  | 'not_configured'
  | 'invalid_token'
  | 'already_linked'
  // Book clubs
  | 'club_full'
  | 'club_limit'
  | 'removed_from_club'
  | 'no_book'
  | 'moderator_limit'
  | 'text_not_allowed';

export function fail(code: SocialErrorCode, extra: Record<string, string | number> = {}): never {
  throw new ConvexError({ code, ...extra });
}

/** The caller's live (not deleted) user row, or a `not_signed_in` error. */
export async function requireUser(ctx: QueryCtx | MutationCtx): Promise<Doc<'users'>> {
  const id = await getAuthUserId(ctx);
  if (!id) fail('not_signed_in');
  const user = await ctx.db.get(id);
  if (!user) fail('not_signed_in');
  if (user.deletedAt !== undefined) fail('account_deleted');
  return user;
}

/** Like [requireUser] but answers null for signed-out callers (queries that render a calm empty state). */
export async function currentUser(ctx: QueryCtx | MutationCtx): Promise<Doc<'users'> | null> {
  const id = await getAuthUserId(ctx);
  if (!id) return null;
  const user = await ctx.db.get(id);
  if (!user || user.deletedAt !== undefined) return null;
  return user;
}

/** A live user by id (deleted or missing → null). */
export async function liveUser(ctx: QueryCtx | MutationCtx, id: Id<'users'>): Promise<Doc<'users'> | null> {
  const user = await ctx.db.get(id);
  if (!user || user.deletedAt !== undefined) return null;
  return user;
}

/** Social features need a confirmed age (16+) and a username. */
export function requireSocialReady(user: Doc<'users'>): void {
  if (user.ageConfirmedAt === undefined) fail('age_not_confirmed');
  if (!user.username) fail('invalid_username');
}

// ---- Friendship pairs ----

export function sortedPair(a: Id<'users'>, b: Id<'users'>): [Id<'users'>, Id<'users'>] {
  return a < b ? [a, b] : [b, a];
}

export async function friendshipOf(
  ctx: QueryCtx | MutationCtx,
  a: Id<'users'>,
  b: Id<'users'>,
): Promise<Doc<'friendships'> | null> {
  const [userA, userB] = sortedPair(a, b);
  return ctx.db
    .query('friendships')
    .withIndex('by_pair', (q) => q.eq('userA', userA).eq('userB', userB))
    .unique();
}

/** The other side of a friendship row. */
export function otherSide(f: Doc<'friendships'>, me: Id<'users'>): Id<'users'> {
  return f.userA === me ? f.userB : f.userA;
}

/** Whether [me] muted the other side of [f]. */
export function mutedBy(f: Doc<'friendships'>, me: Id<'users'>): boolean {
  return (f.userA === me ? f.mutedByA : f.mutedByB) === true;
}

/** All of a user's friendship rows with [status], from both index sides. */
export async function friendshipsOf(
  ctx: QueryCtx | MutationCtx,
  me: Id<'users'>,
  status: 'pending' | 'accepted',
  limit = 500,
): Promise<Doc<'friendships'>[]> {
  const asA = await ctx.db
    .query('friendships')
    .withIndex('by_userA_status', (q) => q.eq('userA', me).eq('status', status))
    .take(limit);
  const asB = await ctx.db
    .query('friendships')
    .withIndex('by_userB_status', (q) => q.eq('userB', me).eq('status', status))
    .take(limit);
  return [...asA, ...asB];
}

export async function isBlocked(
  ctx: QueryCtx | MutationCtx,
  blocker: Id<'users'>,
  blocked: Id<'users'>,
): Promise<boolean> {
  const row = await ctx.db
    .query('blocks')
    .withIndex('by_pair', (q) => q.eq('blocker', blocker).eq('blocked', blocked))
    .first();
  return row !== null;
}

/** Either side blocked the other. */
export async function blockedEitherWay(
  ctx: QueryCtx | MutationCtx,
  a: Id<'users'>,
  b: Id<'users'>,
): Promise<boolean> {
  return (await isBlocked(ctx, a, b)) || (await isBlocked(ctx, b, a));
}

// ---- Rate limits ----

export interface Limit {
  /** Requests allowed per window. */
  max: number;
  windowMs: number;
}

/**
 * Fixed-window counter in `rateLimits`. Records the attempt and throws
 * `rate_limited` (with `retryAfterMs`) once [limit] is spent. Runs inside
 * the calling mutation, so it is exact under concurrency.
 */
export async function hit(
  ctx: MutationCtx,
  key: string,
  limit: Limit,
  now = Date.now(),
): Promise<void> {
  const row = await ctx.db
    .query('rateLimits')
    .withIndex('by_key', (q) => q.eq('key', key))
    .unique();
  if (!row || now - row.windowStart >= limit.windowMs) {
    if (row) await ctx.db.patch(row._id, { windowStart: now, count: 1, updatedAt: now });
    else await ctx.db.insert('rateLimits', { key, windowStart: now, count: 1, updatedAt: now });
    return;
  }
  if (row.count >= limit.max) {
    fail('rate_limited', { retryAfterMs: row.windowStart + limit.windowMs - now });
  }
  await ctx.db.patch(row._id, { count: row.count + 1, updatedAt: now });
}

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

/** Abuse limits, per account (and per device where the app sends an id). */
export const LIMITS = {
  /** Live availability while typing (debounced ~300 ms in the app). */
  usernameCheck: { max: 40, windowMs: MINUTE },
  usernameCheckDaily: { max: 600, windowMs: DAY },
  /** Exact-handle lookups when adding a friend. */
  search: { max: 30, windowMs: HOUR },
  friendRequest: { max: 30, windowMs: DAY },
  report: { max: 20, windowMs: DAY },
  inviteReset: { max: 10, windowMs: DAY },
  inviteResetHourly: { max: 3, windowMs: HOUR },
  /** Friend requests sent through an invite code / QR, per account and per device. */
  inviteRedeem: { max: 20, windowMs: DAY },
  /** New accounts per device (install id the app sends with sign-in). */
  signUpDevice: { max: 3, windowMs: DAY },
  /**
   * New accounts across the whole server per hour. Function calls reach
   * Convex without the client's IP, so this global ceiling stands in for a
   * per-IP limit: it caps a scripted sign-up flood without touching
   * everyday traffic.
   */
  signUpGlobal: { max: 120, windowMs: HOUR },

  // ---- Book clubs (free for every signed-in reader; these keep it cheap and calm) ----
  /** New clubs per person. */
  clubCreate: { max: 3, windowMs: DAY },
  /** Joins through a link, QR code or typed code, per person and per device. */
  clubJoin: { max: 20, windowMs: DAY },
  /** Posts per person in one club. */
  clubPost: { max: 30, windowMs: HOUR },
  /** Posts per person across all clubs. */
  clubPostDaily: { max: 200, windowMs: DAY },
  /** Renames, book changes, role changes and removals per person. */
  clubManage: { max: 60, windowMs: DAY },
  /** Invite page opens per IP (the page is public). */
  clubLanding: { max: 60, windowMs: HOUR },
} as const satisfies Record<string, Limit>;

/** A device id as the app sends it (random UUID), trimmed for use in a key. */
export function deviceKey(deviceId: string | undefined): string | null {
  const id = (deviceId ?? '').trim();
  return /^[\x21-\x7e]{8,128}$/.test(id) ? id.slice(0, 64) : null;
}

export const FRIEND_CAP = 200;
/** Outgoing requests that may wait at once. */
export const PENDING_OUT_CAP = 50;
export const PENDING_TTL_MS = 30 * DAY;
export const USERNAME_COOLDOWN_MS = 30 * DAY;
export const USERNAME_HOLD_MS = 30 * DAY;
export const ACTIVITY_TTL_MS = DAY;
/** A session counts as "now" while beats keep arriving (beats every ~2 min). */
export const ACTIVITY_LIVE_MS = 6 * MINUTE;

/** A random, URL-safe invite code (10 chars, ~60 bits). */
export function newInviteCode(): string {
  const alphabet = 'abcdefghijkmnpqrstuvwxyz23456789';
  const bytes = new Uint8Array(10);
  crypto.getRandomValues(bytes);
  return [...bytes].map((b) => alphabet[b % alphabet.length]).join('');
}

/** What friends and requests show about a person. Never an id of a stranger's provider account. */
export interface PublicProfile {
  userId: Id<'users'>;
  displayName: string;
  username: string;
}

export function publicProfile(user: Doc<'users'>): PublicProfile {
  return {
    userId: user._id,
    displayName: user.displayName ?? user.username ?? '',
    username: user.username ?? '',
  };
}

export function cleanDisplayName(input: string): string {
  // Collapse whitespace and drop control characters; emoji are welcome.
  return input.replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim();
}

/** 1–40 characters (counted as user-perceived code points). */
export function validDisplayName(name: string): boolean {
  const n = [...name].length;
  return n >= 1 && n <= 40;
}
