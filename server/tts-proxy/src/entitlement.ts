import { Clock, FetchLike } from './types';

/** Whether a RevenueCat customer has the Pro entitlement right now. */
export interface EntitlementResult {
  active: boolean;
  /** ISO time the entitlement lapses; null for lifetime or inactive. */
  expiresAt: string | null;
}

/** RevenueCat could not be asked (network, 5xx, bad secret key). */
export class EntitlementUnavailableError extends Error {
  constructor(
    message: string,
    readonly status?: number,
  ) {
    super(message);
    this.name = 'EntitlementUnavailableError';
  }
}

/**
 * Reads entitlement [entitlementId] from a RevenueCat REST v1
 * `GET /v1/subscribers/{id}` body. Active when it has no expiry (lifetime),
 * the expiry is in the future, or a billing grace period is still running.
 */
export function entitlementFromSubscriber(
  json: unknown,
  entitlementId: string,
  nowMs: number,
): EntitlementResult {
  const subscriber = (json as { subscriber?: unknown } | null)?.subscriber as
    | { entitlements?: Record<string, unknown> }
    | undefined;
  const ent = subscriber?.entitlements?.[entitlementId] as
    | {
        expires_date?: string | null;
        grace_period_expires_date?: string | null;
      }
    | undefined;
  if (!ent) return { active: false, expiresAt: null };

  const expires = ent.expires_date ?? null;
  if (expires === null) return { active: true, expiresAt: null };

  const latest = [expires, ent.grace_period_expires_date ?? null]
    .filter((d): d is string => typeof d === 'string')
    .map((d) => Date.parse(d))
    .filter((t) => !Number.isNaN(t))
    .reduce((a, b) => Math.max(a, b), Number.NEGATIVE_INFINITY);
  if (latest > nowMs) {
    return { active: true, expiresAt: new Date(latest).toISOString() };
  }
  return { active: false, expiresAt: null };
}

/** RevenueCat app user ids we accept (anonymous `$RCAnonymousID:…` too). */
export function isPlausibleAppUserId(id: string | undefined): id is string {
  if (!id) return false;
  if (id.length > 256) return false;
  // No control characters or whitespace; RevenueCat ids never have them.
  return /^[\x21-\x7e]+$/.test(id);
}

export interface EntitlementCheckerOptions {
  fetch: FetchLike;
  /** The RevenueCat SECRET API key (read lazily: secrets exist at runtime). */
  apiKey: () => string;
  entitlementId?: string;
  /** How long an "active" answer is trusted (default 10 min). */
  ttlMs?: number;
  /**
   * How long an "inactive" answer is trusted (default 60 s): short, so a
   * user who just bought Pro gets in almost at once.
   */
  negativeTtlMs?: number;
  /** A stale "active" answer still serves while RevenueCat is down (1 h). */
  staleIfErrorMs?: number;
  /** Cache size bound per instance. */
  maxEntries?: number;
  now?: Clock;
  baseUrl?: string;
}

interface CacheEntry {
  result: EntitlementResult;
  checkedAt: number;
}

/**
 * Asks RevenueCat whether a customer is Pro, with a small per-instance
 * cache (Cloud Functions instances live for minutes to hours, which is all
 * the cache needs) and one in-flight request per customer.
 */
export class EntitlementChecker {
  private readonly cache = new Map<string, CacheEntry>();
  private readonly inFlight = new Map<string, Promise<EntitlementResult>>();
  private readonly fetch: FetchLike;
  private readonly apiKey: () => string;
  private readonly entitlementId: string;
  private readonly ttlMs: number;
  private readonly negativeTtlMs: number;
  private readonly staleIfErrorMs: number;
  private readonly maxEntries: number;
  private readonly now: Clock;
  private readonly baseUrl: string;

  constructor(options: EntitlementCheckerOptions) {
    this.fetch = options.fetch;
    this.apiKey = options.apiKey;
    this.entitlementId = options.entitlementId ?? 'pro';
    this.ttlMs = options.ttlMs ?? 10 * 60 * 1000;
    this.negativeTtlMs = options.negativeTtlMs ?? 60 * 1000;
    this.staleIfErrorMs = options.staleIfErrorMs ?? 60 * 60 * 1000;
    this.maxEntries = options.maxEntries ?? 10_000;
    this.now = options.now ?? Date.now;
    this.baseUrl = options.baseUrl ?? 'https://api.revenuecat.com';
  }

  async check(appUserId: string): Promise<EntitlementResult> {
    const now = this.now();
    const cached = this.cache.get(appUserId);
    if (cached && this.fresh(cached, now)) return cached.result;

    const pending = this.inFlight.get(appUserId);
    if (pending) return pending;

    const request = this.lookup(appUserId)
      .then((result) => {
        this.remember(appUserId, result);
        return result;
      })
      .catch((e: unknown) => {
        // RevenueCat is down: a recent "active" answer keeps Pro users
        // listening rather than locking everyone out.
        if (
          cached &&
          cached.result.active &&
          now - cached.checkedAt < this.staleIfErrorMs
        ) {
          return cached.result;
        }
        throw e;
      })
      .finally(() => this.inFlight.delete(appUserId));
    this.inFlight.set(appUserId, request);
    return request;
  }

  /** Forget a customer (e.g. after an upstream says they're not Pro). */
  invalidate(appUserId: string): void {
    this.cache.delete(appUserId);
  }

  private fresh(entry: CacheEntry, now: number): boolean {
    const age = now - entry.checkedAt;
    if (!entry.result.active) return age < this.negativeTtlMs;
    if (age >= this.ttlMs) return false;
    const expires = entry.result.expiresAt
      ? Date.parse(entry.result.expiresAt)
      : Number.POSITIVE_INFINITY;
    return expires > now;
  }

  private remember(appUserId: string, result: EntitlementResult): void {
    if (this.cache.size >= this.maxEntries) {
      // Maps iterate in insertion order: drop the oldest entry.
      const oldest = this.cache.keys().next().value;
      if (oldest !== undefined) this.cache.delete(oldest);
    }
    this.cache.delete(appUserId);
    this.cache.set(appUserId, { result, checkedAt: this.now() });
  }

  private async lookup(appUserId: string): Promise<EntitlementResult> {
    const key = this.apiKey();
    if (!key) {
      throw new EntitlementUnavailableError('REVENUECAT_SECRET_KEY not set');
    }
    let res: Response;
    try {
      res = await this.fetch(
        `${this.baseUrl}/v1/subscribers/${encodeURIComponent(appUserId)}`,
        {
          method: 'GET',
          headers: {
            Authorization: `Bearer ${key}`,
            Accept: 'application/json',
          },
          signal: AbortSignal.timeout(8000),
        },
      );
    } catch (e) {
      throw new EntitlementUnavailableError(
        `RevenueCat unreachable: ${(e as Error).name}`,
      );
    }
    if (res.status === 404) return { active: false, expiresAt: null };
    if (!res.ok) {
      throw new EntitlementUnavailableError(
        `RevenueCat answered ${res.status}`,
        res.status,
      );
    }
    let json: unknown;
    try {
      json = await res.json();
    } catch {
      throw new EntitlementUnavailableError('RevenueCat sent invalid JSON');
    }
    return entitlementFromSubscriber(json, this.entitlementId, this.now());
  }
}
