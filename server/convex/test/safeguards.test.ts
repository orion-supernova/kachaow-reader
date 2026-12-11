import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'vitest';

import { alertLine, isEarlyExhaustion, keyHashPrefix, MemoryAlertSink } from '../convex/lib/tts/alerts';
import { decideRemove, decideTouch, deviceHashOf, MemoryDeviceStore, pruneAtOf } from '../convex/lib/tts/devices';
import { VoiceCatalog } from '../convex/lib/tts/elevenlabs';
import { EntitlementChecker } from '../convex/lib/tts/entitlement';
import {
  handleDevices,
  handleQuota,
  handleRemoveDevice,
  handleTts,
  ProxyDeps,
  ProxyRequest,
  ProxyResponse,
} from '../convex/lib/tts/handlers';
import { bonusUnitsFrom, decide, GRANT_VALID_MS, MemoryQuotaStore } from '../convex/lib/tts/quota';
import { DEFAULT_ALLOWANCES, monthlyAsksFor, monthlyCreditsFor, resolveAllowances } from '../convex/lib/cloud/plans';
import { creditsOfUnits, minutesFor, resolveTiers, tierSummary, unitsFor, unitsOfCredits } from '../convex/lib/tts/tiers';
import { FetchLike, silentLogger } from '../convex/lib/tts/types';

const DAY = 24 * 60 * 60 * 1000;
const NOW = Date.UTC(2026, 11, 11, 12);
const ENTL = 'entl_pro';

const jsonResponse = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

/**
 * RevenueCat v2 fake: customers -> purchase. Two installs (`a1`, `a2`)
 * restored the same lifetime purchase; `s1` has a subscription.
 */
const customers: Record<string, { sub?: string; purchase?: string; ultra?: boolean }> = {
  a1: { purchase: 'purch_life' },
  a2: { purchase: 'purch_life' },
  s1: { sub: 'sub_month' },
  s2: { sub: 'sub_month' },
  // Ultra products carry both entitlements; an old lifetime purchase too.
  u1: { sub: 'sub_ultra', purchase: 'purch_old', ultra: true },
};
const ULTRA = 'entl_ultra';

interface World {
  deps: ProxyDeps;
  quota: MemoryQuotaStore;
  devices: MemoryDeviceStore;
  alerts: MemoryAlertSink;
  calls: Array<{ url: string; init?: RequestInit }>;
  now: number;
}

function world(): World {
  const w = { calls: [], now: NOW } as unknown as World;
  const fetchFn: FetchLike = async (url, init) => {
    w.calls.push({ url, init });
    const m = url.match(/\/customers\/([^/]+)\/(\w+)$/);
    if (m) {
      const c = customers[decodeURIComponent(m[1])];
      if (!c) return jsonResponse({ items: [] });
      const ents = { items: [{ id: ENTL }] };
      const subEnts = c.ultra ? { items: [{ id: ENTL }, { id: ULTRA }] } : ents;
      if (m[2] === 'active_entitlements') {
        return jsonResponse({
          items: [
            { entitlement_id: ENTL, expires_at: null },
            ...(c.ultra ? [{ entitlement_id: ULTRA, expires_at: Date.UTC(2027, 0, 11) }] : []),
          ],
        });
      }
      if (m[2] === 'subscriptions') {
        return jsonResponse({ items: c.sub ? [{ id: c.sub, gives_access: true, starts_at: 5, entitlements: subEnts }] : [] });
      }
      if (m[2] === 'purchases') {
        return jsonResponse({ items: c.purchase ? [{ id: c.purchase, status: 'owned', purchased_at: 1, entitlements: ents }] : [] });
      }
    }
    if (url.includes('/v2/voices')) return jsonResponse({ voices: [{ voice_id: 'v1', name: 'V' }] });
    if (url.includes('/v1/text-to-speech/')) return new Response('{"audio_base64":"AAAA"}\n', { status: 200 });
    throw new Error(`unexpected ${url}`);
  };
  w.quota = new MemoryQuotaStore();
  w.devices = new MemoryDeviceStore();
  w.alerts = new MemoryAlertSink(() => w.now);
  w.deps = {
    fetch: fetchFn,
    elevenLabsKey: () => 'el',
    entitlements: new EntitlementChecker({
      fetch: fetchFn,
      apiKey: () => '',
      v2: () => ({ apiKey: 'k', projectId: 'p', entitlementInternalId: ENTL, ultraEntitlementInternalId: ULTRA }),
      now: () => w.now,
    }),
    quota: w.quota,
    voices: new VoiceCatalog({ fetch: fetchFn, apiKey: () => 'el', allowIds: () => ['v1'], now: () => w.now }),
    limits: (tier) => ({ monthlyUnits: tier === 'ultra' ? 10000 : 4000, requestsPerMinute: 1000 }),
    askLimit: (tier) => (tier === 'ultra' ? 300 : 0),
    tiers: () => resolveTiers({}),
    maxCharsPerRequest: () => 2500,
    devices: w.devices,
    maxDevices: () => 2,
    alerts: w.alerts,
    now: () => w.now,
    logger: silentLogger,
  };
  return w;
}

