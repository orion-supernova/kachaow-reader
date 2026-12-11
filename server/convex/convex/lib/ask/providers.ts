/**
 * The model behind Ask in the cloud, switchable by the operator without an
 * app release (env ASK_PROVIDER):
 *
 *   anthropic  Claude (ANTHROPIC_API_KEY, model ASK_MODEL_ANTHROPIC)
 *   gemini     Gemini (GEMINI_API_KEY, model ASK_MODEL_GEMINI)
 *   openai     OpenAI (OPENAI_API_KEY, model ASK_MODEL_OPENAI)
 *   auto       (default) the first of these with a key, in that order
 *
 * Each provider streams server-sent events in its own shape; [eventParser]
 * turns them into the app's NDJSON lines, so the app never knows which
 * provider answered (and the UI never names one).
 */
import type { AskInput } from './handlers';

export const PROVIDERS = ['anthropic', 'gemini', 'openai'] as const;
export type AskProviderName = (typeof PROVIDERS)[number];

export const DEFAULT_MODELS: Record<AskProviderName, string> = {
  anthropic: 'claude-haiku-5-5',
  // Google's alias for its latest stable Flash model.
  gemini: 'gemini-flash-latest',
  openai: 'gpt-5-mini',
};

export const ANTHROPIC_URL = 'https://api.anthropic.com/v1/messages';
export const ANTHROPIC_VERSION = '2026-10-21';
export const GEMINI_BASE = 'https://generativelanguage.googleapis.com/v1beta/models';
export const OPENAI_URL = 'https://api.openai.com/v1/chat/completions';

export interface ProviderKeys {
  anthropic: string;
  gemini: string;
  openai: string;
}

export interface AskProvider {
  name: AskProviderName;
  key: string;
  model: string;
}

/**
 * The provider to use, or null when none has a key. An explicit choice whose
 * key is missing is null too (a misconfiguration must not silently move
 * readers' text to another provider).
 */
export function chooseProvider(
  choice: string | undefined,
  keys: ProviderKeys,
  models: Partial<Record<AskProviderName, string>> = {},
): AskProvider | null {
  const want = (choice ?? '').trim().toLowerCase() || 'auto';
  const make = (name: AskProviderName): AskProvider | null => {
    const key = keys[name].trim();
    if (!key) return null;
    return { name, key, model: models[name]?.trim() || DEFAULT_MODELS[name] };
  };
  if (want === 'auto') {
    for (const p of PROVIDERS) {
      const got = make(p);
      if (got) return got;
    }
    return null;
  }
  if ((PROVIDERS as readonly string[]).includes(want)) {
    return make(want as AskProviderName);
  }
  return null;
}

/** The conversation as alternating turns that start with the reader and end
 * with the new question. */
export function askTurns(input: AskInput): Array<{ role: 'user' | 'assistant'; content: string }> {
  const messages: Array<{ role: 'user' | 'assistant'; content: string }> = [];
  for (const t of input.history) {
    const last = messages[messages.length - 1];
    if (!last && t.role === 'assistant') continue; // must start with the reader
    if (last && last.role === t.role) {
      last.content = `${last.content}\n\n${t.text}`;
    } else {
      messages.push({ role: t.role, content: t.text });
    }
  }
  const last = messages[messages.length - 1];
  if (last && last.role === 'user') {
    last.content = `${last.content}\n\n${input.question}`;
  } else {
    messages.push({ role: 'user', content: input.question });
  }
  return messages;
}

export function contextBlock(input: AskInput): string | null {
  return input.context.trim()
    ? `THE BOOK SO FAR (up to the reader's position):\n\n${input.context}`
    : null;
}

export interface UpstreamRequest {
  url: string;
  headers: Record<string, string>;
  body: Record<string, unknown>;
}

export function buildGeminiRequest(
  p: AskProvider,
  input: AskInput,
  system: string,
  maxTokens: number,
): UpstreamRequest {
  const ctx = contextBlock(input);
  return {
    url: `${GEMINI_BASE}/${encodeURIComponent(p.model)}:streamGenerateContent?alt=sse`,
    headers: { 'Content-Type': 'application/json', 'x-goog-api-key': p.key },
    body: {
      systemInstruction: { parts: [{ text: ctx ? `${system}\n\n${ctx}` : system }] },
      contents: askTurns(input).map((m) => ({
        role: m.role === 'assistant' ? 'model' : 'user',
        parts: [{ text: m.content }],
      })),
      generationConfig: {
        // Thinking counts against this budget on Gemini: leave room for it.
        maxOutputTokens: maxTokens * 3,
        // Chat about a book: quick answers over deep reasoning.
        thinkingConfig: { thinkingLevel: 'low' },
      },
    },
  };
}

