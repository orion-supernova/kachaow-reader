/**
 * What each paid tier gets from the server, per calendar month (UTC):
 *
 *  - Pro (monthly, yearly or lifetime): a Studio Voices preview of
 *    PRO_MONTHLY_CREDITS (30) credits, while the service is offered; no
 *    cloud Ask.
 *  - Ultra (subscriptions only): ULTRA_MONTHLY_CREDITS (300) credits and
 *    ULTRA_MONTHLY_ASKS (300) cloud Ask questions.
 *  - Free: nothing (the endpoints answer `not_pro`).
 *
 * One credit is one minute of Standard speech (see lib/tts/tiers.ts).
 */
import type { ProTier } from '../tts/entitlement';

export interface PlanAllowances {
  proMonthlyCredits: number;
  ultraMonthlyCredits: number;
  ultraMonthlyAsks: number;
}

export const DEFAULT_ALLOWANCES: PlanAllowances = {
  proMonthlyCredits: 30,
  ultraMonthlyCredits: 300,
  ultraMonthlyAsks: 300,
};

/** Allowances from env values (unset, empty or invalid: the defaults; 0 is allowed). */
export function resolveAllowances(get: (name: string) => string | undefined): PlanAllowances {
  const num = (name: string, fallback: number) => {
    const raw = (get(name) ?? '').trim();
    if (!raw) return fallback;
    const n = Number(raw);
    return Number.isFinite(n) && n >= 0 ? n : fallback;
  };
  return {
    proMonthlyCredits: num('PRO_MONTHLY_CREDITS', DEFAULT_ALLOWANCES.proMonthlyCredits),
    ultraMonthlyCredits: num('ULTRA_MONTHLY_CREDITS', DEFAULT_ALLOWANCES.ultraMonthlyCredits),
    ultraMonthlyAsks: num('ULTRA_MONTHLY_ASKS', DEFAULT_ALLOWANCES.ultraMonthlyAsks),
  };
}

export function monthlyCreditsFor(tier: ProTier, a: PlanAllowances): number {
  return tier === 'ultra' ? a.ultraMonthlyCredits : a.proMonthlyCredits;
}

export function monthlyAsksFor(tier: ProTier | null, a: PlanAllowances): number {
  return tier === 'ultra' ? a.ultraMonthlyAsks : 0;
}
