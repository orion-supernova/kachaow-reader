/**
 * Pieces shared by the club functions: caps, membership checks, ownership
 * hand-over and the purge of a deleted club.
 *
 * Every public club function checks membership itself: a person only ever
 * sees clubs they are an active member of (the invite preview shows a
 * name, a book and a count, nothing more), and only the owner and
 * moderators manage one.
 */
import type { Doc, Id } from '../_generated/dataModel';
import type { MutationCtx, QueryCtx } from '../_generated/server';
import { fail } from '../social/helpers';

/** Members per club, owner included. */
export const CLUB_MEMBER_CAP = 30;
/** Clubs one person can be in at once (their own included). */
export const CLUBS_PER_PERSON = 10;
/** Moderators the owner can choose. */
export const MODERATOR_CAP = 3;
/** Past books remembered per club. */
export const PAST_BOOKS_KEPT = 20;
/** Posts sent to a member per page load (the nearest to their place). */
export const POSTS_PER_PAGE = 300;

export type Role = 'owner' | 'moderator' | 'member';

/** A live (not deleted) club, or `not_found`. */
export async function liveClub(ctx: QueryCtx | MutationCtx, clubId: Id<'clubs'>): Promise<Doc<'clubs'>> {
  const club = await ctx.db.get(clubId);
  if (!club || club.deletedAt !== undefined) fail('not_found');
  return club;
}

export async function membershipOf(
  ctx: QueryCtx | MutationCtx,
  clubId: Id<'clubs'>,
  userId: Id<'users'>,
): Promise<Doc<'clubMembers'> | null> {
  return ctx.db
    .query('clubMembers')
    .withIndex('by_club_user', (q) => q.eq('clubId', clubId).eq('userId', userId))
    .unique();
}

/**
 * The club and the caller's active membership. Anyone else (never joined,
 * left, removed) gets `not_found`: a club you're not in doesn't exist for you.
 */
export async function requireMember(
  ctx: QueryCtx | MutationCtx,
  clubId: Id<'clubs'>,
  userId: Id<'users'>,
): Promise<{ club: Doc<'clubs'>; member: Doc<'clubMembers'> }> {
  const club = await liveClub(ctx, clubId);
  const member = await membershipOf(ctx, clubId, userId);
  if (!member || member.status !== 'active') fail('not_found');
  return { club, member };
}

/** Owner or moderator, else `not_allowed`. */
export function requireManager(member: Doc<'clubMembers'>): void {
  if (member.role !== 'owner' && member.role !== 'moderator') fail('not_allowed');
}

export function requireOwner(member: Doc<'clubMembers'>): void {
  if (member.role !== 'owner') fail('not_allowed');
}

export async function activeMembers(ctx: QueryCtx | MutationCtx, clubId: Id<'clubs'>): Promise<Doc<'clubMembers'>[]> {
  return ctx.db
    .query('clubMembers')
    .withIndex('by_club_status', (q) => q.eq('clubId', clubId).eq('status', 'active'))
    .take(CLUB_MEMBER_CAP + 10);
}

export async function myActiveMemberships(ctx: QueryCtx | MutationCtx, userId: Id<'users'>): Promise<Doc<'clubMembers'>[]> {
  return ctx.db
    .query('clubMembers')
    .withIndex('by_user_status', (q) => q.eq('userId', userId).eq('status', 'active'))
    .take(CLUBS_PER_PERSON + 10);
}

/**
 * Takes [member] out of the club. When the owner goes, ownership passes to
 * the longest-serving moderator, or else the longest-serving member; when
 * nobody is left the club is deleted.
 */
export async function departMember(
  ctx: MutationCtx,
  club: Doc<'clubs'>,
  member: Doc<'clubMembers'>,
  now: number,
): Promise<{ clubDeleted: boolean }> {
  await ctx.db.delete(member._id);
  const rest = (await activeMembers(ctx, club._id)).filter((m) => m._id !== member._id);
  if (rest.length === 0) {
    await softDeleteClub(ctx, club, now);
    return { clubDeleted: true };
  }
  const patch: Partial<Doc<'clubs'>> = { memberCount: rest.length };
  if (member.role === 'owner') {
    const byAge = [...rest].sort((a, b) => a.joinedAt - b.joinedAt);
    const heir = byAge.find((m) => m.role === 'moderator') ?? byAge[0];
    await ctx.db.patch(heir._id, { role: 'owner' });
    patch.ownerId = heir.userId;
  }
  await ctx.db.patch(club._id, patch);
  return { clubDeleted: false };
}

/** Gone for everyone at once; the rows are purged right after (and by the nightly sweep). */
export async function softDeleteClub(ctx: MutationCtx, club: Doc<'clubs'>, now: number): Promise<void> {
  if (club.deletedAt === undefined) {
    await ctx.db.patch(club._id, { deletedAt: now, memberCount: 0 });
  }
}

const PURGE_BATCH = 100;

/** Deletes up to a batch of a deleted club's rows; true when it found any. */
export async function purgeStep(ctx: MutationCtx, clubId: Id<'clubs'>): Promise<boolean> {
  const posts = await ctx.db
    .query('clubPosts')
    .withIndex('by_club_createdAt', (q) => q.eq('clubId', clubId))
    .take(PURGE_BATCH);
  if (posts.length) {
    for (const p of posts) await ctx.db.delete(p._id);
    return true;
  }
  for (const status of ['active', 'removed'] as const) {
    const members = await ctx.db
      .query('clubMembers')
      .withIndex('by_club_status', (q) => q.eq('clubId', clubId).eq('status', status))
      .take(PURGE_BATCH);
    if (members.length) {
      for (const m of members) await ctx.db.delete(m._id);
      return true;
    }
  }
  return false;
}

/** Everyone [me] blocked or was blocked by: their posts are hidden both ways. */
export async function blockedSet(ctx: QueryCtx | MutationCtx, me: Id<'users'>): Promise<Set<Id<'users'>>> {
  const out = new Set<Id<'users'>>();
  const mine = await ctx.db
    .query('blocks')
    .withIndex('by_blocker', (q) => q.eq('blocker', me))
    .take(500);
  for (const b of mine) out.add(b.blocked);
  const theirs = await ctx.db
    .query('blocks')
    .withIndex('by_blocked', (q) => q.eq('blocked', me))
    .take(500);
  for (const b of theirs) out.add(b.blocker);
  return out;
}
