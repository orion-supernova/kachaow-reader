import { Clock, FetchLike, timeoutSignal } from './types';

/** How the customer holds Pro: a renewing subscription or a one-time (lifetime) purchase. */
export type Plan = 'subscription' | 'lifetime';

/**
 * Which paid tier: `pro` (monthly, yearly or lifetime) or `ultra`
 * (subscription only; Ultra products carry both entitlements).
 */
export type ProTier = 'pro' | 'ultra';

/** Whether a RevenueCat customer has the Pro entitlement right now. */
export interface EntitlementResult {
  active: boolean;
  /** ISO time the entitlement lapses; null for lifetime or inactive. */
  expiresAt: string | null;
  /** Which kind of purchase grants Pro (null when inactive or unknown). */
  plan: Plan | null;
  /** Pro or Ultra (null when inactive). */
  tier: ProTier | null;
  /**
   * A stable id of the purchase behind Pro, the same on every install the
   * purchase is restored to: `sub:<RevenueCat subscription id>` or
   * `purchase:<RevenueCat purchase id>`. Null when none could be found
   * (then usage falls back to the app user id).
   */
  purchaseKey: string | null;
}

const INACTIVE: EntitlementResult = { active: false, expiresAt: null, plan: null, tier: null, purchaseKey: null };

/** Product ids of one-time Pro purchases (v1 answers name the product). */
export const DEFAULT_LIFETIME_PRODUCT_IDS = ['kachaow_pro_lifetime'];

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
  lifetimeProductIds: readonly string[] = DEFAULT_LIFETIME_PRODUCT_IDS,
  ultraEntitlementId = '',
): EntitlementResult {
  if (ultraEntitlementId) {
    const ultra = oneV1Entitlement(json, ultraEntitlementId, nowMs, lifetimeProductIds);
    if (ultra.active) return { ...ultra, tier: 'ultra' };
  }
  const pro = oneV1Entitlement(json, entitlementId, nowMs, lifetimeProductIds);
  return pro.active ? { ...pro, tier: 'pro' } : INACTIVE;
}

function oneV1Entitlement(
  json: unknown,
  entitlementId: string,
  nowMs: number,
  lifetimeProductIds: readonly string[],
): EntitlementResult {
  const subscriber = (json as { subscriber?: unknown } | null)?.subscriber as
    | { entitlements?: Record<string, unknown>; non_subscriptions?: Record<string, unknown> }
    | undefined;
  const ent = subscriber?.entitlements?.[entitlementId] as
    | {
        expires_date?: string | null;
        grace_period_expires_date?: string | null;
        product_identifier?: string;
      }
    | undefined;
  if (!ent) return INACTIVE;

  const product = typeof ent.product_identifier === 'string' ? ent.product_identifier : '';
  const lifetime = lifetimeProductIds.includes(product);
  // v1 only has a stable id for one-time purchases (`non_subscriptions[product][].id`);
  // subscriptions fall back to the app user id (v2 knows their id).
  let purchaseKey: string | null = null;
  if (lifetime) {
    const list = subscriber?.non_subscriptions?.[product];
    const first = Array.isArray(list) ? (list[0] as { id?: unknown } | undefined) : undefined;
    if (typeof first?.id === 'string' && first.id) purchaseKey = `purchase:${first.id}`;
  }
  const plan: Plan = lifetime ? 'lifetime' : 'subscription';

  const expires = ent.expires_date ?? null;
  if (expires === null) return { active: true, expiresAt: null, plan, tier: null, purchaseKey };

  const latest = [expires, ent.grace_period_expires_date ?? null]
    .filter((d): d is string => typeof d === 'string')
    .map((d) => Date.parse(d))
    .filter((t) => !Number.isNaN(t))
    .reduce((a, b) => Math.max(a, b), Number.NEGATIVE_INFINITY);
  if (latest > nowMs) {
    return { active: true, expiresAt: new Date(latest).toISOString(), plan, tier: null, purchaseKey };
  }
  return INACTIVE;
}

/**
 * Reads REST v2 `GET /v2/projects/{p}/customers/{c}/active_entitlements`.
 * v2 lists only entitlements active right now (grace periods included) and
 * names them by RevenueCat's internal id (`entl…`), not the lookup key.
 */
export function entitlementFromActiveList(
  json: unknown,
  entitlementInternalId: string,
  ultraInternalId = '',
): EntitlementResult {
  const items = (json as { items?: unknown } | null)?.items;
  if (!Array.isArray(items)) return INACTIVE;
  const find = (id: string) =>
    id
      ? (items.find((i) => (i as { entitlement_id?: unknown })?.entitlement_id === id) as
          | { expires_at?: number | null }
          | undefined)
      : undefined;
  const ultra = find(ultraInternalId);
  const hit = ultra ?? find(entitlementInternalId);
  if (!hit) return INACTIVE;
  const exp = typeof hit.expires_at === 'number' ? new Date(hit.expires_at).toISOString() : null;
  return { active: true, expiresAt: exp, plan: null, tier: ultra ? 'ultra' : 'pro', purchaseKey: null };
}

