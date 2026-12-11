/** Table-backed cache of RevenueCat entitlement answers. */
import { v } from 'convex/values';

import { internalMutation, internalQuery } from '../_generated/server';

export const get = internalQuery({
  args: { appUserId: v.string() },
  handler: async (ctx, { appUserId }) => {
    const row = await ctx.db
      .query('entitlementCache')
      .withIndex('by_appUserId', (q) => q.eq('appUserId', appUserId))
      .unique();
    if (!row) return null;
    // Active answers from before tiers existed lack plan / tier / purchase
    // key: treat them as missing so the next request looks them up.
    if (row.active && (row.plan === undefined || row.tier === undefined)) return null;
    return {
      result: {
        active: row.active,
        expiresAt: row.expiresAt,
        plan: row.plan ?? null,
        tier: row.tier ?? null,
        purchaseKey: row.purchaseKey ?? null,
      },
      checkedAt: row.checkedAt,
    };
  },
});

export const put = internalMutation({
  args: {
    appUserId: v.string(),
    active: v.boolean(),
    expiresAt: v.union(v.string(), v.null()),
    plan: v.union(v.literal('subscription'), v.literal('lifetime'), v.null()),
    purchaseKey: v.union(v.string(), v.null()),
    tier: v.union(v.literal('pro'), v.literal('ultra'), v.null()),
    checkedAt: v.number(),
  },
  handler: async (ctx, args) => {
    const row = await ctx.db
      .query('entitlementCache')
      .withIndex('by_appUserId', (q) => q.eq('appUserId', args.appUserId))
      .unique();
    if (row) await ctx.db.patch(row._id, args);
    else await ctx.db.insert('entitlementCache', args);
  },
});

export const remove = internalMutation({
  args: { appUserId: v.string() },
  handler: async (ctx, { appUserId }) => {
    const row = await ctx.db
      .query('entitlementCache')
      .withIndex('by_appUserId', (q) => q.eq('appUserId', appUserId))
      .unique();
    if (row) await ctx.db.delete(row._id);
  },
});
