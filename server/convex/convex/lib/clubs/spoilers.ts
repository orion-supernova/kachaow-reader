/**
 * Spoiler rules for club discussion, framework-free so they are unit-tested
 * on their own. The Convex query (convex/clubs/posts.ts) applies them
 * before anything leaves the server: a member is never sent the text of a
 * post further into the book than they are, unless they asked for it.
 *
 * Positions are percentages (0–100, one decimal) because members read
 * different editions of the same book; chapters are only a label.
 */

/** Different editions shift positions a little: this much is "the same page". */
export const SPOILER_MARGIN_PCT = 0.5;

/** 0–100, rounded to one decimal. Anything not a finite number reads as 0. */
export function roundPct(value: number): number {
  if (!Number.isFinite(value)) return 0;
  const clamped = Math.min(100, Math.max(0, value));
  return Math.round(clamped * 10) / 10;
}

/**
 * Where a post sits: the writer's own position, or the post it answers,
 * whichever is later, so a reply can never leak what happens further on.
 */
export function postPosition(ownPct: number, parentPct?: number): number {
  const own = roundPct(ownPct);
  return parentPct === undefined ? own : Math.max(own, roundPct(parentPct));
}

export interface ReaderPlace {
  /** The member's synced progress in the club book (unset: not started). */
  progressPct?: number;
  /** Set once they finished the club book: nothing is hidden any more. */
  finishedAt?: number;
}

/**
 * The furthest position a member may read posts at: their own place plus
 * the margin, or further if they chose to see posts ahead ([revealUpTo]).
 * A finished reader sees everything.
 */
export function visibleLimit(place: ReaderPlace, revealUpTo?: number): number {
  if (place.finishedAt !== undefined) return 100;
  const own = Math.min(100, roundPct(place.progressPct ?? 0) + SPOILER_MARGIN_PCT);
  if (revealUpTo === undefined || !Number.isFinite(revealUpTo)) return own;
  return Math.max(own, roundPct(revealUpTo));
}

export function isVisible(positionPct: number, limit: number): boolean {
  return positionPct <= limit;
}

/** One collapsed line for posts further ahead: never their text. */
export interface AheadGroup {
  /** The chapter number the posts were written in (no title: a title can spoil). */
  chapterIndex: number | null;
  /** The lowest and highest position in the group. */
  fromPct: number;
  toPct: number;
  count: number;
}

/**
 * Groups hidden posts by chapter (or, without chapters, by tenths of the
 * book) in reading order. Only numbers go into a group.
 */
export function groupAhead(posts: { positionPct: number; chapterIndex?: number }[]): AheadGroup[] {
  const groups = new Map<string, AheadGroup>();
  for (const p of [...posts].sort((a, b) => a.positionPct - b.positionPct)) {
    const chapter = p.chapterIndex ?? null;
    const key = chapter === null ? `pct:${Math.floor(p.positionPct / 10)}` : `ch:${chapter}`;
    const g = groups.get(key);
    if (g) {
      g.count += 1;
      g.fromPct = Math.min(g.fromPct, p.positionPct);
      g.toPct = Math.max(g.toPct, p.positionPct);
    } else {
      groups.set(key, { chapterIndex: chapter, fromPct: p.positionPct, toPct: p.positionPct, count: 1 });
    }
  }
  return [...groups.values()].sort((a, b) => a.fromPct - b.fromPct);
}
