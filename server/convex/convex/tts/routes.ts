/**
 * Studio Voices HTTP endpoints (ElevenLabs proxy), wired to the pure
 * handlers in lib/tts/handlers.ts. Routed in convex/http.ts under /v1/.
 *
 *   GET  /v1/voices  curated voice list (public, cached)
 *   POST /v1/tts     {voiceId, text, modelId?, rate?, previousText?, nextText?,
 *                    languageCode?} → NDJSON stream of
 *                    {audio_base64, alignment} chunks (24 kHz 16-bit PCM)
 *   GET  /v1/quota   {limit, used, remaining, resetsAt, maxCharsPerRequest}
 */
import { internal } from '../_generated/api';
import { httpAction, type ActionCtx } from '../_generated/server';
import { resolveCuratedVoiceIds, VoiceCatalog } from '../lib/tts/elevenlabs';
import { EntitlementChecker, type EntitlementCache } from '../lib/tts/entitlement';
import {
  handleQuota,
  handleTts,
  handleVoices,
  type ProxyDeps,
  type ProxyRequest,
  type ProxyResponse,
} from '../lib/tts/handlers';
import type { QuotaStore } from '../lib/tts/quota';
import type { FetchLike, Logger } from '../lib/tts/types';

/** Environment variables (`npx convex env set NAME value`). */
function env(name: string): string {
  return (process.env[name] ?? '').trim();
}

function intEnv(name: string, fallback: number): number {
  const n = Number.parseInt(env(name), 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
}

const fetchFn: FetchLike = (input, init) => fetch(input, init);

const logger: Logger = {
  info: (m, d) => console.log(m, d ?? ''),
  warn: (m, d) => console.warn(m, d ?? ''),
  error: (m, d) => console.error(m, d ?? ''),
};

/**
 * The voice list is cached per isolate (module state may or may not survive
 * between requests; listing voices costs no ElevenLabs credits).
 */
const voices = new VoiceCatalog({
  fetch: fetchFn,
  apiKey: () => env('ELEVENLABS_API_KEY'),
  allowIds: () => resolveCuratedVoiceIds(env('CURATED_VOICE_IDS')),
  log: logger,
});

function quotaStore(ctx: ActionCtx): QuotaStore {
  return {
    reserve: (appUserId, chars, limits, nowMs) =>
      ctx.runMutation(internal.tts.usage.reserve, { appUserId, chars, nowMs, ...limits }),
    refund: async (appUserId, chars, nowMs) => {
      await ctx.runMutation(internal.tts.usage.refund, { appUserId, chars, nowMs });
    },
    snapshot: (appUserId, limits, nowMs) =>
      ctx.runQuery(internal.tts.usage.snapshot, { appUserId, nowMs, ...limits }),
  };
}

function entitlementCache(ctx: ActionCtx): EntitlementCache {
  return {
    get: async (appUserId) =>
      (await ctx.runQuery(internal.tts.entitlementCache.get, { appUserId })) ?? undefined,
    set: async (appUserId, entry) => {
      await ctx.runMutation(internal.tts.entitlementCache.put, {
        appUserId,
        active: entry.result.active,
        expiresAt: entry.result.expiresAt,
        checkedAt: entry.checkedAt,
      });
    },
    delete: async (appUserId) => {
      await ctx.runMutation(internal.tts.entitlementCache.remove, { appUserId });
    },
  };
}

function depsFor(ctx: ActionCtx): ProxyDeps {
  return {
    fetch: fetchFn,
    elevenLabsKey: () => env('ELEVENLABS_API_KEY'),
    entitlements: new EntitlementChecker({
      fetch: fetchFn,
      apiKey: () => env('REVENUECAT_SECRET_KEY'),
      entitlementId: env('RC_ENTITLEMENT_ID') || 'pro',
      v2: () => ({
        apiKey: env('REVENUECAT_V2_SECRET_KEY'),
        projectId: env('REVENUECAT_PROJECT_ID'),
        entitlementInternalId: env('REVENUECAT_PRO_ENTITLEMENT_INTERNAL_ID'),
      }),
      cache: entitlementCache(ctx),
    }),
    quota: quotaStore(ctx),
    voices,
    limits: () => ({
      monthlyChars: intEnv('MONTHLY_CHAR_QUOTA', 50_000),
      requestsPerMinute: intEnv('REQUESTS_PER_MINUTE', 30),
    }),
    maxCharsPerRequest: () => intEnv('MAX_CHARS_PER_REQUEST', 2_500),
    testBypassToken: () => env('TTS_TEST_BYPASS_TOKEN') || undefined,
    now: Date.now,
    logger,
  };
}

async function adapt(request: Request): Promise<ProxyRequest> {
  let body: unknown = undefined;
  if (request.method === 'POST') {
    try {
      body = await request.json();
    } catch {
      body = undefined; // handled as a 400 invalid_request
    }
  }
  return {
    method: request.method,
    header: (name) => request.headers.get(name) ?? undefined,
    body,
  };
}

function toResponse(out: ProxyResponse): Response {
  if ('json' in out) {
    return new Response(JSON.stringify(out.json), {
      status: out.status,
      headers: { 'Content-Type': 'application/json; charset=utf-8', ...out.headers },
    });
  }
  // Pass the upstream body through untouched: chunks reach the app as
  // ElevenLabs produces them.
  return new Response(out.stream, { status: out.status, headers: out.headers });
}

function endpoint(
  handler: (req: ProxyRequest, deps: ProxyDeps) => Promise<ProxyResponse>,
) {
  return httpAction(async (ctx, request) => {
    try {
      return toResponse(await handler(await adapt(request), depsFor(ctx)));
    } catch (e) {
      logger.error('unhandled', { message: (e as Error).message });
      return new Response(
        JSON.stringify({ error: { code: 'internal', message: 'Internal error.' } }),
        { status: 500, headers: { 'Content-Type': 'application/json; charset=utf-8' } },
      );
    }
  });
}

export const tts = endpoint(handleTts);
export const voicesEndpoint = endpoint(handleVoices);
export const quota = endpoint(handleQuota);
