import { AlertSink, DEVICE_BURST_THRESHOLD, isEarlyExhaustion } from './alerts';
import {
  cleanDeviceName,
  DEVICE_ACTIVE_WINDOW_MS,
  DEVICE_ID_HEADER,
  DEVICE_NAME_HEADER,
  deviceHashOf,
  DeviceStore,
  isPlausibleDeviceId,
} from './devices';
import { ALLOWED_MODELS, buildTtsRequest, isPlausibleRequestId, VoiceCatalog } from './elevenlabs';
import {
  EntitlementChecker,
  EntitlementUnavailableError,
  isPlausibleAppUserId,
  type Plan,
  type ProTier,
} from './entitlement';
import { periodStartsAt, QuotaLimits, QuotaSnapshot, QuotaStore } from './quota';
import type { AskSnapshot } from '../cloud/asks';
import {
  CHARS_PER_MINUTE,
  creditsOfUnits,
  unitsFor,
  DEFAULT_TIER,
  isTier,
  TierConfig,
  tierSummary,
  TIERS,
} from './tiers';
import { Clock, errorBody, FetchLike, Logger, timeoutSignal } from './types';

/**
 * Framework-free request/response shapes, so the handlers are unit-tested
 * without the Convex runtime (see convex/tts/http.ts for the wiring).
 */
export interface ProxyRequest {
  method: string;
  /** Case-insensitive header lookup. */
  header(name: string): string | undefined;
  body: unknown;
}

export type ProxyResponse =
  | { status: number; headers: Record<string, string>; json: unknown }
  | {
      status: number;
      headers: Record<string, string>;
      stream: ReadableStream<Uint8Array>;
    };

export interface ProxyDeps {
  fetch: FetchLike;
  elevenLabsKey: () => string;
  entitlements: EntitlementChecker;
  quota: QuotaStore;
  voices: VoiceCatalog;
  /** The monthly allowance (in units) and request rate for a tier. */
  limits: (tier: ProTier) => QuotaLimits;
  /** Cloud Ask questions per month for a tier (0: none). */
  askLimit?: (tier: ProTier) => number;
  /** This month's cloud Ask count (read-only here). */
  asks?: { snapshot(key: string, limit: number, nowMs: number): Promise<AskSnapshot> };
  /** Tier → model and credit weight (env TTS_MODEL_STANDARD/PREMIUM, TTS_PREMIUM_WEIGHT). */
  tiers: () => TierConfig;
  maxCharsPerRequest: () => number;
  /** Device records (soft device limit). Unset: no device checks. */
  devices?: DeviceStore;
  /** Devices a purchase may use within 30 days (env MAX_PRO_DEVICES). */
  maxDevices?: () => number;
  /**
   * Whether requests without [DEVICE_ID_HEADER] are refused (env
   * REQUIRE_DEVICE_ID). Off while app versions that don't send it are live.
   */
  requireDeviceId?: () => boolean;
  /** Abuse alerts (de-duplicated by the sink). */
  alerts?: AlertSink;
  /**
   * Operator smoke-test token (env TTS_TEST_BYPASS_TOKEN). When set and the
   * request carries it in [TEST_BYPASS_HEADER], the Pro check is skipped
   * (quota still applies). Empty/unset: the header is ignored entirely.
   */
  testBypassToken?: () => string | undefined;
  now: Clock;
  logger: Logger;
}

export const APP_USER_HEADER = 'X-RC-App-User-Id';
export const TEST_BYPASS_HEADER = 'X-Test-Bypass';

/** Minimum length of a usable bypass token (shorter values are ignored). */
const MIN_BYPASS_TOKEN_LENGTH = 16;

/** Longest context sentence forwarded (context is not billed by quota). */
const MAX_CONTEXT_CHARS = 1000;

function json(
  status: number,
  body: unknown,
  headers: Record<string, string> = {},
): ProxyResponse {
  return {
    status,
    headers: { 'Cache-Control': 'no-store', ...headers },
    json: body,
  };
}

export function quotaHeaders(q: QuotaSnapshot): Record<string, string> {
  return {
    'X-Quota-Limit': String(q.limit),
    'X-Quota-Used': String(q.used),
    'X-Quota-Remaining': String(q.remaining),
    'X-Quota-Resets-At': q.resetsAt,
  };
}

