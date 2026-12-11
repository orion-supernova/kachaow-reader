/**
 * Ask (cloud fallback) HTTP endpoint, wired to the pure handler in
 * lib/ask/handlers.ts. Routed in convex/http.ts as GET|POST /v1/ask.
 *
 * Env: ASK_PROVIDER (anthropic | gemini | openai | auto), the keys
 * ANTHROPIC_API_KEY / GEMINI_API_KEY / OPENAI_API_KEY (none set: 503, the app
 * hides the cloud option), optional ASK_MODEL_ANTHROPIC / ASK_MODEL_GEMINI /
 * ASK_MODEL_OPENAI, and the RevenueCat variables the Studio Voices routes
 * already use.
 */
import { httpAction, type ActionCtx } from '../_generated/server';
import { handleAsk, type AskDeps } from '../lib/ask/handlers';
import { consumeAsk } from '../cloud/asks';
import { monthlyAsksFor, resolveAllowances } from '../lib/cloud/plans';
import { entitlementCheckerFor } from '../tts/routes';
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

function depsFor(ctx: ActionCtx): AskDeps {
  return {
    fetch: fetchFn,
    anthropicKey: () => env('ANTHROPIC_API_KEY'),
    geminiKey: () => env('GEMINI_API_KEY'),
    openaiKey: () => env('OPENAI_API_KEY'),
    providerChoice: () => env('ASK_PROVIDER'),
    models: () => ({
      anthropic: env('ASK_MODEL_ANTHROPIC'),
      gemini: env('ASK_MODEL_GEMINI'),
      openai: env('ASK_MODEL_OPENAI'),
    }),
    // Ultra only: the same RevenueCat check as Studio Voices (tier + purchase key).
    entitlements: entitlementCheckerFor(ctx),
    // Monthly questions per purchase (ULTRA_MONTHLY_ASKS).
    consumeAsk: (key, tier) => consumeAsk(ctx, key, monthlyAsksFor(tier, resolveAllowances(env))),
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
