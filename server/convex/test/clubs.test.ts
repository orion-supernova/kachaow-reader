// @vitest-environment edge-runtime
/// <reference types="vite/client" />
import assert from 'node:assert/strict';
import { convexTest } from 'convex-test';
import { afterEach, beforeEach, describe, it, vi } from 'vitest';

import { api, internal } from '../convex/_generated/api';
import type { Id } from '../convex/_generated/dataModel';
import schema from '../convex/schema';

const modules = import.meta.glob('../convex/**/*.ts');
const DAY = 24 * 60 * 60 * 1000;
const HOUR = 60 * 60 * 1000;

type T = ReturnType<typeof convexTest>;
type Person = Awaited<ReturnType<typeof person>>;

async function person(t: T, name: string, opts: { setup?: boolean } = {}) {
  const { userId, sessionId } = await t.run(async (ctx) => {
    const userId = await ctx.db.insert('users', { name, createdAt: Date.now() });
    const sessionId = await ctx.db.insert('authSessions', { userId, expirationTime: Date.now() + 30 * DAY });
    return { userId, sessionId };
  });
  const as = t.withIdentity({ subject: `${userId}|${sessionId}` });
  if (opts.setup !== false) {
    await as.mutation(api.social.profile.completeSetup, {
      displayName: name,
      username: name.toLowerCase(),
      shareActivity: true,
      confirmAge: true,
    });
  }
  return { userId, sessionId, as, name };
}

async function errorCode(p: Promise<unknown>): Promise<string> {
  try {
    await p;
  } catch (e) {
    const data = (e as { data?: { code?: string } }).data;
    if (data?.code) return data.code;
    throw e;
  }
  throw new Error('expected an error');
}

const BOOK = { title: 'Kürk Mantolu Madonna', author: 'Sabahattin Ali', language: 'tr' };

async function club(owner: Person, name = 'Pazar Okurları') {
  return owner.as.mutation(api.clubs.clubs.create, { name, book: BOOK });
}

async function joined(t: T, owner: Person, ...names: string[]) {
  const c = await club(owner);
  const people: Person[] = [];
  for (const n of names) {
    const p = await person(t, n);
    await p.as.mutation(api.clubs.clubs.join, { code: c.inviteCode });
    people.push(p);
  }
  return { ...c, people };
}

async function post(p: Person, clubId: Id<'clubs'>, body: string, positionPct: number, extra: Record<string, unknown> = {}) {
  return p.as.mutation(api.clubs.posts.create, { clubId, body, positionPct, ...extra });
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date('2026-12-11T12:00:00Z'));
});
afterEach(() => {
  vi.useRealTimers();
});