function req(user: string, opts: { body?: unknown; device?: string; method?: string } = {}): ProxyRequest {
  const headers: Record<string, string> = { 'x-rc-app-user-id': user };
  if (opts.device) {
    headers['x-device-id'] = opts.device;
    headers['x-device-name'] = `Phone ${opts.device}`;
  }
  return { method: opts.method ?? 'POST', header: (n) => headers[n.toLowerCase()], body: opts.body };
}

const tts = (w: World, user: string, text: string, extra: { tier?: string; device?: string } = {}) =>
  handleTts(req(user, { body: { voiceId: 'v1', text, tier: extra.tier }, device: extra.device }), w.deps);

function body(r: ProxyResponse): Record<string, unknown> {
  assert.ok('json' in r);
  return r.json as Record<string, unknown>;
}
const code = (r: ProxyResponse) => (body(r).error as { code: string } | undefined)?.code;

describe('tiers and units', () => {
  it('maps tiers to models from env, never outside the allow-list', () => {
    assert.deepEqual(resolveTiers({}), {
      standard: { model: 'eleven_v4_turbo', weight: 1 },
      premium: { model: 'eleven_v4', weight: 2 },
    });
    const t = resolveTiers({ standardModel: 'eleven_flash_v2_5', premiumModel: 'eleven_v3', premiumWeight: '2.5' });
    assert.equal(t.standard.model, 'eleven_flash_v2_5', 'the old models stay selectable (rollback)');
    assert.equal(t.premium.model, 'eleven_v4', 'unknown or excluded model (v3) falls back');
    assert.equal(resolveTiers({ premiumModel: 'eleven_multilingual_v2' }).premium.model, 'eleven_multilingual_v2');
    assert.equal(t.premium.weight, 2.5);
    assert.equal(resolveTiers({ premiumWeight: '0.1' }).premium.weight, 2, 'weights below 1 are refused');
  });

  it('plan allowances come from env in credits (1 credit = 900 units)', () => {
    const env: Record<string, string> = { ULTRA_MONTHLY_CREDITS: '500', PRO_MONTHLY_CREDITS: '0', ULTRA_MONTHLY_ASKS: 'x' };
    const a = resolveAllowances((n) => env[n]);
    assert.deepEqual(a, { proMonthlyCredits: 0, ultraMonthlyCredits: 500, ultraMonthlyAsks: 300 });
    assert.deepEqual(resolveAllowances(() => undefined), DEFAULT_ALLOWANCES);
    assert.equal(monthlyCreditsFor('pro', DEFAULT_ALLOWANCES), 30);
    assert.equal(monthlyCreditsFor('ultra', DEFAULT_ALLOWANCES), 300);
    assert.equal(monthlyAsksFor('pro', DEFAULT_ALLOWANCES), 0);
    assert.equal(unitsOfCredits(30), 27_000);
    assert.equal(creditsOfUnits(27_000 - 1), 29.9);
  });

  it('top-up grants: unexpired remainder only', () => {
    const t = NOW;
    const grants = [
      { remainingCredits: 120, grantedAt: t - 10, expiresAt: t - 10 + GRANT_VALID_MS },
      { remainingCredits: 300, grantedAt: t - GRANT_VALID_MS - 1, expiresAt: t - 1 },
    ];
    assert.equal(bonusUnitsFrom(grants, t), 120 * 900);
    const q = decide(undefined, 30 * 900 + 1, { monthlyUnits: 30 * 900, requestsPerMinute: 10, bonusUnits: bonusUnitsFrom(grants, t) }, t);
    assert.equal(q.ok, true, 'bonus is used after the monthly allowance');
  });

  it('converts units to minutes per tier', () => {
    assert.equal(unitsFor(101, 2), 202);
    assert.equal(unitsFor(3, 1.5), 5);
    assert.equal(minutesFor(90_000, 1), 100);
    assert.equal(minutesFor(90_000, 2), 50);
    assert.deepEqual(tierSummary(resolveTiers({}), 90_000, 100_000), [
      { id: 'standard', weight: 1, minutesLeft: 100, minutesTotal: 111 },
      { id: 'premium', weight: 2, minutesLeft: 50, minutesTotal: 55 },
    ]);
  });

  it('Premium charges twice and uses the Premium model', async () => {
    const w = world();
    const std = await tts(w, 's1', 'x'.repeat(100), { device: 'device-0001' });
    assert.equal(std.status, 200);
    assert.equal(std.headers['X-Tts-Units'], '100');
    const prem = await tts(w, 's1', 'x'.repeat(100), { tier: 'premium', device: 'device-0001' });
    assert.equal(prem.headers['X-Tts-Units'], '200');
    assert.equal(w.quota.docs.get('sub:sub_month')?.units, 300);
    const models = w.calls
      .filter((c) => c.url.includes('text-to-speech'))
      .map((c) => JSON.parse(String(c.init?.body)).model_id);
    assert.deepEqual(models, ['eleven_v4_turbo', 'eleven_v4']);
    const bad = await tts(w, 's1', 'hi', { tier: 'PREMIUM' });
    assert.equal(bad.status, 400);
  });
});

