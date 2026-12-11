/**
 * Club discussion, spoiler-safe on the server.
 *
 * Every post carries the place in the book it was written at. [page]
 * sends a member the text of posts at or before their own place (plus a
 * small margin for editions), their own posts, and nothing else: posts
 * further on come back only as counts per chapter number. A member may
 * ask to see further ([revealUpTo], after a confirmation in the app);
 * without that, an old build or a modified client still cannot read
 * ahead, because the text never leaves the server.
 *
 * Posts from anyone blocked either way are left out, both ways.
 */
import { v } from 'convex/values';

import type { Doc, Id } from '../_generated/dataModel';
import { mutation, query, type MutationCtx, type QueryCtx } from '../_generated/server';
import { groupAhead, postPosition, roundPct, visibleLimit } from '../lib/clubs/spoilers';
import {
  CHAPTER_TITLE_MAX,
  cleanBody,
  cleanLine,
  clip,
  length,
  postProblem,
  QUOTE_MAX,
} from '../lib/clubs/text';
import {
  currentUser,
  fail,
  friendshipOf,
  hit,
  isBlocked,
  LIMITS,
  liveUser,
  publicProfile,
  requireUser,
} from '../social/helpers';
import {
  activeMembers,
  blockedSet,
  CLUB_MEMBER_CAP,
  POSTS_PER_PAGE,
  requireManager,
  requireMember,
  type Role,
} from './shared';

/** How many posts further ahead are counted (beyond this the count says "many"). */
const AHEAD_SCAN = 1000;

async function profileCache(ctx: QueryCtx) {
  const cache = new Map<Id<'users'>, ReturnType<typeof publicProfile> | null>();
  return async (id: Id<'users'> | undefined) => {
    if (!id) return null;
    if (!cache.has(id)) {
      const u = await liveUser(ctx, id);
      cache.set(id, u ? publicProfile(u) : null);
    }
    return cache.get(id) ?? null;
  };
}

/**
 * Everything the club page shows: the club, members' progress and the
 * discussion up to the caller's place. Null when signed out; `not_found`
 * for anyone who isn't an active member.
 */
export const page = query({
  args: {
    clubId: v.id('clubs'),
    /** Also send posts up to this position (the member chose to see further). */
    revealUpTo: v.optional(v.number()),
  },
  handler: async (ctx, { clubId, revealUpTo }) => {
    const me = await currentUser(ctx);
    if (!me) return null;
    const { club, member } = await requireMember(ctx, clubId, me._id);
    const profile = await profileCache(ctx);
    const blocked = await blockedSet(ctx, me._id);

    const members = [];
    for (const m of await activeMembers(ctx, clubId)) {
      const p = await profile(m.userId);
      if (!p) continue;
      const self = m.userId === me._id;
      const hidden = m.progressHidden && !self;
      members.push({
        ...p,
        role: m.role as Role,
        me: self,
        progressHidden: m.progressHidden,
        progressPct: hidden ? null : (m.progressPct ?? null),
        finished: hidden ? false : m.finishedAt !== undefined,
        joinedAt: m.joinedAt,
      });
    }

    const ownLimit = visibleLimit(member);
    const limit = visibleLimit(member, revealUpTo);
    const posts = [];
    let ahead: ReturnType<typeof groupAhead> = [];
    let aheadTotal = 0;
    let blockedHidden = false;
    const book = club.book;
    if (book) {
      const near = await ctx.db
        .query('clubPosts')
        .withIndex('by_club_book_position', (q) =>
          q.eq('clubId', clubId).eq('bookKey', book.key).lte('positionPct', limit),
        )
        .order('desc')
        .take(POSTS_PER_PAGE);
      const further = await ctx.db
        .query('clubPosts')
        .withIndex('by_club_book_position', (q) =>
          q.eq('clubId', clubId).eq('bookKey', book.key).gt('positionPct', limit),
        )
        .take(AHEAD_SCAN);

      const shown: Doc<'clubPosts'>[] = [];
      const hiddenAhead: Doc<'clubPosts'>[] = [];
      for (const p of near) {
        if (p.authorId && blocked.has(p.authorId)) {
          blockedHidden = true;
          continue;
        }
        shown.push(p);
      }
      for (const p of further) {
        if (p.authorId && blocked.has(p.authorId)) {
          blockedHidden = true;
          continue;
        }
        // Your own posts are never a spoiler for you.
        if (p.authorId === me._id) shown.push(p);
        else if (p.removedAt === undefined) hiddenAhead.push(p);
      }
      ahead = groupAhead(hiddenAhead);
      aheadTotal = hiddenAhead.length;

      shown.sort(
        (a, b) =>
          a.positionPct - b.positionPct ||
          // A post before its replies when they share a place.
          Number(a.parentId !== undefined) - Number(b.parentId !== undefined) ||
          a.createdAt - b.createdAt,
      );
      const shownIds = new Set(shown.map((p) => p._id));
      for (const p of shown) {
        // A removed post stays only as the marker its replies hang under.
        if (p.removedAt !== undefined) {
          const replies = await ctx.db
            .query('clubPosts')
            .withIndex('by_parent', (q) => q.eq('parentId', p._id))
            .take(5);
          if (!replies.some((r) => shownIds.has(r._id))) continue;
        }
        posts.push({
          id: p._id,
          parentId: p.parentId && shownIds.has(p.parentId) ? p.parentId : null,
          author: await profile(p.authorId),
          mine: p.authorId === me._id,
          body: p.removedAt === undefined ? p.body : '',
          quote: p.removedAt === undefined ? (p.quote ?? null) : null,
          positionPct: p.positionPct,
          chapterIndex: p.chapterIndex ?? null,
          chapterTitle: p.chapterTitle ?? null,
          createdAt: p.createdAt,
          removed: p.removedAt !== undefined,
          removedByModerator: p.removedByModerator === true,
          /** Further on than the reader: shown only because they asked. */
          ahead: p.positionPct > ownLimit && p.authorId !== me._id,
        });
      }
    }

    return {
      club: {
        id: club._id,
        name: club.name,
        emoji: club.emoji ?? null,
        inviteCode: club.inviteCode,
        memberCount: club.memberCount,
        memberCap: CLUB_MEMBER_CAP,
        book: book
          ? {
              title: book.title,
              author: book.author,
              language: book.language ?? null,
              source: book.source ?? null,
              key: book.key,
              startedAt: book.startedAt,
            }
          : null,
        pastBooks: club.pastBooks,
        createdAt: club.createdAt,
      },
      me: {
        userId: me._id,
        role: member.role as Role,
        progressPct: member.progressPct ?? null,
        progressHidden: member.progressHidden,
        finished: member.finishedAt !== undefined,
        lastReadAt: member.lastReadAt ?? null,
      },
      members,
      posts,
      ahead,
      aheadTotal,
      /** The furthest position whose posts were sent. */
      visibleUpTo: limit,
      blockedHidden,
    };
  },
});