describe('creating and joining', () => {
  it('needs a signed-in, set-up reader', async () => {
    const t = convexTest(schema, modules);
    assert.equal(await t.query(api.clubs.clubs.mine, {}), null);
    assert.equal(await errorCode(t.mutation(api.clubs.clubs.create, { name: 'X' })), 'not_signed_in');
    const kid = await person(t, 'Kid', { setup: false });
    assert.equal(await errorCode(kid.as.mutation(api.clubs.clubs.create, { name: 'X' })), 'age_not_confirmed');
  });

  it('creates a club with its owner, a book and an invite code', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, inviteCode } = await club(elif);
    assert.match(inviteCode, /^[a-z0-9]{10}$/);
    const mine = await elif.as.query(api.clubs.clubs.mine, {});
    assert.equal(mine?.clubs.length, 1);
    assert.equal(mine?.clubs[0].role, 'owner');
    assert.equal(mine?.clubs[0].book?.title, BOOK.title);
    const page = await elif.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.club.name, 'Pazar Okurları');
    assert.equal(page?.members.length, 1);
    assert.equal(page?.me.role, 'owner');
  });

  it('refuses empty or abusive names, keeps book titles that sound rough', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    assert.equal(await errorCode(elif.as.mutation(api.clubs.clubs.create, { name: '   ' })), 'invalid_argument');
    assert.equal(await errorCode(elif.as.mutation(api.clubs.clubs.create, { name: 'x'.repeat(41) })), 'invalid_argument');
    assert.equal(await errorCode(elif.as.mutation(api.clubs.clubs.create, { name: 'Orospu kulübü' })), 'text_not_allowed');
    await elif.as.mutation(api.clubs.clubs.create, { name: 'The Bastard of Istanbul' });
    await elif.as.mutation(api.clubs.clubs.create, { name: 'I am reading' });
  });

  it('previews a club by code without showing members or posts, and joins with a typed code', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const emre = await person(t, 'Emre');
    const { clubId, inviteCode } = await club(elif);
    await post(elif, clubId, 'Raif Efendi is so quiet.', 5);

    const preview = await emre.as.query(api.clubs.clubs.preview, { code: inviteCode.toUpperCase() });
    assert.ok(preview);
    assert.deepEqual(Object.keys(preview).sort(), [
      'book', 'clubId', 'emoji', 'full', 'member', 'memberCap', 'memberCount', 'name', 'removed', 'startedBy',
    ]);
    assert.equal(preview.startedBy, 'Elif');
    assert.equal(preview.member, false);
    assert.equal(await emre.as.query(api.clubs.clubs.preview, { code: 'nothinghere' }), null);

    // Not a member yet: the club doesn't exist for them.
    assert.equal(await errorCode(emre.as.query(api.clubs.posts.page, { clubId })), 'not_found');

    const typed = `${inviteCode.slice(0, 5)}-${inviteCode.slice(5)}`.toUpperCase();
    assert.deepEqual(await emre.as.mutation(api.clubs.clubs.join, { code: typed }), { clubId, joined: true });
    assert.deepEqual(await emre.as.mutation(api.clubs.clubs.join, { code: inviteCode }), { clubId, joined: false });
    const page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.members.length, 2);
    assert.equal(page?.club.memberCount, 2);
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.join, { code: 'nothinghere' })), 'not_found');
  });

  it('joining never makes members friends', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    await joined(t, elif, 'Emre');
    const friends = await elif.as.query(api.social.friends.list, {});
    assert.equal(friends?.friends.length, 0);
    assert.equal(friends?.incoming.length, 0);
  });
});