describe('quota pooling and plan allowances', () => {
  it('two installs of one purchase share one allowance', async () => {
    const w = world();
    assert.equal((await tts(w, 'a1', 'x'.repeat(1000))).status, 200);
    assert.equal((await tts(w, 'a2', 'x'.repeat(1000))).status, 200);
    assert.equal(w.quota.docs.get('purchase:purch_life')?.units, 2000);
    assert.equal(w.quota.docs.size, 1);
  });

  it('Pro (any plan) and Ultra get their own allowances, shown in the quota endpoint', async () => {
    const w = world();
    const life = body(await handleQuota(req('a1', { method: 'GET' }), w.deps));
    assert.deepEqual([life.tier, life.plan, life.limit], ['pro', 'lifetime', 4000]);
    const sub = body(await handleQuota(req('s1', { method: 'GET' }), w.deps));
    assert.deepEqual([sub.tier, sub.plan, sub.limit], ['pro', 'subscription', 4000]);
    assert.deepEqual((sub.cloudAsk as { limit: number }).limit, 0, 'no cloud Ask on Pro');
    const ultra = body(await handleQuota(req('u1', { method: 'GET' }), w.deps));
    assert.deepEqual([ultra.tier, ultra.plan, ultra.limit], ['ultra', 'subscription', 10000]);
    assert.equal(ultra.resetsAt, '2027-01-01T00:00:00.000Z');
    assert.deepEqual(ultra.credits, { limit: 11.1, used: 0, remaining: 11.1 });
    assert.deepEqual(ultra.cloudAsk, { limit: 300, used: 0, remaining: 300, resetsAt: '2027-01-01T00:00:00.000Z' });
    assert.deepEqual(ultra.tiers, [
      { id: 'standard', weight: 1, minutesLeft: 11, minutesTotal: 11 },
      { id: 'premium', weight: 2, minutesLeft: 5, minutesTotal: 5 },
    ]);
    // Ultra is metered on the subscription that grants Ultra, not the old lifetime.
    await tts(w, 'u1', 'hello');
    assert.equal(w.quota.docs.get('sub:sub_ultra')?.units, 5);
  });

  it('falls back to the app user id without a purchase', async () => {
    const w = world();
    w.deps.entitlements = new EntitlementChecker({
      fetch: async (url) =>
        url.endsWith('/active_entitlements')
          ? jsonResponse({ items: [{ entitlement_id: ENTL, expires_at: null }] })
          : jsonResponse({ items: [] }),
      apiKey: () => '',
      v2: () => ({ apiKey: 'k', projectId: 'p', entitlementInternalId: ENTL }),
      now: () => w.now,
    });
    assert.equal((await tts(w, 'promo', 'hello')).status, 200);
    assert.equal(w.quota.docs.get('user:promo')?.units, 5);
  });
});

