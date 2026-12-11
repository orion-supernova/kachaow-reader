/**
 * Retention sweeps, run nightly by `crons.ts`. Each run deletes at most
 * [BATCH] rows per table and reschedules itself while more are left, so a
 * sweep never becomes one huge transaction on the shared server.
 */
import { v } from 'convex/values';

import { internal } from './_generated/api';
import { internalMutation } from './_generated/server';
import { stalledPurges } from './clubs/clubs';

const DAY = 24 * 60 * 60 * 1000;
const BATCH = 200;

/** Entitlement answers are re-checked within minutes; a month-old one is dead weight. */
export const ENTITLEMENT_TTL_MS = 30 * DAY;
/** Usage rows only matter for the current month; keep a year for support questions. */
export const USAGE_TTL_MS = 400 * DAY;
/** Alert de-dup rows only matter for a day. */
export const ALERT_TTL_MS = 2 * DAY;
/** Friend requests nobody answered. */
export const PENDING_FRIEND_TTL_MS = 30 * DAY;
/** Friend activity fades 24 h after the last heartbeat. */
export const ACTIVITY_TTL_MS = DAY;
/** Resolved reports are kept a year. */
export const RESOLVED_REPORT_TTL_MS = 365 * DAY;
/** A deleted club should be purged within minutes; the sweep retries after an hour. */
export const CLUB_PURGE_GRACE_MS = 60 * 60 * 1000;
/** Rate-limit windows are at most a day long. */
export const RATE_LIMIT_TTL_MS = 2 * DAY;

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
      .query('ttsMeters')
      .withIndex('by_updatedAt', (q) => q.lt('updatedAt', now - USAGE_TTL_MS))
      .take(BATCH);
    for (const row of idleUsage) await ctx.db.delete(row._id);

    // Legacy per-install meters (replaced by ttsMeters): emptied entirely.
    const legacyUsage = await ctx.db.query('ttsUsage').withIndex('by_updatedAt').take(BATCH);
    for (const row of legacyUsage) await ctx.db.delete(row._id);

    // Devices: 30 days after the last request (or after removal, whichever is later).
    const prunedDevices = await ctx.db
      .query('proDevices')
      .withIndex('by_pruneAt', (q) => q.lt('pruneAt', now))
      .take(BATCH);
    for (const row of prunedDevices) await ctx.db.delete(row._id);

    const idleAsks = await ctx.db
      .query('askMeters')
      .withIndex('by_updatedAt', (q) => q.lt('updatedAt', now - USAGE_TTL_MS))
      .take(BATCH);
    for (const row of idleAsks) await ctx.db.delete(row._id);

    const oldAlerts = await ctx.db
      .query('abuseAlerts')
      .withIndex('by_sentAt', (q) => q.lt('sentAt', now - ALERT_TTL_MS))
      .take(BATCH);
    for (const row of oldAlerts) await ctx.db.delete(row._id);

    // ---- Social ----
    const expiredRequests = await ctx.db
      .query('friendships')
      .withIndex('by_status_createdAt', (q) =>
        q.eq('status', 'pending').lt('createdAt', now - PENDING_FRIEND_TTL_MS),
      )
      .take(BATCH);
    for (const row of expiredRequests) await ctx.db.delete(row._id);

    const fadedActivity = await ctx.db
      .query('activity')
      .withIndex('by_lastBeatAt', (q) => q.lt('lastBeatAt', now - ACTIVITY_TTL_MS))
      .take(BATCH);
    for (const row of fadedActivity) await ctx.db.delete(row._id);

    // Held usernames (an old name, or a deleted account's) are freed after 30 days.
    const freedNames = await ctx.db
      .query('usernames')
      .withIndex('by_heldUntil', (q) => q.gt('heldUntil', 0).lt('heldUntil', now))
      .take(BATCH);
    for (const row of freedNames) await ctx.db.delete(row._id);

    const oldReports = await ctx.db
      .query('reports')
      .withIndex('by_resolvedAt', (q) => q.gt('resolvedAt', 0).lt('resolvedAt', now - RESOLVED_REPORT_TTL_MS))
      .take(BATCH);
    for (const row of oldReports) await ctx.db.delete(row._id);

    const staleLimits = await ctx.db
      .query('rateLimits')
      .withIndex('by_updatedAt', (q) => q.lt('updatedAt', now - RATE_LIMIT_TTL_MS))
      .take(BATCH);
    for (const row of staleLimits) await ctx.db.delete(row._id);

    // Convex Auth never deletes expired sessions or refresh tokens itself.
    const expiredTokens = await ctx.db
      .query('authRefreshTokens')
      .withIndex('by_expirationTime', (q) => q.lt('expirationTime', now))
      .take(BATCH);
    for (const row of expiredTokens) await ctx.db.delete(row._id);

    const expiredSessions = await ctx.db
      .query('authSessions')
      .withIndex('by_expirationTime', (q) => q.lt('expirationTime', now))
      .take(BATCH);
    for (const row of expiredSessions) {
      const tokens = await ctx.db
        .query('authRefreshTokens')
        .withIndex('sessionId', (q) => q.eq('sessionId', row._id))
        .take(50);
      for (const t of tokens) await ctx.db.delete(t._id);
      await ctx.db.delete(row._id);
    }

    // ---- Book clubs ----
    // Deleting a club purges it at once; this catches any purge that stopped.
    const stalledClubs = await stalledPurges(ctx, now - CLUB_PURGE_GRACE_MS);
    for (const club of stalledClubs) {
      await ctx.scheduler.runAfter(0, internal.clubs.clubs.purge, { clubId: club._id });
    }

    const counts = {
      entitlements: staleEntitlements.length,
      usage: idleUsage.length,
      legacyUsage: legacyUsage.length,
      devices: prunedDevices.length,
      asks: idleAsks.length,
      alerts: oldAlerts.length,
      friendRequests: expiredRequests.length,
      activity: fadedActivity.length,
      usernames: freedNames.length,
      reports: oldReports.length,
      rateLimits: staleLimits.length,
      refreshTokens: expiredTokens.length,
      sessions: expiredSessions.length,
      clubPurges: stalledClubs.length,
    };
    const more = Object.values(counts).some((n) => n === BATCH);
    if (more) await ctx.scheduler.runAfter(1000, internal.maintenance.sweep, { nowMs: now });
    return { ...counts, more };
  },
});
