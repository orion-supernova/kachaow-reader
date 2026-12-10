import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';

import { curateVoices, VoiceCatalog } from '../src/elevenlabs';
import { EntitlementChecker } from '../src/entitlement';
import {
  handleQuota,
  handleTts,
  handleVoices,
  ProxyDeps,
  ProxyRequest,
  ProxyResponse,
} from '../src/handlers';
import { MemoryQuotaStore } from '../src/quota';
import { FetchLike, silentLogger } from '../src/types';

const NOW = Date.UTC(2026, 11, 11, 12);

const jsonResponse = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

interface World {
  deps: ProxyDeps;
  quota: MemoryQuotaStore;
  calls: Array<{ url: string; init?: RequestInit }>;
  proUsers: Set<string>;
  tts: () => Response;
  appCheckEnforced: boolean;
}

function world(): World {
  const w = {
    calls: [],
    proUsers: new Set(['pro-user']),
    tts: () =>
      new Response(
        '{"audio_base64":"AAAA","alignment":null}\n{"audio_base64":"AAAA"}\n',
        { status: 200 },
      ),
    appCheckEnforced: false,
  } as unknown as World;
  const fetchFn: FetchLike = async (url, init) => {
    w.calls.push({ url, init });
    if (url.startsWith('https://api.revenuecat.com/')) {
      const id = decodeURIComponent(url.split('/').pop()!);
      return jsonResponse({
        subscriber: {
          entitlements: w.proUsers.has(id) ? { pro: { expires_date: null } } : {},
        },
      });
    }
    if (url.includes('/v2/voices')) {
      return jsonResponse({
        voices: [
          { voice_id: 'v1', name: 'George', category: 'premade', preview_url: 'https://x/p.mp3', labels: { accent: 'british' }, sharing: { secret: 1 } },
          { voice_id: 'v2', name: 'Alice', category: 'premade' },
          { voice_id: 'mine', name: 'My clone', category: 'cloned' },
        ],
        has_more: false,
      });
    }
    if (url.includes('/v1/text-to-speech/')) return w.tts();
    throw new Error(`unexpected ${url}`);
  };
  w.quota = new MemoryQuotaStore();
  w.deps = {
    fetch: fetchFn,
    elevenLabsKey: () => 'el_secret',
    entitlements: new EntitlementChecker({ fetch: fetchFn, apiKey: () => 'rc_secret', now: () => NOW }),
    quota: w.quota,
    voices: new VoiceCatalog({ fetch: fetchFn, apiKey: () => 'el_secret', allowIds: () => ['v1', 'v2'], now: () => NOW }),
    limits: () => ({ monthlyChars: 100, requestsPerMinute: 30 }),
    maxCharsPerRequest: () => 50,
    appCheck: {
      enforce: () => w.appCheckEnforced,
      verify: async (token) => token === 'good',
    },
    now: () => NOW,
    logger: silentLogger,
  };
  return w;
}

function request(
  body: unknown,
  headers: Record<string, string> = { 'x-rc-app-user-id': 'pro-user' },
  method = 'POST',
): ProxyRequest {
  const lower = Object.fromEntries(
    Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v]),
  );
  return { method, header: (n) => lower[n.toLowerCase()], body };
}

function errorCode(r: ProxyResponse): string | undefined {
  return 'json' in r ? (r.json as { error?: { code: string } }).error?.code : undefined;
}

