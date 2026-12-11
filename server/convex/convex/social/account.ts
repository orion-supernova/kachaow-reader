/**
 * Account-level actions: linking a second sign-in provider, and deleting
 * the account (App Store 5.1.1(v), GDPR, KVKK).
 *
 * Deletion starts in one mutation that makes the account disappear for
 * everyone at once (deletedAt set, sessions and refresh tokens revoked,
 * activity removed, username held 30 days then freed), then a scheduled
 * mutation walks every table by index in small batches, rescheduling itself
 * until nothing is left, and finally removes the users row.
 */
import { getAuthUserId } from '@convex-dev/auth/server';
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import type { Id } from '../_generated/dataModel';
import { action, internalMutation, internalQuery, type MutationCtx } from '../_generated/server';
import { IdTokenError, revokeAppleAuthorization, verifyIdToken } from '../lib/social/idTokens';
import { deletePostsBy, leaveAllClubs } from '../clubs/clubs';
import { fail, USERNAME_HOLD_MS } from './helpers';

const BATCH = 100;

// ---- Linking ----

export const linkProvider = action({
  args: {
    provider: v.union(v.literal('apple'), v.literal('google')),
    idToken: v.string(),
    nonce: v.optional(v.string()),
  },
  handler: async (ctx, { provider, idToken, nonce }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) fail('not_signed_in');
    let subject: string;
    try {
      subject = (await verifyIdToken(provider, idToken, nonce)).subject;
    } catch (e) {
      fail(e instanceof IdTokenError ? e.code : 'invalid_token');
    }
    await ctx.runMutation(internal.social.account.attachAccount, { userId, provider, subject });
    return null;
  },
});

export const attachAccount = internalMutation({
  args: { userId: v.id('users'), provider: v.string(), subject: v.string() },
  handler: async (ctx, { userId, provider, subject }) => {
    const user = await ctx.db.get(userId);
    if (!user || user.deletedAt !== undefined) fail('account_deleted');
    const existing = await ctx.db
      .query('authAccounts')
      .withIndex('providerAndAccountId', (q) => q.eq('provider', provider).eq('providerAccountId', subject))
      .unique();
    if (existing) {
      if (existing.userId === userId) return null;
      // That Apple ID / Google account already has its own Ka-Chaow account.
      fail('already_linked');
    }
    const mine = await ctx.db
      .query('authAccounts')
      .withIndex('userIdAndProvider', (q) => q.eq('userId', userId).eq('provider', provider))
      .first();
    if (mine) fail('already_linked');
    await ctx.db.insert('authAccounts', { userId, provider, providerAccountId: subject });
    return null;
  },
});

// ---- Deletion ----

export const appleSubjectOf = internalQuery({
  args: { userId: v.id('users') },
  handler: async (ctx, { userId }) => {
    const row = await ctx.db
      .query('authAccounts')
      .withIndex('userIdAndProvider', (q) => q.eq('userId', userId).eq('provider', 'apple'))
      .first();
    return row?.providerAccountId ?? null;
  },
});

/**
 * Deletes the caller's account and every piece of social data. When the
 * account uses Sign in with Apple the app passes a fresh authorization code
 * from a re-authorization, and the Apple grant is revoked. (Google sign-in
 * gives the server no token to revoke; the app disconnects on the device.)
 */
export const deleteAccount = action({
  args: { appleAuthorizationCode: v.optional(v.string()) },
  handler: async (ctx, { appleAuthorizationCode }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) fail('not_signed_in');
    let apple: string = 'not_linked';
    const subject = await ctx.runQuery(internal.social.account.appleSubjectOf, { userId });
    if (subject && appleAuthorizationCode) {
      apple = await revokeAppleAuthorization(appleAuthorizationCode, subject);
    } else if (subject) {
      apple = 'no_code';
    }
    await ctx.runMutation(internal.social.account.beginDeletion, { userId });
    return { apple };
  },
});

