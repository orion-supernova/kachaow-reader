/**
 * Monthly credit allowance (per purchase) and per-minute request limit.
 *
 * Credits: one per character on the Standard tier, more on Premium (see
 * tiers.ts). The allowance is pooled per *quota key*: the purchase behind
 * Pro (`sub:…` / `purchase:…`), or `user:<app user id>` when no purchase
 * could be identified, so restoring Pro on another install shares one
 * allowance instead of starting a fresh one.
 *
 * The decision logic is pure ([decide]); stores only persist [UsageDoc]s
 * atomically (serializable Convex mutations in production, a Map in tests).
 */

export interface QuotaLimits {
  /** Credits the plan grants per calendar month (UTC). */
  monthlyCredits: number;
  /** Synthesis requests a key may start per minute. */
  requestsPerMinute: number;
  /**
   * Extension point for future top-up packs: extra credits available on top
   * of the plan this month (e.g. the unexpired, unspent remainder of packs
   * granted to the purchase key). Always 0 today. A pack store would add it
   * here and draw the overflow (`used - monthlyCredits`) from its grants.
   */
  bonusCredits?: number;
}

/** The credit ceiling of [limits]: plan allowance plus any bonus. */
export function ceilingOf(limits: QuotaLimits): number {
  return limits.monthlyCredits + Math.max(0, limits.bonusCredits ?? 0);
}

/** What is stored per quota key (Convex table `ttsMeters`). */
export interface UsageDoc {
  /** Calendar month the counter belongs to, `YYYY-MM` (UTC). */
  period: string;
  /** Credits used in [period]. */
  credits: number;
  /** Start of the current one-minute window (ms since epoch). */
  windowStart: number;
  /** Requests started in that window. */
  windowCount: number;
}

export interface QuotaSnapshot {
  /** Credits this month (plan allowance plus bonus). */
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

/** The first instant of the month of [nowMs] (UTC). */
export function periodStartsAt(nowMs: number): Date {
  const d = new Date(nowMs);
  return new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1));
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
  const used = doc && doc.period === periodOf(nowMs) ? doc.credits : 0;
  const limit = ceilingOf(limits);
  return {
    limit,
    used,
    remaining: Math.max(0, limit - used),
    resetsAt: periodResetsAt(nowMs).toISOString(),
  };
}

/**
 * Whether a request costing [credits] may go ahead, and the usage
 * document after it. A request that would cross the monthly limit is
 * refused whole (the app then narrates that sentence on-device).
 */
export function decide(
  doc: UsageDoc | undefined,
  credits: number,
  limits: QuotaLimits,
  nowMs: number,
): QuotaDecision {
  const period = periodOf(nowMs);
  const windowStart = Math.floor(nowMs / MINUTE) * MINUTE;
  const used = doc && doc.period === period ? doc.credits : 0;
  const windowCount =
    doc && doc.windowStart === windowStart ? doc.windowCount : 0;
  const resetsAt = periodResetsAt(nowMs);
  const limit = ceilingOf(limits);
  const base = {
    limit,
    used,
    remaining: Math.max(0, limit - used),
    resetsAt: resetsAt.toISOString(),
  };

  if (used + credits > limit) {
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
  const nextUsed = used + credits;
  return {
    ok: true,
    next: {
      period,
      credits: nextUsed,
      windowStart,
      windowCount: windowCount + 1,
    },
    limit,
    used: nextUsed,
    remaining: Math.max(0, limit - nextUsed),
    resetsAt: resetsAt.toISOString(),
  };
}

/** Gives back [credits] (synthesis failed before any audio was produced). */
export function refunded(
  doc: UsageDoc | undefined,
  credits: number,
  nowMs: number,
): UsageDoc | undefined {
  if (!doc || doc.period !== periodOf(nowMs)) return doc;
  return { ...doc, credits: Math.max(0, doc.credits - credits) };
}

/** Atomic persistence of usage documents. */
export interface QuotaStore {
  /** Atomically decides and, when allowed, records the usage. */
  reserve(
    key: string,
    credits: number,
    limits: QuotaLimits,
    nowMs: number,
    plan?: 'subscription' | 'lifetime',
  ): Promise<QuotaDecision>;
  refund(key: string, credits: number, nowMs: number): Promise<void>;
  snapshot(
    key: string,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaSnapshot>;
}

/** In-memory store (tests, local experiments). */
export class MemoryQuotaStore implements QuotaStore {
  readonly docs = new Map<string, UsageDoc>();

  async reserve(
    key: string,
    credits: number,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaDecision> {
    const decision = decide(this.docs.get(key), credits, limits, nowMs);
    if (decision.ok) this.docs.set(key, decision.next);
    return decision;
  }

  async refund(key: string, credits: number, nowMs: number): Promise<void> {
    const next = refunded(this.docs.get(key), credits, nowMs);
    if (next) this.docs.set(key, next);
  }

  async snapshot(
    key: string,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaSnapshot> {
    return snapshotOf(this.docs.get(key), limits, nowMs);
  }
}
