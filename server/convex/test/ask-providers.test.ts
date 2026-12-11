import { describe, expect, it } from 'vitest';
import {
  chooseProvider,
  geminiParser,
  openaiParser,
  buildGeminiRequest,
  DEFAULT_MODELS,
} from '../convex/lib/ask/providers';
import { sseToNdjson, buildUpstreamRequest } from '../convex/lib/ask/handlers';

const keys = { anthropic: '', gemini: 'g-key', openai: '' };
const input = {
  question: 'Who is Donut?',
  context: 'Donut is a cat.',
  title: 'Carl',
  history: [
    { role: 'assistant' as const, text: 'skipped: before the reader' },
    { role: 'user' as const, text: 'Hi' },
    { role: 'assistant' as const, text: 'Hello' },
  ],
};
const logger = { info: () => {}, warn: () => {}, error: () => {} };

async function run(events: string[], parse: ReturnType<typeof geminiParser>) {
  const body = new ReadableStream<Uint8Array>({
    start(c) {
      for (const e of events) c.enqueue(new TextEncoder().encode(`data: ${e}\n\n`));
      c.close();
    },
  });
  const text = await new Response(sseToNdjson(body, logger, parse)).text();
  return text.trim().split('\n').map((l) => JSON.parse(l));
}

describe('ask providers', () => {
  it('auto picks the first provider with a key; an explicit choice never falls over', () => {
    expect(chooseProvider(undefined, keys)?.name).toBe('gemini');
    expect(chooseProvider('auto', { ...keys, anthropic: 'a' })?.name).toBe('anthropic');
    expect(chooseProvider('anthropic', keys)).toBeNull();
    expect(chooseProvider('GEMINI', keys)?.model).toBe(DEFAULT_MODELS.gemini);
    expect(chooseProvider('gemini', keys, { gemini: 'gemini-3.5-flash' })?.model).toBe(
      'gemini-3.5-flash',
    );
    expect(chooseProvider('nonsense', keys)).toBeNull();
    expect(chooseProvider('auto', { anthropic: '', gemini: '', openai: '' })).toBeNull();
  });

  it('builds a Gemini request with the book in the system text and model turns', () => {
    const p = chooseProvider('gemini', keys)!;
    const r = buildGeminiRequest(p, input, 'SYSTEM', 1000);
    expect(r.url).toContain('gemini-flash-latest:streamGenerateContent?alt=sse');
    expect(r.headers['x-goog-api-key']).toBe('g-key');
    const body = r.body as any;
    expect(body.systemInstruction.parts[0].text).toContain('Donut is a cat.');
    expect(body.contents.map((c: any) => c.role)).toEqual(['user', 'model', 'user']);
    expect(body.contents[2].parts[0].text).toBe('Who is Donut?');
    expect(buildUpstreamRequest(p, input).url).toBe(r.url);
  });

  it('streams Gemini text, skips thoughts, and ends with done', async () => {
    const out = await run(
      [
        JSON.stringify({ candidates: [{ content: { parts: [{ text: 'plan', thought: true }] } }] }),
        JSON.stringify({ candidates: [{ content: { parts: [{ text: 'Donut is ' }] } }] }),
        JSON.stringify({
          candidates: [{ content: { parts: [{ text: 'a cat.' }] }, finishReason: 'STOP' }],
        }),
      ],
      geminiParser(),
    );
    expect(out).toEqual([
      { type: 'text', text: 'Donut is ' },
      { type: 'text', text: 'a cat.' },
      { type: 'done', stopReason: 'end_turn' },
    ]);
  });

  it('maps Gemini safety stops to refusal and a cut stream to an error', async () => {
    expect(
      await run([JSON.stringify({ candidates: [{ finishReason: 'SAFETY' }] })], geminiParser()),
    ).toEqual([{ type: 'error', code: 'refusal' }]);
    expect(
      await run(
        [JSON.stringify({ candidates: [{ content: { parts: [{ text: 'half' }] } }] })],
        geminiParser(),
      ),
    ).toEqual([
      { type: 'text', text: 'half' },
      { type: 'error', code: 'upstream_error' },
    ]);
  });

  it('streams OpenAI deltas until [DONE]', async () => {
    const out = await run(
      [
        JSON.stringify({ choices: [{ delta: { content: 'Hi' } }] }),
        JSON.stringify({ choices: [{ delta: {}, finish_reason: 'stop' }] }),
        '[DONE]',
      ],
      openaiParser(),
    );
    expect(out).toEqual([
      { type: 'text', text: 'Hi' },
      { type: 'done', stopReason: 'end_turn' },
    ]);
  });
});
