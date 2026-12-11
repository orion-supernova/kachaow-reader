/**
 * Issue reports: the rate-limited claim, the insert (which schedules the
 * ntfy alert) and the founder's read side for scripts/reports.sh. Every
 * function is internal: the app reaches them only through POST /v1/report
 * (convex/reports/http.ts), the CLI with the admin key.
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import type { Id } from '../_generated/dataModel';
import { internalAction, internalMutation, internalQuery } from '../_generated/server';
import { hit } from '../social/helpers';
import { REPORT_LIMITS } from '../lib/reports/validate';
import { sendAlert } from '../lib/tts/alerts';

/**
 * Counts a report against the device's and the global limits. Answers
 * `duplicate` (with the stored id) for a report id already stored, so a
 * retried send never counts twice. Over a limit it throws `rate_limited`
 * with `retryAfterMs` (and nothing is recorded).
 */
export const claim = internalMutation({
  args: { reportId: v.string(), deviceHash: v.string(), nowMs: v.number() },
  handler: async (ctx, { reportId, deviceHash, nowMs }) => {
    const existing = await ctx.db
      .query('issueReports')
      .withIndex('by_reportId', (q) => q.eq('reportId', reportId))
      .first();
    if (existing) return { duplicate: true as const, id: existing._id };
    await hit(ctx, 'report:global', REPORT_LIMITS.global, nowMs);
    await hit(ctx, `report:hour:${deviceHash}`, REPORT_LIMITS.hourly, nowMs);
    await hit(ctx, `report:day:${deviceHash}`, REPORT_LIMITS.daily, nowMs);
    return { duplicate: false as const };
  },
});

export const insert = internalMutation({
  args: {
    reportId: v.string(),
    deviceHash: v.string(),
    description: v.string(),
    meta: v.record(v.string(), v.string()),
    logsInline: v.optional(v.string()),
    logsStorageId: v.optional(v.id('_storage')),
    logBytes: v.number(),
    screenshotIds: v.array(v.id('_storage')),
    nowMs: v.number(),
    alertLine: v.string(),
  },
  handler: async (ctx, { nowMs, alertLine, ...report }) => {
    const existing = await ctx.db
      .query('issueReports')
      .withIndex('by_reportId', (q) => q.eq('reportId', report.reportId))
      .first();
    if (existing) {
      // Two sends of one report raced: keep the first, drop this one's blobs.
      for (const id of report.screenshotIds) await ctx.storage.delete(id);
      if (report.logsStorageId) await ctx.storage.delete(report.logsStorageId);
      return existing._id;
    }
    const id = await ctx.db.insert('issueReports', { ...report, createdAt: nowMs });
    await ctx.scheduler.runAfter(0, internal.reports.reports.notify, { line: alertLine });
    return id;
  },
});

/** POSTs the one-line alert to ALERT_NTFY_URL (unset: nothing is sent). */
export const notify = internalAction({
  args: { line: v.string() },
  handler: async (_ctx, { line }) => {
    const url = (process.env.ALERT_NTFY_URL ?? '').trim();
    if (!url) return false;
    return sendAlert((input, init) => fetch(input, init), url, line, 'Ka-Chaow issue report');
  },
});

// ---- Founder access (scripts/reports.sh) ----

/** The latest reports, newest first: a summary line each. */
export const list = internalQuery({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, { limit }) => {
    const rows = await ctx.db
      .query('issueReports')
      .withIndex('by_createdAt')
      .order('desc')
      .take(Math.min(Math.max(limit ?? 20, 1), 200));
    return rows.map((r) => ({
      id: r._id,
      createdAt: new Date(r.createdAt).toISOString(),
      app: `${r.meta.appVersion ?? '?'}${r.meta.build ? ` (${r.meta.build})` : ''}`,
      platform: r.meta.platform ?? '',
      device: r.meta.deviceModel ?? '',
      logBytes: r.logBytes,
      screenshots: r.screenshotIds.length,
      description: r.description.length > 120 ? `${r.description.slice(0, 120)}…` : r.description,
    }));
  },
});

/** One report in full, with the ids of its stored files. */
export const get = internalQuery({
  args: { id: v.id('issueReports') },
  handler: async (ctx, { id }) => {
    const r = await ctx.db.get(id);
    if (!r) return null;
    return { ...r, createdAtIso: new Date(r.createdAt).toISOString() };
  },
});

/** A stored file's bytes as base64 (logs or a screenshot), for the script. */
export const download = internalAction({
  args: { storageId: v.id('_storage') },
  handler: async (ctx, { storageId }): Promise<{ contentType: string; base64: string } | null> => {
    const blob = await ctx.storage.get(storageId as Id<'_storage'>);
    if (!blob) return null;
    const bytes = new Uint8Array(await blob.arrayBuffer());
    let bin = '';
    const CHUNK = 0x8000;
    for (let i = 0; i < bytes.length; i += CHUNK) {
      bin += String.fromCharCode(...bytes.subarray(i, i + CHUNK));
    }
    return { contentType: blob.type || 'application/octet-stream', base64: btoa(bin) };
  },
});
