import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'vitest';

import {
  curateVoices,
  DEFAULT_CURATED_VOICE_IDS,
  missingVoiceIds,
  resolveCuratedVoiceIds,
  VoiceCatalog,
} from '../convex/lib/tts/elevenlabs';
import { EntitlementChecker } from '../convex/lib/tts/entitlement';
import {
  handleQuota,
  handleTts,
  handleVoices,
  ProxyDeps,
  ProxyRequest,
  ProxyResponse,
} from '../convex/lib/tts/handlers';
import { MemoryQuotaStore } from '../convex/lib/tts/quota';
import { resolveTiers } from '../convex/lib/tts/tiers';
import { FetchLike, Logger, silentLogger } from '../convex/lib/tts/types';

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
  bypassToken: string | undefined;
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
    bypassToken: undefined,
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
    limits: (tier) => ({ monthlyUnits: tier === 'ultra' ? 1000 : 100, requestsPerMinute: 30 }),
    tiers: () => resolveTiers({}),
    maxCharsPerRequest: () => 50,
    testBypassToken: () => w.bypassToken,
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
    assert.equal(sent.model_id, 'eleven_v4_turbo', 'Standard tier by default');
    assert.deepEqual(
      sent.voice_settings,
      { stability: 0.5, similarity_boost: 0.75, style: 0, use_speaker_boost: true },
      'pinned narration settings; no rate: natural speed',
    );
    assert.equal(w.quota.docs.get('user:pro-user')?.units, 12);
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
    w.quota.docs.set('user:pro-user', { period: '2026-12', units: 95, windowStart: 0, windowCount: 0 });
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
    w.deps.limits = () => ({ monthlyUnits: 1000, requestsPerMinute: 2 });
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
    const tier = await handleTts(request({ voiceId: 'v1', text: 'Hi', tier: 'ultra' }), w.deps);
    assert.equal(tier.status, 400);
    assert.equal(errorCode(tier), 'invalid_request');
    // A legacy raw model id is ignored: Standard model, Standard price.
    const legacy = await handleTts(request({ voiceId: 'v1', text: 'Hi', modelId: 'eleven_v3_expensive' }), w.deps);
    assert.equal(legacy.status, 200);
    const sent = JSON.parse(String(w.calls.filter((c) => c.url.includes('text-to-speech')).pop()!.init?.body));
    assert.equal(sent.model_id, 'eleven_v4_turbo');
  });

  it('refunds the characters when ElevenLabs fails', async () => {
    w.tts = () => jsonResponse({ detail: { code: 'quota_exceeded' } }, 401);
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hello' }), w.deps);
    assert.equal(r.status, 503);
    assert.equal(errorCode(r), 'service_unavailable');
    assert.equal(w.quota.docs.get('user:pro-user')?.units, 0);
    assert.equal(r.headers['X-Quota-Remaining'], '100');
  });

  it('maps an ElevenLabs 429 to a retryable 503', async () => {
    w.tts = () => jsonResponse({ detail: { code: 'too_many_concurrent_requests' } }, 429);
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hello' }), w.deps);
    assert.equal(r.status, 503);
    assert.equal(errorCode(r), 'upstream_busy');
  });

  it('forwards an explicit rate as a clamped voice speed', async () => {
    await handleTts(request({ voiceId: 'v1', text: 'Hi', rate: 3, languageCode: 'tr' }), w.deps);
    const sent = JSON.parse(String(w.calls.find((c) => c.url.includes('text-to-speech'))!.init?.body));
    assert.equal(sent.voice_settings.speed, 1.2);
    assert.equal(sent.voice_settings.stability, 0.5);
    assert.equal(sent.language_code, 'tr');
    assert.equal(sent.apply_text_normalization, 'on');
  });

  it('forwards context and stitching ids, and returns the request id', async () => {
    w.tts = () =>
      new Response('{"audio_base64":"AAAA"}\n', { status: 200, headers: { 'request-id': 'Q8tvxM0m2ZrCksJeCdFG' } });
    const r = await handleTts(
      request({
        voiceId: 'v1',
        text: 'Hi there.',
        previousText: 'Before.',
        nextText: 'After.',
        previousRequestIds: ['old1aaaaaaaa', 'bad id!', 'r2aaaaaaaaaa', 'r3aaaaaaaaaa', 'r4aaaaaaaaaa', 42],
        languageCode: 'en',
      }),
      w.deps,
    );
    assert.equal(r.status, 200);
    assert.equal(r.headers['X-Tts-Request-Id'], 'Q8tvxM0m2ZrCksJeCdFG');
    const sent = JSON.parse(String(w.calls.find((c) => c.url.includes('text-to-speech'))!.init?.body));
    assert.equal(sent.previous_text, 'Before.');
    assert.equal(sent.next_text, 'After.');
    assert.deepEqual(sent.previous_request_ids, ['r2aaaaaaaaaa', 'r3aaaaaaaaaa', 'r4aaaaaaaaaa'], 'last 3 well-formed');
    assert.equal(sent.language_code, 'en');
  });

  it('omits the request id header when upstream sends none', async () => {
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hi' }), w.deps);
    assert.equal(r.headers['X-Tts-Request-Id'], undefined);
  });

  it('test bypass token: inert unless configured, then skips the Pro check only', async () => {
    const free = { 'X-RC-App-User-Id': 'free-user', 'X-Test-Bypass': 'a-long-random-test-token' };
    const off = await handleTts(request({ voiceId: 'v1', text: 'Hi' }, free), w.deps);
    assert.equal(off.status, 402, 'no env var: header ignored');

    w.bypassToken = 'short';
    const weak = await handleTts(request({ voiceId: 'v1', text: 'Hi' }, { ...free, 'X-Test-Bypass': 'short' }), w.deps);
    assert.equal(weak.status, 402, 'too-short tokens are never accepted');

    w.bypassToken = 'a-long-random-test-token';
    const wrong = await handleTts(request({ voiceId: 'v1', text: 'Hi' }, { ...free, 'X-Test-Bypass': 'a-long-random-test-tokeX' }), w.deps);
    assert.equal(wrong.status, 402);
    const rcCalls = () => w.calls.filter((c) => c.url.includes('revenuecat')).length;
    const before = rcCalls();
    const ok = await handleTts(request({ voiceId: 'v1', text: 'Hi' }, free), w.deps);
    assert.equal(ok.status, 200);
    assert.equal(w.quota.docs.get('user:free-user')?.units, 2, 'quota still meters');
    assert.equal(rcCalls(), before, 'RevenueCat not asked');
  });

  it('answers 503 entitlement_unavailable when RevenueCat has no key', async () => {
    w.deps.entitlements = new EntitlementChecker({ fetch: w.deps.fetch, apiKey: () => '', now: () => NOW });
    const r = await handleTts(request({ voiceId: 'v1', text: 'Hi' }), w.deps);
    assert.equal(r.status, 503);
    assert.equal(errorCode(r), 'entitlement_unavailable');
    assert.equal(r.headers['Retry-After'], '30');
    const q = await handleQuota(request(undefined, undefined, 'GET'), w.deps);
    assert.equal(q.status, 503);
    assert.equal(errorCode(q), 'entitlement_unavailable');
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

  it('uses the built-in curated list unless the env var overrides it', () => {
    assert.deepEqual(resolveCuratedVoiceIds(''), [...DEFAULT_CURATED_VOICE_IDS]);
    assert.deepEqual(resolveCuratedVoiceIds(' a, b ,'), ['a', 'b']);
  });

  it('the built-in list is 12 unique ids without the two that left the account', () => {
    assert.equal(DEFAULT_CURATED_VOICE_IDS.length, 12);
    assert.equal(new Set(DEFAULT_CURATED_VOICE_IDS).size, 12);
    for (const gone of ['EXAVITQu4vr4xnAAx8sx', 'XB0fDUnXU5powFXDhCwa']) {
      assert.ok(!DEFAULT_CURATED_VOICE_IDS.includes(gone), gone);
    }
    for (const id of DEFAULT_CURATED_VOICE_IDS) assert.match(id, /^[A-Za-z0-9]{20}$/);
  });

  it('warns about allowlisted voices the account lacks', async () => {
    const warnings: Array<Record<string, unknown> | undefined> = [];
    const log: Logger = { ...silentLogger, warn: (_m, d) => warnings.push(d) };
    const fetchFn: FetchLike = async () =>
      new Response(JSON.stringify({ voices: [{ voice_id: 'a', name: 'A' }] }), { status: 200 });
    const catalog = new VoiceCatalog({
      fetch: fetchFn,
      apiKey: () => 'k',
      allowIds: () => ['a', 'gone'],
      log,
    });
    assert.deepEqual((await catalog.list()).map((v) => v.voice_id), ['a']);
    assert.deepEqual(warnings, [{ missing: ['gone'] }]);
    assert.deepEqual(missingVoiceIds([{ voice_id: 'a' }], ['a']), []);
  });
});

