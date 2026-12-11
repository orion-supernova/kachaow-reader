/**
 * Book clubs: small private groups reading one book together
 * (docs/book-clubs.md). Free for every signed-in reader who passed the
 * 16+ gate and chose a username; the caps and rate limits in
 * `social/helpers.ts` and `./shared.ts` keep them cheap and calm.
 *
 * A club is found only through its invite code (link, QR code or typed):
 * there is no directory and no search. Joining never makes members
 * friends. The owner and moderators manage it; only the owner deletes it
 * or hands it over.
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import type { Doc, Id } from '../_generated/dataModel';
import { internalMutation, mutation, query, type MutationCtx, type QueryCtx } from '../_generated/server';
import { roundPct } from '../lib/clubs/spoilers';
import {
  BOOK_AUTHOR_MAX,
  BOOK_TITLE_MAX,
  bookKeyOf,
  cleanLine,
  cleanSource,
  clip,
  clubNameProblem,
} from '../lib/clubs/text';
import {
  currentUser,
  deviceKey,
  fail,
  hit,
  LIMITS,
  liveUser,
  newInviteCode,
  publicProfile,
  requireSocialReady,
  requireUser,
} from '../social/helpers';
import { unreadFor } from './posts';
import {
  activeMembers,
  blockedSet,
  CLUB_MEMBER_CAP,
  CLUBS_PER_PERSON,
  departMember,
  liveClub,
  membershipOf,
  MODERATOR_CAP,
  myActiveMemberships,
  PAST_BOOKS_KEPT,
  purgeStep,
  requireManager,
  requireMember,
  requireOwner,
  softDeleteClub,
} from './shared';

const bookArg = v.object({
  title: v.string(),
  author: v.string(),
  language: v.optional(v.string()),
  source: v.optional(v.string()),
});

function cleanName(input: string): string {
  const name = cleanLine(input);
  const problem = clubNameProblem(name);
  if (problem === 'not_allowed') fail('text_not_allowed');
  if (problem) fail('invalid_argument', { field: 'name', reason: problem });
  return name;
}

function cleanEmoji(input: string | undefined): string | undefined {
  if (!input) return undefined;
  const e = cleanLine(input);
  // One emoji (a few code points for flags, skin tones and joiners); no letters.
  if (!e || [...e].length > 8 || /[\p{L}\p{N}]/u.test(e)) return undefined;
  return e;
}

function cleanBook(book: { title: string; author: string; language?: string; source?: string }, now: number) {
  const title = clip(cleanLine(book.title), BOOK_TITLE_MAX);
  if (!title) fail('invalid_argument', { field: 'book' });
  const author = clip(cleanLine(book.author), BOOK_AUTHOR_MAX);
  const language = book.language && /^[a-z]{2,3}(-[A-Za-z0-9]{2,8})?$/.test(book.language) ? book.language : undefined;
  return {
    title,
    author,
    language,
    source: cleanSource(book.source),
    key: bookKeyOf(title, author, now),
    startedAt: now,
  };
}

/** A club code as typed: dashes, spaces and capitals are forgiven. */
export function normalizeCode(code: string): string | null {
  const clean = code.replace(/[\s-]/g, '').toLowerCase();
  return /^[a-z0-9]{6,32}$/.test(clean) ? clean : null;
}

async function clubByCode(ctx: QueryCtx | MutationCtx, code: string): Promise<Doc<'clubs'> | null> {
  const clean = normalizeCode(code);
  if (!clean) return null;
  const club = await ctx.db
    .query('clubs')
    .withIndex('by_inviteCode', (q) => q.eq('inviteCode', clean))
    .unique();
  return club && club.deletedAt === undefined ? club : null;
}

async function uniqueCode(ctx: MutationCtx): Promise<string> {
  for (let i = 0; i < 5; i++) {
    const code = newInviteCode();
    const taken = await ctx.db
      .query('clubs')
      .withIndex('by_inviteCode', (q) => q.eq('inviteCode', code))
      .first();
    if (!taken) return code;
  }
  fail('rate_limited');
}

