import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import {
  entitlementFromSubscriber,
  EntitlementChecker,
  EntitlementUnavailableError,
  isPlausibleAppUserId,
  MemoryEntitlementCache,
} from '../convex/lib/tts/entitlement';
import { FetchLike } from '../convex/lib/tts/types';

const NOW = Date.UTC(2026, 11, 11, 12);
const iso = (ms: number) => new Date(ms).toISOString();

function subscriber(ent?: Record<string, unknown>) {
  return { subscriber: { entitlements: ent ? { pro: ent } : {} } };
}

/** A fetch that answers from [answer] and records calls. */
function mockFetch(answer: (url: string) => Response | Promise<Response>) {
  const calls: Array<{ url: string; init?: RequestInit }> = [];
  const fn: FetchLike = async (url, init) => {
    calls.push({ url, init });
    return answer(url);
  };
  return { fn, calls };
}

const jsonResponse = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

describe('entitlementFromSubscriber', () => {
  it('lifetime (no expiry) is active', () => {
    assert.deepEqual(
      entitlementFromSubscriber(subscriber({ expires_date: null }), 'pro', NOW),
      { active: true, expiresAt: null },
    );
  });

  it('future expiry is active, past expiry is not', () => {
    const future = iso(NOW + 86_400_000);
    assert.equal(
      entitlementFromSubscriber(subscriber({ expires_date: future }), 'pro', NOW).active,
      true,
    );
    assert.equal(
      entitlementFromSubscriber(subscriber({ expires_date: iso(NOW - 1) }), 'pro', NOW).active,
      false,
    );
  });

  it('a running billing grace period keeps it active', () => {
    const r = entitlementFromSubscriber(
      subscriber({
        expires_date: iso(NOW - 1000),
        grace_period_expires_date: iso(NOW + 1000),
      }),
      'pro',
      NOW,
    );
    assert.equal(r.active, true);
    assert.equal(r.expiresAt, iso(NOW + 1000));
  });

  it('missing entitlement or garbage is inactive', () => {
    assert.equal(entitlementFromSubscriber(subscriber(), 'pro', NOW).active, false);
    assert.equal(entitlementFromSubscriber(null, 'pro', NOW).active, false);
    assert.equal(entitlementFromSubscriber({ x: 1 }, 'pro', NOW).active, false);
  });
});

describe('isPlausibleAppUserId', () => {
  it('accepts RevenueCat ids and rejects junk', () => {
    assert.ok(isPlausibleAppUserId('$RCAnonymousID:3f2c9a0b1d'));
    assert.ok(isPlausibleAppUserId('user_42'));
    assert.ok(!isPlausibleAppUserId(''));
    assert.ok(!isPlausibleAppUserId(undefined));
    assert.ok(!isPlausibleAppUserId('has space'));
    assert.ok(!isPlausibleAppUserId('x'.repeat(300)));
  });
});

describe('EntitlementChecker', () => {
  it('calls RevenueCat v1 with the secret key and an encoded id', async () => {
    const m = mockFetch(() => jsonResponse(subscriber({ expires_date: null })));
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'sk_test', now: () => NOW });
    const r = await c.check('$RCAnonymousID:abc');
    assert.equal(r.active, true);
    assert.equal(
      m.calls[0].url,
      'https://api.revenuecat.com/v1/subscribers/%24RCAnonymousID%3Aabc',
    );
    const headers = m.calls[0].init?.headers as Record<string, string>;
    assert.equal(headers.Authorization, 'Bearer sk_test');
  });

  it('caches an active answer for 10 minutes', async () => {
    let now = NOW;
    const m = mockFetch(() => jsonResponse(subscriber({ expires_date: null })));
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => now });
    await c.check('u');
    now += 9 * 60_000;
    await c.check('u');
    assert.equal(m.calls.length, 1);
    now += 2 * 60_000;
    await c.check('u');
    assert.equal(m.calls.length, 2);
  });

  it('caches an inactive answer only briefly (a new purchase gets in fast)', async () => {
    let now = NOW;
    let pro = false;
    const m = mockFetch(() =>
      jsonResponse(subscriber(pro ? { expires_date: null } : undefined)),
    );
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => now });
    assert.equal((await c.check('u')).active, false);
    pro = true;
    now += 30_000;
    assert.equal((await c.check('u')).active, false, 'still cached');
    now += 31_000;
    assert.equal((await c.check('u')).active, true);
  });

  it('does not trust the cache past the entitlement expiry', async () => {
    let now = NOW;
    const m = mockFetch(() =>
      jsonResponse(subscriber({ expires_date: iso(NOW + 60_000) })),
    );
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => now });
    await c.check('u');
    now += 2 * 60_000;
    await c.check('u');
    assert.equal(m.calls.length, 2);
  });

  it('shares one in-flight request between parallel checks', async () => {
    const m = mockFetch(async () => {
      await new Promise((r) => setTimeout(r, 10));
      return jsonResponse(subscriber({ expires_date: null }));
    });
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW });
    await Promise.all([c.check('u'), c.check('u'), c.check('u')]);
    assert.equal(m.calls.length, 1);
  });

  it('unknown customer (404) is simply not Pro', async () => {
    const m = mockFetch(() => jsonResponse({}, 404));
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW });
    assert.equal((await c.check('u')).active, false);
  });

  it('RevenueCat errors throw, unless a recent active answer can serve', async () => {
    let now = NOW;
    let down = false;
    const m = mockFetch(() =>
      down ? jsonResponse({}, 500) : jsonResponse(subscriber({ expires_date: null })),
    );
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => now });
    await c.check('u');
    down = true;
    now += 15 * 60_000;
    assert.equal((await c.check('u')).active, true, 'stale-if-error');
    await assert.rejects(c.check('other'), EntitlementUnavailableError);
  });

  it('network failures and a missing key are "unavailable"', async () => {
    const m = mockFetch(() => {
      throw new TypeError('fetch failed');
    });
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW });
    await assert.rejects(c.check('u'), EntitlementUnavailableError);
    const noKey = new EntitlementChecker({ fetch: m.fn, apiKey: () => '', now: () => NOW });
    await assert.rejects(noKey.check('u'), EntitlementUnavailableError);
  });

  it('shares answers through an injected cache (e.g. a database table)', async () => {
    const m = mockFetch(() => jsonResponse(subscriber({ expires_date: null })));
    const cache = new MemoryEntitlementCache();
    const a = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW, cache });
    const b = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW, cache });
    await a.check('u');
    assert.equal((await b.check('u')).active, true);
    assert.equal(m.calls.length, 1);
  });

  it('a failing cache only costs a lookup', async () => {
    const m = mockFetch(() => jsonResponse(subscriber({ expires_date: null })));
    const broken = {
      get: async () => { throw new Error('db down'); },
      set: async () => { throw new Error('db down'); },
      delete: async () => {},
    };
    const c = new EntitlementChecker({ fetch: m.fn, apiKey: () => 'k', now: () => NOW, cache: broken });
    assert.equal((await c.check('u')).active, true);
  });
});
