/**
 * Studio Voices quality tiers and the credit unit.
 *
 * The monthly allowance is counted in credits. One credit is one character
 * on the Standard tier; Premium uses a costlier model and charges
 * [TierConfig.premium.weight] credits per character (default 2). The app
 * picks a tier, never a raw model id: the server maps tier → model.
 *
 * People see the allowance as listening time, converted at
 * [CHARS_PER_MINUTE] characters per minute of speech (Standard).
 */
import { ALLOWED_MODELS } from './elevenlabs';

export const TIERS = ['standard', 'premium'] as const;
export type Tier = (typeof TIERS)[number];
export const DEFAULT_TIER: Tier = 'standard';

/** Characters of speech per minute (≈150 words). Converts credits to time. */
export const CHARS_PER_MINUTE = 900;

export const DEFAULT_STANDARD_MODEL = 'eleven_flash_v2_5';
export const DEFAULT_PREMIUM_MODEL = 'eleven_multilingual_v2';
export const DEFAULT_PREMIUM_WEIGHT = 2;

export interface TierSpec {
  model: string;
  /** Credits charged per character. */
  weight: number;
}

export type TierConfig = Record<Tier, TierSpec>;

function allowedModel(id: string | undefined, fallback: string): string {
  const clean = (id ?? '').trim();
  return (ALLOWED_MODELS as readonly string[]).includes(clean) ? clean : fallback;
}

/**
 * Tier settings from env values (unknown models fall back to the defaults,
 * so a typo can never route traffic to a model outside the allow-list).
 */
export function resolveTiers(env: {
  standardModel?: string;
  premiumModel?: string;
  premiumWeight?: string;
}): TierConfig {
  const w = Number.parseFloat((env.premiumWeight ?? '').trim());
  return {
    standard: { model: allowedModel(env.standardModel, DEFAULT_STANDARD_MODEL), weight: 1 },
    premium: {
      model: allowedModel(env.premiumModel, DEFAULT_PREMIUM_MODEL),
      weight: Number.isFinite(w) && w >= 1 && w <= 10 ? w : DEFAULT_PREMIUM_WEIGHT,
    },
  };
}

export function isTier(v: unknown): v is Tier {
  return typeof v === 'string' && (TIERS as readonly string[]).includes(v);
}

/** Credits a text of [chars] characters costs on a tier of [weight]. */
export function creditsFor(chars: number, weight: number): number {
  return Math.ceil(chars * weight);
}

/** Whole minutes of listening [credits] buy on a tier of [weight]. */
export function minutesFor(credits: number, weight: number): number {
  return Math.max(0, Math.floor(credits / (CHARS_PER_MINUTE * weight)));
}

/** Per-tier listening time for the quota endpoint. */
export function tierSummary(
  tiers: TierConfig,
  remaining: number,
  limit: number,
): Array<{ id: Tier; weight: number; minutesLeft: number; minutesTotal: number }> {
  return TIERS.map((id) => ({
    id,
    weight: tiers[id].weight,
    minutesLeft: minutesFor(remaining, tiers[id].weight),
    minutesTotal: minutesFor(limit, tiers[id].weight),
  }));
}