/** Your clubs, newest activity first, with a count of new posts you can safely read. */
export const mine = query({
  args: {},
  handler: async (ctx) => {
    const me = await currentUser(ctx);
    if (!me) return null;
    const blocked = await blockedSet(ctx, me._id);
    const clubs = [];
    for (const m of await myActiveMemberships(ctx, me._id)) {
      const club = await ctx.db.get(m.clubId);
      if (!club || club.deletedAt !== undefined) continue;
      clubs.push({
        id: club._id,
        name: club.name,
        emoji: club.emoji ?? null,
        role: m.role,
        memberCount: club.memberCount,
        book: club.book
          ? {
              title: club.book.title,
              author: club.book.author,
              language: club.book.language ?? null,
              source: club.book.source ?? null,
              key: club.book.key,
            }
          : null,
        progressPct: m.progressPct ?? null,
        finished: m.finishedAt !== undefined,
        unread: await unreadFor(ctx, club, m, blocked),
        joinedAt: m.joinedAt,
      });
    }
    clubs.sort((a, b) => b.unread - a.unread || b.joinedAt - a.joinedAt);
    return { clubs, clubCap: CLUBS_PER_PERSON, memberCap: CLUB_MEMBER_CAP };
  },
});

/**
 * What a "Join this club?" card shows: name, book, member count and who
 * started it. Nothing about members or posts. Null for an unknown, reset
 * or deleted code.
 */
export const preview = query({
  args: { code: v.string() },
  handler: async (ctx, { code }) => {
    const me = await currentUser(ctx);
    const club = await clubByCode(ctx, code);
    if (!club) return null;
    const owner = await liveUser(ctx, club.ownerId);
    const mine = me ? await membershipOf(ctx, club._id, me._id) : null;
    const removed = mine?.status === 'removed' && mine.removedCode === club.inviteCode;
    return {
      clubId: club._id,
      name: club.name,
      emoji: club.emoji ?? null,
      book: club.book ? { title: club.book.title, author: club.book.author } : null,
      memberCount: club.memberCount,
      memberCap: CLUB_MEMBER_CAP,
      startedBy: owner ? publicProfile(owner).displayName : null,
      member: mine?.status === 'active',
      removed,
      full: club.memberCount >= CLUB_MEMBER_CAP,
    };
  },
});

/** Starts a club with you as its owner. The book is metadata only. */
export const create = mutation({
  args: {
    name: v.string(),
    emoji: v.optional(v.string()),
    book: v.optional(bookArg),
  },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    requireSocialReady(me);
    const name = cleanName(args.name);
    if ((await myActiveMemberships(ctx, me._id)).length >= CLUBS_PER_PERSON) fail('club_limit');
    const now = Date.now();
    await hit(ctx, `clubCreate:user:${me._id}`, LIMITS.clubCreate, now);
    const inviteCode = await uniqueCode(ctx);
    const clubId = await ctx.db.insert('clubs', {
      name,
      emoji: cleanEmoji(args.emoji),
      ownerId: me._id,
      inviteCode,
      book: args.book ? cleanBook(args.book, now) : undefined,
      pastBooks: [],
      memberCount: 1,
      createdAt: now,
    });
    await ctx.db.insert('clubMembers', {
      clubId,
      userId: me._id,
      role: 'owner',
      status: 'active',
      progressHidden: false,
      lastReadAt: now,
      joinedAt: now,
    });
    return { clubId, inviteCode };
  },
});

/** Joins by invite code (link, QR or typed). Already a member: answers the club. */
export const join = mutation({
  args: { code: v.string(), deviceId: v.optional(v.string()) },
  handler: async (ctx, { code, deviceId }) => {
    const me = await requireUser(ctx);
    requireSocialReady(me);
    const now = Date.now();
    await hit(ctx, `clubJoin:user:${me._id}`, LIMITS.clubJoin, now);
    const device = deviceKey(deviceId);
    if (device) await hit(ctx, `clubJoin:device:${device}`, LIMITS.clubJoin, now);

    const club = await clubByCode(ctx, code);
    if (!club) fail('not_found');
    const existing = await membershipOf(ctx, club._id, me._id);
    if (existing?.status === 'active') return { clubId: club._id, joined: false };
    // Removed members wait for a new link.
    if (existing?.status === 'removed' && existing.removedCode === club.inviteCode) fail('removed_from_club');
    if (club.memberCount >= CLUB_MEMBER_CAP) fail('club_full');
    if ((await myActiveMemberships(ctx, me._id)).length >= CLUBS_PER_PERSON) fail('club_limit');

    const fresh = { role: 'member' as const, status: 'active' as const, progressHidden: false, joinedAt: now };
    if (existing) {
      // Back after a reset link: a clean slate.
      await ctx.db.replace(existing._id, { clubId: club._id, userId: me._id, ...fresh });
    } else {
      await ctx.db.insert('clubMembers', { clubId: club._id, userId: me._id, ...fresh });
    }
    await ctx.db.patch(club._id, { memberCount: club.memberCount + 1 });
    return { clubId: club._id, joined: true };
  },
});

