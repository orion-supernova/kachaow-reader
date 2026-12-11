/**
 * POST /v1/report: "Report an issue" from the app. Validates the payload
 * (lib/reports/validate.ts), rate-limits per device (5 an hour, 20 a day),
 * stores screenshots (and large logs) in file storage, inserts an
 * `issueReports` row and sends an ntfy alert. No auth: reports must work
 * for readers without an account, and the payload carries no personal data.
 */
import { ConvexError } from 'convex/values';

import { internal } from '../_generated/api';
import type { Id } from '../_generated/dataModel';
import { httpAction } from '../_generated/server';
import { INLINE_LOG_BYTES, MAX_BODY_BYTES, reportAlertLine, validateReport } from '../lib/reports/validate';

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...headers },
  });
}

function error(status: number, code: string, message: string, extra: Record<string, unknown> = {}): Response {
  return json(status, { error: { code, message, ...extra } });
}

/** sha256 hex prefix: the stored device key (the app already sends a hash). */
async function hashPrefix(s: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
    .slice(0, 16);
}

export const report = httpAction(async (ctx, request) => {
  if (request.method !== 'POST') return error(405, 'method_not_allowed', 'Use POST.');
  const declared = Number(request.headers.get('content-length') ?? '0');
  if (declared > MAX_BODY_BYTES) return error(413, 'payload_too_large', 'The report is too large.');
  let raw: string;
  try {
    raw = await request.text();
  } catch {
    return error(400, 'invalid_request', 'Unreadable body.');
  }
  if (raw.length > MAX_BODY_BYTES) return error(413, 'payload_too_large', 'The report is too large.');
  let body: unknown;
  try {
    body = JSON.parse(raw);
  } catch {
    return error(400, 'invalid_request', 'Expected JSON.');
  }
  const checked = validateReport(body);
  if (!checked.ok) return error(checked.status, checked.code, checked.message);
  const r = checked.report;
  const deviceHash = await hashPrefix(r.deviceId);
  const now = Date.now();

  try {
    const claim = await ctx.runMutation(internal.reports.reports.claim, {
      reportId: r.reportId,
      deviceHash,
      nowMs: now,
    });
    if (claim.duplicate) return json(200, { ok: true, id: claim.id, duplicate: true });
  } catch (e) {
    const data = e instanceof ConvexError ? (e.data as { code?: string; retryAfterMs?: number }) : null;
    if (data?.code === 'rate_limited') {
      const retryAfterMs = Math.max(0, data.retryAfterMs ?? 60_000);
      return error(429, 'rate_limited', 'Too many reports from this device; try later.', { retryAfterMs });
    }
    throw e;
  }

  const screenshotIds: Id<'_storage'>[] = [];
  for (const s of r.screenshots) {
    screenshotIds.push(await ctx.storage.store(new Blob([s.bytes as BlobPart], { type: s.contentType })));
  }
  let logsInline: string | undefined;
  let logsStorageId: Id<'_storage'> | undefined;
  if (r.logs !== undefined) {
    if (r.logBytes > INLINE_LOG_BYTES) {
      logsStorageId = await ctx.storage.store(new Blob([r.logs], { type: 'text/plain; charset=utf-8' }));
    } else {
      logsInline = r.logs;
    }
  }
  const id = await ctx.runMutation(internal.reports.reports.insert, {
    reportId: r.reportId,
    deviceHash,
    description: r.description,
    meta: r.meta,
    logsInline,
    logsStorageId,
    logBytes: r.logBytes,
    screenshotIds,
    nowMs: now,
    alertLine: reportAlertLine(r.description, r.meta),
  });
  return json(200, { ok: true, id });
});
