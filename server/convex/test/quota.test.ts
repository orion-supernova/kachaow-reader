import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import {
  decide,
  MemoryQuotaStore,
  periodOf,
  periodResetsAt,
  refunded,
  snapshotOf,
} from '../convex/lib/tts/quota';

const limits = { monthlyCredits: 1000, requestsPerMinute: 3 };
const t0 = Date.UTC(2026, 11, 11, 12, 0, 5); // 2026-12-11T12:00:05Z

describe('periods', () => {
  it('names the UTC month and resets on the 1st of the next', () => {
    assert.equal(periodOf(t0), '2026-12');
    assert.equal(periodResetsAt(t0).toISOString(), '2027-01-01T00:00:00.000Z');
  });
});

describe('decide', () => {
  it('allows and counts characters', () => {
    const d = decide(undefined, 400, limits, t0);
    assert.equal(d.ok, true);
    assert.equal(d.used, 400);
    assert.equal(d.remaining, 600);
    if (d.ok) {
      assert.equal(d.next.credits, 400);
      assert.equal(d.next.windowCount, 1);
    }
  });

  it('refuses a request that would cross the monthly limit', () => {
    const doc = { period: '2026-12', credits: 900, windowStart: 0, windowCount: 0 };
    const d = decide(doc, 101, limits, t0);
    assert.equal(d.ok, false);
    if (!d.ok) {
      assert.equal(d.reason, 'quota_exceeded');
      assert.equal(d.remaining, 100);
      assert.equal(d.resetsAt, '2027-01-01T00:00:00.000Z');
      assert.ok(d.retryAfterSeconds > 0);
    }
    assert.equal(decide(doc, 100, limits, t0).ok, true, 'exactly the limit is fine');
  });

  it('a new month starts from zero', () => {
    const doc = { period: '2026-11', credits: 1000, windowStart: 0, windowCount: 0 };
    const d = decide(doc, 500, limits, t0);
    assert.equal(d.ok, true);
    assert.equal(d.used, 500);
  });

  it('rate limits per minute window, then lets the next minute through', () => {
    const store = new MemoryQuotaStore();
    const results: boolean[] = [];
    for (let i = 0; i < 4; i++) {
      const d = decide(store.docs.get('u'), 1, limits, t0 + i);
      if (d.ok) store.docs.set('u', d.next);
      results.push(d.ok);
    }
    assert.deepEqual(results, [true, true, true, false]);
    const blocked = decide(store.docs.get('u'), 1, limits, t0);
    assert.equal(!blocked.ok && blocked.reason, 'rate_limited');
    assert.equal(!blocked.ok && blocked.retryAfterSeconds, 55);
    assert.equal(decide(store.docs.get('u'), 1, limits, t0 + 60_000).ok, true);
  });

  it('a rate-limited request does not consume characters', async () => {
    const store = new MemoryQuotaStore();
    for (let i = 0; i < 3; i++) await store.reserve('u', 10, limits, t0);
    const d = await store.reserve('u', 10, limits, t0);
    assert.equal(d.ok, false);
    assert.equal(store.docs.get('u')?.credits, 30);
  });
});

describe('refunds and snapshots', () => {
  it('refund gives characters back within the month only', async () => {
    const store = new MemoryQuotaStore();
    await store.reserve('u', 300, limits, t0);
    await store.refund('u', 300, t0);
    assert.equal((await store.snapshot('u', limits, t0)).remaining, 1000);

    const old = { period: '2026-11', credits: 50, windowStart: 0, windowCount: 0 };
    assert.equal(refunded(old, 50, t0), old, 'last month is left alone');
  });

  it('snapshot of an unknown user is a full allowance', () => {
    const s = snapshotOf(undefined, limits, t0);
    assert.deepEqual(s, {
      limit: 1000,
      used: 0,
      remaining: 1000,
      resetsAt: '2027-01-01T00:00:00.000Z',
    });
  });
});