/** Whether a v2 subscription / purchase grants [entitlementInternalId]. */
function grants(item: Record<string, unknown>, entitlementInternalId: string): boolean {
  const list = (item.entitlements as { items?: unknown } | undefined)?.items;
  // The app sells only Pro products: an item without an entitlement list
  // (not expanded) is taken to grant Pro.
  if (!Array.isArray(list)) return true;
  return list.some((e) => (e as { id?: unknown })?.id === entitlementInternalId);
}

function itemsOf(json: unknown): Record<string, unknown>[] {
  const items = (json as { items?: unknown } | null)?.items;
  return Array.isArray(items)
    ? items.filter((i): i is Record<string, unknown> => !!i && typeof i === 'object')
    : [];
}

/**
 * The purchase behind an active Pro entitlement, from REST v2
 * `GET …/customers/{c}/subscriptions` and `GET …/customers/{c}/purchases`.
 *
 * Keyed on RevenueCat's own `id` of the subscription / purchase: it stays
 * the same across renewals and when the purchase is restored or transferred
 * to another app user id (`original_customer_id` then differs). The store's
 * `store_subscription_identifier` is NOT used: it is the latest
 * transaction / order id and changes with every renewal.
 *
 * A subscription that `gives_access` wins over a one-time purchase (the
 * customer pays for it, and it carries the larger allowance); among several,
 * the oldest. One-time purchases count while `status` is `owned` (not
 * `refunded`). Nothing found: plan `subscription`, no key (promotional
 * grants and the like).
 */
export function purchaseFromV2(
  subscriptions: unknown,
  purchases: unknown,
  entitlementInternalId: string,
): { plan: Plan; purchaseKey: string | null } {
  const num = (v: unknown) => (typeof v === 'number' ? v : Number.POSITIVE_INFINITY);
  const subs = itemsOf(subscriptions)
    .filter((s) => s.gives_access === true && typeof s.id === 'string' && grants(s, entitlementInternalId))
    .sort((a, b) => num(a.starts_at) - num(b.starts_at));
  if (subs[0]) return { plan: 'subscription', purchaseKey: `sub:${subs[0].id as string}` };
  const owned = itemsOf(purchases)
    .filter((p) => p.status === 'owned' && typeof p.id === 'string' && grants(p, entitlementInternalId))
    .sort((a, b) => num(a.purchased_at) - num(b.purchased_at));
  if (owned[0]) return { plan: 'lifetime', purchaseKey: `purchase:${owned[0].id as string}` };
  return { plan: 'subscription', purchaseKey: null };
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
  v2?: () => {
    apiKey: string;
    projectId: string;
    entitlementInternalId: string;
    /** The `ultra` entitlement's internal id; empty: no Ultra. */
    ultraEntitlementInternalId?: string;
  } | null;
  /** v1: the `ultra` entitlement's lookup key (empty: no Ultra). */
  ultraEntitlementId?: string;
  /** Product ids of one-time Pro purchases (v1 plan detection). */
  lifetimeProductIds?: () => readonly string[];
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
  private readonly lifetimeProductIds: () => readonly string[];
  private readonly ultraEntitlementId: string;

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
    this.lifetimeProductIds = options.lifetimeProductIds ?? (() => DEFAULT_LIFETIME_PRODUCT_IDS);
    this.ultraEntitlementId = options.ultraEntitlementId ?? '';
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
      const customer = `${this.baseUrl}/v2/projects/${encodeURIComponent(v2.projectId)}/customers/${encodeURIComponent(appUserId)}`;
      const json = await this.getJson(`${customer}/active_entitlements`, v2.apiKey);
      if (json === null) return INACTIVE;
      const ultraId = v2.ultraEntitlementInternalId ?? '';
      const result = entitlementFromActiveList(json, v2.entitlementInternalId, ultraId);
      if (!result.active) return result;
      // Only Pro customers cost the two extra reads (once per cache period).
      const [subs, purchases] = await Promise.all([
        this.getJson(`${customer}/subscriptions`, v2.apiKey),
        this.getJson(`${customer}/purchases`, v2.apiKey),
      ]);
      // Ultra: the purchase that grants Ultra (never a lifetime one).
      const granting = result.tier === 'ultra' ? ultraId : v2.entitlementInternalId;
      return { ...result, ...purchaseFromV2(subs, purchases, granting) };
    }
    const key = this.apiKey();
    if (!key) {
      throw new EntitlementUnavailableError('REVENUECAT_SECRET_KEY not set');
    }
    const json = await this.getJson(
      `${this.baseUrl}/v1/subscribers/${encodeURIComponent(appUserId)}`,
      key,
    );
    if (json === null) return INACTIVE;
    return entitlementFromSubscriber(
      json,
      this.entitlementId,
      this.now(),
      this.lifetimeProductIds(),
      this.ultraEntitlementId,
    );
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
