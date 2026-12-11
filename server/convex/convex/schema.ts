import { defineSchema, defineTable } from 'convex/server';
import { v } from 'convex/values';

/**
 * Tables, grouped by feature. Studio Voices (tts) today; cloud sync and
 * social will add their own groups here.
 */
export default defineSchema({
  // ---- Studio Voices (tts) ----

  /** Per-customer character meter and per-minute window (see lib/tts/quota.ts). */
  ttsUsage: defineTable({
    /** RevenueCat app user id. */
    appUserId: v.string(),
    /** Calendar month (UTC) the counter belongs to, `YYYY-MM`. */
    period: v.string(),
    /** Characters used in [period]. */
    chars: v.number(),
    /** Start of the current one-minute window (ms since epoch). */
    windowStart: v.number(),
    /** Requests started in that window. */
    windowCount: v.number(),
    updatedAt: v.number(),
  }).index('by_appUserId', ['appUserId']),

  /** Remembered RevenueCat entitlement answers (see lib/tts/entitlement.ts). */
  entitlementCache: defineTable({
    appUserId: v.string(),
    active: v.boolean(),
    /** ISO time the entitlement lapses; null for lifetime or inactive. */
    expiresAt: v.union(v.string(), v.null()),
    checkedAt: v.number(),
  }).index('by_appUserId', ['appUserId']),
});