/** Leave a club. An owner hands it to the longest-serving moderator (or member). */
export const leave = mutation({
  args: { clubId: v.id('clubs') },
  handler: async (ctx, { clubId }) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, clubId, me._id);
    const { clubDeleted } = await departMember(ctx, club, member, Date.now());
    if (clubDeleted) await ctx.scheduler.runAfter(0, internal.clubs.clubs.purge, { clubId });
    return null;
  },
});

export const rename = mutation({
  args: { clubId: v.id('clubs'), name: v.string(), emoji: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    requireManager(member);
    const name = cleanName(args.name);
    await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage);
    await ctx.db.patch(club._id, { name, emoji: cleanEmoji(args.emoji) });
    return null;
  },
});

/**
 * Starts a new club book. The old one moves to past books, its posts stay
 * with it (they no longer show), and everyone's progress starts over.
 */
export const setBook = mutation({
  args: { clubId: v.id('clubs'), book: bookArg },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    requireManager(member);
    const now = Date.now();
    await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage, now);
    const book = cleanBook(args.book, now);
    const pastBooks = club.book
      ? [...club.pastBooks, { title: club.book.title, author: club.book.author, endedAt: now }].slice(-PAST_BOOKS_KEPT)
      : club.pastBooks;
    await ctx.db.patch(club._id, { book, pastBooks });
    for (const m of await activeMembers(ctx, club._id)) {
      await ctx.db.patch(m._id, { progressPct: undefined, progressAt: undefined, finishedAt: undefined });
    }
    return null;
  },
});

/** A fresh link: old links and QR codes stop working; members stay. Owner only. */
export const resetInvite = mutation({
  args: { clubId: v.id('clubs') },
  handler: async (ctx, { clubId }) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, clubId, me._id);
    requireOwner(member);
    const now = Date.now();
    await hit(ctx, `inviteResetHourly:user:${me._id}`, LIMITS.inviteResetHourly, now);
    await hit(ctx, `inviteReset:user:${me._id}`, LIMITS.inviteReset, now);
    const inviteCode = await uniqueCode(ctx);
    await ctx.db.patch(club._id, { inviteCode });
    return { inviteCode };
  },
});

async function targetMember(ctx: MutationCtx, clubId: Id<'clubs'>, userId: Id<'users'>) {
  const m = await membershipOf(ctx, clubId, userId);
  if (!m || m.status !== 'active') fail('not_found');
  return m;
}

/** The owner makes a member a moderator (up to three) or back. */
export const setRole = mutation({
  args: { clubId: v.id('clubs'), userId: v.id('users'), role: v.union(v.literal('moderator'), v.literal('member')) },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    requireOwner(member);
    const target = await targetMember(ctx, club._id, args.userId);
    if (target.role === 'owner') fail('not_allowed');
    if (target.role === args.role) return null;
    await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage);
    if (args.role === 'moderator') {
      const mods = (await activeMembers(ctx, club._id)).filter((m) => m.role === 'moderator');
      if (mods.length >= MODERATOR_CAP) fail('moderator_limit');
    }
    await ctx.db.patch(target._id, { role: args.role });
    return null;
  },
});

/** The owner hands the club to another member and becomes a moderator. */
export const transferOwnership = mutation({
  args: { clubId: v.id('clubs'), userId: v.id('users') },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    requireOwner(member);
    const target = await targetMember(ctx, club._id, args.userId);
    if (target._id === member._id) return null;
    await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage);
    const mods = (await activeMembers(ctx, club._id)).filter((m) => m.role === 'moderator' && m._id !== target._id);
    await ctx.db.patch(target._id, { role: 'owner' });
    await ctx.db.patch(member._id, { role: mods.length < MODERATOR_CAP ? 'moderator' : 'member' });
    await ctx.db.patch(club._id, { ownerId: target.userId });
    return null;
  },
});

/**
 * Removes someone (owner and moderators; a moderator can't remove the
 * owner or another moderator). They can't rejoin with the current link.
 */
export const removeMember = mutation({
  args: { clubId: v.id('clubs'), userId: v.id('users') },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    requireManager(member);
    if (args.userId === me._id) fail('not_allowed');
    const target = await targetMember(ctx, club._id, args.userId);
    if (target.role === 'owner') fail('not_allowed');
    if (target.role === 'moderator' && member.role !== 'owner') fail('not_allowed');
    await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage);
    await ctx.db.patch(target._id, {
      status: 'removed',
      role: 'member',
      removedCode: club.inviteCode,
    });
    await ctx.db.patch(club._id, { memberCount: Math.max(0, club.memberCount - 1) });
    return null;
  },
});

