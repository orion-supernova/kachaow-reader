// @vitest-environment edge-runtime
/// <reference types="vite/client" />
import assert from 'node:assert/strict';
import { convexTest } from 'convex-test';
import { afterEach, beforeEach, describe, it, vi } from 'vitest';

import { internal } from '../convex/_generated/api';
import type { Id } from '../convex/_generated/dataModel';
import schema from '../convex/schema';
import {
  INLINE_LOG_BYTES,
  MAX_SCREENSHOT_BYTES,
  reportAlertLine,
  validateReport,
} from '../convex/lib/reports/validate';

const modules = import.meta.glob('../convex/**/*.ts');

/** A tiny "JPEG": the magic bytes and filler. */
function jpeg(size = 64): string {
  const bytes = new Uint8Array(size);
  bytes.set([0xff, 0xd8, 0xff, 0xe0]);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

let seq = 0;
function payload(extra: Record<string, unknown> = {}) {
  seq++;
  return {
    reportId: `report-${seq.toString().padStart(4, '0')}`,
    deviceId: 'devicehash0123456789',
    description: 'Taps stop working after I close a book.',
    meta: { appVersion: '1.0.35', build: '35', platform: 'iOS', deviceModel: 'iPhone16,1', theme: 'obsidian' },
    logs: '2026-12-12T10:00:00.000Z I dock open\n',
    screenshots: [jpeg()],
    ...extra,
  };
}

function post(t: ReturnType<typeof convexTest>, body: unknown) {
  return t.fetch('/v1/report', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date('2026-12-12T12:00:00Z'));
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  delete process.env.ALERT_NTFY_URL;
});

describe('validateReport', () => {
  it('accepts a full report and cleans the description', () => {
    const v = validateReport(payload({ description: '  Frozen\u0007 after closing  ' }));
    assert.ok(v.ok);
    assert.equal(v.report.description, 'Frozen after closing');
    assert.equal(v.report.screenshots.length, 1);
    assert.equal(v.report.screenshots[0].contentType, 'image/jpeg');
  });

  it('caps the description at 5,000 characters', () => {
    assert.ok(validateReport(payload({ description: 'a'.repeat(5000) })).ok);
    const v = validateReport(payload({ description: 'a'.repeat(5001) }));
    assert.ok(!v.ok);
    assert.equal(v.code, 'description_too_long');
  });

  it('caps logs at 1.5 MB', () => {
    assert.ok(validateReport(payload({ logs: 'x'.repeat(1_500_000) })).ok);
    const v = validateReport(payload({ logs: 'x'.repeat(1_500_001) }));
    assert.ok(!v.ok);
    assert.equal(v.code, 'logs_too_large');
  });

  it('takes at most three screenshots, each at most 600 KB and an image', () => {
    assert.ok(validateReport(payload({ screenshots: [jpeg(), jpeg(), jpeg()] })).ok);
    const four = validateReport(payload({ screenshots: [jpeg(), jpeg(), jpeg(), jpeg()] }));
    assert.ok(!four.ok);
    assert.equal(four.code, 'too_many_screenshots');
    const big = validateReport(payload({ screenshots: [jpeg(MAX_SCREENSHOT_BYTES + 1)] }));
    assert.ok(!big.ok);
    assert.equal(big.code, 'screenshot_too_large');
    const text = validateReport(payload({ screenshots: [btoa('hello there')] }));
    assert.ok(!text.ok);
    assert.equal(text.code, 'invalid_request');
  });

  it('refuses malformed ids, empty text and odd metadata', () => {
    assert.ok(!validateReport(payload({ reportId: 'x' })).ok);
    assert.ok(!validateReport(payload({ deviceId: 'has spaces in it' })).ok);
    assert.ok(!validateReport(payload({ description: '   ' })).ok);
    assert.ok(!validateReport(payload({ meta: { nested: { a: 1 } } })).ok);
    assert.ok(!validateReport([]).ok);
  });

  it('builds the alert line from the first 80 characters', () => {
    const line = reportAlertLine('word '.repeat(40), { appVersion: '1.0.35', build: '35', platform: 'Android' });
    assert.match(line, /^New issue report: (word ){15}word…, app 1\.0\.35 \(35\), Android$/);
  });
});