/** Constant-time string comparison (no early exit on the first mismatch). */
export function safeEqual(a: string, b: string): boolean {
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  }
  return diff === 0;
}

/** Whether the request carries the configured operator bypass token. */
function bypassesEntitlement(req: ProxyRequest, deps: ProxyDeps): boolean {
  const expected = deps.testBypassToken?.()?.trim();
  if (!expected || expected.length < MIN_BYPASS_TOKEN_LENGTH) return false;
  const sent = req.header(TEST_BYPASS_HEADER);
  return !!sent && safeEqual(sent, expected);
}

/** Who is calling: the customer, their plan and the key their allowance is pooled on. */
export interface Caller {
  appUserId: string;
  plan: Plan;
  /** Pro or Ultra: decides the allowances. */
  tier: ProTier;
  /** Purchase key (`sub:…`, `purchase:…`) or `user:<app user id>`. */
  key: string;
}

/** The customer id, then Pro. */
async function authorize(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<Caller | { error: ProxyResponse }> {
  const appUserId = req.header(APP_USER_HEADER)?.trim();
  if (!isPlausibleAppUserId(appUserId)) {
    return {
      error: json(
        401,
        errorBody('missing_app_user_id', `Send the RevenueCat app user id in ${APP_USER_HEADER}.`),
      ),
    };
  }

  if (bypassesEntitlement(req, deps)) {
    deps.logger.warn('entitlement check bypassed (operator test token)');
    return { appUserId, plan: 'subscription', tier: 'pro', key: `user:${appUserId}` };
  }

  try {
    const ent = await deps.entitlements.check(appUserId);
    if (!ent.active) {
      return {
        error: json(402, errorBody('not_pro', 'Cloud voices need Ka-Chaow Pro.')),
      };
    }
    return {
      appUserId,
      plan: ent.plan ?? 'subscription',
      tier: ent.tier ?? 'pro',
      key: ent.purchaseKey ?? `user:${appUserId}`,
    };
  } catch (e) {
    if (e instanceof EntitlementUnavailableError) {
      deps.logger.error('entitlement check failed', {
        message: e.message,
        status: e.status,
      });
      return {
        error: json(
          503,
          errorBody('entitlement_unavailable', 'Could not verify Pro right now.'),
          { 'Retry-After': '30' },
        ),
      };
    }
    throw e;
  }
}

/** This install's hash for [caller]'s purchase, when the app sent an id. */
async function deviceHashFor(req: ProxyRequest, caller: Caller): Promise<string | undefined> {
  const id = req.header(DEVICE_ID_HEADER)?.trim();
  return isPlausibleDeviceId(id) ? deviceHashOf(caller.key, id) : undefined;
}

function maxDevices(deps: ProxyDeps): number {
  return deps.maxDevices?.() ?? 5;
}

/**
 * The soft device limit: a known device passes, a new one joins while
 * there's room, else 409 `device_limit` with the purchase's devices.
 */
async function admitDevice(
  req: ProxyRequest,
  deps: ProxyDeps,
  caller: Caller,
): Promise<ProxyResponse | null> {
  if (!deps.devices) return null;
  const hash = await deviceHashFor(req, caller);
  if (!hash) {
    if (deps.requireDeviceId?.()) {
      return json(400, errorBody('missing_device_id', `Send this install's id in ${DEVICE_ID_HEADER}.`));
    }
    return null;
  }
  const name = cleanDeviceName(req.header(DEVICE_NAME_HEADER));
  const max = maxDevices(deps);
  const result = await deps.devices.touch(caller.key, hash, name, { max }, deps.now());
  if (result.distinct24h > DEVICE_BURST_THRESHOLD) {
    await notify(deps, {
      kind: 'devices',
      key: caller.key,
      plan: `${caller.tier}/${caller.plan}`,
      counts: { distinct24h: result.distinct24h, max },
    });
  }
  if (result.ok) return null;
  if (result.reason === 'device_removed') {
    return json(
      403,
      errorBody('device_removed', 'This device was removed from this purchase.', {
        retryAt: new Date(result.retryAt).toISOString(),
      }),
    );
  }
  return json(
    409,
    errorBody('device_limit', `Pro server features work on up to ${result.max} devices.`, {
      max: result.max,
      devices: result.devices.map(deviceJson),
    }),
  );
}

function deviceJson(d: { id: string; name: string; lastSeenAt: number; current: boolean }) {
  return { id: d.id, name: d.name, lastSeenAt: new Date(d.lastSeenAt).toISOString(), current: d.current };
}

async function notify(deps: ProxyDeps, alert: Parameters<AlertSink['notify']>[0]): Promise<void> {
  try {
    await deps.alerts?.notify(alert);
  } catch (e) {
    deps.logger.warn('alert failed', { message: (e as Error).message });
  }
}

function str(v: unknown): string | undefined {
  return typeof v === 'string' ? v : undefined;
}

/** Up to 3 well-formed request ids from [v] (oldest first), else undefined. */
function requestIds(v: unknown): string[] | undefined {
  if (!Array.isArray(v)) return undefined;
  const ids = v.filter(isPlausibleRequestId).slice(-3);
  return ids.length > 0 ? ids : undefined;
}

/** `POST /tts` — streams speech with character timestamps. */
export async function handleTts(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'POST') {
    return json(405, errorBody('method_not_allowed', 'Use POST.'), {
      Allow: 'POST',
    });
  }

  // Validate cheap things first, before any RevenueCat or database call.
  const body = (req.body ?? {}) as Record<string, unknown>;
  const voiceId = str(body.voiceId)?.trim();
  const text = str(body.text);
  if (!voiceId || !text || !text.trim()) {
    return json(400, errorBody('invalid_request', 'voiceId and text are required.'));
  }
  // The app picks a tier; the server picks the model. A legacy `modelId`
  // (app builds before tiers) is ignored: those requests get Standard.
  const tier = body.tier === undefined || body.tier === null ? DEFAULT_TIER : body.tier;
  if (!isTier(tier)) {
    return json(400, errorBody('invalid_request', 'Unsupported tier.', { allowedTiers: TIERS }));
  }
  const tierSpec = deps.tiers()[tier];
  const modelId = tierSpec.model;
  let speed: number | undefined;
  if (body.rate !== undefined && body.rate !== null) {
    if (typeof body.rate !== 'number' || !Number.isFinite(body.rate)) {
      return json(400, errorBody('invalid_request', 'rate must be a number.'));
    }
    speed = Math.min(1.2, Math.max(0.7, body.rate));
  }
  const maxChars = deps.maxCharsPerRequest();
  const chars = text.length;
  if (chars > maxChars) {
    return json(413, errorBody('text_too_long', `At most ${maxChars} characters per request.`, {
      maxChars,
    }));
  }

  const caller = await authorize(req, deps);
  if ('error' in caller) return caller.error;
  const deviceError = await admitDevice(req, deps, caller);
  if (deviceError) return deviceError;
  const { key } = caller;
  const units = unitsFor(chars, tierSpec.weight);

  let voiceAllowed: boolean;
  try {
    voiceAllowed = await deps.voices.allows(voiceId);
  } catch (e) {
    deps.logger.error('voice catalog unavailable', { message: (e as Error).message });
    return json(502, errorBody('upstream_error', 'Voices are unavailable right now.'), {
      'Retry-After': '30',
    });
  }
  if (!voiceAllowed) {
    return json(404, errorBody('voice_not_found', 'This voice is not offered.'));
  }

  const now = deps.now();
  const limits = deps.limits(caller.tier);
  const decision = await deps.quota.reserve(key, units, limits, now, { plan: caller.plan, tier: caller.tier });
  if (
    (decision.ok || decision.reason === 'quota_exceeded') &&
    isEarlyExhaustion(decision, decision.ok ? 0 : units, now)
  ) {
    await notify(deps, {
      kind: 'quota_early',
      key,
      plan: `${caller.tier}/${caller.plan}`,
      counts: { used: decision.used, limit: decision.limit },
    });
  }
  if (!decision.ok) {
    const headers = {
      ...quotaHeaders(decision),
      'Retry-After': String(decision.retryAfterSeconds),
    };
    return decision.reason === 'quota_exceeded'
      ? json(
          429,
          errorBody('quota_exceeded', 'Monthly cloud voice allowance used up.', {
            limit: decision.limit,
            used: decision.used,
            remaining: decision.remaining,
            resetsAt: decision.resetsAt,
          }),
          headers,
        )
      : json(
          429,
          errorBody('rate_limited', 'Too many requests; slow down.', {
            retryAfterSeconds: decision.retryAfterSeconds,
          }),
          headers,
        );
  }

  const refund = async () => {
    try {
      await deps.quota.refund(key, units, deps.now());
    } catch (e) {
      deps.logger.error('quota refund failed', { message: (e as Error).message });
    }
  };

  const { url, init } = buildTtsRequest(
    {
      voiceId,
      text,
      modelId,
      previousText: str(body.previousText)?.slice(-MAX_CONTEXT_CHARS),
      nextText: str(body.nextText)?.slice(0, MAX_CONTEXT_CHARS),
      previousRequestIds: requestIds(body.previousRequestIds),
      languageCode: str(body.languageCode)?.slice(0, 8),
      speed,
    },
    deps.elevenLabsKey(),
  );

  let upstream: Response;
  try {
    upstream = await deps.fetch(url, { ...init, signal: timeoutSignal(30_000) });
  } catch (e) {
    await refund();
    deps.logger.warn('ElevenLabs unreachable', { message: (e as Error).message });
    return json(502, errorBody('upstream_error', 'Speech service unreachable.'), {
      'Retry-After': '10',
    });
  }

  if (!upstream.ok || !upstream.body) {
    await refund();
    const detail = await upstream.text().catch(() => '');
    const restored = {
      ...decision,
      used: decision.used - units,
      remaining: decision.remaining + units,
    };
    return mapUpstreamError(upstream.status, detail, deps.logger, quotaHeaders(restored));
  }

  deps.logger.info('tts', { chars, units, tier, remaining: decision.remaining });
  // ElevenLabs' id for this generation: the app sends it back as
  // `previousRequestIds` with the next utterance (request stitching).
  const requestId = upstream.headers.get('request-id');
  return {
    status: 200,
    headers: {
      'Content-Type': 'application/x-ndjson',
      'Cache-Control': 'no-store',
      'X-Tts-Tier': tier,
      'X-Tts-Units': String(units),
      ...(isPlausibleRequestId(requestId) ? { 'X-Tts-Request-Id': requestId } : {}),
      ...quotaHeaders(decision),
    },
    stream: upstream.body,
  };
}

