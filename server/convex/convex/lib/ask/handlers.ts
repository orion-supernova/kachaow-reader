/**
 * Ask (cloud fallback): answers a reader's question about the book they are
 * reading, from the text the app sends — which never reaches past the
 * reader's position (the app builds that spoiler-safe context; the system
 * prompt here also forbids guessing ahead).
 *
 *   GET  /v1/ask  200 {available: true} | 503 ask_unavailable (no API key)
 *   POST /v1/ask  {question, context, book: {title, author?},
 *                  history?: [{role: 'user'|'assistant', text}]}
 *                 → NDJSON stream: {"type":"text","text":"…"}…
 *                   then {"type":"done","stopReason":"end_turn"}
 *                   or {"type":"error","code":"refusal"|"upstream_error"}
 *
 * The app shows the cloud option only when GET answers 200, and only to
 * readers whose tier includes it. Errors use the shared
 * `{"error": {"code", "message"}}` body (see lib/tts/types.ts).
 *
 * Framework-free like lib/tts/handlers.ts, so it is unit-tested without the
 * Convex runtime (convex/ask/routes.ts wires it up).
 */
import type { ProTier } from '../tts/entitlement';
import {
  EntitlementChecker,
  EntitlementUnavailableError,
  isPlausibleAppUserId,
} from '../tts/entitlement';
import type { ProxyRequest, ProxyResponse } from '../tts/handlers';
import { Clock, errorBody, FetchLike, Logger, timeoutSignal } from '../tts/types';

export const APP_USER_HEADER = 'X-RC-App-User-Id';
export const TEST_BYPASS_HEADER = 'X-Test-Bypass';

/** The model behind the cloud fallback (never named in the app's UI). */
export const ASK_MODEL = 'claude-haiku-5-5';
export const ANTHROPIC_URL = 'https://api.anthropic.com/v1/messages';
export const ANTHROPIC_VERSION = '2026-10-21';

/** Request size limits (the app trims to these before sending). */
export const MAX_QUESTION_CHARS = 2_000;
export const MAX_CONTEXT_CHARS = 160_000;
export const MAX_HISTORY_TURNS = 12;
export const MAX_TURN_CHARS = 4_000;
export const MAX_TITLE_CHARS = 300;
export const MAX_ANSWER_TOKENS = 1_200;

const MIN_BYPASS_TOKEN_LENGTH = 16;

export interface AskDeps {
  fetch: FetchLike;
  /** env ANTHROPIC_API_KEY; empty means the cloud fallback is off (503). */
  anthropicKey: () => string;
  entitlements: EntitlementChecker;
  /** Uses one cloud question of the purchase's monthly allowance. */
  consumeAsk: (key: string, tier: ProTier) => Promise<{ ok: boolean; resetsAt?: string | number }>;
  /** Operator smoke-test token, as for /v1/tts (env TTS_TEST_BYPASS_TOKEN). */
  testBypassToken?: () => string | undefined;
  now: Clock;
  logger: Logger;
}

export interface AskTurn {
  role: 'user' | 'assistant';
  text: string;
}

export interface AskInput {
  question: string;
  context: string;
  title: string;
  author?: string;
  history: AskTurn[];
}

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

function safeEqual(a: string, b: string): boolean {
  let diff = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  }
  return diff === 0;
}

function bypasses(req: ProxyRequest, deps: AskDeps): boolean {
  const expected = deps.testBypassToken?.()?.trim();
  if (!expected || expected.length < MIN_BYPASS_TOKEN_LENGTH) return false;
  const sent = req.header(TEST_BYPASS_HEADER);
  return !!sent && safeEqual(sent, expected);
}

/**
 * The customer id, then the entitlement — the same RevenueCat check the
 * Studio Voices routes use.
 */
