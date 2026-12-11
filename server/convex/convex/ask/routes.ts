/**
 * Ask (cloud fallback) HTTP endpoint, wired to the pure handler in
 * lib/ask/handlers.ts. Routed in convex/http.ts as GET|POST /v1/ask.
 *
 * Env: ANTHROPIC_API_KEY (unset: 503, the app hides the cloud option) and
 * the RevenueCat variables the Studio Voices routes already use.
 */
import { internal } from '../_generated/api';
import { httpAction, type ActionCtx } from '../_generated/server';
import { handleAsk, type AskDeps } from '../lib/ask/handlers';
import { EntitlementChecker, type EntitlementCache } from '../lib/tts/entitlement';
import type { ProxyRequest, ProxyResponse } from '../lib/tts/handlers';
import type { FetchLike, Logger } from '../lib/tts/types';

function env(name: string): string {
  return (process.env[name] ?? '').trim();
}

const fetchFn: FetchLike = (input, init) => fetch(input, init);

const logger: Logger = {
  info: (m, d) => console.log(m, d ?? ''),
  warn: (m, d) => console.warn(m, d ?? ''),
  error: (m, d) => console.error(m, d ?? ''),
};

/** The same table-backed RevenueCat answer cache as Studio Voices. */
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

function depsFor(ctx: ActionCtx): AskDeps {
  return {
    fetch: fetchFn,
    anthropicKey: () => env('ANTHROPIC_API_KEY'),
    // TODO(ultra): switch to the "ultra" entitlement (and its cache) once
    // it exists; see the TODO in lib/ask/handlers.ts `authorize`.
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
      body = undefined; // a 400 invalid_request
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
  return new Response(out.stream, { status: out.status, headers: out.headers });
}

export const ask = httpAction(async (ctx, request) => {
  try {
    return toResponse(await handleAsk(await adapt(request), depsFor(ctx)));
  } catch (e) {
    logger.error('ask: unhandled', { message: (e as Error).message });
    return new Response(
      JSON.stringify({ error: { code: 'internal', message: 'Internal error.' } }),
      { status: 500, headers: { 'Content-Type': 'application/json; charset=utf-8' } },
    );
  }
});
