/**
 * Friends: both sides must accept. Added by invite link / QR code (a
 * random, resettable code) or by exact @username, never by browsing.
 * Remove and mute are silent; block hides you from them entirely (they
 * can't find or add you and are not told). Reports are kept for review.
 */
import { v } from 'convex/values';

import type { Doc, Id } from '../_generated/dataModel';
import { mutation, query, type MutationCtx, type QueryCtx } from '../_generated/server';
import { normalizeUsername } from '../lib/social/username';
import {
  blockedEitherWay,
  currentUser,
  deviceKey,
  fail,
  FRIEND_CAP,
  friendshipOf,
  friendshipsOf,
  hit,
  isBlocked,
  LIMITS,
  liveUser,
  mutedBy,
  otherSide,
  PENDING_OUT_CAP,
  publicProfile,
  requireSocialReady,
  requireUser,
  sortedPair,
  type PublicProfile,
} from './helpers';

type Relation = 'none' | 'friends' | 'requested' | 'incoming' | 'self';

async function relationOf(ctx: QueryCtx | MutationCtx, me: Id<'users'>, other: Id<'users'>): Promise<Relation> {
  if (me === other) return 'self';
  const f = await friendshipOf(ctx, me, other);
  if (!f) return 'none';
  if (f.status === 'accepted') return 'friends';
  return f.requestedBy === me ? 'requested' : 'incoming';
}

/** A person by handle, as a stranger may see them; null when blocked either way or missing. */
async function findVisible(
  ctx: QueryCtx | MutationCtx,
  me: Doc<'users'>,
  handle: string,
): Promise<Doc<'users'> | null> {
  const normalized = normalizeUsername(handle);
  const row = await ctx.db
    .query('usernames')
    .withIndex('by_normalized', (q) => q.eq('normalized', normalized))
    .unique();
  // Held names (old or deleted accounts) find nobody.
  if (!row || row.heldUntil !== undefined || !row.userId) return null;
  const user = await liveUser(ctx, row.userId);
  if (!user || !user.username || user.ageConfirmedAt === undefined) return null;
  if (await blockedEitherWay(ctx, me._id, user._id)) return null;
  return user;
}

async function byInviteCode(ctx: QueryCtx | MutationCtx, me: Doc<'users'> | null, code: string) {
  const clean = code.trim().toLowerCase();
  if (!/^[a-z0-9]{6,32}$/.test(clean)) return null;
  const user = await ctx.db
    .query('users')
    .withIndex('by_inviteCode', (q) => q.eq('inviteCode', clean))
    .unique();
  if (!user || user.deletedAt !== undefined || !user.username) return null;
  if (me && (await blockedEitherWay(ctx, me._id, user._id))) return null;
  return user;
}

/** Exact-handle lookup for "Add friend". Rate-limited; answers nothing for a blocked or unknown name. */
export const findByUsername = mutation({
  args: { username: v.string() },
  handler: async (ctx, { username }) => {
    const me = await requireUser(ctx);
    requireSocialReady(me);
    await hit(ctx, `search:user:${me._id}`, LIMITS.search);
    const user = await findVisible(ctx, me, username);
    if (!user) return null;
    return { ...publicProfile(user), relation: await relationOf(ctx, me._id, user._id) };
  },
});

/** Who an invite link belongs to (for the "Add Elif?" confirmation). */
export const previewInvite = query({
  args: { code: v.string() },
  handler: async (ctx, { code }) => {
    const me = await currentUser(ctx);
    const user = await byInviteCode(ctx, me, code);
    if (!user) return null;
    return {
      ...publicProfile(user),
      relation: me ? await relationOf(ctx, me._id, user._id) : ('none' as Relation),
    };
  },
});

async function acceptedCount(ctx: MutationCtx, id: Id<'users'>) {
  return (await friendshipsOf(ctx, id, 'accepted', FRIEND_CAP + 1)).length;
}

