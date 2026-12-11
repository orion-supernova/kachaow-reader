import { Clock, FetchLike, Logger, silentLogger, timeoutSignal } from './types';

export const ELEVENLABS_BASE_URL = 'https://api.elevenlabs.io';

/**
 * Models the tiers may map to. Anything else is refused (cost control).
 * Upstream price per character, as ElevenLabs bills it (the `character-cost`
 * response header, checked 2026-12-11): the Flash / Turbo class (Flash
 * v2.5, Turbo v2.5, v4 Turbo) costs half a credit, the full models
 * (Multilingual v2, v4) one credit. Eleven v3 is left out on purpose: it
 * refuses `previous_text`/`next_text` and request stitching, which
 * sentence-by-sentence narration depends on.
 */
export const ALLOWED_MODELS = [
  'eleven_v4',
  'eleven_v4_turbo',
  'eleven_multilingual_v2',
  'eleven_flash_v2_5',
  'eleven_turbo_v2_5',
] as const;

/**
 * Audio format the proxy always requests: raw 16-bit mono PCM at 24 kHz.
 * The app streams it straight into its audio engine (no decoder) and gets
 * character timestamps alongside for word highlighting. (`pcm_44100` needs
 * the ElevenLabs Pro plan and adds nothing audible on a phone speaker for
 * speech; see docs/voice-quality.md.)
 */
export const OUTPUT_FORMAT = 'pcm_24000';

/**
 * Narration voice settings, pinned so every request (and every chunk of a
 * book) sounds the same whatever is stored on the voice: ElevenLabs'
 * defaults, which suit long-form reading. Lower stability gets livelier but
 * drifts between chunks; style > 0 costs latency and over-acts prose.
 */
export const NARRATION_VOICE_SETTINGS = {
  stability: 0.5,
  similarity_boost: 0.75,
  style: 0,
  use_speaker_boost: true,
} as const;

/** Models that refuse `previous_text`/`next_text` and request ids (400). */
export function supportsContext(modelId: string): boolean {
  return !modelId.startsWith('eleven_v3');
}

/** Models that take a `language_code` (Multilingual v2 ignores it). */
export function supportsLanguageCode(modelId: string): boolean {
  return modelId !== 'eleven_multilingual_v2';
}

/**
 * Low-latency models skip number and date normalisation unless asked
 * ("1984" read digit by digit, "Dr." as "D R").
 */
export function needsNormalizationFlag(modelId: string): boolean {
  return modelId.includes('flash') || modelId.includes('turbo');
}

/** A plausible ElevenLabs `request-id` (what the stitching ids are). */
export function isPlausibleRequestId(v: unknown): v is string {
  return typeof v === 'string' && /^[A-Za-z0-9_-]{8,64}$/.test(v);
}

export interface TtsParams {
  voiceId: string;
  text: string;
  modelId: string;
  previousText?: string;
  nextText?: string;
  /**
   * Request ids of the utterances just before this one (oldest first, at
   * most 3, under 2 h old): ElevenLabs then continues their prosody
   * ("request stitching"). Upstream ignores [previousText] when these are
   * sent; unknown or expired ids are ignored too.
   */
  previousRequestIds?: string[];
  languageCode?: string;
  /**
   * Optional ElevenLabs `voice_settings.speed` (0.7–1.2). The app does NOT
   * send it: it synthesizes at natural speed and applies the reading rate
   * at playback, which keeps its on-device cache valid across speeds.
   */
  speed?: number;
}

