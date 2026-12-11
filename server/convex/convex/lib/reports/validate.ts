/**
 * Issue reports ("Report an issue" in the app): the request contract and
 * its validation, kept pure so it is tested without Convex.
 *
 * POST /v1/report with JSON:
 *   {reportId, deviceId, description, meta?, logs?, screenshots?: [base64]}
 *
 * The app sends no personal data: `deviceId` is a hash of the install id,
 * `meta` is the app version, OS, device model, locale, theme, reading mode
 * and plan, and `logs` are the app's own redacted diagnostic lines.
 */

/** Longest description, in characters. */
export const MAX_DESCRIPTION_CHARS = 5000;
/** Largest log attachment, in UTF-8 bytes. */
export const MAX_LOG_BYTES = 1_500_000;
/** Most screenshots per report. */
export const MAX_SCREENSHOTS = 3;
/** Largest screenshot, decoded (the app compresses to JPEG under this). */
export const MAX_SCREENSHOT_BYTES = 600 * 1024;
/** Largest request body: logs + three base64 screenshots + slack. */
export const MAX_BODY_BYTES = 4_800_000;
/** Logs larger than this go to file storage instead of the document. */
export const INLINE_LOG_BYTES = 100_000;
/** At most this many metadata fields, each value at most this long. */
export const MAX_META_FIELDS = 30;
export const MAX_META_VALUE_CHARS = 200;

const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;

/** Per-device limits (fixed windows in `rateLimits`). */
export const REPORT_LIMITS = {
  hourly: { max: 5, windowMs: HOUR },
  daily: { max: 20, windowMs: DAY },
  /** Across every device: a ceiling for a scripted flood. */
  global: { max: 300, windowMs: HOUR },
} as const;

export type ReportErrorCode =
  | 'invalid_request'
  | 'description_too_long'
  | 'logs_too_large'
  | 'too_many_screenshots'
  | 'screenshot_too_large'
  | 'payload_too_large';

export interface Screenshot {
  bytes: Uint8Array;
  contentType: 'image/jpeg' | 'image/png';
}

export interface ValidReport {
  reportId: string;
  deviceId: string;
  description: string;
  meta: Record<string, string>;
  logs?: string;
  logBytes: number;
  screenshots: Screenshot[];
}

export type Validation =
  | { ok: true; report: ValidReport }
  | { ok: false; status: number; code: ReportErrorCode; message: string };

function bad(code: ReportErrorCode, message: string, status = 400): Validation {
  return { ok: false, status, code, message };
}

const ID_RE = /^[A-Za-z0-9_-]{8,64}$/;

/** Bytes of [s] encoded as UTF-8. */
export function utf8Length(s: string): number {
  return new TextEncoder().encode(s).length;
}