export function buildOpenAIRequest(
  p: AskProvider,
  input: AskInput,
  system: string,
  maxTokens: number,
): UpstreamRequest {
  const ctx = contextBlock(input);
  return {
    url: OPENAI_URL,
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${p.key}` },
    body: {
      model: p.model,
      stream: true,
      // Reasoning models count reasoning here too: leave room for it.
      max_completion_tokens: maxTokens * 3,
      reasoning_effort: 'low',
      messages: [
        { role: 'system', content: ctx ? `${system}\n\n${ctx}` : system },
        ...askTurns(input),
      ],
    },
  };
}

/** What one upstream event means for the app's stream. */
export interface ParsedEvent {
  text?: string;
  /** The answer is complete: 'end_turn', 'max_tokens'… or 'refusal'. */
  stop?: string;
  /** The upstream failed mid-stream ('busy' or 'upstream_error'). */
  error?: string;
}

export type EventParser = (data: string) => ParsedEvent[];

/** Anthropic Messages API events. */
export function anthropicParser(): EventParser {
  let stopReason: string | null = null;
  return (data) => {
    let event: Record<string, unknown>;
    try {
      event = JSON.parse(data) as Record<string, unknown>;
    } catch {
      return [];
    }
    switch (event.type) {
      case 'content_block_delta': {
        const delta = event.delta as { type?: string; text?: string } | undefined;
        return delta?.type === 'text_delta' && delta.text ? [{ text: delta.text }] : [];
      }
      case 'message_delta': {
        const d = event.delta as { stop_reason?: string | null } | undefined;
        if (d?.stop_reason) stopReason = d.stop_reason;
        return [];
      }
      case 'message_stop':
        return [{ stop: stopReason ?? 'end_turn' }];
      case 'error': {
        const err = event.error as { type?: string } | undefined;
        return [{ error: err?.type === 'overloaded_error' ? 'busy' : 'upstream_error' }];
      }
      default:
        return [];
    }
  };
}

const GEMINI_BLOCKED = new Set([
  'SAFETY',
  'RECITATION',
  'BLOCKLIST',
  'PROHIBITED_CONTENT',
  'SPII',
  'IMAGE_SAFETY',
]);

/** Gemini streamGenerateContent (alt=sse) chunks. */
export function geminiParser(): EventParser {
  return (data) => {
    let chunk: Record<string, unknown>;
    try {
      chunk = JSON.parse(data) as Record<string, unknown>;
    } catch {
      return [];
    }
    if (chunk.error) {
      const status = (chunk.error as { status?: string }).status;
      return [
        { error: status === 'UNAVAILABLE' || status === 'RESOURCE_EXHAUSTED' ? 'busy' : 'upstream_error' },
      ];
    }
    const feedback = chunk.promptFeedback as { blockReason?: string } | undefined;
    if (feedback?.blockReason) return [{ stop: 'refusal' }];
    const cand = (chunk.candidates as Array<Record<string, unknown>> | undefined)?.[0];
    if (!cand) return [];
    const out: ParsedEvent[] = [];
    const parts = (cand.content as { parts?: Array<{ text?: string; thought?: boolean }> } | undefined)
      ?.parts;
    for (const part of parts ?? []) {
      if (part.text && !part.thought) out.push({ text: part.text });
    }
    const finish = cand.finishReason as string | undefined;
    if (finish && finish !== 'FINISH_REASON_UNSPECIFIED') {
      out.push({
        stop: GEMINI_BLOCKED.has(finish)
          ? 'refusal'
          : finish === 'MAX_TOKENS'
            ? 'max_tokens'
            : 'end_turn',
      });
    }
    return out;
  };
}

/** OpenAI Chat Completions stream chunks (ends with `[DONE]`). */
export function openaiParser(): EventParser {
  let finish: string | null = null;
  return (data) => {
    if (data.trim() === '[DONE]') {
      return [
        {
          stop:
            finish === 'content_filter'
              ? 'refusal'
              : finish === 'length'
                ? 'max_tokens'
                : 'end_turn',
        },
      ];
    }
    let chunk: Record<string, unknown>;
    try {
      chunk = JSON.parse(data) as Record<string, unknown>;
    } catch {
      return [];
    }
    if (chunk.error) return [{ error: 'upstream_error' }];
    const choice = (chunk.choices as Array<Record<string, unknown>> | undefined)?.[0];
    if (!choice) return [];
    if (typeof choice.finish_reason === 'string') finish = choice.finish_reason;
    const delta = choice.delta as { content?: string; refusal?: string } | undefined;
    if (delta?.refusal) finish = 'content_filter';
    return delta?.content ? [{ text: delta.content }] : [];
  };
}

export function parserFor(name: AskProviderName): EventParser {
  switch (name) {
    case 'anthropic':
      return anthropicParser();
    case 'gemini':
      return geminiParser();
    case 'openai':
      return openaiParser();
  }
}

/** Whether an upstream HTTP error means "busy, try again" for the reader. */
export function isBusy(name: AskProviderName, status: number, detail: string): boolean {
  if (status === 429 || status === 503 || status === 529) return true;
  if (name === 'anthropic') {
    try {
      return (JSON.parse(detail) as { error?: { type?: string } }).error?.type === 'overloaded_error';
    } catch {
      return false;
    }
  }
  return false;
}
