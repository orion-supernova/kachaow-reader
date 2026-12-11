import { Clock, FetchLike, timeoutSignal } from './types';

export const ELEVENLABS_BASE_URL = 'https://api.elevenlabs.io';

/** Models the app may ask for. Anything else is refused (cost control). */
export const ALLOWED_MODELS = [
  'eleven_multilingual_v2',
  'eleven_flash_v2_5',
  'eleven_turbo_v2_5',
] as const;
export const DEFAULT_MODEL = 'eleven_multilingual_v2';

/**
 * Audio format the proxy always requests: raw 16-bit mono PCM at 24 kHz.
 * The app streams it straight into its audio engine (no decoder) and gets
 * character timestamps alongside for word highlighting.
 */
export const OUTPUT_FORMAT = 'pcm_24000';

export interface TtsParams {
  voiceId: string;
  text: string;
  modelId: string;
  previousText?: string;
  nextText?: string;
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
  const body: Record<string, unknown> = {
    text: params.text,
    model_id: params.modelId,
  };
  if (params.previousText) body.previous_text = params.previousText;
  if (params.nextText) body.next_text = params.nextText;
  // Only the v2.5 models accept a language override.
  if (params.languageCode && params.modelId.includes('v2_5')) {
    body.language_code = params.languageCode;
  }
  // Flash/Turbo skip number and date normalisation unless asked.
  if (params.modelId !== 'eleven_multilingual_v2') {
    body.apply_text_normalization = 'on';
  }
  if (params.speed !== undefined) {
    body.voice_settings = { speed: params.speed };
  }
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
    return curateVoices(raw, this.options.allowIds());
  }
}