/** Decodes standard or URL-safe base64; null when it isn't base64. */
export function decodeBase64(s: string): Uint8Array | null {
  const clean = s.replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/');
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(clean) || clean.length % 4 === 1) return null;
  try {
    const bin = atob(clean);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

/** Decoded size of a base64 string without decoding it. */
export function base64DecodedLength(s: string): number {
  const clean = s.replace(/\s+/g, '');
  const pad = clean.endsWith('==') ? 2 : clean.endsWith('=') ? 1 : 0;
  return Math.floor((clean.length * 3) / 4) - pad;
}

function imageType(bytes: Uint8Array): Screenshot['contentType'] | null {
  if (bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length > 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) {
    return 'image/png';
  }
  return null;
}

/** Strips control characters (newlines kept in the description only). */
function clean(s: string, keepNewlines: boolean): string {
  const re = keepNewlines ? /[\u0000-\u0009\u000b-\u001f\u007f]/g : /[\u0000-\u001f\u007f]/g;
  return s.replace(re, '');
}

export function validateReport(body: unknown): Validation {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return bad('invalid_request', 'Expected a JSON object.');
  }
  const b = body as Record<string, unknown>;
  if (typeof b.reportId !== 'string' || !ID_RE.test(b.reportId)) {
    return bad('invalid_request', 'reportId is missing or malformed.');
  }
  if (typeof b.deviceId !== 'string' || !ID_RE.test(b.deviceId)) {
    return bad('invalid_request', 'deviceId is missing or malformed.');
  }
  if (typeof b.description !== 'string') return bad('invalid_request', 'description is required.');
  const description = clean(b.description, true).trim();
  if (description.length === 0) return bad('invalid_request', 'description is empty.');
  if (description.length > MAX_DESCRIPTION_CHARS) {
    return bad('description_too_long', `description is over ${MAX_DESCRIPTION_CHARS} characters.`, 413);
  }

  const meta: Record<string, string> = {};
  if (b.meta !== undefined && b.meta !== null) {
    if (typeof b.meta !== 'object' || Array.isArray(b.meta)) return bad('invalid_request', 'meta must be an object.');
    const entries = Object.entries(b.meta as Record<string, unknown>);
    if (entries.length > MAX_META_FIELDS) return bad('invalid_request', 'meta has too many fields.');
    for (const [k, v] of entries) {
      if (!/^[A-Za-z][A-Za-z0-9_]{0,39}$/.test(k)) return bad('invalid_request', 'meta has a malformed key.');
      if (v === null || v === undefined) continue;
      if (typeof v !== 'string' && typeof v !== 'number' && typeof v !== 'boolean') {
        return bad('invalid_request', 'meta values must be strings, numbers or booleans.');
      }
      meta[k] = clean(String(v), false).slice(0, MAX_META_VALUE_CHARS);
    }
  }

  let logs: string | undefined;
  let logBytes = 0;
  if (b.logs !== undefined && b.logs !== null) {
    if (typeof b.logs !== 'string') return bad('invalid_request', 'logs must be a string.');
    logBytes = utf8Length(b.logs);
    if (logBytes > MAX_LOG_BYTES) return bad('logs_too_large', 'logs are over 1.5 MB.', 413);
    if (logBytes > 0) logs = b.logs;
  }

  const screenshots: Screenshot[] = [];
  if (b.screenshots !== undefined && b.screenshots !== null) {
    if (!Array.isArray(b.screenshots)) return bad('invalid_request', 'screenshots must be an array.');
    if (b.screenshots.length > MAX_SCREENSHOTS) {
      return bad('too_many_screenshots', `At most ${MAX_SCREENSHOTS} screenshots.`);
    }
    for (const s of b.screenshots) {
      if (typeof s !== 'string') return bad('invalid_request', 'screenshots must be base64 strings.');
      if (base64DecodedLength(s) > MAX_SCREENSHOT_BYTES) {
        return bad('screenshot_too_large', 'A screenshot is over 600 KB.', 413);
      }
      const bytes = decodeBase64(s);
      if (!bytes) return bad('invalid_request', 'A screenshot is not valid base64.');
      if (bytes.length > MAX_SCREENSHOT_BYTES) return bad('screenshot_too_large', 'A screenshot is over 600 KB.', 413);
      const contentType = imageType(bytes);
      if (!contentType) return bad('invalid_request', 'A screenshot is not a JPEG or PNG image.');
      screenshots.push({ bytes, contentType });
    }
  }

  return {
    ok: true,
    report: { reportId: b.reportId, deviceId: b.deviceId, description, meta, logs, logBytes, screenshots },
  };
}

/** The ntfy line: `New issue report: <first 80 chars>, app 1.0.35 (35), iOS`. */
export function reportAlertLine(description: string, meta: Record<string, string>): string {
  const flat = description.replace(/\s+/g, ' ').trim();
  const head = flat.length > 80 ? `${flat.slice(0, 80).trimEnd()}…` : flat;
  const version = meta.appVersion ? `app ${meta.appVersion}${meta.build ? ` (${meta.build})` : ''}` : 'app ?';
  const os = meta.platform || meta.os || 'unknown OS';
  return `New issue report: ${head}, ${version}, ${os}`;
}
