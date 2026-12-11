/**
 * Cloud Ask counters, one row per purchase key (table `askMeters`).
 *
 * The future Ask endpoint authorizes like Studio Voices (RevenueCat →
 * purchase key and tier), then calls [consumeAsk] before it answers:
 *
 *   const r = await consumeAsk(ctx, caller.key, monthlyAsksFor(caller.tier, allowances));
 *   if (!r.ok) return 429 `ask_quota_exceeded` with r.resetsAt;
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import { internalMutation, internalQuery, type ActionCtx, type QueryCtx } from '../_generated/server';
import { askSnapshot, decideAsk } from '../lib/cloud/asks';

async function row(ctx: QueryCtx, key: string) {
  return ctx.db
    .query('askMeters')
    .withIndex('by_key', (q) => q.eq('key', key))
    .unique();
}

export const consume = internalMutation({
  args: { key: v.string(), limit: v.number(), nowMs: v.number() },
  handler: async (ctx, { key, limit, nowMs }) => {
    const r = await row(ctx, key);
    const d = decideAsk(r ? { period: r.period, used: r.used } : undefined, limit, nowMs);
    if (d.ok) {
      if (r) await ctx.db.patch(r._id, { ...d.next, updatedAt: nowMs });
      else await ctx.db.insert('askMeters', { key, ...d.next, updatedAt: nowMs });
    }
    const { ok, limit: l, used, remaining, resetsAt } = d;
    return { ok, limit: l, used, remaining, resetsAt };
  },
});

export const snapshot = internalQuery({
  args: { key: v.string(), limit: v.number(), nowMs: v.number() },
  handler: async (ctx, { key, limit, nowMs }) => {
    const r = await row(ctx, key);
    return askSnapshot(r ? { period: r.period, used: r.used } : undefined, limit, nowMs);
  },
});

/** Uses one question of [key]'s monthly [limit]; `ok: false` once spent. */
export function consumeAsk(ctx: ActionCtx, key: string, limit: number, nowMs = Date.now()) {
  return ctx.runMutation(internal.cloud.asks.consume, { key, limit, nowMs });
}
