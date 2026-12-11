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

type T = ReturnType<typeof convexTest>;

/** A signed-in person: a users row, a session, and a client acting as them. */
async function person(t: T, name: string, opts: { setup?: boolean } = {}) {
  const { userId, sessionId } = await t.run(async (ctx) => {
    const userId = await ctx.db.insert('users', { name, createdAt: Date.now(), inviteCode: `inv${name.toLowerCase()}xx` });
    const sessionId = await ctx.db.insert('authSessions', { userId, expirationTime: Date.now() + DAY });
    await ctx.db.insert('authAccounts', { userId, provider: 'apple', providerAccountId: `sub-${name}` });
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
  return { userId, sessionId, as };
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

async function befriend(a: Awaited<ReturnType<typeof person>>, b: Awaited<ReturnType<typeof person>>, bName: string) {
  await a.as.mutation(api.social.friends.sendRequest, { username: bName });
  await b.as.mutation(api.social.friends.respond, { userId: a.userId, accept: true });
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date('2026-12-11T12:00:00Z'));
});
afterEach(() => {
  vi.useRealTimers();
});

describe('profile and usernames', () => {
  it('is signed out without an identity', async () => {
    const t = convexTest(schema, modules);
    assert.equal(await t.query(api.social.profile.me, {}), null);
    assert.equal(await errorCode(t.mutation(api.social.profile.claimUsername, { username: 'elif' })), 'not_signed_in');
  });

  it('completes setup with share-activity as a visible, stored choice', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const me = await elif.as.query(api.social.profile.me, {});
    assert.ok(me);
    assert.equal(me.username, 'elif');
    assert.equal(me.displayName, 'Elif');
    assert.equal(me.shareActivity, true);
    assert.equal(me.ageConfirmed, true);
    assert.equal(me.setupComplete, true);
    assert.deepEqual(me.providers, ['apple']);
  });

  it('needs the 16+ confirmation', async () => {
    const t = convexTest(schema, modules);
    const p = await person(t, 'Kid', { setup: false });
    const code = await errorCode(
      p.as.mutation(api.social.profile.completeSetup, {
        displayName: 'Kid',
        username: 'kid',
        shareActivity: true,
        confirmAge: false,
      }),
    );
    assert.equal(code, 'age_not_confirmed');
  });

  it('gives one owner per normalized name (Turkish I included)', async () => {
    const t = convexTest(schema, modules);
    await person(t, 'Elif');
    const other = await person(t, 'Other', { setup: false });
    assert.equal(await errorCode(other.as.mutation(api.social.profile.claimUsername, { username: 'ELIF' })), 'username_taken');
    assert.equal(await errorCode(other.as.mutation(api.social.profile.claimUsername, { username: 'elıf' })), 'username_taken');
    const check = await other.as.mutation(api.social.profile.checkUsername, { username: 'ELİF' });
    assert.deepEqual(check, { status: 'taken', normalized: 'elif' });
  });

  it('answers invalid names with a reason, never claims them', async () => {
    const t = convexTest(schema, modules);
    const p = await person(t, 'Pat', { setup: false });
    assert.deepEqual(await p.as.mutation(api.social.profile.checkUsername, { username: 'admin' }), {
      status: 'invalid',
      reason: 'reserved',
    });
    assert.equal(await errorCode(p.as.mutation(api.social.profile.claimUsername, { username: 'a..b' })), 'invalid_username');
  });

  it('allows one change per 30 days, holds the old name, and lets its owner take it back', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const other = await person(t, 'Other');

    await elif.as.mutation(api.social.profile.claimUsername, { username: 'elif.reads' });
    // Old name is held: nobody else can take it.
    assert.equal(await errorCode(other.as.mutation(api.social.profile.claimUsername, { username: 'elif' })), 'username_taken');
    // A second change inside 30 days is refused…
    assert.equal(await errorCode(elif.as.mutation(api.social.profile.claimUsername, { username: 'elif.two' })), 'username_cooldown');
    // …but taking the old one back is fine.
    assert.deepEqual(await elif.as.mutation(api.social.profile.checkUsername, { username: 'elif' }), {
      status: 'available',
      normalized: 'elif',
    });
    await elif.as.mutation(api.social.profile.claimUsername, { username: 'Elif' });
    const me = await elif.as.query(api.social.profile.me, {});
    assert.equal(me?.username, 'Elif');
    assert.equal(me?.heldUsername?.username, 'elif.reads');

    // After the hold the sweep frees it.
    vi.setSystemTime(Date.now() + 31 * DAY);
    await t.mutation(internal.maintenance.sweep, {});
    await other.as.mutation(api.social.profile.claimUsername, { username: 'elif.reads' });
  });

  it('suggests free handles from the display name', async () => {
    const t = convexTest(schema, modules);
    await person(t, 'Elif');
    const p = await person(t, 'Newbie', { setup: false });
    const s = await p.as.mutation(api.social.profile.suggestUsernames, { displayName: 'Elif' });
    assert.ok(s.length > 0);
    assert.ok(!s.includes('elif'));
    assert.ok(s.includes('elif.reads'));
  });

  it('rate-limits the availability check per account', async () => {
    const t = convexTest(schema, modules);
    const p = await person(t, 'Pat', { setup: false });
    for (let i = 0; i < 40; i++) await p.as.mutation(api.social.profile.checkUsername, { username: `pat${i}` });
    assert.equal(await errorCode(p.as.mutation(api.social.profile.checkUsername, { username: 'pat99' })), 'rate_limited');
  });

  it('links the RevenueCat id', async () => {
    const t = convexTest(schema, modules);
    const p = await person(t, 'Pat');
    await p.as.mutation(api.social.profile.linkPurchases, { rcAppUserId: '$RCAnonymousID:abc' });
    const row = await t.run((ctx) => ctx.db.get(p.userId));
    assert.equal(row?.rcAppUserId, '$RCAnonymousID:abc');
  });
});