/** Owner only: the club is gone for everyone at once; its posts and members are purged right after. */
export const deleteClub = mutation({
  args: { clubId: v.id('clubs') },
  handler: async (ctx, { clubId }) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, clubId, me._id);
    requireOwner(member);
    await softDeleteClub(ctx, club, Date.now());
    await ctx.scheduler.runAfter(0, internal.clubs.clubs.purge, { clubId });
    return null;
  },
});

/** Batched purge of a deleted club; reschedules itself until nothing is left. */
export const purge = internalMutation({
  args: { clubId: v.id('clubs') },
  handler: async (ctx, { clubId }) => {
    const club = await ctx.db.get(clubId);
    if (!club) return { done: true };
    if (club.deletedAt === undefined) return { done: true };
    for (let i = 0; i < 5; i++) {
      if (!(await purgeStep(ctx, clubId))) {
        await ctx.db.delete(clubId);
        return { done: true };
      }
    }
    await ctx.scheduler.runAfter(250, internal.clubs.clubs.purge, { clubId });
    return { done: false };
  },
});

/**
 * Your place in the club book (0–100). The app sends it when a book is
 * closed and when the club page opens, at most once a minute; the server
 * clamps it. [finished] lifts every spoiler cover for you.
 */
export const setProgress = mutation({
  args: { clubId: v.id('clubs'), pct: v.number(), finished: v.optional(v.boolean()) },
  handler: async (ctx, { clubId, pct, finished }) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, clubId, me._id);
    if (!club.book) return null;
    const now = Date.now();
    const progressPct = finished ? 100 : roundPct(pct);
    if (member.progressPct === progressPct && (finished ? member.finishedAt !== undefined : true)) return null;
    await ctx.db.patch(member._id, {
      progressPct,
      progressAt: now,
      ...(finished || progressPct >= 100 ? { finishedAt: member.finishedAt ?? now } : {}),
    });
    return null;
  },
});

/** Others see "Reading" instead of your percentage. */
export const setProgressHidden = mutation({
  args: { clubId: v.id('clubs'), hidden: v.boolean() },
  handler: async (ctx, { clubId, hidden }) => {
    const me = await requireUser(ctx);
    const { member } = await requireMember(ctx, clubId, me._id);
    await ctx.db.patch(member._id, { progressHidden: hidden });
    return null;
  },
});

/** Every club membership of a deleted account goes, handing ownership over (account deletion). */
export async function leaveAllClubs(ctx: MutationCtx, userId: Id<'users'>, now: number): Promise<boolean> {
  const rows = await ctx.db
    .query('clubMembers')
    .withIndex('by_user_status', (q) => q.eq('userId', userId))
    .take(20);
  if (!rows.length) return false;
  for (const row of rows) {
    const club = await ctx.db.get(row.clubId);
    if (row.status === 'active' && club && club.deletedAt === undefined) {
      const { clubDeleted } = await departMember(ctx, club, row, now);
      if (clubDeleted) await ctx.scheduler.runAfter(0, internal.clubs.clubs.purge, { clubId: club._id });
    } else {
      await ctx.db.delete(row._id);
    }
  }
  return true;
}

/** A deleted account's posts: deleted, with a marker left where others replied. */
export async function deletePostsBy(ctx: MutationCtx, userId: Id<'users'>, now: number): Promise<boolean> {
  const posts = await ctx.db
    .query('clubPosts')
    .withIndex('by_authorId', (q) => q.eq('authorId', userId))
    .take(100);
  if (!posts.length) return false;
  for (const p of posts) {
    const reply = await ctx.db
      .query('clubPosts')
      .withIndex('by_parent', (q) => q.eq('parentId', p._id))
      .first();
    if (reply) {
      await ctx.db.patch(p._id, { authorId: undefined, body: '', quote: undefined, removedAt: now });
    } else {
      await ctx.db.delete(p._id);
    }
  }
  return true;
}

/** Clubs whose purge never finished (the sweep's safety net). */
export async function stalledPurges(ctx: QueryCtx, olderThan: number) {
  return ctx.db
    .query('clubs')
    .withIndex('by_deletedAt', (q) => q.gt('deletedAt', 0).lt('deletedAt', olderThan))
    .take(20);
}
