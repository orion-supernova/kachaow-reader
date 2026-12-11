import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import {
  ANTHROPIC_URL,
  ANTHROPIC_VERSION,
  ASK_MODEL,
  AskDeps,
  buildAnthropicRequest,
  handleAsk,
  MAX_QUESTION_CHARS,
  parseAskBody,
  sseToNdjson,
} from '../convex/lib/ask/handlers';
import { EntitlementChecker } from '../convex/lib/tts/entitlement';
import type { ProxyRequest, ProxyResponse } from '../convex/lib/tts/handlers';
import { FetchLike, silentLogger } from '../convex/lib/tts/types';

const NOW = Date.UTC(2026, 11, 11, 12);

const jsonResponse = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

/** A Messages API SSE body from a list of events. */
function sse(events: Array<Record<string, unknown>>, chunkSize = 17): Response {
  const text = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join('');
  const bytes = new TextEncoder().encode(text);
  // Odd-sized chunks, so events straddle reads.
  const stream = new ReadableStream<Uint8Array>({
    start(c) {
      for (let i = 0; i < bytes.length; i += chunkSize) c.enqueue(bytes.slice(i, i + chunkSize));
      c.close();
    },
  });
  return new Response(stream, { status: 200, headers: { 'Content-Type': 'text/event-stream' } });
}

const answerEvents = (parts: string[], stopReason = 'end_turn') => [
  { type: 'message_start', message: { id: 'msg_1', type: 'message', role: 'assistant', content: [] } },
  { type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } },
  ...parts.map((p) => ({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: p } })),
  { type: 'content_block_stop', index: 0 },
  { type: 'message_delta', delta: { stop_reason: stopReason }, usage: { output_tokens: 9 } },
  { type: 'message_stop' },
];

interface World {
  deps: AskDeps;
  key: string;
  calls: Array<{ url: string; init?: RequestInit }>;
  proUsers: Set<string>;
  ultraUsers: Set<string>;
  asksLeft: number;
  metered: string[];
  upstream: () => Response;
}

function world(): World {
  const w = {
    key: 'sk-test',
    calls: [],
    proUsers: new Set(['pro-user', 'only-pro']),
    ultraUsers: new Set(['pro-user']),
    asksLeft: 100,
    metered: [],
    upstream: () => sse(answerEvents(['He ', 'left ', 'the house.'])),
  } as unknown as World;
  const fetchFn: FetchLike = async (url, init) => {
    w.calls.push({ url, init });
    if (url.startsWith('https://api.revenuecat.com/')) {
      const id = decodeURIComponent(url.split('/').pop()!);
      return jsonResponse({
        subscriber: {
          entitlements: {
            ...(w.proUsers.has(id) ? { pro: { expires_date: null } } : {}),
            ...(w.ultraUsers.has(id) ? { ultra: { expires_date: null } } : {}),
          },
        },
      });
    }
    if (url === ANTHROPIC_URL) return w.upstream();
    throw new Error(`unexpected ${url}`);
  };
  w.deps = {
    fetch: fetchFn,
    anthropicKey: () => w.key,
    entitlements: new EntitlementChecker({
      fetch: fetchFn,
      apiKey: () => 'rc_secret',
      ultraEntitlementId: 'ultra',
      now: () => NOW,
    }),
    consumeAsk: async (key) => {
      w.metered.push(key);
      if (w.asksLeft <= 0) return { ok: false, resetsAt: '2027-01-01T00:00:00.000Z' };
      w.asksLeft -= 1;
      return { ok: true };
    },
    now: () => NOW,
    logger: silentLogger,
  };
  return w;
}

function request(
  method: string,
  body?: unknown,
  headers: Record<string, string> = { 'X-RC-App-User-Id': 'pro-user' },
): ProxyRequest {
  const lower = Object.fromEntries(Object.entries(headers).map(([k, v]) => [k.toLowerCase(), v]));
  return { method, header: (n) => lower[n.toLowerCase()], body };
}

