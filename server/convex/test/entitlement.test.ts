import assert from 'node:assert/strict';
import { describe, expect, it } from 'vitest';

import {
  entitlementFromSubscriber,
  purchaseFromV2,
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
      { active: true, expiresAt: null, plan: 'subscription', tier: 'pro', purchaseKey: null },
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

describe('REST v2 (read-only lookups)', () => {
  const v2 = () => ({ apiKey: 'sk_v2', projectId: 'proj123', entitlementInternalId: 'entl_pro' });

  it('reads the active list by internal entitlement id', async () => {
    const urls: string[] = [];
    const checker = new EntitlementChecker({
      fetch: async (url) => {
        urls.push(String(url));
        return new Response(
          JSON.stringify({ items: [{ entitlement_id: 'entl_pro', expires_at: Date.parse('2030-01-01T00:00:00Z') }] }),
          { status: 200 },
        );
      },
      apiKey: () => 'sk_v1',
      v2,
    });
    const r = await checker.check('user 1');
    expect(r).toEqual({ active: true, expiresAt: '2030-01-01T00:00:00.000Z', plan: 'subscription', tier: 'pro', purchaseKey: null });
    expect(urls[0]).toBe('https://api.revenuecat.com/v2/projects/proj123/customers/user%201/active_entitlements');
  });

  it('other entitlements, empty list or 404 mean not Pro', async () => {
    for (const [status, body] of [
      [200, { items: [{ entitlement_id: 'entl_other', expires_at: null }] }],
      [200, { items: [] }],
      [404, { type: 'resource_missing' }],
    ] as const) {
      const checker = new EntitlementChecker({
        fetch: async () => new Response(JSON.stringify(body), { status }),
        apiKey: () => 'sk_v1',
        v2,
      });
      expect(await checker.check('u')).toEqual({ active: false, expiresAt: null, plan: null, tier: null, purchaseKey: null });
    }
  });

  it('lifetime (no expiry) is active with null expiry', async () => {
    const checker = new EntitlementChecker({
      fetch: async () => new Response(JSON.stringify({ items: [{ entitlement_id: 'entl_pro', expires_at: null }] }), { status: 200 }),
      apiKey: () => '',
      v2,
    });
    expect(await checker.check('u')).toEqual({ active: true, expiresAt: null, plan: 'subscription', tier: 'pro', purchaseKey: null });
  });

  it('falls back to v1 when v2 is not fully configured', async () => {
    const urls: string[] = [];
    const checker = new EntitlementChecker({
      fetch: async (url) => {
        urls.push(String(url));
        return new Response(JSON.stringify({ subscriber: { entitlements: {} } }), { status: 200 });
      },
      apiKey: () => 'sk_v1',
      v2: () => ({ apiKey: 'sk_v2', projectId: '', entitlementInternalId: 'entl_pro' }),
    });
    await checker.check('u');
    expect(urls[0]).toContain('/v1/subscribers/');
  });

  it('5xx is "unavailable", not "not Pro"', async () => {
    const checker = new EntitlementChecker({
      fetch: async () => new Response('', { status: 503 }),
      apiKey: () => '',
      v2,
    });
    await expect(checker.check('u')).rejects.toBeInstanceOf(EntitlementUnavailableError);
  });
});

describe('purchase key and plan', () => {
  const v2 = () => ({ apiKey: 'sk_v2', projectId: 'proj123', entitlementInternalId: 'entl_pro' });
  const ents = (id = 'entl_pro') => ({ object: 'list', items: [{ id, lookup_key: 'pro' }] });

  it('an active subscription is keyed on its RevenueCat id, not the store transaction', () => {
    const subs = {
      items: [
        { id: 'sub_new', gives_access: true, starts_at: 200, store_subscription_identifier: 'GPA.2', entitlements: ents() },
        { id: 'sub_old', gives_access: true, starts_at: 100, store_subscription_identifier: '2000001', entitlements: ents() },
        { id: 'sub_gone', gives_access: false, starts_at: 50, entitlements: ents() },
      ],
    };
    assert.deepEqual(purchaseFromV2(subs, { items: [] }, 'entl_pro'), { plan: 'subscription', purchaseKey: 'sub:sub_old' });
  });

  it('an owned one-time purchase is lifetime; refunded or other entitlements are not', () => {
    const purchases = {
      items: [
        { id: 'purch_refunded', status: 'refunded', purchased_at: 1, entitlements: ents() },
        { id: 'purch_other', status: 'owned', purchased_at: 2, entitlements: ents('entl_other') },
        { id: 'purch_pro', status: 'owned', purchased_at: 3, entitlements: ents() },
      ],
    };
    assert.deepEqual(purchaseFromV2({ items: [] }, purchases, 'entl_pro'), { plan: 'lifetime', purchaseKey: 'purchase:purch_pro' });
  });

  it('a subscription wins over lifetime; nothing found keeps no key', () => {
    const subs = { items: [{ id: 's1', gives_access: true, starts_at: 1, entitlements: ents() }] };
    const purchases = { items: [{ id: 'p1', status: 'owned', purchased_at: 1, entitlements: ents() }] };
    assert.equal(purchaseFromV2(subs, purchases, 'entl_pro').purchaseKey, 'sub:s1');
    assert.deepEqual(purchaseFromV2(null, null, 'entl_pro'), { plan: 'subscription', purchaseKey: null });
  });

  it('v2: two installs restoring the same purchase get the same key', async () => {
    const urls: string[] = [];
    const checker = new EntitlementChecker({
      fetch: async (url) => {
        urls.push(String(url));
        if (url.endsWith('/active_entitlements')) return jsonResponse({ items: [{ entitlement_id: 'entl_pro', expires_at: null }] });
        if (url.endsWith('/subscriptions')) return jsonResponse({ items: [] });
        if (url.endsWith('/purchases')) {
          return jsonResponse({ items: [{ id: 'purch_1', status: 'owned', purchased_at: 5, original_customer_id: 'a', entitlements: ents() }] });
        }
        throw new Error(url);
      },
      apiKey: () => '',
      v2,
    });
    const a = await checker.check('$RCAnonymousID:a');
    const b = await checker.check('$RCAnonymousID:b');
    expect(a).toEqual({ active: true, expiresAt: null, plan: 'lifetime', tier: 'pro', purchaseKey: 'purchase:purch_1' });
    expect(b.purchaseKey).toBe(a.purchaseKey);
    expect(urls.filter((u) => u.includes('/v1/'))).toEqual([]);
  });

  it('v2: a customer without Pro costs one read only', async () => {
    const urls: string[] = [];
    const checker = new EntitlementChecker({
      fetch: async (url) => {
        urls.push(String(url));
        return jsonResponse({ items: [] });
      },
      apiKey: () => '',
      v2,
    });
    await checker.check('u');
    expect(urls.length).toBe(1);
  });

  it('v1: the lifetime product sets the plan and the non-subscription id the key', () => {
    const json = {
      subscriber: {
        entitlements: { pro: { expires_date: null, product_identifier: 'kachaow_pro_lifetime' } },
        non_subscriptions: { kachaow_pro_lifetime: [{ id: 'abc123', store_transaction_id: '2000' }] },
      },
    };
    assert.deepEqual(entitlementFromSubscriber(json, 'pro', NOW), {
      active: true,
      expiresAt: null,
      plan: 'lifetime',
      tier: 'pro',
      purchaseKey: 'purchase:abc123',
    });
    const monthly = subscriber({ expires_date: iso(NOW + 1000), product_identifier: 'kachaow_pro_monthly' });
    const r = entitlementFromSubscriber(monthly, 'pro', NOW);
    assert.equal(r.plan, 'subscription');
    assert.equal(r.purchaseKey, null);
  });
});

describe('Ultra', () => {
  it('v2: the ultra entitlement makes the tier ultra, keyed on the Ultra subscription', async () => {
    const ents = (...ids: string[]) => ({ items: ids.map((id) => ({ id })) });
    const checker = new EntitlementChecker({
      fetch: async (url) => {
        if (url.endsWith('/active_entitlements')) {
          return jsonResponse({ items: [{ entitlement_id: 'entl_pro', expires_at: null }, { entitlement_id: 'entl_ultra', expires_at: Date.parse('2027-01-11T00:00:00Z') }] });
        }
        if (url.endsWith('/subscriptions')) {
          return jsonResponse({ items: [
            { id: 'sub_pro_old', gives_access: true, starts_at: 1, entitlements: ents('entl_pro') },
            { id: 'sub_ultra', gives_access: true, starts_at: 2, entitlements: ents('entl_pro', 'entl_ultra') },
          ] });
        }
        return jsonResponse({ items: [] });
      },
      apiKey: () => '',
      v2: () => ({ apiKey: 'k', projectId: 'p', entitlementInternalId: 'entl_pro', ultraEntitlementInternalId: 'entl_ultra' }),
    });
    expect(await checker.check('u')).toEqual({
      active: true,
      expiresAt: '2027-01-11T00:00:00.000Z',
      plan: 'subscription',
      tier: 'ultra',
      purchaseKey: 'sub:sub_ultra',
    });
  });

  it('unset ultra id: everyone is Pro', async () => {
    const checker = new EntitlementChecker({
      fetch: async (url) =>
        url.endsWith('/active_entitlements')
          ? jsonResponse({ items: [{ entitlement_id: 'entl_ultra', expires_at: null }, { entitlement_id: 'entl_pro', expires_at: null }] })
          : jsonResponse({ items: [] }),
      apiKey: () => '',
      v2: () => ({ apiKey: 'k', projectId: 'p', entitlementInternalId: 'entl_pro', ultraEntitlementInternalId: '' }),
    });
    expect((await checker.check('u')).tier).toBe('pro');
  });

  it('v1: the ultra lookup key wins over pro', () => {
    const json = {
      subscriber: {
        entitlements: {
          pro: { expires_date: iso(NOW + 1000), product_identifier: 'kachaow_ultra_monthly' },
          ultra: { expires_date: iso(NOW + 1000), product_identifier: 'kachaow_ultra_monthly' },
        },
      },
    };
    assert.equal(entitlementFromSubscriber(json, 'pro', NOW, undefined, 'ultra').tier, 'ultra');
    assert.equal(entitlementFromSubscriber(json, 'pro', NOW).tier, 'pro');
  });
});