/** Unread posts for one membership: safe ones only, never your own, never from someone blocked. */
export async function unreadFor(
  ctx: QueryCtx,
  club: Doc<'clubs'>,
  member: Doc<'clubMembers'>,
  blocked: Set<Id<'users'>>,
): Promise<number> {
  const book = club.book;
  if (!book) return 0;
  const since = member.lastReadAt ?? member.joinedAt;
  const limit = visibleLimit(member);
  const recent = await ctx.db
    .query('clubPosts')
    .withIndex('by_club_createdAt', (q) => q.eq('clubId', club._id).gt('createdAt', since))
    .take(200);
  return recent.filter(
    (p) =>
      p.bookKey === book.key &&
      p.positionPct <= limit &&
      p.removedAt === undefined &&
      p.authorId !== member.userId &&
      !(p.authorId && blocked.has(p.authorId)),
  ).length;
}

/**
 * A new post (or a reply) at the writer's place in the club book.
 * Rate-limited per club and per day; plain text up to 1,000 characters.
 */
export const create = mutation({
  args: {
    clubId: v.id('clubs'),
    body: v.string(),
    quote: v.optional(v.string()),
    positionPct: v.number(),
    chapterIndex: v.optional(v.number()),
    chapterTitle: v.optional(v.string()),
    parentId: v.optional(v.id('clubPosts')),
  },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club, member } = await requireMember(ctx, args.clubId, me._id);
    const book = club.book;
    if (!book) fail('no_book');

    const body = cleanBody(args.body);
    const problem = postProblem(body);
    if (problem === 'not_allowed') fail('text_not_allowed');
    if (problem) fail('invalid_argument', { field: 'body', reason: problem });
    let quote = args.quote === undefined ? undefined : cleanBody(args.quote);
    if (quote !== undefined && length(quote) === 0) quote = undefined;
    if (quote !== undefined && length(quote) > QUOTE_MAX) fail('invalid_argument', { field: 'quote' });

    let parentPct: number | undefined;
    let parentId: Id<'clubPosts'> | undefined;
    if (args.parentId) {
      const parent = await ctx.db.get(args.parentId);
      if (!parent || parent.clubId !== club._id || parent.bookKey !== book.key || parent.removedAt !== undefined) {
        fail('not_found');
      }
      // Replies hang under top-level posts only.
      const root = parent.parentId ? await ctx.db.get(parent.parentId) : null;
      const top = root && root.removedAt === undefined ? root : parent;
      parentId = top._id;
      parentPct = Math.max(parent.positionPct, top.positionPct);
    }

    const now = Date.now();
    await hit(ctx, `clubPost:club:${club._id}:user:${me._id}`, LIMITS.clubPost, now);
    await hit(ctx, `clubPostDaily:user:${me._id}`, LIMITS.clubPostDaily, now);

    const positionPct = postPosition(args.positionPct, parentPct);
    const chapterTitle = args.chapterTitle ? clip(cleanLine(args.chapterTitle), CHAPTER_TITLE_MAX) : undefined;
    const chapterIndex =
      args.chapterIndex !== undefined && Number.isInteger(args.chapterIndex) && args.chapterIndex >= 0
        ? Math.min(args.chapterIndex, 10000)
        : undefined;
    const id = await ctx.db.insert('clubPosts', {
      clubId: club._id,
      authorId: me._id,
      bookKey: book.key,
      parentId,
      body,
      quote,
      positionPct,
      chapterIndex,
      chapterTitle: chapterTitle || undefined,
      createdAt: now,
    });
    // Writing at a place means you've read to it; what you've seen is read.
    const ownPct = roundPct(args.positionPct);
    await ctx.db.patch(member._id, {
      lastReadAt: now,
      ...(member.progressPct === undefined || ownPct > member.progressPct
        ? { progressPct: ownPct, progressAt: now }
        : {}),
    });
    return { postId: id, positionPct };
  },
});

