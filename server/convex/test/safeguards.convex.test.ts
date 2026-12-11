// @vitest-environment edge-runtime
/// <reference types="vite/client" />
import assert from 'node:assert/strict';
import { convexTest } from 'convex-test';
import { afterEach, beforeEach, describe, it, vi } from 'vitest';

import { api, internal } from '../convex/_generated/api';
import schema from '../convex/schema';

const modules = import.meta.glob('../convex/**/*.ts');
const DAY = 24 * 60 * 60 * 1000;
type T = ReturnType<typeof convexTest>;

async function errorData(p: Promise<unknown>): Promise<Record<string, unknown>> {
  try {
    await p;
  } catch (e) {
    const data = (e as { data?: Record<string, unknown> }).data;
    if (data?.code) return data;
    throw e;
  }
  throw new Error('expected an error');
}

async function person(t: T, name: string) {
  const { userId, sessionId } = await t.run(async (ctx) => {
    const userId = await ctx.db.insert('users', { name, createdAt: Date.now(), inviteCode: `inv${name.toLowerCase()}xxxx` });
    const sessionId = await ctx.db.insert('authSessions', { userId, expirationTime: Date.now() + DAY });
    return { userId, sessionId };
  });
  const as = t.withIdentity({ subject: `${userId}|${sessionId}` });
  await as.mutation(api.social.profile.completeSetup, {
    displayName: name,
    username: name.toLowerCase(),
    shareActivity: true,
    confirmAge: true,
  });
  return { userId, as };
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date('2026-12-11T12:00:00Z'));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete process.env.ALERT_NTFY_URL;
});

describe('credit meters', () => {
  it('one row per purchase key, pooled and refundable', async () => {
    const t = convexTest(schema, modules);
    const now = Date.now();
    const limits = { monthlyUnits: 1000, requestsPerMinute: 100 };
    const a = await t.mutation(internal.tts.usage.reserve, { key: 'purchase:p1', plan: 'lifetime', tier: 'pro', units: 600, nowMs: now, ...limits });
    assert.equal(a.ok, true);
    const b = await t.mutation(internal.tts.usage.reserve, { key: 'purchase:p1', plan: 'lifetime', tier: 'pro', units: 600, nowMs: now, ...limits });
    assert.equal(b.ok, false);
    await t.mutation(internal.tts.usage.refund, { key: 'purchase:p1', units: 100, nowMs: now });
    const snap = await t.query(internal.tts.usage.snapshot, { key: 'purchase:p1', nowMs: now, ...limits });
    assert.deepEqual([snap.used, snap.remaining], [500, 500]);
    const rows = await t.run((ctx) => ctx.db.query('ttsMeters').collect());
    assert.equal(rows.length, 1);
    assert.equal(rows[0].plan, 'lifetime');
  });
});

describe('devices', () => {
  it('limit, authorized removal, and pruning in the sweep', async () => {
    const t = convexTest(schema, modules);
    const now = Date.now();
    const touch = (hash: string, nowMs = now) =>
      t.mutation(internal.tts.devices.touch, { purchaseKey: 'sub:s', deviceHash: hash, name: hash, max: 2, nowMs });
    assert.equal((await touch('a'.repeat(32))).ok, true);
    assert.equal((await touch('b'.repeat(32))).ok, true);
    const third = await touch('c'.repeat(32));
    assert.equal(third.ok, false);

    const notAllowed = await t.mutation(internal.tts.devices.remove, {
      purchaseKey: 'sub:s', requesterHash: 'c'.repeat(32), targetHash: 'b'.repeat(32), nowMs: now,
    });
    assert.equal(notAllowed, 'not_allowed');
    const otherPurchase = await t.mutation(internal.tts.devices.remove, {
      purchaseKey: 'sub:other', requesterHash: 'a'.repeat(32), targetHash: 'b'.repeat(32), nowMs: now,
    });
    assert.equal(otherPurchase, 'not_allowed');
    const removed = await t.mutation(internal.tts.devices.remove, {
      purchaseKey: 'sub:s', requesterHash: 'a'.repeat(32), targetHash: 'b'.repeat(32), nowMs: now,
    });
    assert.equal(removed, 'removed');
    const list = await t.query(internal.tts.devices.list, { purchaseKey: 'sub:s', currentHash: 'a'.repeat(32), nowMs: now });
    assert.deepEqual(list.map((d) => [d.name, d.current]), [['a'.repeat(32), true]]);

    // 31 days later everything idle is gone except the removed one's hold… which ends at the same time.
    vi.setSystemTime(now + 31 * DAY);
    await t.mutation(internal.maintenance.sweep, {});
    const left = await t.run((ctx) => ctx.db.query('proDevices').collect());
    assert.equal(left.length, 0);
  });
});