const goodBody = {
  question: 'Why did he leave?',
  context: 'Chapter 1. He packed his bag at dawn.',
  book: { title: 'The Road', author: 'A. Writer' },
  history: [
    { role: 'user', text: 'Who is he?' },
    { role: 'assistant', text: 'The narrator.' },
  ],
};

async function readLines(out: ProxyResponse): Promise<Array<Record<string, unknown>>> {
  assert.ok('stream' in out, 'expected a stream');
  const text = await new Response(out.stream).text();
  return text
    .split('\n')
    .filter((l) => l.trim())
    .map((l) => JSON.parse(l) as Record<string, unknown>);
}

describe('GET /v1/ask', () => {
  it('reports availability when the key is set', async () => {
    const w = world();
    const out = await handleAsk(request('GET', undefined, {}), w.deps);
    assert.equal(out.status, 200);
    assert.deepEqual('json' in out && out.json, { available: true });
    assert.equal(w.calls.length, 0);
  });

  it('answers 503 without ANTHROPIC_API_KEY, for GET and POST alike', async () => {
    const w = world();
    w.key = '';
    for (const method of ['GET', 'POST']) {
      const out = await handleAsk(request(method, goodBody), w.deps);
      assert.equal(out.status, 503);
      assert.equal('json' in out && (out.json as { error: { code: string } }).error.code, 'ask_unavailable');
    }
    assert.equal(w.calls.length, 0, 'never reaches RevenueCat or upstream');
  });

  it('rejects other methods', async () => {
    const out = await handleAsk(request('PUT'), world().deps);
    assert.equal(out.status, 405);
  });
});