describe('permissions', () => {
  it('lets only the owner and moderators manage, and only the owner delete or reset', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre', 'Lina', 'Deniz');
    const [emre, lina, deniz] = people;

    // A member can't manage.
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.rename, { clubId, name: 'Mine' })), 'not_allowed');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.setBook, { clubId, book: BOOK })), 'not_allowed');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.resetInvite, { clubId })), 'not_allowed');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.deleteClub, { clubId })), 'not_allowed');
    assert.equal(
      await errorCode(emre.as.mutation(api.clubs.clubs.removeMember, { clubId, userId: lina.userId })),
      'not_allowed',
    );
    assert.equal(
      await errorCode(emre.as.mutation(api.clubs.clubs.setRole, { clubId, userId: lina.userId, role: 'moderator' })),
      'not_allowed',
    );

    // The owner makes Emre a moderator: he can rename and remove members, not delete or reset.
    await elif.as.mutation(api.clubs.clubs.setRole, { clubId, userId: emre.userId, role: 'moderator' });
    await emre.as.mutation(api.clubs.clubs.rename, { clubId, name: 'Salı Okurları' });
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.deleteClub, { clubId })), 'not_allowed');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.resetInvite, { clubId })), 'not_allowed');
    assert.equal(
      await errorCode(emre.as.mutation(api.clubs.clubs.removeMember, { clubId, userId: elif.userId })),
      'not_allowed',
    );
    await elif.as.mutation(api.clubs.clubs.setRole, { clubId, userId: lina.userId, role: 'moderator' });
    // A moderator can't remove another moderator.
    assert.equal(
      await errorCode(emre.as.mutation(api.clubs.clubs.removeMember, { clubId, userId: lina.userId })),
      'not_allowed',
    );
    await emre.as.mutation(api.clubs.clubs.removeMember, { clubId, userId: deniz.userId });
    assert.equal(await errorCode(deniz.as.query(api.clubs.posts.page, { clubId })), 'not_found');
    const page = await elif.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.club.name, 'Salı Okurları');
    assert.equal(page?.club.memberCount, 3);
  });

  it('caps moderators at three', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Ayla', 'Baran', 'Cem', 'Defne');
    for (const p of people.slice(0, 3)) {
      await elif.as.mutation(api.clubs.clubs.setRole, { clubId, userId: p.userId, role: 'moderator' });
    }
    assert.equal(
      await errorCode(elif.as.mutation(api.clubs.clubs.setRole, { clubId, userId: people[3].userId, role: 'moderator' })),
      'moderator_limit',
    );
  });

  it('keeps a removed member out until the link is reset', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, inviteCode, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await elif.as.mutation(api.clubs.clubs.removeMember, { clubId, userId: emre.userId });
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.join, { code: inviteCode })), 'removed_from_club');
    assert.equal((await emre.as.query(api.clubs.clubs.preview, { code: inviteCode }))?.removed, true);
    const { inviteCode: fresh } = await elif.as.mutation(api.clubs.clubs.resetInvite, { clubId });
    assert.notEqual(fresh, inviteCode);
    // The old link is dead for everyone.
    assert.equal(await emre.as.query(api.clubs.clubs.preview, { code: inviteCode }), null);
    assert.deepEqual(await emre.as.mutation(api.clubs.clubs.join, { code: fresh }), { clubId, joined: true });
  });

  it('hands ownership to the oldest moderator, then the oldest member, and deletes an empty club', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre', 'Lina');
    const [emre, lina] = people;
    await elif.as.mutation(api.clubs.clubs.setRole, { clubId, userId: lina.userId, role: 'moderator' });
    await elif.as.mutation(api.clubs.clubs.leave, { clubId });
    let page = await lina.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.me.role, 'owner');
    await lina.as.mutation(api.clubs.clubs.leave, { clubId });
    page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.me.role, 'owner');
    await post(emre, clubId, 'Alone with the book.', 10);
    await emre.as.mutation(api.clubs.clubs.leave, { clubId });
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    const left = await t.run(async (ctx) => ({
      club: await ctx.db.get(clubId),
      members: await ctx.db.query('clubMembers').collect(),
      posts: await ctx.db.query('clubPosts').collect(),
    }));
    assert.equal(left.club, null);
    assert.equal(left.members.length, 0);
    assert.equal(left.posts.length, 0);
  });

  it('transfers ownership on request', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    await elif.as.mutation(api.clubs.clubs.transferOwnership, { clubId, userId: people[0].userId });
    assert.equal((await people[0].as.query(api.clubs.posts.page, { clubId }))?.me.role, 'owner');
    assert.equal((await elif.as.query(api.clubs.posts.page, { clubId }))?.me.role, 'moderator');
  });

  it('deletes a club for everyone at once, then purges it', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, inviteCode, people } = await joined(t, elif, 'Emre');
    await post(people[0], clubId, 'First thoughts.', 3);
    await elif.as.mutation(api.clubs.clubs.deleteClub, { clubId });
    assert.equal(await errorCode(people[0].as.query(api.clubs.posts.page, { clubId })), 'not_found');
    assert.equal((await people[0].as.query(api.clubs.clubs.mine, {}))?.clubs.length, 0);
    assert.equal(await people[0].as.query(api.clubs.clubs.preview, { code: inviteCode }), null);
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    const rows = await t.run(async (ctx) => (await ctx.db.query('clubPosts').collect()).length);
    assert.equal(rows, 0);
  });
});