describe('POST /v1/report', () => {
  it('stores the report, its screenshots in file storage and alerts', async () => {
    process.env.ALERT_NTFY_URL = 'https://ntfy.example/kachaow';
    const sent: { body: string; title: string | null }[] = [];
    vi.stubGlobal('fetch', async (_url: string, init: RequestInit) => {
      sent.push({ body: String(init.body), title: new Headers(init.headers).get('Title') });
      return new Response('ok');
    });
    const t = convexTest(schema, modules);
    const res = await post(t, payload({ screenshots: [jpeg(), jpeg(200)] }));
    assert.equal(res.status, 200);
    const { id } = (await res.json()) as { id: Id<'issueReports'> };
    const row = await t.query(internal.reports.reports.get, { id });
    assert.ok(row);
    assert.equal(row.screenshotIds.length, 2);
    assert.equal(row.logsInline, '2026-12-12T10:00:00.000Z I dock open\n');
    assert.equal(row.logsStorageId, undefined);
    assert.equal(row.meta.platform, 'iOS');
    assert.notEqual(row.deviceHash, 'devicehash0123456789');
    const shot = await t.action(internal.reports.reports.download, { storageId: row.screenshotIds[1] });
    assert.equal(shot?.contentType, 'image/jpeg');
    assert.equal(atob(shot!.base64).length, 200);

    await t.finishAllScheduledFunctions(vi.runAllTimers);
    assert.equal(sent.length, 1);
    assert.equal(sent[0].title, 'Ka-Chaow issue report');
    assert.match(sent[0].body, /^New issue report: Taps stop working after I close a book\., app 1\.0\.35 \(35\), iOS$/);

    const list = await t.query(internal.reports.reports.list, {});
    assert.equal(list.length, 1);
    assert.equal(list[0].screenshots, 2);
  });

  it('puts large logs in file storage', async () => {
    const t = convexTest(schema, modules);
    const logs = 'I tap ok\n'.repeat(Math.ceil((INLINE_LOG_BYTES + 10) / 9));
    const res = await post(t, payload({ logs }));
    assert.equal(res.status, 200);
    const { id } = (await res.json()) as { id: Id<'issueReports'> };
    const row = await t.query(internal.reports.reports.get, { id });
    assert.equal(row?.logsInline, undefined);
    assert.ok(row?.logsStorageId);
    const file = await t.action(internal.reports.reports.download, { storageId: row!.logsStorageId! });
    assert.equal(atob(file!.base64), logs);
  });

  it('answers a retried report id once', async () => {
    const t = convexTest(schema, modules);
    const p = payload();
    const a = (await (await post(t, p)).json()) as { id: string };
    const res = await post(t, p);
    assert.equal(res.status, 200);
    const b = (await res.json()) as { id: string; duplicate?: boolean };
    assert.equal(b.id, a.id);
    assert.equal(b.duplicate, true);
    assert.equal((await t.query(internal.reports.reports.list, {})).length, 1);
  });

  it('rate-limits a device to 5 an hour and 20 a day', async () => {
    const t = convexTest(schema, modules);
    for (let i = 0; i < 5; i++) assert.equal((await post(t, payload())).status, 200);
    const limited = await post(t, payload());
    assert.equal(limited.status, 429);
    const err = (await limited.json()) as { error: { code: string; retryAfterMs: number } };
    assert.equal(err.error.code, 'rate_limited');
    assert.ok(err.error.retryAfterMs > 0);
    // Another device is unaffected.
    assert.equal((await post(t, payload({ deviceId: 'otherdevice987654321' }))).status, 200);

    // Hourly windows reset; the daily cap of 20 holds.
    let ok = 5;
    for (let hour = 1; hour <= 4; hour++) {
      vi.setSystemTime(new Date(Date.now() + 61 * 60 * 1000));
      for (let i = 0; i < 5; i++) if ((await post(t, payload())).status === 200) ok++;
    }
    assert.equal(ok, 20);
    vi.setSystemTime(new Date(Date.now() + 61 * 60 * 1000));
    assert.equal((await post(t, payload())).status, 429);
  });

  it('refuses bad requests with the contract codes', async () => {
    const t = convexTest(schema, modules);
    assert.equal((await t.fetch('/v1/report')).status, 405);
    assert.equal((await post(t, 'not json')).status, 400);
    const long = await post(t, payload({ description: 'a'.repeat(5001) }));
    assert.equal(long.status, 413);
    assert.equal(((await long.json()) as { error: { code: string } }).error.code, 'description_too_long');
    const many = await post(t, payload({ screenshots: [jpeg(), jpeg(), jpeg(), jpeg()] }));
    assert.equal(many.status, 400);
    assert.equal((await t.query(internal.reports.reports.list, {})).length, 0);
  });
});