async function accept(ctx: MutationCtx, f: Doc<'friendships'>, me: Id<'users'>) {
  if ((await acceptedCount(ctx, me)) >= FRIEND_CAP) fail('friend_limit');
  if ((await acceptedCount(ctx, otherSide(f, me))) >= FRIEND_CAP) fail('their_friend_limit');
  await ctx.db.patch(f._id, { status: 'accepted', acceptedAt: Date.now() });
}

/**
 * Sends a friend request, by `username` or invite `code`. If they already
 * asked you, this accepts. Answers the resulting relation.
 */
export const sendRequest = mutation({
  args: { username: v.optional(v.string()), code: v.optional(v.string()), deviceId: v.optional(v.string()) },
  handler: async (ctx, { username, code, deviceId }): Promise<{ relation: Relation; friend: PublicProfile }> => {
    const me = await requireUser(ctx);
    requireSocialReady(me);
    if (!username && code) {
      // Invite redemptions, per account and per device. (A code that
      // matches nobody throws below, which rolls this back: invite codes
      // carry ~50 bits, so guessing is not the risk; bulk adding is.)
      const now = Date.now();
      await hit(ctx, `inviteRedeem:user:${me._id}`, LIMITS.inviteRedeem, now);
      const device = deviceKey(deviceId);
      if (device) await hit(ctx, `inviteRedeem:device:${device}`, LIMITS.inviteRedeem, now);
    }
    const target = username
      ? await findVisible(ctx, me, username)
      : code
        ? await byInviteCode(ctx, me, code)
        : null;
    // Blocked looks exactly like unknown.
    if (!target) fail('not_found');
    if (target._id === me._id) fail('not_allowed');

    const existing = await friendshipOf(ctx, me._id, target._id);
    if (existing?.status === 'accepted') return { relation: 'friends', friend: publicProfile(target) };
    if (existing && existing.requestedBy !== me._id) {
      await accept(ctx, existing, me._id);
      return { relation: 'friends', friend: publicProfile(target) };
    }
    if (existing) return { relation: 'requested', friend: publicProfile(target) };

    await hit(ctx, `friendRequest:user:${me._id}`, LIMITS.friendRequest);
    if ((await acceptedCount(ctx, me._id)) >= FRIEND_CAP) fail('friend_limit');
    const outgoing = (await friendshipsOf(ctx, me._id, 'pending', 200)).filter((f) => f.requestedBy === me._id);
    if (outgoing.length >= PENDING_OUT_CAP) fail('rate_limited');

    const [userA, userB] = sortedPair(me._id, target._id);
    await ctx.db.insert('friendships', {
      userA,
      userB,
      status: 'pending',
      requestedBy: me._id,
      createdAt: Date.now(),
    });
    return { relation: 'requested', friend: publicProfile(target) };
  },
});

/** Accept or decline a request someone sent you. Declining is silent. */
export const respond = mutation({
  args: { userId: v.id('users'), accept: v.boolean() },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const f = await friendshipOf(ctx, me._id, args.userId);
    if (!f || f.status !== 'pending' || f.requestedBy === me._id) fail('not_found');
    if (args.accept) {
      requireSocialReady(me);
      if (!(await liveUser(ctx, args.userId))) fail('not_found');
      await accept(ctx, f, me._id);
    } else {
      await ctx.db.delete(f._id);
    }
    return null;
  },
});

/** Unfriend, cancel a sent request, or decline: the row just goes. They are not told. */
export const remove = mutation({
  args: { userId: v.id('users') },
  handler: async (ctx, { userId }) => {
    const me = await requireUser(ctx);
    const f = await friendshipOf(ctx, me._id, userId);
    if (f) await ctx.db.delete(f._id);
    return null;
  },
});

/** Hide a friend's activity from your list. They are not told. */
export const setMuted = mutation({
  args: { userId: v.id('users'), muted: v.boolean() },
  handler: async (ctx, { userId, muted }) => {
    const me = await requireUser(ctx);
    const f = await friendshipOf(ctx, me._id, userId);
    if (!f || f.status !== 'accepted') fail('not_found');
    await ctx.db.patch(f._id, f.userA === me._id ? { mutedByA: muted } : { mutedByB: muted });
    return null;
  },
});