describe('spoiler-safe discussion', () => {
  it('never sends the text of a post past your place, only a count per chapter', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await post(elif, clubId, 'Maria Puder dies at the end.', 92, { chapterIndex: 14, chapterTitle: 'The Letter' });
    await post(elif, clubId, 'The diary begins.', 8, { chapterIndex: 1 });
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 20 });

    const page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.ok(page);
    assert.deepEqual(
      page.posts.map((p) => p.body),
      ['The diary begins.'],
    );
    assert.equal(page.aheadTotal, 1);
    assert.deepEqual(page.ahead, [{ chapterIndex: 14, fromPct: 92, toPct: 92, count: 1 }]);
    // Neither the text nor the chapter's title leaves the server.
    const wire = JSON.stringify(page);
    assert.ok(!wire.includes('Maria Puder'));
    assert.ok(!wire.includes('The Letter'));
  });

  it('shows posts further on only when the reader asks, marked as ahead', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await post(elif, clubId, 'Berlin chapter!', 50);
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 10 });
    const revealed = await emre.as.query(api.clubs.posts.page, { clubId, revealUpTo: 50 });
    assert.equal(revealed?.posts.length, 1);
    assert.equal(revealed?.posts[0].ahead, true);
    assert.equal(revealed?.aheadTotal, 0);

    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 60 });
    const caughtUp = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(caughtUp?.posts[0].ahead, false);
  });

  it('allows a half-percent margin for editions, and hides nothing once finished', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await post(elif, clubId, 'Same page.', 10.4);
    await post(elif, clubId, 'Next page.', 10.6);
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 10 });
    let page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.deepEqual(page?.posts.map((p) => p.body), ['Same page.']);
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 40, finished: true });
    page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.posts.length, 2);
    assert.equal(page?.me.finished, true);
  });

  it('puts a reply at the later of the two places, so a reply never leaks', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre', 'Lina');
    const [emre, lina] = people;
    const { postId } = await post(elif, clubId, 'What did you think of the portrait?', 30);
    // Emre is further on and answers with what he knows.
    const reply = await post(emre, clubId, 'Wait until you see who painted it.', 70, { parentId: postId });
    assert.equal(reply.positionPct, 70);
    // Lina, at 35%, sees the question but not the answer.
    await lina.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 35 });
    const page = await lina.as.query(api.clubs.posts.page, { clubId });
    assert.deepEqual(page?.posts.map((p) => p.body), ['What did you think of the portrait?']);
    assert.equal(page?.aheadTotal, 1);
    // A reply written from earlier in the book still sits at its parent's place.
    const early = await post(lina, clubId, 'Following along!', 35, { parentId: reply.postId });
    assert.equal(early.positionPct, 70);
  });

  it('always shows your own posts and moves your place forward when you post', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId } = await club(elif);
    await post(elif, clubId, 'Notes from the middle.', 55);
    const page = await elif.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.posts.length, 1);
    assert.equal(page?.posts[0].mine, true);
    assert.equal(page?.me.progressPct, 55);
  });

  it('hides posts between people who blocked each other, both ways', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await post(elif, clubId, 'Hello club.', 1);
    await post(emre, clubId, 'Hi!', 1);
    await elif.as.mutation(api.social.friends.block, { userId: emre.userId });
    const forElif = await elif.as.query(api.clubs.posts.page, { clubId });
    const forEmre = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.deepEqual(forElif?.posts.map((p) => p.body), ['Hello club.']);
    assert.deepEqual(forEmre?.posts.map((p) => p.body), ['Hi!']);
    assert.equal(forElif?.blockedHidden, true);
    assert.equal(forEmre?.blockedHidden, true);
  });

  it('hides a member’s percentage when they ask', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 42 });
    await emre.as.mutation(api.clubs.clubs.setProgressHidden, { clubId, hidden: true });
    const page = await elif.as.query(api.clubs.posts.page, { clubId });
    const row = page?.members.find((m) => m.userId === emre.userId);
    assert.equal(row?.progressPct, null);
    assert.equal(row?.progressHidden, true);
    // Still their own number for themselves.
    const own = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(own?.members.find((m) => m.me)?.progressPct, 42);
  });

  it('starts over with a new book: old posts and progress stay with the old one', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    await post(people[0], clubId, 'Old book talk.', 10);
    vi.advanceTimersByTime(1000);
    await elif.as.mutation(api.clubs.clubs.setBook, {
      clubId,
      book: { title: 'Moby-Dick', author: 'Herman Melville', source: 'gutenberg:2701' },
    });
    const page = await people[0].as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.club.book?.title, 'Moby-Dick');
    assert.equal(page?.club.book?.source, 'gutenberg:2701');
    assert.deepEqual(page?.club.pastBooks.map((b) => b.title), [BOOK.title]);
    assert.equal(page?.posts.length, 0);
    assert.equal(page?.me.progressPct, null);
  });

  it('counts unread posts you can safely read, not your own and not ahead', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    await emre.as.mutation(api.clubs.posts.markRead, { clubId });
    vi.advanceTimersByTime(1000);
    await emre.as.mutation(api.clubs.clubs.setProgress, { clubId, pct: 30 });
    await post(elif, clubId, 'Safe for you.', 20);
    await post(elif, clubId, 'Not yet.', 80);
    await post(emre, clubId, 'Mine.', 25);
    let mine = await emre.as.query(api.clubs.clubs.mine, {});
    // Posting marks the club read.
    assert.equal(mine?.clubs[0].unread, 0);
    vi.advanceTimersByTime(1000);
    await post(elif, clubId, 'Another safe one.', 22);
    mine = await emre.as.query(api.clubs.clubs.mine, {});
    assert.equal(mine?.clubs[0].unread, 1);
  });
});