describe('POST /tts', () => {
  let w: World;
  beforeEach(() => {
    w = world();
  });

  it('streams ElevenLabs audio for a Pro user and meters characters', async () => {
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hello there.' }), w.deps);
    assert.equal(r.status, 200);
    assert.ok('stream' in r);
    assert.equal(r.headers['X-Quota-Remaining'], '88');
    assert.equal(r.headers['X-Quota-Limit'], '100');
    assert.equal(r.headers['X-Quota-Resets-At'], '2027-01-01T00:00:00.000Z');
    const upstream = w.calls.find((c) => c.url.includes('text-to-speech'))!;
    assert.match(upstream.url, /\/v1\/text-to-speech\/v1\/stream\/with-timestamps\?output_format=pcm_24000$/);
    assert.equal((upstream.init?.headers as Record<string, string>)['xi-api-key'], 'el_secret');
    const sent = JSON.parse(String(upstream.init?.body));
    assert.equal(sent.text, 'Hello there.');
    assert.equal(sent.model_id, 'eleven_multilingual_v2');
    assert.equal(sent.voice_settings, undefined, 'no rate: natural speed');
    assert.equal(w.quota.docs.get('pro-user')?.chars, 12);
  });

  it('refuses a non-Pro user with 402 and never calls ElevenLabs', async () => {
    const r = await handleTts(
      request({ voiceId: 'v1', text: 'Hi' }, { 'X-RC-App-User-Id': 'free-user' }),
      w.deps,
    );
    assert.equal(r.status, 402);
    assert.equal(errorCode(r), 'not_pro');
    assert.ok(!w.calls.some((c) => c.url.includes('elevenlabs')));
  });

  it('requires the app user id header', async () => {
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hi' }, {}), w.deps);
    assert.equal(r.status, 401);
    assert.equal(errorCode(r), 'missing_app_user_id');
  });

  it('enforces the monthly quota with the reset date', async () => {
    w.quota.docs.set('pro-user', { period: '2026-12', chars: 95, windowStart: 0, windowCount: 0 });
    const r = await handleTts(request({ voiceId: 'v1', text: 'Ten chars.' }), w.deps);
    assert.equal(r.status, 429);
    assert.equal(errorCode(r), 'quota_exceeded');
    assert.ok('json' in r);
    const err = (r.json as { error: Record<string, unknown> }).error;
    assert.equal(err.resetsAt, '2027-01-01T00:00:00.000Z');
    assert.equal(err.remaining, 5);
    assert.equal(r.headers['X-Quota-Remaining'], '5');
    assert.ok(!w.calls.some((c) => c.url.includes('text-to-speech')));
  });

  it('rate limits per minute', async () => {
    w.deps.limits = () => ({ monthlyChars: 1000, requestsPerMinute: 2 });
    await handleTts(request({ voiceId: 'v1', text: 'a' }), w.deps);
    await handleTts(request({ voiceId: 'v1', text: 'b' }), w.deps);
    const r = await handleTts(request({ voiceId: 'v1', text: 'c' }), w.deps);
    assert.equal(r.status, 429);
    assert.equal(errorCode(r), 'rate_limited');
    assert.ok(Number(r.headers['Retry-After']) > 0);
  });

  it('rejects text over the per-request maximum before any lookup', async () => {
    const r = await handleTts(request({ voiceId: 'v1', text: 'x'.repeat(51) }), w.deps);
    assert.equal(r.status, 413);
    assert.equal(errorCode(r), 'text_too_long');
    assert.equal(w.calls.length, 0);
  });

  it('only offers curated voices and allowed models', async () => {
    const voice = await handleTts(request({ voiceId: 'mine', text: 'Hi' }), w.deps);
    assert.equal(voice.status, 404);
    assert.equal(errorCode(voice), 'voice_not_found');
    const model = await handleTts(request({ voiceId: 'v1', text: 'Hi', modelId: 'eleven_v3_expensive' }), w.deps);
    assert.equal(model.status, 400);
  });

  it('refunds the characters when ElevenLabs fails', async () => {
    w.tts = () => jsonResponse({ detail: { code: 'quota_exceeded' } }, 401);
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hello' }), w.deps);
    assert.equal(r.status, 503);
    assert.equal(errorCode(r), 'service_unavailable');
    assert.equal(w.quota.docs.get('pro-user')?.chars, 0);
    assert.equal(r.headers['X-Quota-Remaining'], '100');
  });

  it('maps an ElevenLabs 429 to a retryable 503', async () => {
    w.tts = () => jsonResponse({ detail: { code: 'too_many_concurrent_requests' } }, 429);
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hello' }), w.deps);
    assert.equal(r.status, 503);
    assert.equal(errorCode(r), 'upstream_busy');
  });

  it('forwards an explicit rate as a clamped voice speed', async () => {
    await handleTts(request({ voiceId: 'v1', text: 'Hi', rate: 3, modelId: 'eleven_flash_v2_5', languageCode: 'tr' }), w.deps);
    const sent = JSON.parse(String(w.calls.find((c) => c.url.includes('text-to-speech'))!.init?.body));
    assert.deepEqual(sent.voice_settings, { speed: 1.2 });
    assert.equal(sent.language_code, 'tr');
    assert.equal(sent.apply_text_normalization, 'on');
  });

  it('App Check: optional by default, required when enforced', async () => {
    const bad = await handleTts(
      request({ voiceId: 'v1', text: 'Hi' }, { 'X-RC-App-User-Id': 'pro-user', 'X-Firebase-AppCheck': 'bad' }),
      w.deps,
    );
    assert.equal(bad.status, 200, 'not enforced: an invalid token is only logged');

    w.appCheckEnforced = true;
    const missing = await handleTts(request({ voiceId: 'v1', text: 'Hi' }), w.deps);
    assert.equal(missing.status, 401);
    assert.equal(errorCode(missing), 'app_check_failed');
    const good = await handleTts(
      request({ voiceId: 'v1', text: 'Hi' }, { 'X-RC-App-User-Id': 'pro-user', 'X-Firebase-AppCheck': 'good' }),
      w.deps,
    );
    assert.equal(good.status, 200);
  });

  it('only accepts POST', async () => {
    const r = await handleTts(request({}, {}, 'GET'), w.deps);
    assert.equal(r.status, 405);
  });
});