async function authorize(
  req: ProxyRequest,
  deps: AskDeps,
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
  if (bypasses(req, deps)) {
    deps.logger.warn('ask: entitlement check bypassed (operator test token)');
    return { appUserId };
  }
  try {
    // The cloud fallback belongs to Ultra, metered per purchase.
    const ent = await deps.entitlements.check(appUserId);
    if (!ent.active || ent.tier !== 'ultra') {
      return { error: json(402, errorBody('not_ultra', 'Ask in the cloud is part of Ultra.')) };
    }
    const used = await deps.consumeAsk(ent.purchaseKey ?? `user:${appUserId}`, ent.tier);
    if (!used.ok) {
      return {
        error: json(429, { ...errorBody('ask_quota_exceeded', 'This month\'s cloud questions are used up.'), resetsAt: used.resetsAt ?? null }),
      };
    }
  } catch (e) {
    if (e instanceof EntitlementUnavailableError) {
      deps.logger.error('ask: entitlement check failed', { message: e.message, status: e.status });
      return {
        error: json(
          503,
          errorBody('entitlement_unavailable', 'Could not verify the subscription right now.'),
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

/** Validates the POST body; a string is the error message. */
export function parseAskBody(body: unknown): AskInput | string {
  if (!body || typeof body !== 'object') return 'Send a JSON body.';
  const b = body as Record<string, unknown>;
  const question = str(b.question)?.trim();
  if (!question) return 'question is required.';
  if (question.length > MAX_QUESTION_CHARS) {
    return `question is longer than ${MAX_QUESTION_CHARS} characters.`;
  }
  const context = str(b.context) ?? '';
  if (context.length > MAX_CONTEXT_CHARS) {
    return `context is longer than ${MAX_CONTEXT_CHARS} characters.`;
  }
  const book = (b.book ?? {}) as Record<string, unknown>;
  const title = str(book.title)?.trim().slice(0, MAX_TITLE_CHARS);
  if (!title) return 'book.title is required.';
  const author = str(book.author)?.trim().slice(0, MAX_TITLE_CHARS) || undefined;
  const rawHistory = b.history ?? [];
  if (!Array.isArray(rawHistory)) return 'history must be a list.';
  const history: AskTurn[] = [];
  for (const t of rawHistory.slice(-MAX_HISTORY_TURNS)) {
    const role = (t as { role?: unknown })?.role;
    const text = str((t as { text?: unknown })?.text)?.trim();
    if ((role !== 'user' && role !== 'assistant') || !text) continue;
    history.push({ role, text: text.slice(0, MAX_TURN_CHARS) });
  }
  return { question, context, title, author, history };
}

/** The standing instructions: spoiler safety first. */
export function systemPrompt(title: string, author?: string): string {
  const book = author ? `"${title}" by ${author}` : `"${title}"`;
  return [
    `You are a calm, friendly reading companion inside an e-reader app. The reader is partway through ${book}.`,
    'You are given the parts of the book the reader has already reached: summaries of earlier chapters and the text of the current chapter up to their position. That text stops exactly where the reader is.',
    'Never reveal, hint at or guess anything that happens after that point, even if you know this book or its author well. If the reader asks about later events, say kindly that you only know the pages they have reached so far.',
    'Base your answers on the given text. If the answer is not in it, say so briefly instead of inventing details.',
    'Keep answers short and clear: a few sentences, or a short list when it truly helps. No headings. Plain text only, no markdown symbols.',
    'Answer in the same language as the reader’s question.',
  ].join('\n');
}

/**
 * The Messages API request. The book context sits in the system prompt
 * after the instructions (marked cacheable: follow-up questions at the
 * same position reuse it); the conversation alternates user/assistant and
 * ends with the new question.
 */
export function buildAnthropicRequest(input: AskInput): Record<string, unknown> {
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
  const system: Array<Record<string, unknown>> = [
    { type: 'text', text: systemPrompt(input.title, input.author) },
  ];
  if (input.context.trim()) {
    system.push({
      type: 'text',
      text: `THE BOOK SO FAR (up to the reader's position):\n\n${input.context}`,
      cache_control: { type: 'ephemeral' },
    });
  }
  return {
    model: ASK_MODEL,
    max_tokens: MAX_ANSWER_TOKENS,
    stream: true,
    // Chat about a book: quick answers matter more than deep reasoning.
    output_config: { effort: 'low' },
    system,
    messages,
  };
}

const encoder = new TextEncoder();
const line = (o: unknown) => encoder.encode(`${JSON.stringify(o)}\n`);

/**
 * Turns the Messages API's server-sent events into the app's NDJSON:
 * text deltas as they come, then one `done` or `error` line.
 */
export function sseToNdjson(
  upstream: ReadableStream<Uint8Array>,
  logger: Logger,
): ReadableStream<Uint8Array> {
  const reader = upstream.getReader();
  const decoder = new TextDecoder();
  let buffer = '';
  let stopReason: string | null = null;
  let finished = false;
  let sent = 0;
  const emit = (out: ReadableStreamDefaultController<Uint8Array>, chunk: Uint8Array) => {
    sent++;
    out.enqueue(chunk);
  };

  const handleEvent = (data: string, out: ReadableStreamDefaultController<Uint8Array>) => {
    let event: Record<string, unknown>;
    try {
      event = JSON.parse(data) as Record<string, unknown>;
    } catch {
      return;
    }
    switch (event.type) {
      case 'content_block_delta': {
        const delta = event.delta as { type?: string; text?: string } | undefined;
        if (delta?.type === 'text_delta' && delta.text) {
          emit(out, line({ type: 'text', text: delta.text }));
        }
        break;
      }
      case 'message_delta': {
        const d = event.delta as { stop_reason?: string | null } | undefined;
        if (d?.stop_reason) stopReason = d.stop_reason;
        break;
      }
      case 'message_stop':
        finished = true;
        emit(
          out,
          stopReason === 'refusal'
            ? line({ type: 'error', code: 'refusal' })
            : line({ type: 'done', stopReason: stopReason ?? 'end_turn' }),
        );
        break;
      case 'error': {
        const err = event.error as { type?: string } | undefined;
        logger.warn('ask: upstream stream error', { type: err?.type });
        finished = true;
        emit(
          out,
          line({
            type: 'error',
            code: err?.type === 'overloaded_error' ? 'busy' : 'upstream_error',
          }),
        );
        break;
      }
      default:
        break;
    }
  };

  const drain = (out: ReadableStreamDefaultController<Uint8Array>) => {
    // Events are separated by a blank line; `data:` lines carry the JSON.
    let cut: number;
    while ((cut = buffer.search(/\r?\n\r?\n/)) >= 0) {
      const raw = buffer.slice(0, cut);
      const sep = buffer.slice(cut).match(/^\r?\n\r?\n/)![0].length;
      buffer = buffer.slice(cut + sep);
      const data = raw
        .split(/\r?\n/)
        .filter((l) => l.startsWith('data:'))
        .map((l) => l.slice(5).trimStart())
        .join('\n');
      if (data) handleEvent(data, out);
    }
  };

  return new ReadableStream<Uint8Array>({
    async pull(out) {
      try {
        // Keep reading until a line goes out: a pull that enqueues nothing
        // is not called again, and the reader would wait forever.
        for (;;) {
          const before = sent;
          const { value, done } = await reader.read();
          if (done) {
            buffer += decoder.decode();
            buffer += '\n\n';
            drain(out);
            if (!finished) out.enqueue(line({ type: 'error', code: 'upstream_error' }));
            out.close();
            return;
          }
          buffer += decoder.decode(value, { stream: true });
          drain(out);
          if (sent !== before) return;
        }
      } catch (e) {
        logger.warn('ask: upstream read failed', { message: (e as Error).message });
        if (!finished) out.enqueue(line({ type: 'error', code: 'upstream_error' }));
        out.close();
      }
    },
    cancel(reason) {
      void reader.cancel(reason);
    },
  });
}

/** `GET|POST /v1/ask`. */
export async function handleAsk(req: ProxyRequest, deps: AskDeps): Promise<ProxyResponse> {
  if (req.method !== 'GET' && req.method !== 'POST') {
    return json(405, errorBody('method_not_allowed', 'Use GET or POST.'), {
      Allow: 'GET, POST',
    });
  }
  // No key: the cloud fallback is off and the app hides it.
  const key = deps.anthropicKey().trim();
  if (!key) {
    return json(503, errorBody('ask_unavailable', 'Ask in the cloud is not available.'), {
      'Retry-After': '3600',
    });
  }
  if (req.method === 'GET') return json(200, { available: true });

  const input = parseAskBody(req.body);
  if (typeof input === 'string') {
    return json(400, errorBody('invalid_request', input));
  }

  const auth = await authorize(req, deps);
  if ('error' in auth) return auth.error;

  let upstream: Response;
  try {
    upstream = await deps.fetch(ANTHROPIC_URL, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': key,
        'anthropic-version': ANTHROPIC_VERSION,
      },
      body: JSON.stringify(buildAnthropicRequest(input)),
      signal: timeoutSignal(60_000),
    });
  } catch (e) {
    deps.logger.warn('ask: upstream unreachable', { message: (e as Error).message });
    return json(502, errorBody('upstream_error', 'The answer service is unreachable.'), {
      'Retry-After': '10',
    });
  }

  if (!upstream.ok || !upstream.body) {
    const status = upstream.status;
    const detail = await upstream.text().catch(() => '');
    let type = '';
    try {
      type = String((JSON.parse(detail) as { error?: { type?: string } }).error?.type ?? '');
    } catch {
      // not JSON
    }
    if (status === 429 || status === 529 || type === 'overloaded_error') {
      return json(503, errorBody('busy', 'The answer service is busy. Try again shortly.'), {
        'Retry-After': '10',
      });
    }
    // 400/401/403/404: our request, key or account, never the reader's fault.
    deps.logger.error('ask: upstream error', { status, type });
    return json(502, errorBody('upstream_error', 'The answer service failed.'), {
      'Retry-After': '30',
    });
  }

  deps.logger.info('ask', {
    contextChars: input.context.length,
    historyTurns: input.history.length,
  });
  return {
    status: 200,
    headers: {
      'Content-Type': 'application/x-ndjson',
      'Cache-Control': 'no-store',
    },
    stream: sseToNdjson(upstream.body, deps.logger),
  };
}