describe('GET /quota', () => {
  it('reports the allowance to Pro users only', async () => {
    const w = world();
    w.quota.docs.set('user:pro-user', { period: '2026-12', units: 40, windowStart: 0, windowCount: 0 });
    const r = await handleQuota(request(undefined, undefined, 'GET'), w.deps);
    assert.equal(r.status, 200);
    assert.ok('json' in r);
    assert.deepEqual(r.json, {
      limit: 100,
      used: 40,
      remaining: 60,
      resetsAt: '2027-01-01T00:00:00.000Z',
      plan: 'subscription',
      tier: 'pro',
      unit: 'units',
      credits: { limit: 0.1, used: 0.1, remaining: 0 },
      cloudAsk: { limit: 0, used: 0, remaining: 0, resetsAt: '2027-01-01T00:00:00.000Z' },
      periodStart: '2026-12-01T00:00:00.000Z',
      maxCharsPerRequest: 50,
      charsPerMinute: 900,
      defaultTier: 'standard',
      tiers: [
        { id: 'standard', weight: 1, minutesLeft: 0, minutesTotal: 0 },
        { id: 'premium', weight: 2, minutesLeft: 0, minutesTotal: 0 },
      ],
    });
    const free = await handleQuota(request(undefined, { 'X-RC-App-User-Id': 'nobody' }, 'GET'), w.deps);
    assert.equal(free.status, 402);
  });
});