describe('device limit', () => {
  it('admits up to the limit, then answers 409 with the devices', async () => {
    const w = world();
    assert.equal((await tts(w, 'a1', 'hi', { device: 'device-0001' })).status, 200);
    assert.equal((await tts(w, 'a2', 'hi', { device: 'device-0002' })).status, 200);
    const third = await tts(w, 'a2', 'hi', { device: 'device-0003' });
    assert.equal(third.status, 409);
    assert.equal(code(third), 'device_limit');
    const err = body(third).error as { devices: Array<{ name: string; id: string }>; max: number };
    assert.equal(err.max, 2);
    assert.deepEqual(err.devices.map((d) => d.name).sort(), ['Phone device-0001', 'Phone device-0002']);
    assert.ok(err.devices.every((d) => /^[0-9a-f]{32}$/.test(d.id)), 'handles, never raw ids');
    // The quota endpoint answers the same, so the app can show the screen early.
    assert.equal(code(await handleQuota(req('a2', { method: 'GET', device: 'device-0003' }), w.deps)), 'device_limit');
    // A device of another purchase is unaffected.
    assert.equal((await tts(w, 's1', 'hi', { device: 'device-0003' })).status, 200);
  });

  it('devices quiet for 30 days stop counting', async () => {
    const w = world();
    await tts(w, 'a1', 'hi', { device: 'device-0001' });
    await tts(w, 'a1', 'hi', { device: 'device-0002' });
    w.now += 31 * DAY;
    assert.equal((await tts(w, 'a1', 'hi', { device: 'device-0003' })).status, 200);
  });

  it('only an active device of the same purchase may remove one', async () => {
    const w = world();
    await tts(w, 'a1', 'hi', { device: 'device-0001' });
    await tts(w, 'a2', 'hi', { device: 'device-0002' });
    await tts(w, 'a2', 'hi', { device: 'device-0003' }); // refused
    const list = body(await handleDevices(req('a2', { method: 'GET', device: 'device-0003' }), w.deps));
    const devices = list.devices as Array<{ id: string; name: string; current: boolean }>;
    assert.equal(devices.length, 2);
    assert.ok(devices.every((d) => !d.current), 'the refused device is not on the list');
    const target = devices.find((d) => d.name === 'Phone device-0002')!.id;

    // The refused device can't free a slot for itself.
    const refused = await handleRemoveDevice(req('a2', { body: { id: target }, device: 'device-0003' }), w.deps);
    assert.equal(refused.status, 403);
    assert.equal(code(refused), 'device_not_allowed');
    // Nor can a device of another purchase, or a request without a device id.
    assert.equal((await handleRemoveDevice(req('s1', { body: { id: target }, device: 'device-0001' }), w.deps)).status, 403);
    assert.equal((await handleRemoveDevice(req('a1', { body: { id: target } }), w.deps)).status, 403);

    // An active device can.
    const ok = await handleRemoveDevice(req('a1', { body: { id: target }, device: 'device-0001' }), w.deps);
    assert.equal(ok.status, 200);
    assert.equal((body(ok).devices as unknown[]).length, 1);
    assert.equal((await tts(w, 'a2', 'hi', { device: 'device-0003' })).status, 200, 'the slot is free');
    // The removed device can't come straight back.
    const back = await tts(w, 'a2', 'hi', { device: 'device-0002' });
    assert.equal(back.status, 403);
    assert.equal(code(back), 'device_removed');
  });

  it('requests without a device id pass unless REQUIRE_DEVICE_ID is on', async () => {
    const w = world();
    assert.equal((await tts(w, 'a1', 'hi')).status, 200);
    w.deps.requireDeviceId = () => true;
    const r = await tts(w, 'a1', 'hi');
    assert.equal(r.status, 400);
    assert.equal(code(r), 'missing_device_id');
  });

  it('hashes ids per purchase and refreshes lastSeen only now and then', async () => {
    assert.notEqual(await deviceHashOf('sub:a', 'device-1'), await deviceHashOf('sub:b', 'device-1'));
    const first = decideTouch([], 'h1', 'Phone', { max: 5 }, NOW);
    assert.ok(first.write);
    const again = decideTouch([first.write!], 'h1', 'Phone', { max: 5 }, NOW + 60_000);
    assert.equal(again.write, undefined, 'no write a minute later');
    assert.ok(decideTouch([first.write!], 'h1', 'Phone', { max: 5 }, NOW + 11 * 60_000).write);
    assert.equal(pruneAtOf({ lastSeenAt: NOW }), NOW + 30 * DAY);
    assert.equal(decideRemove([first.write!], 'h1', 'nope', NOW).result, 'not_found');
  });
});

