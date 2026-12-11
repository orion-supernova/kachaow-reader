/**
 * Monthly cloud "Ask" counter (questions per purchase key per calendar
 * month). Pure rules here; persistence in convex/cloud/asks.ts, whose
 * [consumeAsk] the Ask endpoint calls before answering.
 */
import { periodOf, periodResetsAt } from '../tts/quota';

export interface AskDoc {
  period: string;
  used: number;
}

export interface AskSnapshot {
  limit: number;
  used: number;
  remaining: number;
  resetsAt: string;
}

export function askSnapshot(doc: AskDoc | undefined, limit: number, nowMs: number): AskSnapshot {
  const used = doc && doc.period === periodOf(nowMs) ? doc.used : 0;
  return { limit, used, remaining: Math.max(0, limit - used), resetsAt: periodResetsAt(nowMs).toISOString() };
}

/** One question: allowed while under [limit] (then [next] is the doc to store). */
export function decideAsk(
  doc: AskDoc | undefined,
  limit: number,
  nowMs: number,
): ({ ok: true; next: AskDoc } | { ok: false }) & AskSnapshot {
  const snap = askSnapshot(doc, limit, nowMs);
  if (snap.used >= limit) return { ok: false, ...snap };
  const used = snap.used + 1;
  return {
    ok: true,
    next: { period: periodOf(nowMs), used },
    ...snap,
    used,
    remaining: Math.max(0, limit - used),
  };
}
