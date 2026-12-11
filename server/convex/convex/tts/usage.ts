/**
 * Studio Voices credit meters, one row per quota key (purchase key, or
 * `user:<app user id>`). Convex mutations are serializable transactions, so
 * the check-and-increment in [reserve] can't overspend when the app
 * prefetches several sentences in parallel, from one device or several.
 */
import { v } from 'convex/values';

import { internalMutation, internalQuery, type QueryCtx } from '../_generated/server';
import { decide, refunded, snapshotOf, type UsageDoc } from '../lib/tts/quota';

const limitsArgs = {
  monthlyCredits: v.number(),
  requestsPerMinute: v.number(),
  bonusCredits: v.optional(v.number()),
};

const plan = v.union(v.literal('subscription'), v.literal('lifetime'));

async function meterRow(ctx: QueryCtx, key: string) {
  return ctx.db
    .query('ttsMeters')
    .withIndex('by_key', (q) => q.eq('key', key))
    .unique();
}

function toDoc(row: Awaited<ReturnType<typeof meterRow>>): UsageDoc | undefined {
  if (!row) return undefined;
  return {
    period: row.period,
    credits: row.credits,
    windowStart: row.windowStart,
    windowCount: row.windowCount,
  };
}

/** Atomically decides and, when allowed, records a request of [credits]. */
export const reserve = internalMutation({
  args: { key: v.string(), plan, credits: v.number(), nowMs: v.number(), ...limitsArgs },
  handler: async (ctx, { key, plan, credits, nowMs, ...limits }) => {
    const row = await meterRow(ctx, key);
    const decision = decide(toDoc(row), credits, limits, nowMs);
    if (decision.ok) {
      const next = { ...decision.next, plan, updatedAt: nowMs };
      if (row) await ctx.db.patch(row._id, next);
      else await ctx.db.insert('ttsMeters', { key, ...next });
    }
    return decision;
  },
});

/** Gives back [credits] after a synthesis failed before producing audio. */
export const refund = internalMutation({
  args: { key: v.string(), credits: v.number(), nowMs: v.number() },
  handler: async (ctx, { key, credits, nowMs }) => {
    const row = await meterRow(ctx, key);
    const doc = toDoc(row);
    const next = refunded(doc, credits, nowMs);
    if (row && next && next !== doc) {
      await ctx.db.patch(row._id, { ...next, updatedAt: nowMs });
    }
  },
});

/** This month's allowance as the client sees it. */
export const snapshot = internalQuery({
  args: { key: v.string(), nowMs: v.number(), ...limitsArgs },
  handler: async (ctx, { key, nowMs, ...limits }) => {
    const row = await meterRow(ctx, key);
    return snapshotOf(toDoc(row), limits, nowMs);
  },
});
