import {
  ALLOWED_MODELS,
  buildTtsRequest,
  DEFAULT_MODEL,
  VoiceCatalog,
} from './elevenlabs';
import {
  EntitlementChecker,
  EntitlementUnavailableError,
  isPlausibleAppUserId,
} from './entitlement';
import { QuotaLimits, QuotaSnapshot, QuotaStore } from './quota';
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
  limits: () => QuotaLimits;
  maxCharsPerRequest: () => number;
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

/** The customer id, then Pro. */
async function authorize(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<{ appUserId: string } | { error: ProxyResponse }> {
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
    return { appUserId };
  }

  try {
    const ent = await deps.entitlements.check(appUserId);
    if (!ent.active) {
      return {
        error: json(402, errorBody('not_pro', 'Cloud voices need Ka-Chaow Pro.')),
      };
    }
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
  return { appUserId };
}

function str(v: unknown): string | undefined {
  return typeof v === 'string' ? v : undefined;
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
  const modelId = str(body.modelId) ?? DEFAULT_MODEL;
  if (!voiceId || !text || !text.trim()) {
    return json(400, errorBody('invalid_request', 'voiceId and text are required.'));
  }
  if (!(ALLOWED_MODELS as readonly string[]).includes(modelId)) {
    return json(400, errorBody('invalid_request', 'Unsupported modelId.', {
      allowedModels: ALLOWED_MODELS,
    }));
  }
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

  const auth = await authorize(req, deps);
  if ('error' in auth) return auth.error;
  const { appUserId } = auth;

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
  const limits = deps.limits();
  const decision = await deps.quota.reserve(appUserId, chars, limits, now);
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
      await deps.quota.refund(appUserId, chars, deps.now());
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
      used: decision.used - chars,
      remaining: decision.remaining + chars,
    };
    return mapUpstreamError(upstream.status, detail, deps.logger, quotaHeaders(restored));
  }

  deps.logger.info('tts', { chars, modelId, remaining: decision.remaining });
  return {
    status: 200,
    headers: {
      'Content-Type': 'application/x-ndjson',
      'Cache-Control': 'no-store',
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
  // 401/402/403: our key, plan or credits — never the user's fault.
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
    return {
      status: 200,
      headers: { 'Cache-Control': 'public, max-age=3600' },
      json: { voices, models: ALLOWED_MODELS, defaultModel: DEFAULT_MODEL },
    };
  } catch (e) {
    deps.logger.error('voice list failed', { message: (e as Error).message });
    return json(502, errorBody('upstream_error', 'Voices are unavailable right now.'), {
      'Retry-After': '30',
    });
  }
}

/** `GET /quota` — this month's allowance for the calling Pro user. */
export async function handleQuota(
  req: ProxyRequest,
  deps: ProxyDeps,
): Promise<ProxyResponse> {
  if (req.method !== 'GET') {
    return json(405, errorBody('method_not_allowed', 'Use GET.'), { Allow: 'GET' });
  }
  const auth = await authorize(req, deps);
  if ('error' in auth) return auth.error;
  const snapshot = await deps.quota.snapshot(auth.appUserId, deps.limits(), deps.now());
  return json(
    200,
    { ...snapshot, maxCharsPerRequest: deps.maxCharsPerRequest() },
    quotaHeaders(snapshot),
  );
}