async function removePost(ctx: MutationCtx, post: Doc<'clubPosts'>, byModerator: boolean, now: number) {
  const replies = await ctx.db
    .query('clubPosts')
    .withIndex('by_parent', (q) => q.eq('parentId', post._id))
    .first();
  if (replies) {
    // The text goes; a marker stays so the replies keep their thread.
    await ctx.db.patch(post._id, {
      body: '',
      quote: undefined,
      chapterTitle: undefined,
      removedAt: now,
      removedByModerator: byModerator,
    });
  } else {
    await ctx.db.delete(post._id);
  }
}

/** The writer deletes their post, or the owner or a moderator removes it. The text is deleted, not hidden. */
export const remove = mutation({
  args: { postId: v.id('clubPosts') },
  handler: async (ctx, { postId }) => {
    const me = await requireUser(ctx);
    const post = await ctx.db.get(postId);
    if (!post || post.removedAt !== undefined) fail('not_found');
    const { member } = await requireMember(ctx, post.clubId, me._id);
    const own = post.authorId === me._id;
    if (!own) {
      requireManager(member);
      await hit(ctx, `clubManage:user:${me._id}`, LIMITS.clubManage);
    }
    await removePost(ctx, post, !own, Date.now());
    return null;
  },
});

/** Marks everything up to now as seen (the unread badge). */
export const markRead = mutation({
  args: { clubId: v.id('clubs') },
  handler: async (ctx, { clubId }) => {
    const me = await requireUser(ctx);
    const { member } = await requireMember(ctx, clubId, me._id);
    await ctx.db.patch(member._id, { lastReadAt: Date.now() });
    return null;
  },
});

const reportReason = v.union(
  v.literal('spoiler'),
  v.literal('offTopic'),
  v.literal('spam'),
  v.literal('harassment'),
  v.literal('name'),
  v.literal('other'),
);

/**
 * Reports a post, or the whole club (no [postId]), into the same review
 * queue as profile reports. Optionally blocks the writer too.
 */
export const report = mutation({
  args: {
    clubId: v.id('clubs'),
    postId: v.optional(v.id('clubPosts')),
    reason: reportReason,
    details: v.optional(v.string()),
    alsoBlock: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const me = await requireUser(ctx);
    const { club } = await requireMember(ctx, args.clubId, me._id);
    await hit(ctx, `report:user:${me._id}`, LIMITS.report);
    let target: Id<'users'> | undefined = club.ownerId;
    let excerpt = club.name;
    if (args.postId) {
      const post = await ctx.db.get(args.postId);
      if (!post || post.clubId !== club._id) fail('not_found');
      target = post.authorId;
      excerpt = post.body;
    }
    if (target === me._id) fail('not_allowed');
    const person = target ? await ctx.db.get(target) : null;
    await ctx.db.insert('reports', {
      reporter: me._id,
      target,
      targetUsername: person?.username,
      targetDisplayName: person?.displayName,
      reason: args.reason,
      details: args.details?.trim().slice(0, 1000) || undefined,
      clubId: club._id,
      postId: args.postId,
      excerpt: excerpt.slice(0, 1200),
      createdAt: Date.now(),
    });
    if (args.alsoBlock && target && args.postId) {
      // The same block as from a profile: any friendship ends too.
      const f = await friendshipOf(ctx, me._id, target);
      if (f) await ctx.db.delete(f._id);
      if (!(await isBlocked(ctx, me._id, target))) {
        await ctx.db.insert('blocks', { blocker: me._id, blocked: target, createdAt: Date.now() });
      }
    }
    return null;
  },
});
