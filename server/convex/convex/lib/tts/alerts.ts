/**
 * Abuse alerts: one plain-text line POSTed to an ntfy-style URL
 * (env ALERT_NTFY_URL; nothing is sent while it is unset). Each kind fires
 * at most once per day per purchase key. Alerts carry no personal data:
 * a hash prefix of the purchase key, the plan and counts only.
 */
import { periodStartsAt } from './quota';
import { FetchLike, timeoutSignal } from './types';

export type AlertKind = 'devices' | 'quota_early';

/** More distinct devices than this in 24 h raises a `devices` alert. */
export const DEVICE_BURST_THRESHOLD = 5;
/** Using the whole allowance this soon after the month starts raises `quota_early`. */
export const QUOTA_EARLY_WINDOW_MS = 3 * 24 * 60 * 60 * 1000;
/** De-duplication: one alert per kind and key per this long. */
export const ALERT_DEDUP_MS = 24 * 60 * 60 * 1000;

export interface Alert {
  kind: AlertKind;
  /** Quota key (purchase key or `user:<id>`); only its hash prefix leaves the server. */
  key: string;
  plan: string;
  counts: Record<string, number>;
}

/** Where alerts go. The Convex side de-duplicates, then sends. */
export interface AlertSink {
  notify(alert: Alert): Promise<void>;
}

/** First 10 hex chars of sha256([key]). */
export async function keyHashPrefix(key: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key));
  return [...new Uint8Array(digest)]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
    .slice(0, 10);
}

/** `kachaow alert devices key=ab12cd34ef plan=lifetime distinct24h=7` */
export function alertLine(kind: AlertKind, hashPrefix: string, plan: string, counts: Record<string, number>): string {
  const parts = Object.entries(counts).map(([k, v]) => `${k}=${v}`);
  return ['kachaow alert', kind, `key=${hashPrefix}`, `plan=${plan}`, ...parts].join(' ');
}

/** Whether a quota answer means the allowance ran out early in the month. */
export function isEarlyExhaustion(
  q: { limit: number; used: number; remaining: number },
  requested: number,
  nowMs: number,
): boolean {
  if (nowMs - periodStartsAt(nowMs).getTime() >= QUOTA_EARLY_WINDOW_MS) return false;
  if (q.limit <= 0) return false;
  // Used up exactly, or refused while (almost) nothing was left.
  return q.remaining === 0 || (q.used + requested > q.limit && q.used >= q.limit * 0.9);
}

/** POSTs [line] to [url]. Failures are swallowed: alerts are best effort. */
export async function sendAlert(
  fetch: FetchLike,
  url: string,
  line: string,
  title = 'Ka-Chaow abuse alert',
): Promise<boolean> {
  if (!url) return false;
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'text/plain; charset=utf-8', Title: title },
      body: line,
      signal: timeoutSignal(8000),
    });
    return res.ok;
  } catch {
    return false;
  }
}

/** In-memory sink with the same de-duplication (tests). */
export class MemoryAlertSink implements AlertSink {
  readonly sent: Alert[] = [];
  private readonly last = new Map<string, number>();
  constructor(private readonly now: () => number = Date.now) {}

  async notify(alert: Alert): Promise<void> {
    const id = `${alert.kind}:${alert.key}`;
    const t = this.now();
    const prev = this.last.get(id);
    if (prev !== undefined && t - prev < ALERT_DEDUP_MS) return;
    this.last.set(id, t);
    this.sent.push(alert);
  }
}
