/**
 * Abuse alerts: [claim] de-duplicates (one per kind and key per day) and
 * schedules [send], which POSTs one plain-text line to ALERT_NTFY_URL.
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import { internalAction, internalMutation } from '../_generated/server';
import { ALERT_DEDUP_MS, sendAlert } from '../lib/tts/alerts';

/** Records the alert unless the same one fired in the last day; true when it should go out. */
export const claim = internalMutation({
  args: { alertKey: v.string(), line: v.string(), nowMs: v.number() },
  handler: async (ctx, { alertKey, line, nowMs }) => {
    const row = await ctx.db
      .query('abuseAlerts')
      .withIndex('by_alertKey', (q) => q.eq('alertKey', alertKey))
      .unique();
    if (row && nowMs - row.sentAt < ALERT_DEDUP_MS) return false;
    if (row) await ctx.db.patch(row._id, { sentAt: nowMs });
    else await ctx.db.insert('abuseAlerts', { alertKey, sentAt: nowMs });
    await ctx.scheduler.runAfter(0, internal.tts.alerts.send, { line });
    return true;
  },
});

export const send = internalAction({
  args: { line: v.string() },
  handler: async (_ctx, { line }) => {
    const url = (process.env.ALERT_NTFY_URL ?? '').trim();
    if (!url) return false; // not configured: skip silently
    return sendAlert((input, init) => fetch(input, init), url, line);
  },
});