describe('abuse alerts', () => {
  let w: World;
  beforeEach(() => {
    w = world();
  });

  it('fires once a day when a purchase sees more than 5 devices in 24 h', async () => {
    w.deps.maxDevices = () => 3;
    for (let i = 1; i <= 8; i++) await tts(w, 'a1', 'hi', { device: `device-000${i}` });
    assert.equal(w.alerts.sent.length, 1);
    assert.equal(w.alerts.sent[0].kind, 'devices');
    assert.equal(w.alerts.sent[0].plan, 'pro/lifetime');
    assert.equal(w.alerts.sent[0].counts.distinct24h, 6);
    w.now += 25 * 60 * 60 * 1000;
    for (let i = 1; i <= 8; i++) await tts(w, 'a1', 'hi', { device: `device-001${i}` });
    assert.equal(w.alerts.sent.length, 2, 'again the next day');
  });

  it('fires when the allowance runs out in the first 3 days, not later', async () => {
    w.now = Date.UTC(2026, 11, 2, 12);
    w.deps.limits = () => ({ monthlyUnits: 3000, requestsPerMinute: 1000 });
    for (let i = 0; i < 3; i++) await tts(w, 's1', 'x'.repeat(1000));
    await tts(w, 's1', 'x'.repeat(1000)); // refused
    await tts(w, 's2', 'x'.repeat(10)); // refused, same purchase
    assert.equal(w.alerts.sent.length, 1);
    assert.equal(w.alerts.sent[0].kind, 'quota_early');
    assert.equal(w.alerts.sent[0].plan, 'pro/subscription');
    assert.deepEqual(w.alerts.sent[0].counts, { used: 3000, limit: 3000 });

    assert.equal(isEarlyExhaustion({ limit: 100, used: 100, remaining: 0 }, 0, Date.UTC(2026, 11, 5)), false);
    assert.equal(isEarlyExhaustion({ limit: 100, used: 50, remaining: 50 }, 60, Date.UTC(2026, 11, 1)), false);
  });

  it('carries no personal data', async () => {
    const prefix = await keyHashPrefix('purchase:purch_life');
    assert.match(prefix, /^[0-9a-f]{10}$/);
    assert.equal(
      alertLine('devices', prefix, 'lifetime', { distinct24h: 7 }),
      `kachaow alert devices key=${prefix} plan=lifetime distinct24h=7`,
    );
  });
});
