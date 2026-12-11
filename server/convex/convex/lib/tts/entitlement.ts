import { Clock, FetchLike, timeoutSignal } from './types';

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

/**
 * Reads REST v2 `GET /v2/projects/{p}/customers/{c}/active_entitlements`.
 * v2 lists only entitlements active right now (grace periods included) and
 * names them by RevenueCat's internal id (`entl…`), not the lookup key.
 */
export function entitlementFromActiveList(
  json: unknown,
  entitlementInternalId: string,
): EntitlementResult {
  const items = (json as { items?: unknown } | null)?.items;
  if (!Array.isArray(items)) return { active: false, expiresAt: null };
  const hit = items.find(
    (i) => (i as { entitlement_id?: unknown })?.entitlement_id === entitlementInternalId,
  ) as { expires_at?: number | null } | undefined;
  if (!hit) return { active: false, expiresAt: null };
  const exp = typeof hit.expires_at === 'number' ? new Date(hit.expires_at).toISOString() : null;
  return { active: true, expiresAt: exp };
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
  /**
   * Where answers are remembered. Default: an in-memory map (per process).
   * On Convex the HTTP action passes a table-backed cache, since isolates
   * don't reliably keep module state between requests.
   */
  cache?: EntitlementCache;
  now?: Clock;
  baseUrl?: string;
  /**
   * REST v2 settings. When all three are set the checker uses v2, which
   * only reads (v1's GET creates a customer for any id it is asked about).
   */
  v2?: () => { apiKey: string; projectId: string; entitlementInternalId: string } | null;
}

/** One remembered RevenueCat answer. */
export interface EntitlementCacheEntry {
  result: EntitlementResult;
  checkedAt: number;
}

/** Storage for remembered answers (may be async, e.g. a database table). */
export interface EntitlementCache {
  get(appUserId: string): Promise<EntitlementCacheEntry | undefined>;
  set(appUserId: string, entry: EntitlementCacheEntry): Promise<void>;
  delete(appUserId: string): Promise<void>;
}

/** Bounded in-memory cache (tests, single-process use). */
export class MemoryEntitlementCache implements EntitlementCache {
  private readonly map = new Map<string, EntitlementCacheEntry>();
  constructor(private readonly maxEntries = 10_000) {}

  async get(appUserId: string) {
    return this.map.get(appUserId);
  }

  async set(appUserId: string, entry: EntitlementCacheEntry) {
    if (this.map.size >= this.maxEntries && !this.map.has(appUserId)) {
      // Maps iterate in insertion order: drop the oldest entry.
      const oldest = this.map.keys().next().value;
      if (oldest !== undefined) this.map.delete(oldest);
    }
    this.map.delete(appUserId);
    this.map.set(appUserId, entry);
  }

  async delete(appUserId: string) {
    this.map.delete(appUserId);
  }
}

type CacheEntry = EntitlementCacheEntry;

/**
 * Asks RevenueCat whether a customer is Pro, with a cache (see
 * [EntitlementCache]) and one in-flight request per customer per checker.
 */
export class EntitlementChecker {
  private readonly cache: EntitlementCache;
  private readonly inFlight = new Map<string, Promise<EntitlementResult>>();
  private readonly fetch: FetchLike;
  private readonly apiKey: () => string;
  private readonly entitlementId: string;
  private readonly ttlMs: number;
  private readonly negativeTtlMs: number;
  private readonly staleIfErrorMs: number;
  private readonly now: Clock;
  private readonly baseUrl: string;
  private readonly v2: EntitlementCheckerOptions['v2'];

  constructor(options: EntitlementCheckerOptions) {
    this.fetch = options.fetch;
    this.apiKey = options.apiKey;
    this.entitlementId = options.entitlementId ?? 'pro';
    this.ttlMs = options.ttlMs ?? 10 * 60 * 1000;
    this.negativeTtlMs = options.negativeTtlMs ?? 60 * 1000;
    this.staleIfErrorMs = options.staleIfErrorMs ?? 60 * 60 * 1000;
    this.cache = options.cache ?? new MemoryEntitlementCache();
    this.now = options.now ?? Date.now;
    this.baseUrl = options.baseUrl ?? 'https://api.revenuecat.com';
    this.v2 = options.v2;
  }

  async check(appUserId: string): Promise<EntitlementResult> {
    const pending = this.inFlight.get(appUserId);
    if (pending) return pending;
    const request = this.resolve(appUserId).finally(() =>
      this.inFlight.delete(appUserId),
    );
    this.inFlight.set(appUserId, request);
    return request;
  }

  private async resolve(appUserId: string): Promise<EntitlementResult> {
    const now = this.now();
    const cached = await this.readCache(appUserId);
    if (cached && this.fresh(cached, now)) return cached.result;

    return this.lookup(appUserId)
      .then(async (result) => {
        await this.remember(appUserId, result);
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
      });
  }

  /** Forget a customer (e.g. after an upstream says they're not Pro). */
  async invalidate(appUserId: string): Promise<void> {
    await this.cache.delete(appUserId);
  }

  /** A cache that fails is treated as empty: RevenueCat is the truth. */
  private async readCache(appUserId: string): Promise<CacheEntry | undefined> {
    try {
      return await this.cache.get(appUserId);
    } catch {
      return undefined;
    }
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

  private async remember(appUserId: string, result: EntitlementResult): Promise<void> {
    try {
      await this.cache.set(appUserId, { result, checkedAt: this.now() });
    } catch {
      // Not remembering only costs another lookup next time.
    }
  }

  private async lookup(appUserId: string): Promise<EntitlementResult> {
    const v2 = this.v2?.() ?? null;
    if (v2 && v2.apiKey && v2.projectId && v2.entitlementInternalId) {
      const json = await this.getJson(
        `${this.baseUrl}/v2/projects/${encodeURIComponent(v2.projectId)}/customers/${encodeURIComponent(appUserId)}/active_entitlements`,
        v2.apiKey,
      );
      return json === null
        ? { active: false, expiresAt: null }
        : entitlementFromActiveList(json, v2.entitlementInternalId);
    }
    const key = this.apiKey();
    if (!key) {
      throw new EntitlementUnavailableError('REVENUECAT_SECRET_KEY not set');
    }
    const json = await this.getJson(
      `${this.baseUrl}/v1/subscribers/${encodeURIComponent(appUserId)}`,
      key,
    );
    if (json === null) return { active: false, expiresAt: null };
    return entitlementFromSubscriber(json, this.entitlementId, this.now());
  }

  /** GET a RevenueCat JSON body; null for 404 (unknown customer). */
  private async getJson(url: string, key: string): Promise<unknown | null> {
    let res: Response;
    try {
      res = await this.fetch(url, {
        method: 'GET',
        headers: { Authorization: `Bearer ${key}`, Accept: 'application/json' },
        signal: timeoutSignal(8000),
      });
    } catch (e) {
      throw new EntitlementUnavailableError(
        `RevenueCat unreachable: ${(e as Error).name}`,
      );
    }
    if (res.status === 404) return null;
    if (!res.ok) {
      throw new EntitlementUnavailableError(`RevenueCat answered ${res.status}`, res.status);
    }
    try {
      return await res.json();
    } catch {
      throw new EntitlementUnavailableError('RevenueCat sent invalid JSON');
    }
  }
}
