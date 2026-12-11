/**
 * The signed-in person's own profile: display name, @username, privacy
 * switches, the 16+ confirmation and the RevenueCat link.
 *
 * Username claims follow docs/next-steps.html#accounts: a normalized unique
 * table, one atomic claim mutation, a rate-limited availability check that
 * only ever answers available / taken / not allowed, a change at most every
 * 30 days, and the old name held for 30 days (its owner may take it back).
 */
import { v } from 'convex/values';

import type { Doc } from '../_generated/dataModel';
import { mutation, query, type MutationCtx, type QueryCtx } from '../_generated/server';
import { suggestionBases, validateUsername, type Availability } from '../lib/social/username';
import {
  cleanDisplayName,
  currentUser,
  fail,
  hit,
  LIMITS,
  newInviteCode,
  requireUser,
  USERNAME_COOLDOWN_MS,
  USERNAME_HOLD_MS,
  validDisplayName,
} from './helpers';

async function rowsOf(ctx: QueryCtx | MutationCtx, user: Doc<'users'>) {
  const rows = await ctx.db
    .query('usernames')
    .withIndex('by_userId', (q) => q.eq('userId', user._id))
    .take(10);
  return {
    live: rows.find((r) => r.heldUntil === undefined) ?? null,
    held: rows.filter((r) => r.heldUntil !== undefined),
  };
}

async function byNormalized(ctx: QueryCtx | MutationCtx, normalized: string) {
  return ctx.db
    .query('usernames')
    .withIndex('by_normalized', (q) => q.eq('normalized', normalized))
    .unique();
}

/** The caller's profile, or null when signed out. */
export const me = query({
  args: {},
  handler: async (ctx) => {
    const user = await currentUser(ctx);
    if (!user) return null;
    const { held } = await rowsOf(ctx, user);
    const now = Date.now();
    const providers = await ctx.db
      .query('authAccounts')
      .withIndex('userIdAndProvider', (q) => q.eq('userId', user._id))
      .take(5);
    return {
      userId: user._id,
      displayName: user.displayName ?? null,
      /** Name the provider shared, to prefill setup. */
      suggestedName: user.name ?? null,
      username: user.username ?? null,
      /** The earliest time the username may change again (null: any time). */
      usernameChangeAt:
        user.usernameChangedAt !== undefined && user.usernameChangedAt + USERNAME_COOLDOWN_MS > now
          ? user.usernameChangedAt + USERNAME_COOLDOWN_MS
          : null,
      /** The previous name, still held for its owner. */
      heldUsername: held[0] ? { username: held[0].display, heldUntil: held[0].heldUntil! } : null,
      shareActivity: user.shareActivity ?? true,
      ageConfirmed: user.ageConfirmedAt !== undefined,
      setupComplete: Boolean(user.displayName && user.username && user.ageConfirmedAt !== undefined),
      inviteCode: user.inviteCode ?? null,
      providers: providers.map((p) => p.provider),
    };
  },
});

/**
 * The claim itself: checks and writes in one transaction, so two people
 * tapping at the same moment can never both get a name.
 */
async function claim(ctx: MutationCtx, user: Doc<'users'>, input: string, now: number): Promise<string> {
  const valid = validateUsername(input);
  if (!valid.ok) fail('invalid_username', { reason: valid.reason });
  const { normalized, display } = valid;
  const { live, held } = await rowsOf(ctx, user);

  // Same name, maybe new capitals: free, no cooldown.
  if (live && live.normalized === normalized) {
    if (live.display !== display) await ctx.db.patch(live._id, { display });
    await ctx.db.patch(user._id, { username: display });
    return display;
  }

  const existing = await byNormalized(ctx, normalized);
  const reclaim = existing !== null && existing.userId === user._id && existing.heldUntil !== undefined;
  if (existing && !reclaim) fail('username_taken');

  if (live && !reclaim && user.usernameChangedAt !== undefined) {
    const allowedAt = user.usernameChangedAt + USERNAME_COOLDOWN_MS;
    if (now < allowedAt) fail('username_cooldown', { retryAt: allowedAt });
  }

  // At most one held name per person: the older one is freed.
  for (const h of held) if (!reclaim || h._id !== existing!._id) await ctx.db.delete(h._id);
  if (live) await ctx.db.patch(live._id, { heldUntil: now + USERNAME_HOLD_MS });

  if (reclaim) await ctx.db.patch(existing!._id, { heldUntil: undefined, display });
  else await ctx.db.insert('usernames', { normalized, display, userId: user._id });

  await ctx.db.patch(user._id, {
    username: display,
    // The first claim is free; changes (not take-backs) start the 30 days.
    ...(live && !reclaim ? { usernameChangedAt: now } : {}),
  });
  return display;
}