describe('moderation', () => {
  it('lets the writer delete and a moderator remove; the text is gone from the server', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre', 'Lina');
    const [emre, lina] = people;
    const a = await post(emre, clubId, 'Rude post.', 5);
    await post(lina, clubId, 'Reply to rude post.', 5, { parentId: a.postId });
    const b = await post(emre, clubId, 'Another one.', 6);
    assert.equal(await errorCode(lina.as.mutation(api.clubs.posts.remove, { postId: b.postId })), 'not_allowed');
    await elif.as.mutation(api.clubs.posts.remove, { postId: a.postId });
    await emre.as.mutation(api.clubs.posts.remove, { postId: b.postId });

    const page = await lina.as.query(api.clubs.posts.page, { clubId });
    const marker = page?.posts.find((p) => p.id === a.postId);
    assert.equal(marker?.removed, true);
    assert.equal(marker?.removedByModerator, true);
    assert.equal(marker?.body, '');
    assert.equal(page?.posts.find((p) => p.id === b.postId), undefined);
    const stored = await t.run(async (ctx) => ctx.db.get(a.postId));
    assert.equal(stored?.body, '');
  });

  it('files a report with the post and can block its writer', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    const { postId } = await post(emre, clubId, 'The ending: everyone dies.', 2);
    await elif.as.mutation(api.clubs.posts.report, { clubId, postId, reason: 'spoiler', alsoBlock: true });
    const reports = await t.run(async (ctx) => ctx.db.query('reports').collect());
    assert.equal(reports.length, 1);
    assert.equal(reports[0].reason, 'spoiler');
    assert.equal(reports[0].postId, postId);
    assert.equal(reports[0].excerpt, 'The ending: everyone dies.');
    const page = await elif.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.posts.length, 0);
    assert.equal(page?.blockedHidden, true);
  });

  it('removes a deleted account from every club and hands its clubs over', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId, people } = await joined(t, elif, 'Emre');
    const [emre] = people;
    const { postId } = await post(elif, clubId, 'My thoughts.', 3);
    await post(emre, clubId, 'Agreed.', 3, { parentId: postId });
    await post(elif, clubId, 'Solo thought.', 4);
    await t.mutation(internal.social.account.beginDeletion, { userId: elif.userId });
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    const page = await emre.as.query(api.clubs.posts.page, { clubId });
    assert.equal(page?.me.role, 'owner');
    assert.equal(page?.members.length, 1);
    assert.deepEqual(
      page?.posts.map((p) => [p.body, p.removed]),
      [
        ['', true],
        ['Agreed.', false],
      ],
    );
    const left = await t.run(async (ctx) => ctx.db.query('clubPosts').withIndex('by_authorId', (q) => q.eq('authorId', elif.userId)).collect());
    assert.equal(left.length, 0);
  });
});

