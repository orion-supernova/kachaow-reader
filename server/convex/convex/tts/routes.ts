/**
 * Studio Voices HTTP endpoints (ElevenLabs proxy), wired to the pure
 * handlers in lib/tts/handlers.ts. Routed in convex/http.ts under /v1/.
 *
 *   GET  /v1/voices  curated voice list (public, cached)
 *   POST /v1/tts     {voiceId, text, modelId?, rate?, previousText?, nextText?,
 *                    languageCode?} → NDJSON stream of
 *                    {audio_base64, alignment} chunks (24 kHz 16-bit PCM)
 *   GET  /v1/quota   {plan, limit, used, remaining, resetsAt, tiers, …} (units)
 *   GET  /v1/devices          the purchase's active devices
 *   POST /v1/devices/remove   {id} (from an active device of the same purchase)
 */
import { internal } from '../_generated/api';
import { httpAction, type ActionCtx } from '../_generated/server';
import { resolveCuratedVoiceIds, VoiceCatalog } from '../lib/tts/elevenlabs';
import { alertLine, keyHashPrefix, type AlertSink } from '../lib/tts/alerts';
import type { DeviceStore } from '../lib/tts/devices';
import {
  DEFAULT_LIFETIME_PRODUCT_IDS,
  EntitlementChecker,
  type EntitlementCache,
} from '../lib/tts/entitlement';
import {
  handleDevices,
  handleQuota,
  handleRemoveDevice,
  handleTts,
  handleVoices,
  type ProxyDeps,
  type ProxyRequest,
  type ProxyResponse,
} from '../lib/tts/handlers';
import type { QuotaStore } from '../lib/tts/quota';
import { monthlyAsksFor, monthlyCreditsFor, resolveAllowances } from '../lib/cloud/plans';
import { resolveTiers, unitsOfCredits } from '../lib/tts/tiers';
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
 * between requests; listing voices costs no ElevenLabs units).
 */
const voices = new VoiceCatalog({
  fetch: fetchFn,
  apiKey: () => env('ELEVENLABS_API_KEY'),
  allowIds: () => resolveCuratedVoiceIds(env('CURATED_VOICE_IDS')),
  log: logger,
});

function boolEnv(name: string): boolean {
  return ['1', 'true', 'yes', 'on'].includes(env(name).toLowerCase());
}

function quotaStore(ctx: ActionCtx): QuotaStore {
  return {
    reserve: (key, units, limits, nowMs, meta = { plan: 'subscription', tier: 'pro' }) =>
      ctx.runMutation(internal.tts.usage.reserve, { key, ...meta, units, nowMs, ...limits }),
    refund: async (key, units, nowMs) => {
      await ctx.runMutation(internal.tts.usage.refund, { key, units, nowMs });
    },
    snapshot: (key, limits, nowMs) =>
      ctx.runQuery(internal.tts.usage.snapshot, { key, nowMs, ...limits }),
  };
}

function deviceStore(ctx: ActionCtx): DeviceStore {
  return {
    touch: (purchaseKey, deviceHash, name, limits, nowMs) =>
      ctx.runMutation(internal.tts.devices.touch, { purchaseKey, deviceHash, name, max: limits.max, nowMs }),
    list: (purchaseKey, currentHash, nowMs) =>
      ctx.runQuery(internal.tts.devices.list, { purchaseKey, currentHash, nowMs }),
    remove: (purchaseKey, requesterHash, targetHash, nowMs) =>
      ctx.runMutation(internal.tts.devices.remove, { purchaseKey, requesterHash, targetHash, nowMs }),
  };
}

function alertSink(ctx: ActionCtx): AlertSink {
  return {
    notify: async ({ kind, key, plan, counts }) => {
      const prefix = await keyHashPrefix(key);
      await ctx.runMutation(internal.tts.alerts.claim, {
        alertKey: `${kind}:${prefix}`,
        line: alertLine(kind, prefix, plan, counts),
        nowMs: Date.now(),
      });
    },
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
        plan: entry.result.plan,
        tier: entry.result.tier,
        purchaseKey: entry.result.purchaseKey,
        checkedAt: entry.checkedAt,
      });
    },
    delete: async (appUserId) => {
      await ctx.runMutation(internal.tts.entitlementCache.remove, { appUserId });
    },
  };
}

/** The RevenueCat check shared by Studio Voices and Ask (Pro/Ultra, purchase key, cached). */
export function entitlementCheckerFor(ctx: ActionCtx): EntitlementChecker {
  return new EntitlementChecker({
      fetch: fetchFn,
      apiKey: () => env('REVENUECAT_SECRET_KEY'),
      entitlementId: env('RC_ENTITLEMENT_ID') || 'pro',
      v2: () => ({
        apiKey: env('REVENUECAT_V2_SECRET_KEY'),
        projectId: env('REVENUECAT_PROJECT_ID'),
        entitlementInternalId: env('REVENUECAT_PRO_ENTITLEMENT_INTERNAL_ID'),
        // Unset: no Ultra (everyone with an entitlement is Pro).
        ultraEntitlementInternalId: env('RC_ULTRA_ENTITLEMENT_INTERNAL_ID'),
      }),
      ultraEntitlementId: env('RC_ULTRA_ENTITLEMENT_ID'),
      cache: entitlementCache(ctx),
      lifetimeProductIds: () => {
        const ids = env('RC_LIFETIME_PRODUCT_IDS').split(',').map((s) => s.trim()).filter(Boolean);
        return ids.length ? ids : DEFAULT_LIFETIME_PRODUCT_IDS;
      },
    });
}

function depsFor(ctx: ActionCtx): ProxyDeps {
  return {
    fetch: fetchFn,
    elevenLabsKey: () => env('ELEVENLABS_API_KEY'),
    entitlements: entitlementCheckerFor(ctx),
    quota: quotaStore(ctx),
    voices,
    // Credits per month by tier (PRO_MONTHLY_CREDITS, ULTRA_MONTHLY_CREDITS),
    // metered in units (1 credit = 900 units = 1 Standard minute).
    limits: (tier) => ({
      monthlyUnits: unitsOfCredits(monthlyCreditsFor(tier, resolveAllowances(env))),
      requestsPerMinute: intEnv('REQUESTS_PER_MINUTE', 30),
    }),
    askLimit: (tier) => monthlyAsksFor(tier, resolveAllowances(env)),
    asks: {
      snapshot: (key, limit, nowMs) => ctx.runQuery(internal.cloud.asks.snapshot, { key, limit, nowMs }),
    },
    tiers: () =>
      resolveTiers({
        standardModel: env('TTS_MODEL_STANDARD') || env('TTS_MODEL'),
        premiumModel: env('TTS_MODEL_PREMIUM'),
        premiumWeight: env('TTS_PREMIUM_WEIGHT'),
      }),
    maxCharsPerRequest: () => intEnv('MAX_CHARS_PER_REQUEST', 2_500),
    devices: deviceStore(ctx),
    maxDevices: () => intEnv('MAX_PRO_DEVICES', 5),
    requireDeviceId: () => boolEnv('REQUIRE_DEVICE_ID'),
    alerts: alertSink(ctx),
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
export const devices = endpoint(handleDevices);
export const removeDevice = endpoint(handleRemoveDevice);