/** The upstream `stream/with-timestamps` request for [params]. */
export function buildTtsRequest(
  params: TtsParams,
  apiKey: string,
  baseUrl = ELEVENLABS_BASE_URL,
): { url: string; init: RequestInit } {
  const model = params.modelId;
  const body: Record<string, unknown> = {
    text: params.text,
    model_id: model,
  };
  if (supportsContext(model)) {
    if (params.previousText) body.previous_text = params.previousText;
    if (params.nextText) body.next_text = params.nextText;
    const ids = (params.previousRequestIds ?? []).filter(isPlausibleRequestId).slice(-3);
    if (ids.length > 0) body.previous_request_ids = ids;
  }
  if (params.languageCode && supportsLanguageCode(model)) {
    body.language_code = params.languageCode;
  }
  if (needsNormalizationFlag(model)) {
    body.apply_text_normalization = 'on';
  }
  body.voice_settings =
    params.speed !== undefined
      ? { ...NARRATION_VOICE_SETTINGS, speed: params.speed }
      : { ...NARRATION_VOICE_SETTINGS };
  return {
    url:
      `${baseUrl}/v1/text-to-speech/${encodeURIComponent(params.voiceId)}` +
      `/stream/with-timestamps?output_format=${OUTPUT_FORMAT}`,
    init: {
      method: 'POST',
      headers: {
        'xi-api-key': apiKey,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify(body),
    },
  };
}

/** The voice fields the app shows (an ElevenLabs-shaped subset). */
export interface CuratedVoice {
  voice_id: string;
  name: string;
  category?: string;
  preview_url?: string;
  labels?: Record<string, string>;
}

/** Trims an ElevenLabs voice to [CuratedVoice] (no account details leak). */
export function toCuratedVoice(raw: unknown): CuratedVoice | null {
  const v = raw as Record<string, unknown> | null;
  if (!v || typeof v.voice_id !== 'string' || !v.voice_id) return null;
  const labels: Record<string, string> = {};
  const rawLabels = v.labels as Record<string, unknown> | undefined;
  for (const k of ['accent', 'description', 'gender', 'age', 'language', 'use_case']) {
    const value = rawLabels?.[k];
    if (typeof value === 'string' && value.trim()) labels[k] = value.trim();
  }
  const out: CuratedVoice = {
    voice_id: v.voice_id,
    name: typeof v.name === 'string' && v.name.trim() ? v.name.trim() : 'Voice',
  };
  if (typeof v.category === 'string') out.category = v.category;
  if (typeof v.preview_url === 'string' && v.preview_url) {
    out.preview_url = v.preview_url;
  }
  if (Object.keys(labels).length) out.labels = labels;
  return out;
}

/**
 * The Studio Voices offered, in display order, when `CURATED_VOICE_IDS` is
 * unset. All are ElevenLabs *premade* voices (every account has them, no
 * library slots used), 6 female and 6 male, and all read Turkish through
 * every model the proxy allows. Checked against the account's
 * `/v2/voices` on 2026-12-11.
 */
export const DEFAULT_CURATED_VOICE_IDS: readonly string[] = [
  'JBFqnCBsd6RMkjVDRZzb', // George: warm British storyteller (m)
  'Xb7hH8MSUJpSbSDYk0k2', // Alice: clear British educator (f)
  'nPczCjzI2devNBz1zQrb', // Brian: deep, comforting (m)
  'EXAVITQu4vr4xnSDxMaL', // Sarah: calm, reassuring (f)
  'onwK4e9ZLuTAKqWW03F9', // Daniel: steady British broadcaster (m)
  'pFZP5JQG7iQjIQuC4Bku', // Lily: velvety British actress (f)
  'hpp4J3VqNfWAUOO0d1Us', // Bella: warm, bright narrator (f)
  'XrExE9yKIg1WjnnlVkGX', // Matilda: knowledgeable, professional (f)
  'pqHfZKP75CvOlQylNhV4', // Bill: wise, mature (m)
  'cjVigY5qzO86Huf0OWal', // Eric: smooth, trustworthy (m)
  'cgSgspJ2msm6clMCkdW9', // Jessica: playful, warm (f)
  'TX3LPaxmHKxFdv7VOQHJ', // Liam: energetic (m)
];

/**
 * The allowlist in force: `CURATED_VOICE_IDS` when set, else
 * [DEFAULT_CURATED_VOICE_IDS].
 */
export function resolveCuratedVoiceIds(envValue: string): string[] {
  const fromEnv = parseVoiceIds(envValue);
  return fromEnv.length > 0 ? fromEnv : [...DEFAULT_CURATED_VOICE_IDS];
}

/** Allowlisted ids the account's library doesn't have (they'd be skipped). */
export function missingVoiceIds(raw: unknown[], allowIds: string[]): string[] {
  const have = new Set(
    raw.map(toCuratedVoice).filter((v): v is CuratedVoice => v !== null).map((v) => v.voice_id),
  );
  return allowIds.filter((id) => !have.has(id));
}

/**
 * Picks the offered voices from the account's library: the [allowIds] in
 * that order (ids the account lacks are skipped), or, with an empty
 * allowlist, every premade voice.
 */
export function curateVoices(raw: unknown[], allowIds: string[]): CuratedVoice[] {
  const voices = raw
    .map(toCuratedVoice)
    .filter((v): v is CuratedVoice => v !== null);
  if (allowIds.length === 0) {
    return voices.filter((v) => (v.category ?? 'premade') === 'premade');
  }
  const byId = new Map(voices.map((v) => [v.voice_id, v]));
  return allowIds
    .map((id) => byId.get(id))
    .filter((v): v is CuratedVoice => v !== undefined);
}

/** Parses the comma-separated CURATED_VOICE_IDS param. */
export function parseVoiceIds(raw: string): string[] {
  return raw
    .split(',')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}

export class UpstreamError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
    this.name = 'UpstreamError';
  }
}