export const beginDeletion = internalMutation({
  args: { userId: v.id('users'), nowMs: v.optional(v.number()) },
  handler: async (ctx, { userId, nowMs }) => {
    const user = await ctx.db.get(userId);
    if (!user) return null;
    const now = nowMs ?? Date.now();
    if (user.deletedAt === undefined) {
      await ctx.db.patch(userId, {
        deletedAt: now,
        // Nothing personal stays on the row while the sweep runs.
        displayName: undefined,
        name: undefined,
        username: undefined,
        rcAppUserId: undefined,
        inviteCode: undefined,
        shareActivity: false,
      });
    }
    // Names are released after the hold, so nobody can take one over to
    // pose as the person who just left.
    const names = await ctx.db
      .query('usernames')
      .withIndex('by_userId', (q) => q.eq('userId', userId))
      .take(10);
    for (const n of names) {
      await ctx.db.patch(n._id, {
        userId: undefined,
        heldUntil: Math.max(n.heldUntil ?? 0, now + USERNAME_HOLD_MS),
      });
    }
    const activity = await ctx.db
      .query('activity')
      .withIndex('by_userId', (q) => q.eq('userId', userId))
      .unique();
    if (activity) await ctx.db.delete(activity._id);
    await ctx.scheduler.runAfter(0, internal.social.account.deleteBatch, { userId });
    return null;
  },
});

/** Deletes up to BATCH rows of one kind; true when it found any. */
async function step(ctx: MutationCtx, userId: Id<'users'>): Promise<boolean> {
  // Sessions first: no token keeps working while the rest goes.
  const sessions = await ctx.db
    .query('authSessions')
    .withIndex('userId', (q) => q.eq('userId', userId))
    .take(20);
  if (sessions.length) {
    for (const s of sessions) {
      const tokens = await ctx.db
        .query('authRefreshTokens')
        .withIndex('sessionId', (q) => q.eq('sessionId', s._id))
        .take(BATCH);
      for (const t of tokens) await ctx.db.delete(t._id);
      if (tokens.length < BATCH) await ctx.db.delete(s._id);
    }
    return true;
  }

  for (const index of ['by_userA_status', 'by_userB_status'] as const) {
    const field = index === 'by_userA_status' ? 'userA' : 'userB';
    const rows = await ctx.db
      .query('friendships')
      .withIndex(index, (q) => q.eq(field as never, userId as never))
      .take(BATCH);
    if (rows.length) {
      for (const r of rows) await ctx.db.delete(r._id);
      return true;
    }
  }

  for (const index of ['by_blocker', 'by_blocked'] as const) {
    const field = index === 'by_blocker' ? 'blocker' : 'blocked';
    const rows = await ctx.db
      .query('blocks')
      .withIndex(index, (q) => q.eq(field as never, userId as never))
      .take(BATCH);
    if (rows.length) {
      for (const r of rows) await ctx.db.delete(r._id);
      return true;
    }
  }

  // Book clubs: memberships go (ownership is handed over), then posts.
  if (await leaveAllClubs(ctx, userId, Date.now())) return true;
  if (await deletePostsBy(ctx, userId, Date.now())) return true;

  // Reports stay for review, without a link to the person who left.
  const filed = await ctx.db
    .query('reports')
    .withIndex('by_reporter', (q) => q.eq('reporter', userId))
    .take(BATCH);
  if (filed.length) {
    for (const r of filed) await ctx.db.patch(r._id, { reporter: undefined });
    return true;
  }
  const about = await ctx.db
    .query('reports')
    .withIndex('by_target', (q) => q.eq('target', userId))
    .take(BATCH);
  if (about.length) {
    for (const r of about) await ctx.db.patch(r._id, { target: undefined });
    return true;
  }

  const accounts = await ctx.db
    .query('authAccounts')
    .withIndex('userIdAndProvider', (q) => q.eq('userId', userId))
    .take(BATCH);
  if (accounts.length) {
    for (const a of accounts) {
      const codes = await ctx.db
        .query('authVerificationCodes')
        .withIndex('accountId', (q) => q.eq('accountId', a._id))
        .take(BATCH);
      for (const c of codes) await ctx.db.delete(c._id);
      await ctx.db.delete(a._id);
    }
    return true;
  }
  return false;
}

export const deleteBatch = internalMutation({
  args: { userId: v.id('users') },
  handler: async (ctx, { userId }) => {
    // A few steps per run keeps each transaction small on the shared box.
    for (let i = 0; i < 5; i++) {
      if (!(await step(ctx, userId))) {
        const user = await ctx.db.get(userId);
        if (user) await ctx.db.delete(userId);
        return { done: true };
      }
    }
    await ctx.scheduler.runAfter(250, internal.social.account.deleteBatch, { userId });
    return { done: false };
  },
});