describe('GET /voices', () => {
  it('returns the curated list in allowlist order, trimmed, and caches it', async () => {
    const w = world();
    const r = await handleVoices(request(undefined, {}, 'GET'), w.deps);
    assert.equal(r.status, 200);
    assert.ok('json' in r);
    const body = r.json as { voices: Array<Record<string, unknown>> };
    assert.deepEqual(body.voices.map((v) => v.voice_id), ['v1', 'v2']);
    assert.equal(body.voices[0].sharing, undefined, 'no account details leak');
    assert.deepEqual(body.voices[0].labels, { accent: 'british' });
    await handleVoices(request(undefined, {}, 'GET'), w.deps);
    assert.equal(w.calls.filter((c) => c.url.includes('/v2/voices')).length, 1);
  });

  it('an empty allowlist offers every premade voice', () => {
    const list = curateVoices(
      [
        { voice_id: 'a', name: 'A', category: 'premade' },
        { voice_id: 'b', name: 'B', category: 'cloned' },
      ],
      [],
    );
    assert.deepEqual(list.map((v) => v.voice_id), ['a']);
  });
});

describe('GET /quota', () => {
  it('reports the allowance to Pro users only', async () => {
    const w = world();
    w.quota.docs.set('pro-user', { period: '2026-12', chars: 40, windowStart: 0, windowCount: 0 });
    const r = await handleQuota(request(undefined, undefined, 'GET'), w.deps);
    assert.equal(r.status, 200);
    assert.ok('json' in r);
    assert.deepEqual(r.json, {
      limit: 100,
      used: 40,
      remaining: 60,
      resetsAt: '2027-01-01T00:00:00.000Z',
      maxCharsPerRequest: 50,
    });
    const free = await handleQuota(request(undefined, { 'X-RC-App-User-Id': 'nobody' }, 'GET'), w.deps);
    assert.equal(free.status, 402);
  });
});