/** Maps an ElevenLabs error to what the app should do about it. */
export function mapUpstreamError(
  status: number,
  detail: string,
  logger: Logger,
  headers: Record<string, string> = {},
): ProxyResponse {
  let code = '';
  try {
    const d = (JSON.parse(detail) as { detail?: { code?: string; status?: string } }).detail;
    code = String(d?.code ?? d?.status ?? '');
  } catch {
    // not JSON
  }
  if (status === 404 || code.includes('voice_not_found')) {
    return json(404, errorBody('voice_not_found', 'This voice is not available.'), headers);
  }
  if (status === 429) {
    return json(503, errorBody('upstream_busy', 'Speech service busy; retry shortly.'), {
      ...headers,
      'Retry-After': '10',
    });
  }
  if (status === 400 || status === 422) {
    logger.warn('ElevenLabs rejected request', { status, code });
    return json(400, errorBody('invalid_request', 'The speech service rejected this text.'), headers);
  }
  // 401/402/403: our key, plan or units — never the user's fault.
  logger.error('ElevenLabs error', { status, code });
  return json(
    503,
    errorBody('service_unavailable', 'Cloud voices are temporarily unavailable.'),
    { ...headers, 'Retry-After': '300' },
  );
}

/** `GET /voices` — the curated voice list (no Pro needed: it's a menu). */
export async function handleVoices(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'GET') {
    return json(405, errorBody('method_not_allowed', 'Use GET.'), { Allow: 'GET' });
  }
  try {
    const voices = await deps.voices.list();
    const tiers = deps.tiers();
    return {
      status: 200,
      headers: { 'Cache-Control': 'public, max-age=3600' },
      json: {
        voices,
        models: ALLOWED_MODELS,
        defaultModel: tiers[DEFAULT_TIER].model,
        tiers: TIERS.map((id) => ({ id, weight: tiers[id].weight })),
        defaultTier: DEFAULT_TIER,
      },
    };
  } catch (e) {
    deps.logger.error('voice list failed', { message: (e as Error).message });
    return json(502, errorBody('upstream_error', 'Voices are unavailable right now.'), {
      'Retry-After': '30',
    });
  }
}

