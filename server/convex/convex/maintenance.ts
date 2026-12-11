/**
 * Retention sweeps, run nightly by `crons.ts`. Each run deletes at most
 * [BATCH] rows per table and reschedules itself while more are left, so a
 * sweep never becomes one huge transaction on the shared server.
 */
import { v } from 'convex/values';

import { internal } from './_generated/api';
import { internalMutation } from './_generated/server';

const DAY = 24 * 60 * 60 * 1000;
const BATCH = 200;

/** Entitlement answers are re-checked within minutes; a month-old one is dead weight. */
export const ENTITLEMENT_TTL_MS = 30 * DAY;
/** Usage rows only matter for the current month; keep a year for support questions. */
export const USAGE_TTL_MS = 400 * DAY;

export const sweep = internalMutation({
  args: { nowMs: v.optional(v.number()) },
  handler: async (ctx, { nowMs }) => {
    const now = nowMs ?? Date.now();

    const staleEntitlements = await ctx.db
      .query('entitlementCache')
      .withIndex('by_checkedAt', (q) => q.lt('checkedAt', now - ENTITLEMENT_TTL_MS))
      .take(BATCH);
    for (const row of staleEntitlements) await ctx.db.delete(row._id);

    const idleUsage = await ctx.db
      .query('ttsUsage')
      .withIndex('by_updatedAt', (q) => q.lt('updatedAt', now - USAGE_TTL_MS))
      .take(BATCH);
    for (const row of idleUsage) await ctx.db.delete(row._id);

    const more = staleEntitlements.length === BATCH || idleUsage.length === BATCH;
    if (more) await ctx.scheduler.runAfter(1000, internal.maintenance.sweep, { nowMs: now });
    return { entitlements: staleEntitlements.length, usage: idleUsage.length, more };
  },
});