describe('POST /v1/ask', () => {
  it('streams the answer as NDJSON', async () => {
    const w = world();
    const out = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(out.status, 200);
    assert.equal(out.headers['Content-Type'], 'application/x-ndjson');
    const lines = await readLines(out);
    assert.deepEqual(lines, [
      { type: 'text', text: 'He ' },
      { type: 'text', text: 'left ' },
      { type: 'text', text: 'the house.' },
      { type: 'done', stopReason: 'end_turn' },
    ]);
  });

  it('sends the right request upstream', async () => {
    const w = world();
    await readLines(await handleAsk(request('POST', goodBody), w.deps));
    const call = w.calls.find((c) => c.url === ANTHROPIC_URL)!;
    const headers = call.init!.headers as Record<string, string>;
    assert.equal(headers['x-api-key'], 'sk-test');
    assert.equal(headers['anthropic-version'], ANTHROPIC_VERSION);
    const sent = JSON.parse(call.init!.body as string);
    assert.equal(sent.model, ASK_MODEL);
    assert.equal(sent.model, 'claude-haiku-5-5');
    assert.equal(sent.stream, true);
    assert.equal(sent.temperature, undefined, 'no sampling parameters');
    assert.match(sent.system[0].text, /Never reveal, hint at or guess anything/);
    assert.match(sent.system[0].text, /"The Road" by A\. Writer/);
    assert.match(sent.system[1].text, /He packed his bag at dawn/);
    assert.deepEqual(sent.messages, [
      { role: 'user', content: 'Who is he?' },
      { role: 'assistant', content: 'The narrator.' },
      { role: 'user', content: 'Why did he leave?' },
    ]);
  });

  it('needs the customer id, then the entitlement', async () => {
    const w = world();
    const anon = await handleAsk(request('POST', goodBody, {}), w.deps);
    assert.equal(anon.status, 401);
    const free = await handleAsk(
      request('POST', goodBody, { 'X-RC-App-User-Id': 'free-user' }),
      w.deps,
    );
    assert.equal(free.status, 402);
    assert.equal(w.calls.filter((c) => c.url === ANTHROPIC_URL).length, 0);
  });

  it('is Ultra only: Pro without Ultra is refused before any upstream call', async () => {
    const w = world();
    const pro = await handleAsk(request('POST', goodBody, { 'X-RC-App-User-Id': 'only-pro' }), w.deps);
    assert.equal(pro.status, 402);
    assert.ok('json' in pro && (pro.json as { error: { code: string } }).error.code === 'not_ultra');
    assert.equal(w.metered.length, 0);
    assert.equal(w.calls.filter((c) => c.url === ANTHROPIC_URL).length, 0);
  });

  it('meters each question and answers 429 once the month is spent', async () => {
    const w = world();
    w.asksLeft = 1;
    const first = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(first.status, 200);
    const second = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(second.status, 429);
    assert.ok('json' in second && (second.json as { error: { code: string } }).error.code === 'ask_quota_exceeded');
    assert.equal(w.metered.length, 2);
    assert.equal(w.calls.filter((c) => c.url === ANTHROPIC_URL).length, 1);
  });

  it('validates the body before any lookup', async () => {
    const w = world();
    for (const body of [
      undefined,
      { ...goodBody, question: '  ' },
      { ...goodBody, question: 'x'.repeat(MAX_QUESTION_CHARS + 1) },
      { ...goodBody, book: {} },
      { ...goodBody, history: 'nope' },
    ]) {
      const out = await handleAsk(request('POST', body), w.deps);
      assert.equal(out.status, 400, JSON.stringify(body)?.slice(0, 60));
    }
    assert.equal(w.calls.length, 0);
  });

  it('maps upstream failures', async () => {
    const w = world();
    w.upstream = () => jsonResponse({ type: 'error', error: { type: 'overloaded_error' } }, 529);
    const busy = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(busy.status, 503);
    assert.equal('json' in busy && (busy.json as { error: { code: string } }).error.code, 'busy');

    w.upstream = () => jsonResponse({ type: 'error', error: { type: 'authentication_error' } }, 401);
    const broken = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(broken.status, 502);

    w.upstream = () => {
      throw new Error('network down');
    };
    const down = await handleAsk(request('POST', goodBody), w.deps);
    assert.equal(down.status, 502);
  });

  it('reports a refusal as an error line', async () => {
    const w = world();
    w.upstream = () => sse(answerEvents([], 'refusal'));
    const lines = await readLines(await handleAsk(request('POST', goodBody), w.deps));
    assert.deepEqual(lines.at(-1), { type: 'error', code: 'refusal' });
  });

  it('ends with an error line when the stream breaks off', async () => {
    const w = world();
    w.upstream = () => sse(answerEvents(['Half']).slice(0, 3));
    const lines = await readLines(await handleAsk(request('POST', goodBody), w.deps));
    assert.deepEqual(lines, [
      { type: 'text', text: 'Half' },
      { type: 'error', code: 'upstream_error' },
    ]);
  });
});

describe('request building', () => {
  it('starts with the reader and merges repeated roles', () => {
    const input = parseAskBody({
      ...goodBody,
      history: [
        { role: 'assistant', text: 'Hello! Ask me anything.' },
        { role: 'user', text: 'One' },
        { role: 'user', text: 'Two' },
        { role: 'bogus', text: 'x' },
      ],
    });
    assert.ok(typeof input !== 'string');
    const req = buildAnthropicRequest(input) as { messages: Array<{ role: string; content: string }> };
    assert.deepEqual(req.messages, [{ role: 'user', content: 'One\n\nTwo\n\nWhy did he leave?' }]);
  });

  it('omits the context block when there is none', () => {
    const input = parseAskBody({ ...goodBody, context: '' });
    assert.ok(typeof input !== 'string');
    const req = buildAnthropicRequest(input) as { system: unknown[] };
    assert.equal(req.system.length, 1);
  });

  it('parses CRLF-separated events', async () => {
    const text =
      'event: content_block_delta\r\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hi"}}\r\n\r\n' +
      'event: message_stop\r\ndata: {"type":"message_stop"}\r\n\r\n';
    const out = sseToNdjson(new Response(text).body!, silentLogger);
    const lines = (await new Response(out).text()).trim().split('\n').map((l) => JSON.parse(l));
    assert.deepEqual(lines, [
      { type: 'text', text: 'Hi' },
      { type: 'done', stopReason: 'end_turn' },
    ]);
  });
});