/**
 * `GET /quota` — this month's allowance for the calling Pro user: units,
 * and what they buy as listening time on each tier.
 */
export async function handleQuota(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'GET') {
    return json(405, errorBody('method_not_allowed', 'Use GET.'), { Allow: 'GET' });
  }
  const caller = await authorize(req, deps);
  if ('error' in caller) return caller.error;
  const deviceError = await admitDevice(req, deps, caller);
  if (deviceError) return deviceError;
  const now = deps.now();
  const snapshot = await deps.quota.snapshot(caller.key, deps.limits(caller.tier), now);
  const askLimit = deps.askLimit?.(caller.tier) ?? 0;
  const cloudAsk = deps.asks
    ? await deps.asks.snapshot(caller.key, askLimit, now)
    : { limit: askLimit, used: 0, remaining: askLimit, resetsAt: snapshot.resetsAt };
  return json(
    200,
    {
      ...snapshot,
      plan: caller.plan,
      tier: caller.tier,
      // limit / used / remaining above are units (1 per Standard character);
      // credits are what people see (1 credit = 1 minute of Standard speech).
      unit: 'units',
      credits: {
        limit: creditsOfUnits(snapshot.limit),
        used: Math.ceil((snapshot.used / CHARS_PER_MINUTE) * 10) / 10,
        remaining: creditsOfUnits(snapshot.remaining),
      },
      cloudAsk,
      periodStart: periodStartsAt(now).toISOString(),
      maxCharsPerRequest: deps.maxCharsPerRequest(),
      charsPerMinute: CHARS_PER_MINUTE,
      defaultTier: DEFAULT_TIER,
      tiers: tierSummary(deps.tiers(), snapshot.remaining, snapshot.limit),
    },
    quotaHeaders(snapshot),
  );
}