describe('friends', () => {
  it('requests, accepts and lists both ways', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    const sent = await elif.as.mutation(api.social.friends.sendRequest, { username: '@Lina' });
    assert.equal(sent.relation, 'requested');
    const linaList = await lina.as.query(api.social.friends.list, {});
    assert.equal(linaList?.incoming[0]?.username, 'elif');
    await lina.as.mutation(api.social.friends.respond, { userId: elif.userId, accept: true });
    const elifList = await elif.as.query(api.social.friends.list, {});
    assert.equal(elifList?.friends.length, 1);
    assert.equal(elifList?.friends[0].username, 'lina');
  });

  it('accepts when both ask, and works through invite codes', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    await elif.as.mutation(api.social.friends.sendRequest, { username: 'lina' });
    const r = await lina.as.mutation(api.social.friends.sendRequest, { code: 'invelifxx' });
    assert.equal(r.relation, 'friends');
    const preview = await lina.as.query(api.social.friends.previewInvite, { code: 'invelifxx' });
    assert.equal(preview?.relation, 'friends');
  });

  it('finds exact handles only, and never a blocker', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    assert.equal(await elif.as.mutation(api.social.friends.findByUsername, { username: 'lin' }), null);
    assert.equal((await elif.as.mutation(api.social.friends.findByUsername, { username: 'LINA' }))?.username, 'lina');
    await lina.as.mutation(api.social.friends.block, { userId: elif.userId });
    assert.equal(await elif.as.mutation(api.social.friends.findByUsername, { username: 'lina' }), null);
    assert.equal(await errorCode(elif.as.mutation(api.social.friends.sendRequest, { username: 'lina' })), 'not_found');
    assert.equal(await errorCode(elif.as.mutation(api.social.friends.sendRequest, { code: 'invlinaxx' })), 'not_found');
  });

  it('enforces the friend cap', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    await t.run(async (ctx) => {
      for (let i = 0; i < 200; i++) {
        const other = await ctx.db.insert('users', { displayName: `F${i}`, username: `f${i}` });
        const [userA, userB] = elif.userId < other ? [elif.userId, other] : [other, elif.userId];
        await ctx.db.insert('friendships', { userA, userB, status: 'accepted', requestedBy: other, createdAt: Date.now() });
      }
    });
    assert.equal(await errorCode(elif.as.mutation(api.social.friends.sendRequest, { username: 'lina' })), 'friend_limit');
    await lina.as.mutation(api.social.friends.sendRequest, { username: 'elif' });
    assert.equal(await errorCode(elif.as.mutation(api.social.friends.respond, { userId: lina.userId, accept: true })), 'friend_limit');
  });

  it('expires pending requests after 30 days', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    await elif.as.mutation(api.social.friends.sendRequest, { username: 'lina' });
    vi.setSystemTime(Date.now() + 31 * DAY);
    await t.mutation(internal.maintenance.sweep, {});
    assert.equal((await lina.as.query(api.social.friends.list, {}))?.incoming.length, 0);
  });

  it('files reports and can block at the same time', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    await befriend(elif, lina, 'lina');
    await elif.as.mutation(api.social.friends.report, { userId: lina.userId, reason: 'name', alsoBlock: true });
    const list = await elif.as.query(api.social.friends.list, {});
    assert.equal(list?.friends.length, 0);
    assert.equal(list?.blocked[0]?.username, 'lina');
    const reports = await t.run((ctx) => ctx.db.query('reports').collect());
    assert.equal(reports[0].targetUsername, 'lina');
  });
});

const book = { state: 'reading' as const, bookTitle: 'Kürk Mantolu Madonna', bookAuthor: 'Sabahattin Ali' };

