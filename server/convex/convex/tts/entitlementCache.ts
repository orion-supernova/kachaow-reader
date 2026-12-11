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
    return {
      result: { active: row.active, expiresAt: row.expiresAt },
      checkedAt: row.checkedAt,
    };
  },
});

export const put = internalMutation({
  args: {
    appUserId: v.string(),
    active: v.boolean(),
    expiresAt: v.union(v.string(), v.null()),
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
