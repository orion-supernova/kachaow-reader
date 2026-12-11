/**
 * Studio Voices usage counters. Convex mutations are serializable
 * transactions, so the check-and-increment in [reserve] can't overspend
 * when the app prefetches several sentences in parallel.
 */
import { v } from 'convex/values';

import { internalMutation, internalQuery, type QueryCtx } from '../_generated/server';
import { decide, refunded, snapshotOf, type UsageDoc } from '../lib/tts/quota';

const limitsArgs = {
  monthlyChars: v.number(),
  requestsPerMinute: v.number(),
};

async function usageRow(ctx: QueryCtx, appUserId: string) {
  return ctx.db
    .query('ttsUsage')
    .withIndex('by_appUserId', (q) => q.eq('appUserId', appUserId))
    .unique();
}

function toDoc(row: Awaited<ReturnType<typeof usageRow>>): UsageDoc | undefined {
  if (!row) return undefined;
  return {
    period: row.period,
    chars: row.chars,
    windowStart: row.windowStart,
    windowCount: row.windowCount,
  };
}

/** Atomically decides and, when allowed, records a request of [chars]. */
export const reserve = internalMutation({
  args: { appUserId: v.string(), chars: v.number(), nowMs: v.number(), ...limitsArgs },
  handler: async (ctx, { appUserId, chars, nowMs, monthlyChars, requestsPerMinute }) => {
    const row = await usageRow(ctx, appUserId);
    const decision = decide(toDoc(row), chars, { monthlyChars, requestsPerMinute }, nowMs);
    if (decision.ok) {
      const next = { ...decision.next, updatedAt: nowMs };
      if (row) await ctx.db.patch(row._id, next);
      else await ctx.db.insert('ttsUsage', { appUserId, ...next });
    }
    return decision;
  },
});

/** Gives back [chars] after a synthesis failed before producing audio. */
export const refund = internalMutation({
  args: { appUserId: v.string(), chars: v.number(), nowMs: v.number() },
  handler: async (ctx, { appUserId, chars, nowMs }) => {
    const row = await usageRow(ctx, appUserId);
    const doc = toDoc(row);
    const next = refunded(doc, chars, nowMs);
    if (row && next && next !== doc) {
      await ctx.db.patch(row._id, { ...next, updatedAt: nowMs });
    }
  },
});

/** This month's allowance as the client sees it. */
export const snapshot = internalQuery({
  args: { appUserId: v.string(), nowMs: v.number(), ...limitsArgs },
  handler: async (ctx, { appUserId, nowMs, monthlyChars, requestsPerMinute }) => {
    const row = await usageRow(ctx, appUserId);
    return snapshotOf(toDoc(row), { monthlyChars, requestsPerMinute }, nowMs);
  },
});