export interface VoiceCatalogOptions {
  fetch: FetchLike;
  apiKey: () => string;
  allowIds: () => string[];
  /** How long the list is cached per instance (default 6 h). */
  ttlMs?: number;
  now?: Clock;
  baseUrl?: string;
  /** Warns when allowlisted voices are missing from the account. */
  log?: Logger;
}

/** The curated voice list, fetched from ElevenLabs and cached. */
export class VoiceCatalog {
  private cached: { voices: CuratedVoice[]; at: number } | null = null;
  private inFlight: Promise<CuratedVoice[]> | null = null;
  private readonly ttlMs: number;
  private readonly now: Clock;
  private readonly baseUrl: string;

  constructor(private readonly options: VoiceCatalogOptions) {
    this.ttlMs = options.ttlMs ?? 6 * 60 * 60 * 1000;
    this.now = options.now ?? Date.now;
    this.baseUrl = options.baseUrl ?? ELEVENLABS_BASE_URL;
  }

  async list(): Promise<CuratedVoice[]> {
    const c = this.cached;
    if (c && this.now() - c.at < this.ttlMs) return c.voices;
    if (this.inFlight) return this.inFlight;
    this.inFlight = this.fetchAll()
      .then((voices) => {
        this.cached = { voices, at: this.now() };
        return voices;
      })
      .catch((e: unknown) => {
        // Serve a stale list rather than nothing.
        if (c) return c.voices;
        throw e;
      })
      .finally(() => {
        this.inFlight = null;
      });
    return this.inFlight;
  }

  /** Whether [voiceId] may be synthesized. */
  async allows(voiceId: string): Promise<boolean> {
    const allow = this.options.allowIds();
    if (allow.length > 0) return allow.includes(voiceId);
    return (await this.list()).some((v) => v.voice_id === voiceId);
  }

  private async fetchAll(): Promise<CuratedVoice[]> {
    const key = this.options.apiKey();
    if (!key) throw new UpstreamError(500, 'ELEVENLABS_API_KEY not set');
    const raw: unknown[] = [];
    let token: string | undefined;
    for (let page = 0; page < 10; page++) {
      const q = new URLSearchParams({ page_size: '100' });
      if (token) q.set('next_page_token', token);
      const res = await this.options.fetch(`${this.baseUrl}/v2/voices?${q}`, {
        method: 'GET',
        headers: { 'xi-api-key': key, Accept: 'application/json' },
        signal: timeoutSignal(10_000),
      });
      if (!res.ok) {
        throw new UpstreamError(res.status, `voices answered ${res.status}`);
      }
      const json = (await res.json()) as {
        voices?: unknown[];
        has_more?: boolean;
        next_page_token?: string | null;
      };
      if (Array.isArray(json.voices)) raw.push(...json.voices);
      token = json.next_page_token ?? undefined;
      if (!json.has_more || !token) break;
    }
    const allow = this.options.allowIds();
    const missing = missingVoiceIds(raw, allow);
    if (missing.length > 0) {
      // Silently skipped otherwise: a curated voice that vanished from the
      // account (or a typo) just disappears from the app's menu.
      (this.options.log ?? silentLogger).warn('curated voices missing from the account', {
        missing,
      });
    }
    return curateVoices(raw, allow);
  }
}