/** Live hint while typing. Rate-limited per account and per device. */
export const checkUsername = mutation({
  args: { username: v.string(), deviceId: v.optional(v.string()) },
  handler: async (ctx, { username, deviceId }): Promise<Availability> => {
    const user = await requireUser(ctx);
    const now = Date.now();
    await hit(ctx, `usernameCheck:user:${user._id}`, LIMITS.usernameCheck, now);
    await hit(ctx, `usernameCheckDaily:user:${user._id}`, LIMITS.usernameCheckDaily, now);
    if (deviceId) {
      await hit(ctx, `usernameCheck:device:${deviceId.slice(0, 64)}`, LIMITS.usernameCheck, now);
    }
    const valid = validateUsername(username);
    if (!valid.ok) return { status: 'invalid', reason: valid.reason };
    const row = await byNormalized(ctx, valid.normalized);
    if (!row) return { status: 'available', normalized: valid.normalized };
    if (row.userId === user._id) {
      return row.heldUntil === undefined
        ? { status: 'yours', normalized: valid.normalized }
        : { status: 'available', normalized: valid.normalized };
    }
    return { status: 'taken', normalized: valid.normalized };
  },
});

/** Free handles for a display name, for one-tap sign-up. */
export const suggestUsernames = mutation({
  args: { displayName: v.string(), deviceId: v.optional(v.string()) },
  handler: async (ctx, { displayName }) => {
    const user = await requireUser(ctx);
    const now = Date.now();
    await hit(ctx, `usernameCheck:user:${user._id}`, LIMITS.usernameCheck, now);
    const free: string[] = [];
    for (const candidate of suggestionBases(displayName || user.name || '', now)) {
      const row = await byNormalized(ctx, candidate);
      if (!row || (row.userId === user._id && row.heldUntil !== undefined)) free.push(candidate);
      if (free.length === 3) break;
    }
    return free;
  },
});

export const claimUsername = mutation({
  args: { username: v.string() },
  handler: async (ctx, { username }) => {
    const user = await requireUser(ctx);
    return { username: await claim(ctx, user, username, Date.now()) };
  },
});

/**
 * Sign-up in one step: name, handle, the activity choice (shown on, as a
 * visible choice) and the 16+ confirmation. All or nothing.
 */
export const completeSetup = mutation({
  args: {
    displayName: v.string(),
    username: v.string(),
    shareActivity: v.boolean(),
    confirmAge: v.boolean(),
  },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx);
    if (!args.confirmAge) fail('age_not_confirmed');
    const displayName = cleanDisplayName(args.displayName);
    if (!validDisplayName(displayName)) fail('invalid_argument', { field: 'displayName' });
    const now = Date.now();
    const username = await claim(ctx, user, args.username, now);
    await ctx.db.patch(user._id, {
      displayName,
      shareActivity: args.shareActivity,
      ageConfirmedAt: user.ageConfirmedAt ?? now,
      inviteCode: user.inviteCode ?? newInviteCode(),
    });
    if (!args.shareActivity) await clearActivity(ctx, user);
    return { username };
  },
});

export const setDisplayName = mutation({
  args: { displayName: v.string() },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx);
    const displayName = cleanDisplayName(args.displayName);
    if (!validDisplayName(displayName)) fail('invalid_argument', { field: 'displayName' });
    await ctx.db.patch(user._id, { displayName });
    return { displayName };
  },
});

async function clearActivity(ctx: MutationCtx, user: Doc<'users'>) {
  const row = await ctx.db
    .query('activity')
    .withIndex('by_userId', (q) => q.eq('userId', user._id))
    .unique();
  if (row) await ctx.db.delete(row._id);
}

/** Turning sharing off also removes what friends could see right now. */
export const setShareActivity = mutation({
  args: { shareActivity: v.boolean() },
  handler: async (ctx, { shareActivity }) => {
    const user = await requireUser(ctx);
    await ctx.db.patch(user._id, { shareActivity });
    if (!shareActivity) await clearActivity(ctx, user);
    return { shareActivity };
  },
});

/**
 * Remembers the RevenueCat app user id of this device, so the server can
 * check Pro for the account later (cloud sync). The app calls it after
 * every sign-in and when the id changes.
 */
export const linkPurchases = mutation({
  args: { rcAppUserId: v.string() },
  handler: async (ctx, { rcAppUserId }) => {
    const user = await requireUser(ctx);
    const id = rcAppUserId.trim();
    if (!id || id.length > 200) fail('invalid_argument', { field: 'rcAppUserId' });
    if (user.rcAppUserId !== id) await ctx.db.patch(user._id, { rcAppUserId: id });
    return null;
  },
});

/** A new invite code: old links and QR codes stop working. */
export const resetInviteCode = mutation({
  args: {},
  handler: async (ctx) => {
    const user = await requireUser(ctx);
    const now = Date.now();
    await hit(ctx, `inviteResetHourly:user:${user._id}`, LIMITS.inviteResetHourly, now);
    await hit(ctx, `inviteReset:user:${user._id}`, LIMITS.inviteReset, now);
    const inviteCode = newInviteCode();
    await ctx.db.patch(user._id, { inviteCode });
    return { inviteCode };
  },
});