describe('activity', () => {
  it('shows friends what they read now, then earlier, and keeps one row per person', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    await befriend(elif, lina, 'lina');

    await elif.as.mutation(api.social.activity.beat, book);
    vi.setSystemTime(Date.now() + 2 * 60 * 1000);
    await elif.as.mutation(api.social.activity.beat, book);
    vi.setSystemTime(Date.now() + 2 * 60 * 1000);
    await elif.as.mutation(api.social.activity.beat, { ...book, state: 'listening' });
    const rows = await t.run((ctx) => ctx.db.query('activity').collect());
    assert.equal(rows.length, 1);

    let feed = await lina.as.query(api.social.activity.feed, {});
    assert.equal(feed?.now.length, 1);
    assert.equal(feed?.now[0].state, 'listening');
    assert.equal(feed?.now[0].bookTitle, 'Kürk Mantolu Madonna');

    vi.setSystemTime(Date.now() + 21 * 60 * 1000);
    await elif.as.mutation(api.social.activity.end, { finished: true });
    feed = await lina.as.query(api.social.activity.feed, {});
    assert.equal(feed?.now.length, 0);
    assert.equal(feed?.earlier[0].minutes, 25);
    assert.equal(feed?.earlier[0].finished, true);

    vi.setSystemTime(Date.now() + DAY + 1000);
    assert.equal((await lina.as.query(api.social.activity.feed, {}))?.earlier.length, 0);
    await t.mutation(internal.maintenance.sweep, {});
    assert.equal((await t.run((ctx) => ctx.db.query('activity').collect())).length, 0);
  });

  it('never shows strangers, muted friends, or people who stopped sharing', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    const stranger = await person(t, 'Stranger');
    await stranger.as.mutation(api.social.activity.beat, book);
    await elif.as.mutation(api.social.activity.beat, book);
    // Not friends yet (a pending request is not enough).
    await elif.as.mutation(api.social.friends.sendRequest, { username: 'lina' });
    assert.equal((await lina.as.query(api.social.activity.feed, {}))?.now.length, 0);

    await lina.as.mutation(api.social.friends.respond, { userId: elif.userId, accept: true });
    assert.equal((await lina.as.query(api.social.activity.feed, {}))?.now.length, 1);

    await lina.as.mutation(api.social.friends.setMuted, { userId: elif.userId, muted: true });
    assert.equal((await lina.as.query(api.social.activity.feed, {}))?.now.length, 0);
    await lina.as.mutation(api.social.friends.setMuted, { userId: elif.userId, muted: false });

    await elif.as.mutation(api.social.profile.setShareActivity, { shareActivity: false });
    assert.equal((await lina.as.query(api.social.activity.feed, {}))?.now.length, 0);
    assert.deepEqual(await elif.as.mutation(api.social.activity.beat, book), { shared: false });
    assert.equal((await t.run((ctx) => ctx.db.query('activity').collect())).length, 1); // only the stranger's
  });

  it('clear removes the entry at once (private session)', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    await elif.as.mutation(api.social.activity.beat, book);
    await elif.as.mutation(api.social.activity.clear, {});
    assert.equal((await t.run((ctx) => ctx.db.query('activity').collect())).length, 0);
  });
});

describe('account deletion', () => {
  it('removes everything, revokes sessions, holds the name, anonymizes reports', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    const lina = await person(t, 'Lina');
    const emre = await person(t, 'Emre');
    await befriend(elif, lina, 'lina');
    await emre.as.mutation(api.social.friends.sendRequest, { username: 'elif' });
    await elif.as.mutation(api.social.friends.block, { userId: emre.userId });
    await elif.as.mutation(api.social.friends.report, { userId: emre.userId, reason: 'spam' });
    await elif.as.mutation(api.social.activity.beat, book);
    await t.run(async (ctx) => {
      await ctx.db.insert('authRefreshTokens', { sessionId: elif.sessionId as Id<'authSessions'>, expirationTime: Date.now() + DAY });
    });

    await t.mutation(internal.social.account.beginDeletion, { userId: elif.userId });
    // Gone for everyone at once.
    assert.equal(await elif.as.query(api.social.profile.me, {}), null);
    assert.equal(await errorCode(elif.as.mutation(api.social.activity.beat, book)), 'account_deleted');
    assert.equal((await lina.as.query(api.social.friends.list, {}))?.friends.length, 0);
    await t.finishAllScheduledFunctions(vi.runAllTimers);

    await t.run(async (ctx) => {
      assert.equal(await ctx.db.get(elif.userId), null);
      const byTable = async (table: 'friendships' | 'blocks' | 'activity' | 'authSessions' | 'authRefreshTokens' | 'authAccounts') =>
        (await ctx.db.query(table).collect()).length;
      assert.equal(await byTable('friendships'), 0);
      assert.equal(await byTable('blocks'), 0);
      assert.equal(await byTable('activity'), 0);
      assert.equal(await byTable('authRefreshTokens'), 0);
      assert.equal(await byTable('authSessions'), 2); // Lina's and Emre's
      assert.equal(await byTable('authAccounts'), 2);
      const reports = await ctx.db.query('reports').collect();
      assert.equal(reports[0].reporter, undefined);
      const name = await ctx.db
        .query('usernames')
        .withIndex('by_normalized', (q) => q.eq('normalized', 'elif'))
        .unique();
      assert.equal(name?.userId, undefined);
      assert.ok((name?.heldUntil ?? 0) > Date.now());
    });
    // The name can't be taken during the hold.
    assert.equal(await errorCode(lina.as.mutation(api.social.profile.claimUsername, { username: 'elif' })), 'username_taken');
  });
});
