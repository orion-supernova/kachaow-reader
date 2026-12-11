/**
 * Per-user monthly character quota and per-minute request limit.
 *
 * The decision logic is pure ([decide]); stores only persist [UsageDoc]s
 * atomically (serializable Convex mutations in production, a Map in tests).
 */

export interface QuotaLimits {
  /** Characters a user may synthesize per calendar month (UTC). */
  monthlyChars: number;
  /** Synthesis requests a user may start per minute. */
  requestsPerMinute: number;
}

/** What is stored per user (Convex table `ttsUsage`, keyed by appUserId). */
export interface UsageDoc {
  /** Calendar month the counter belongs to, `YYYY-MM` (UTC). */
  period: string;
  /** Characters used in [period]. */
  chars: number;
  /** Start of the current one-minute window (ms since epoch). */
  windowStart: number;
  /** Requests started in that window. */
  windowCount: number;
}

export interface QuotaSnapshot {
  limit: number;
  used: number;
  remaining: number;
  /** When the monthly counter resets (ISO, first of next month UTC). */
  resetsAt: string;
}

export type QuotaDecision =
  | ({ ok: true; next: UsageDoc } & QuotaSnapshot)
  | ({
      ok: false;
      reason: 'quota_exceeded' | 'rate_limited';
      /** Seconds until a retry can succeed. */
      retryAfterSeconds: number;
    } & QuotaSnapshot);

const MINUTE = 60 * 1000;

/** `YYYY-MM` of [nowMs] in UTC. */
export function periodOf(nowMs: number): string {
  const d = new Date(nowMs);
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

/** The first instant of the month after [nowMs] (UTC). */
export function periodResetsAt(nowMs: number): Date {
  const d = new Date(nowMs);
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 1));
}

/** The current usage as the client should see it. */
export function snapshotOf(
  doc: UsageDoc | undefined,
  limits: QuotaLimits,
  nowMs: number,
): QuotaSnapshot {
  const used = doc && doc.period === periodOf(nowMs) ? doc.chars : 0;
  return {
    limit: limits.monthlyChars,
    used,
    remaining: Math.max(0, limits.monthlyChars - used),
    resetsAt: periodResetsAt(nowMs).toISOString(),
  };
}

/**
 * Whether a request for [chars] characters may go ahead, and the usage
 * document after it. A request that would cross the monthly limit is
 * refused whole (the app then narrates that sentence on-device).
 */
export function decide(
  doc: UsageDoc | undefined,
  chars: number,
  limits: QuotaLimits,
  nowMs: number,
): QuotaDecision {
  const period = periodOf(nowMs);
  const windowStart = Math.floor(nowMs / MINUTE) * MINUTE;
  const used = doc && doc.period === period ? doc.chars : 0;
  const windowCount =
    doc && doc.windowStart === windowStart ? doc.windowCount : 0;
  const resetsAt = periodResetsAt(nowMs);
  const base = {
    limit: limits.monthlyChars,
    used,
    remaining: Math.max(0, limits.monthlyChars - used),
    resetsAt: resetsAt.toISOString(),
  };

  if (used + chars > limits.monthlyChars) {
    return {
      ok: false,
      reason: 'quota_exceeded',
      retryAfterSeconds: Math.ceil((resetsAt.getTime() - nowMs) / 1000),
      ...base,
    };
  }
  if (windowCount >= limits.requestsPerMinute) {
    return {
      ok: false,
      reason: 'rate_limited',
      retryAfterSeconds: Math.max(
        1,
        Math.ceil((windowStart + MINUTE - nowMs) / 1000),
      ),
      ...base,
    };
  }
  const nextUsed = used + chars;
  return {
    ok: true,
    next: {
      period,
      chars: nextUsed,
      windowStart,
      windowCount: windowCount + 1,
    },
    limit: limits.monthlyChars,
    used: nextUsed,
    remaining: Math.max(0, limits.monthlyChars - nextUsed),
    resetsAt: resetsAt.toISOString(),
  };
}

/** Gives back [chars] (synthesis failed before any audio was produced). */
export function refunded(
  doc: UsageDoc | undefined,
  chars: number,
  nowMs: number,
): UsageDoc | undefined {
  if (!doc || doc.period !== periodOf(nowMs)) return doc;
  return { ...doc, chars: Math.max(0, doc.chars - chars) };
}

/** Atomic persistence of usage documents. */
export interface QuotaStore {
  /** Atomically decides and, when allowed, records the usage. */
  reserve(
    appUserId: string,
    chars: number,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaDecision>;
  refund(appUserId: string, chars: number, nowMs: number): Promise<void>;
  snapshot(
    appUserId: string,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaSnapshot>;
}

/** In-memory store (tests, local experiments). */
export class MemoryQuotaStore implements QuotaStore {
  readonly docs = new Map<string, UsageDoc>();

  async reserve(
    appUserId: string,
    chars: number,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaDecision> {
    const decision = decide(this.docs.get(appUserId), chars, limits, nowMs);
    if (decision.ok) this.docs.set(appUserId, decision.next);
    return decision;
  }

  async refund(appUserId: string, chars: number, nowMs: number): Promise<void> {
    const next = refunded(this.docs.get(appUserId), chars, nowMs);
    if (next) this.docs.set(appUserId, next);
  }

  async snapshot(
    appUserId: string,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaSnapshot> {
    return snapshotOf(this.docs.get(appUserId), limits, nowMs);
  }
}
