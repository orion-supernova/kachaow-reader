/**
 * Friend activity: "Elif is reading Kürk Mantolu Madonna right now".
 *
 * While a book is open the app sends a heartbeat every ~2 minutes (never per
 * word). Each beat overwrites the person's single `activity` row, so the
 * table stays one row per person however much anyone reads. Closing the
 * book marks the row ended ("Read 25 min"); 24 h after the last beat the
 * nightly sweep removes it, and the feed already hides it.
 *
 * Only accepted friends ever see a row, never strangers, and never someone
 * who has sharing off, a muted friend, or anyone blocked either way.
 */
import { v } from 'convex/values';

import type { Doc } from '../_generated/dataModel';
import { mutation, query, type MutationCtx } from '../_generated/server';
import {
  ACTIVITY_LIVE_MS,
  ACTIVITY_TTL_MS,
  blockedEitherWay,
  currentUser,
  fail,
  FRIEND_CAP,
  friendshipsOf,
  liveUser,
  mutedBy,
  otherSide,
  publicProfile,
  requireUser,
} from './helpers';

/** Beats closer together than this are acknowledged without a write. */
export const MIN_BEAT_GAP_MS = 45 * 1000;
/** A gap longer than this starts a new session (new "started at"). */
export const SESSION_GAP_MS = 15 * 60 * 1000;

const state = v.union(v.literal('reading'), v.literal('listening'));

function clip(s: string, max: number): string {
  const clean = s.replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim();
  const chars = [...clean];
  return chars.length > max ? chars.slice(0, max - 1).join('') + '…' : clean;
}

async function rowOf(ctx: MutationCtx, user: Doc<'users'>) {
  return ctx.db
    .query('activity')
    .withIndex('by_userId', (q) => q.eq('userId', user._id))
    .unique();
}

/**
 * "I'm reading this now." Upserts the caller's one row. Does nothing (and
 * removes any row) while sharing is off.
 */
export const beat = mutation({
  args: {
    state,
    bookTitle: v.string(),
    bookAuthor: v.string(),
    coverHash: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const user = await requireUser(ctx);
    const row = await rowOf(ctx, user);
    if (user.shareActivity === false || user.ageConfirmedAt === undefined) {
      if (row) await ctx.db.delete(row._id);
      return { shared: false };
    }
    const bookTitle = clip(args.bookTitle, 200);
    if (!bookTitle) fail('invalid_argument', { field: 'bookTitle' });
    const bookAuthor = clip(args.bookAuthor, 120);
    const coverHash = args.coverHash && /^[a-f0-9]{8,64}$/.test(args.coverHash) ? args.coverHash : undefined;
    const now = Date.now();

    const sameSession =
      row !== null &&
      row.endedAt === undefined &&
      row.bookTitle === bookTitle &&
      now - row.lastBeatAt < SESSION_GAP_MS;
    if (sameSession && row.state === args.state && now - row.lastBeatAt < MIN_BEAT_GAP_MS) {
      return { shared: true };
    }
    const next = {
      state: args.state,
      bookTitle,
      bookAuthor,
      coverHash,
      startedAt: sameSession ? row.startedAt : now,
      lastBeatAt: now,
      endedAt: undefined,
      finished: undefined,
    };
    if (row) await ctx.db.patch(row._id, next);
    else await ctx.db.insert('activity', { userId: user._id, ...next });
    return { shared: true };
  },
});

/** The book was closed: the entry moves to "Earlier today". */
export const end = mutation({
  args: { finished: v.optional(v.boolean()) },
  handler: async (ctx, { finished }) => {
    const user = await requireUser(ctx);
    const row = await rowOf(ctx, user);
    if (!row || row.endedAt !== undefined) return null;
    const now = Date.now();
    await ctx.db.patch(row._id, { endedAt: now, lastBeatAt: now, finished: finished || undefined });
    return null;
  },
});

/** Removes the caller's entry at once (private session, a private book, sharing off). */
export const clear = mutation({
  args: {},
  handler: async (ctx) => {
    const user = await requireUser(ctx);
    const row = await rowOf(ctx, user);
    if (row) await ctx.db.delete(row._id);
    return null;
  },
});

/**
 * The Friends tab: what accepted, unmuted friends who share activity are
 * reading. `now` entries are live sessions; `earlier` ones ended or went
 * quiet within the last 24 hours.
 */
export const feed = query({
  args: {},
  handler: async (ctx) => {
    const me = await currentUser(ctx);
    if (!me) return null;
    const now = Date.now();
    const items = [];
    for (const f of await friendshipsOf(ctx, me._id, 'accepted', FRIEND_CAP + 50)) {
      if (mutedBy(f, me._id)) continue;
      const friendId = otherSide(f, me._id);
      const row = await ctx.db
        .query('activity')
        .withIndex('by_userId', (q) => q.eq('userId', friendId))
        .unique();
      if (!row || now - row.lastBeatAt > ACTIVITY_TTL_MS) continue;
      const friend = await liveUser(ctx, friendId);
      if (!friend || friend.shareActivity === false) continue;
      if (await blockedEitherWay(ctx, me._id, friendId)) continue;
      const live = row.endedAt === undefined && now - row.lastBeatAt <= ACTIVITY_LIVE_MS;
      items.push({
        friend: publicProfile(friend),
        state: row.state,
        bookTitle: row.bookTitle,
        bookAuthor: row.bookAuthor,
        coverHash: row.coverHash ?? null,
        live,
        startedAt: row.startedAt,
        lastBeatAt: row.lastBeatAt,
        /** Minutes in the session (shown for "Earlier": "Read 25 min"). */
        minutes: Math.max(1, Math.round(((row.endedAt ?? row.lastBeatAt) - row.startedAt) / 60000)),
        finished: row.finished === true,
      });
    }
    items.sort((a, b) => b.lastBeatAt - a.lastBeatAt);
    return {
      now: items.filter((i) => i.live),
      earlier: items.filter((i) => !i.live),
      serverTime: now,
    };
  },
});
