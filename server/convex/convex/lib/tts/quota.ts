/**
 * Monthly credit allowance (per purchase) and per-minute request limit.
 *
 * Units: one per character on the Standard tier, more on Premium (see
 * tiers.ts). The allowance is pooled per *quota key*: the purchase behind
 * Pro (`sub:…` / `purchase:…`), or `user:<app user id>` when no purchase
 * could be identified, so restoring Pro on another install shares one
 * allowance instead of starting a fresh one.
 *
 * The decision logic is pure ([decide]); stores only persist [UsageDoc]s
 * atomically (serializable Convex mutations in production, a Map in tests).
 */

export interface QuotaLimits {
  /** Units the plan grants per calendar month (UTC). */
  monthlyUnits: number;
  /** Synthesis requests a key may start per minute. */
  requestsPerMinute: number;
  /**
   * Extension point for top-up packs (future consumables
   * `kachaow_credits_120` / `kachaow_credits_300`): extra units on top of
   * the plan, i.e. [bonusUnitsFrom] the purchase key's grants. Always 0
   * today. A pack store would pass it here and, after each reserve, draw the
   * overflow (`used - monthlyUnits`) from its grants, oldest-expiring first.
   */
  bonusUnits?: number;
}

/** Top-up credits granted to a purchase key (not built yet: see [QuotaLimits.bonusUnits]). */
export interface CreditGrant {
  /** Credits still unspent. */
  remainingCredits: number;
  grantedAt: number;
  /** [grantedAt] + [GRANT_VALID_MS]. */
  expiresAt: number;
}

/** Bought credits last 12 months, and are used after the monthly allowance. */
export const GRANT_VALID_MS = 365 * 24 * 60 * 60 * 1000;

/** Units the unexpired grants still hold. */
export function bonusUnitsFrom(grants: readonly CreditGrant[], nowMs: number, unitsPerCredit = 900): number {
  return grants
    .filter((g) => g.expiresAt > nowMs && g.remainingCredits > 0)
    .reduce((sum, g) => sum + Math.round(g.remainingCredits * unitsPerCredit), 0);
}

/** The credit ceiling of [limits]: plan allowance plus any bonus. */
export function ceilingOf(limits: QuotaLimits): number {
  return limits.monthlyUnits + Math.max(0, limits.bonusUnits ?? 0);
}

/** What is stored per quota key (Convex table `ttsMeters`). */
export interface UsageDoc {
  /** Calendar month the counter belongs to, `YYYY-MM` (UTC). */
  period: string;
  /** Units used in [period]. */
  units: number;
  /** Start of the current one-minute window (ms since epoch). */
  windowStart: number;
  /** Requests started in that window. */
  windowCount: number;
}

export interface QuotaSnapshot {
  /** Units this month (plan allowance plus bonus). */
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
  const used = doc && doc.period === periodOf(nowMs) ? doc.units : 0;
  const limit = ceilingOf(limits);
  return {
    limit,
    used,
    remaining: Math.max(0, limit - used),
    resetsAt: periodResetsAt(nowMs).toISOString(),
  };
}

/**
 * Whether a request costing [units] may go ahead, and the usage
 * document after it. A request that would cross the monthly limit is
 * refused whole (the app then narrates that sentence on-device).
 */
export function decide(
  doc: UsageDoc | undefined,
  units: number,
  limits: QuotaLimits,
  nowMs: number,
): QuotaDecision {
  const period = periodOf(nowMs);
  const windowStart = Math.floor(nowMs / MINUTE) * MINUTE;
  const used = doc && doc.period === period ? doc.units : 0;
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

  if (used + units > limit) {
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
  const nextUsed = used + units;
  return {
    ok: true,
    next: {
      period,
      units: nextUsed,
      windowStart,
      windowCount: windowCount + 1,
    },
    limit,
    used: nextUsed,
    remaining: Math.max(0, limit - nextUsed),
    resetsAt: resetsAt.toISOString(),
  };
}

/** Gives back [units] (synthesis failed before any audio was produced). */
export function refunded(
  doc: UsageDoc | undefined,
  units: number,
  nowMs: number,
): UsageDoc | undefined {
  if (!doc || doc.period !== periodOf(nowMs)) return doc;
  return { ...doc, units: Math.max(0, doc.units - units) };
}

/** Atomic persistence of usage documents. */
export interface QuotaStore {
  /** Atomically decides and, when allowed, records the usage. */
  reserve(
    key: string,
    units: number,
    limits: QuotaLimits,
    nowMs: number,
    meta?: { plan: 'subscription' | 'lifetime'; tier: 'pro' | 'ultra' },
  ): Promise<QuotaDecision>;
  refund(key: string, units: number, nowMs: number): Promise<void>;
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
    units: number,
    limits: QuotaLimits,
    nowMs: number,
  ): Promise<QuotaDecision> {
    const decision = decide(this.docs.get(key), units, limits, nowMs);
    if (decision.ok) this.docs.set(key, decision.next);
    return decision;
  }

  async refund(key: string, units: number, nowMs: number): Promise<void> {
    const next = refunded(this.docs.get(key), units, nowMs);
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