/** Block: ends any friendship or request, and they can no longer find or add you. */
export const block = mutation({
  args: { userId: v.id('users') },
  handler: async (ctx, { userId }) => {
    const me = await requireUser(ctx);
    if (userId === me._id) fail('not_allowed');
    if (!(await ctx.db.get(userId))) fail('not_found');
    const f = await friendshipOf(ctx, me._id, userId);
    if (f) await ctx.db.delete(f._id);
    if (!(await isBlocked(ctx, me._id, userId))) {
      await ctx.db.insert('blocks', { blocker: me._id, blocked: userId, createdAt: Date.now() });
    }
    return null;
  },
});

export const unblock = mutation({
  args: { userId: v.id('users') },
  handler: async (ctx, { userId }) => {
    const me = await requireUser(ctx);
    const rows = await ctx.db
      .query('blocks')
      .withIndex('by_pair', (q) => q.eq('blocker', me._id).eq('blocked', userId))
      .take(10);
    for (const r of rows) await ctx.db.delete(r._id);
    return null;
  },
});

/** Report a profile or a name (App Store rule 1.2). Optionally blocks too. */
export const report = mutation({
  args: {
    userId: v.id('users'),
    reason: v.union(
      v.literal('name'),
      v.literal('spam'),
      v.literal('harassment'),
      v.literal('impersonation'),
      v.literal('other'),
    ),
    details: v.optional(v.string()),
    alsoBlock: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    if (args.userId === me._id) fail('not_allowed');
    await hit(ctx, `report:user:${me._id}`, LIMITS.report);
    const target = await ctx.db.get(args.userId);
    if (!target) fail('not_found');
    await ctx.db.insert('reports', {
      reporter: me._id,
      target: target._id,
      targetUsername: target.username,
      targetDisplayName: target.displayName,
      reason: args.reason,
      details: args.details?.trim().slice(0, 1000) || undefined,
      createdAt: Date.now(),
    });
    if (args.alsoBlock) {
      const f = await friendshipOf(ctx, me._id, target._id);
      if (f) await ctx.db.delete(f._id);
      if (!(await isBlocked(ctx, me._id, target._id))) {
        await ctx.db.insert('blocks', { blocker: me._id, blocked: target._id, createdAt: Date.now() });
      }
    }
    return null;
  },
});

/** Friends, requests both ways and the people you blocked. */
export const list = query({
  args: {},
  handler: async (ctx) => {
    const me = await currentUser(ctx);
    if (!me) return null;
    const profileOf = async (id: Id<'users'>) => {
      const u = await liveUser(ctx, id);
      return u ? publicProfile(u) : null;
    };

    const friends: (PublicProfile & { muted: boolean; since: number })[] = [];
    for (const f of await friendshipsOf(ctx, me._id, 'accepted', FRIEND_CAP + 50)) {
      const p = await profileOf(otherSide(f, me._id));
      if (p) friends.push({ ...p, muted: mutedBy(f, me._id), since: f.acceptedAt ?? f.createdAt });
    }
    friends.sort((a, b) => a.displayName.localeCompare(b.displayName));

    const incoming: (PublicProfile & { requestedAt: number })[] = [];
    const outgoing: (PublicProfile & { requestedAt: number })[] = [];
    for (const f of await friendshipsOf(ctx, me._id, 'pending', 200)) {
      const p = await profileOf(otherSide(f, me._id));
      if (!p) continue;
      (f.requestedBy === me._id ? outgoing : incoming).push({ ...p, requestedAt: f.createdAt });
    }
    incoming.sort((a, b) => b.requestedAt - a.requestedAt);
    outgoing.sort((a, b) => b.requestedAt - a.requestedAt);

    const blocked: PublicProfile[] = [];
    const blocks = await ctx.db
      .query('blocks')
      .withIndex('by_blocker', (q) => q.eq('blocker', me._id))
      .take(500);
    for (const b of blocks) {
      const p = await profileOf(b.blocked);
      if (p) blocked.push(p);
    }

    return { friends, incoming, outgoing, blocked, friendCap: FRIEND_CAP };
  },
});