describe('limits', () => {
  it('keeps posts to 1,000 characters of plain text', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId } = await club(elif);
    assert.equal(await errorCode(post(elif, clubId, 'x'.repeat(1001), 1)), 'invalid_argument');
    assert.equal(await errorCode(post(elif, clubId, '  \n ', 1)), 'invalid_argument');
    await post(elif, clubId, 'ü'.repeat(1000), 1);
  });

  it('allows 30 posts an hour per club', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { clubId } = await club(elif);
    for (let i = 0; i < 30; i++) await post(elif, clubId, `Post ${i}`, 1);
    assert.equal(await errorCode(post(elif, clubId, 'One too many', 1)), 'rate_limited');
    vi.advanceTimersByTime(HOUR + 1000);
    await post(elif, clubId, 'Fresh hour', 1);
  });

  it('allows three new clubs a day and ten clubs in all', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    for (let i = 0; i < 3; i++) await club(elif, `Club ${i}`);
    assert.equal(await errorCode(club(elif, 'Club 4')), 'rate_limited');

    const owners: Person[] = [];
    for (let i = 0; i < 10; i++) owners.push(await person(t, `Owner${i}`));
    const emre = await person(t, 'Emre');
    for (let i = 0; i < 10; i++) {
      const c = await club(owners[i], `Club ${i}`);
      if (i < 10) await emre.as.mutation(api.clubs.clubs.join, { code: c.inviteCode });
    }
    const extra = await club(owners[0], 'One more');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.join, { code: extra.inviteCode })), 'club_limit');
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.create, { name: 'Own club' })), 'club_limit');
  });

  it('caps a club at 30 members', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { inviteCode } = await club(elif);
    for (let i = 0; i < 29; i++) {
      const p = await person(t, `Reader${i}`);
      await p.as.mutation(api.clubs.clubs.join, { code: inviteCode });
    }
    const late = await person(t, 'Late');
    assert.equal((await late.as.query(api.clubs.clubs.preview, { code: inviteCode }))?.full, true);
    assert.equal(await errorCode(late.as.mutation(api.clubs.clubs.join, { code: inviteCode })), 'club_full');
  });

  it('limits joins to 20 a day', async () => {
    const t = convexTest(schema, modules);
    const emre = await person(t, 'Emre');
    const owner = await person(t, 'Owner');
    const codes: string[] = [];
    for (let i = 0; i < 3; i++) codes.push((await club(owner, `C${i}`)).inviteCode);
    // Re-joining an existing club still counts as an attempt.
    for (let i = 0; i < 20; i++) await emre.as.mutation(api.clubs.clubs.join, { code: codes[i % 3] });
    assert.equal(await errorCode(emre.as.mutation(api.clubs.clubs.join, { code: codes[0] })), 'rate_limited');
  });
});

describe('invite page', () => {
  it('serves the club page, a 404 for a dead code, and limits opens per IP', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const { inviteCode } = await club(elif, 'Pazar <Okurları>');
    const res = await t.fetch(`/v1/club/${inviteCode}`, { headers: { 'cf-connecting-ip': '1.2.3.4' } });
    assert.equal(res.status, 200);
    const html = await res.text();
    assert.ok(html.includes(`kachaow://club/${inviteCode}`));
    assert.ok(html.includes('Pazar &#60;Okurları&#62;'));
    assert.ok(html.includes(BOOK.title));

    const tr = await t.fetch(`/v1/club/${inviteCode}`, {
      headers: { 'cf-connecting-ip': '1.2.3.5', 'accept-language': 'tr-TR' },
    });
    assert.ok((await tr.text()).includes('kitap kulübüne davet edildin'));

    const dead = await t.fetch('/v1/club/nothinghere', { headers: { 'cf-connecting-ip': '1.2.3.6' } });
    assert.equal(dead.status, 404);

    for (let i = 0; i < 59; i++) {
      await t.fetch(`/v1/club/${inviteCode}`, { headers: { 'cf-connecting-ip': '9.9.9.9' } });
    }
    const last = await t.fetch(`/v1/club/${inviteCode}`, { headers: { 'cf-connecting-ip': '9.9.9.9' } });
    assert.equal(last.status, 200);
    const limited = await t.fetch(`/v1/club/${inviteCode}`, { headers: { 'cf-connecting-ip': '9.9.9.9' } });
    assert.equal(limited.status, 429);
  });
});