describe('alerts', () => {
  it('de-duplicates per kind and key for a day and posts one plain line', async () => {
    const t = convexTest(schema, modules);
    const posts: Array<{ url: string; body: unknown }> = [];
    vi.stubGlobal('fetch', async (url: string, init?: RequestInit) => {
      posts.push({ url, body: init?.body });
      return new Response('ok');
    });
    process.env.ALERT_NTFY_URL = 'https://ntfy.example/topic';
    const now = Date.now();
    const claim = (alertKey: string, nowMs = now) =>
      t.mutation(internal.tts.alerts.claim, { alertKey, line: `kachaow alert ${alertKey}`, nowMs });
    assert.equal(await claim('devices:abc'), true);
    assert.equal(await claim('devices:abc', now + 60_000), false);
    assert.equal(await claim('quota_early:abc', now + 60_000), true, 'other kind');
    assert.equal(await claim('devices:abc', now + DAY + 1), true, 'next day');
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    assert.equal(posts.length, 3);
    assert.equal(posts[0].url, 'https://ntfy.example/topic');
    assert.equal(posts[0].body, 'kachaow alert devices:abc');
  });

  it('skips silently without ALERT_NTFY_URL', async () => {
    const t = convexTest(schema, modules);
    const spy = vi.fn();
    vi.stubGlobal('fetch', spy);
    await t.mutation(internal.tts.alerts.claim, { alertKey: 'devices:x', line: 'x', nowMs: Date.now() });
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    assert.equal(spy.mock.calls.length, 0);
  });
});

describe('account safeguards', () => {
  it('limits new accounts per device and server-wide', async () => {
    const t = convexTest(schema, modules);
    for (let i = 0; i < 3; i++) await t.mutation(internal.social.limits.signUp, { deviceId: 'install-0001' });
    const err = await errorData(t.mutation(internal.social.limits.signUp, { deviceId: 'install-0001' }));
    assert.equal(err.code, 'rate_limited');
    assert.ok(Number(err.retryAfterMs) > 0);
    await t.mutation(internal.social.limits.signUp, { deviceId: 'install-0002' });
    await t.mutation(internal.social.limits.signUp, {});
  });

  it('username: first claim free, then one change per 30 days with the next date', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif'); // first claim at setup: no cooldown
    const changedAt = Date.now();
    await elif.as.mutation(api.social.profile.claimUsername, { username: 'elif.reads' });
    const err = await errorData(elif.as.mutation(api.social.profile.claimUsername, { username: 'elif.two' }));
    assert.equal(err.code, 'username_cooldown');
    const retryAt = Number(err.retryAt);
    assert.ok(Math.abs(retryAt - (changedAt + 30 * DAY)) < 1000);
    const me = await elif.as.query(api.social.profile.me, {});
    assert.equal(me?.usernameChangeAt, retryAt);
    vi.setSystemTime(retryAt + 1);
    await elif.as.mutation(api.social.profile.claimUsername, { username: 'elif.two' });
  });

  it('limits invite resets per hour and redemptions per day', async () => {
    const t = convexTest(schema, modules);
    const elif = await person(t, 'Elif');
    for (let i = 0; i < 3; i++) await elif.as.mutation(api.social.profile.resetInviteCode, {});
    assert.equal((await errorData(elif.as.mutation(api.social.profile.resetInviteCode, {}))).code, 'rate_limited');

    const lina = await person(t, 'Lina');
    const codes: string[] = [];
    for (let i = 0; i < 21; i++) {
      const p = await person(t, `Reader${i}`);
      const me = await p.as.query(api.social.profile.me, {});
      codes.push(me!.inviteCode!);
    }
    for (let i = 0; i < 20; i++) {
      await lina.as.mutation(api.social.friends.sendRequest, { code: codes[i], deviceId: 'install-lina' });
    }
    const err = await errorData(lina.as.mutation(api.social.friends.sendRequest, { code: codes[20], deviceId: 'install-lina' }));
    assert.equal(err.code, 'rate_limited');
  });
});

describe('cloud Ask counter', () => {
  it('counts questions per key per month and stops at the limit', async () => {
    const t = convexTest(schema, modules);
    const now = Date.now();
    const ask = (nowMs = now) => t.mutation(internal.cloud.asks.consume, { key: 'sub:u', limit: 2, nowMs });
    assert.equal((await ask()).ok, true);
    const second = await ask();
    assert.deepEqual([second.ok, second.used, second.remaining], [true, 2, 0]);
    assert.equal((await ask()).ok, false);
    assert.equal((await t.mutation(internal.cloud.asks.consume, { key: 'sub:u', limit: 0, nowMs: now })).ok, false, 'Pro: none');
    // Next month starts over.
    assert.equal((await ask(Date.UTC(2027, 0, 2))).ok, true);
    const snap = await t.query(internal.cloud.asks.snapshot, { key: 'sub:u', limit: 300, nowMs: Date.UTC(2027, 0, 2) });
    assert.deepEqual([snap.used, snap.remaining], [1, 299]);
  });
});