/** `GET /devices` — the purchase's active devices. Works for a refused device too. */
export async function handleDevices(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'GET') {
    return json(405, errorBody('method_not_allowed', 'Use GET.'), { Allow: 'GET' });
  }
  const caller = await authorize(req, deps);
  if ('error' in caller) return caller.error;
  const hash = await deviceHashFor(req, caller);
  const devices = deps.devices ? await deps.devices.list(caller.key, hash, deps.now()) : [];
  return json(200, {
    devices: devices.map(deviceJson),
    max: maxDevices(deps),
    activeWindowDays: DEVICE_ACTIVE_WINDOW_MS / (24 * 60 * 60 * 1000),
  });
}

/**
 * `POST /devices/remove {id}` — frees a device slot. Only an active device
 * of the same purchase may do this (identified by its own install id).
 */
export async function handleRemoveDevice(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'POST') {
    return json(405, errorBody('method_not_allowed', 'Use POST.'), { Allow: 'POST' });
  }
  const target = str((req.body as Record<string, unknown> | undefined)?.id)?.trim();
  if (!target || !/^[0-9a-f]{32}$/.test(target)) {
    return json(400, errorBody('invalid_request', 'id is required.'));
  }
  const caller = await authorize(req, deps);
  if ('error' in caller) return caller.error;
  const hash = await deviceHashFor(req, caller);
  if (!hash || !deps.devices) {
    return json(403, errorBody('device_not_allowed', 'Remove devices from a device that uses this purchase.'));
  }
  const now = deps.now();
  const result = await deps.devices.remove(caller.key, hash, target, now);
  if (result === 'not_allowed') {
    return json(403, errorBody('device_not_allowed', 'Remove devices from a device that uses this purchase.'));
  }
  if (result === 'not_found') {
    return json(404, errorBody('device_not_found', 'No such device.'));
  }
  const devices = await deps.devices.list(caller.key, hash, now);
  return json(200, { devices: devices.map(deviceJson), max: maxDevices(deps) });
}
