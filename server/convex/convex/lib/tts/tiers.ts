/**
 * Studio Voices quality tiers, units and credits.
 *
 * Meters count *units*: one per character on the Standard tier; Premium
 * uses a costlier model and charges [TierConfig.premium.weight] units per
 * character (default 2). The app picks a tier, never a raw model id: the
 * server maps tier → model.
 *
 * Allowances are set and shown in *credits*: one credit is one minute of
 * Standard speech, [CHARS_PER_MINUTE] units (a Premium minute costs two).
 */
import { ALLOWED_MODELS } from './elevenlabs';

export const TIERS = ['standard', 'premium'] as const;
export type Tier = (typeof TIERS)[number];
export const DEFAULT_TIER: Tier = 'standard';

/** Characters of speech per minute (≈150 words). Converts units to time. */
export const CHARS_PER_MINUTE = 900;

/**
 * Standard: Eleven v4 Turbo. Same upstream price as Flash v2.5 (half a
 * credit per character) but the v4 voice model, which narrates prose far
 * better and supports previous/next text and request stitching.
 */
export const DEFAULT_STANDARD_MODEL = 'eleven_v4_turbo';
/**
 * Premium: Eleven v4, ElevenLabs' long-form narration model. Same upstream
 * price as Multilingual v2 (one credit per character, twice Standard), so
 * the Premium weight stays 2.
 */
export const DEFAULT_PREMIUM_MODEL = 'eleven_v4';
export const DEFAULT_PREMIUM_WEIGHT = 2;

export interface TierSpec {
  model: string;
  /** Units charged per character. */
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

/** Units in [credits] credits. */
export function unitsOfCredits(credits: number): number {
  return Math.round(credits * CHARS_PER_MINUTE);
}

/** Credits in [units] units, to one decimal (down, so "left" never overstates). */
export function creditsOfUnits(units: number): number {
  return Math.floor((units / CHARS_PER_MINUTE) * 10) / 10;
}

/** Units a text of [chars] characters costs on a tier of [weight]. */
export function unitsFor(chars: number, weight: number): number {
  return Math.ceil(chars * weight);
}

/** Whole minutes of listening [units] buy on a tier of [weight]. */
export function minutesFor(units: number, weight: number): number {
  return Math.max(0, Math.floor(units / (CHARS_PER_MINUTE * weight)));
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
