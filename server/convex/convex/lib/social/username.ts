/**
 * Username (@handle) rules. Pure and framework-free, so the app's live hint
 * and the server's claim run the very same checks (the app mirrors these in
 * lib/features/social/username_rules.dart; the server is the authority).
 *
 *  - 3–20 characters of a–z, 0–9, dot and underscore;
 *  - no dot at the start or end, never two dots in a row;
 *  - case-insensitive, with Turkish dotted/dotless I handled explicitly
 *    (İ, I and ı all become i), so `Elif`, `ELIF` and `elıf` are one name;
 *  - any other character (é, ş, Cyrillic look-alikes…) is refused, never
 *    mapped, so look-alike names can't impersonate anyone;
 *  - reserved brand/staff names and an English + Turkish profanity list are
 *    checked on a folded skeleton, so `ad.min` or `4dm1n` don't slip past.
 */
import {
  PROFANITY_ANYWHERE,
  PROFANITY_EXACT,
  RESERVED_EXACT,
  RESERVED_PREFIXES,
} from './wordlists';

export const USERNAME_MIN = 3;
export const USERNAME_MAX = 20;

export type UsernameProblem =
  | 'too_short'
  | 'too_long'
  | 'invalid_chars'
  | 'dot_edge'
  | 'dot_double'
  | 'reserved'
  | 'not_allowed';

/** What the availability check answers. Never anything about who holds a name. */
export type Availability =
  | { status: 'available'; normalized: string }
  | { status: 'yours'; normalized: string }
  | { status: 'taken'; normalized: string }
  | { status: 'invalid'; reason: UsernameProblem };

/**
 * Turkish-safe, locale-independent case folding. JavaScript's own
 * `toLowerCase` turns `İ` into `i̇` (i + combining dot), which would then be
 * refused as a stray character, so the I family is mapped first.
 */
export function foldCase(input: string): string {
  return input.replace(/[İIı]/g, 'i').toLowerCase();
}

/**
 * The display form: what the person typed, minus a leading `@` and spaces
 * around it, with Turkish ı/İ written as plain i/I (they are not allowed
 * characters otherwise). Case is kept for display only.
 */
export function displayFormOf(input: string): string {
  return input.trim().replace(/^@+/, '').replace(/ı/g, 'i').replace(/İ/g, 'I');
}

/** The unique key a username is stored and compared under. */
export function normalizeUsername(input: string): string {
  return foldCase(displayFormOf(input));
}

/** First rule a normalized handle breaks, or null when its shape is fine. */
export function shapeProblem(normalized: string): UsernameProblem | null {
  if (normalized.length < USERNAME_MIN) return 'too_short';
  if (normalized.length > USERNAME_MAX) return 'too_long';
  if (!/^[a-z0-9._]+$/.test(normalized)) return 'invalid_chars';
  if (normalized.startsWith('.') || normalized.endsWith('.')) return 'dot_edge';
  if (normalized.includes('..')) return 'dot_double';
  return null;
}

const LEET: Record<string, string> = {
  '0': 'o',
  '1': 'i',
  '3': 'e',
  '4': 'a',
  '5': 's',
  '7': 't',
  '8': 'b',
};

/**
 * Two skeletons of a normalized handle for the word lists: separators
 * dropped with digits read as letters (`4dm1n` → `admin`), and separators
 * and digits dropped entirely (`admin2` → `admin`).
 */
export function skeletonsOf(normalized: string): [string, string] {
  const bare = normalized.replace(/[._]/g, '');
  const leet = bare.replace(/[0-9]/g, (d) => LEET[d] ?? '');
  const noDigits = bare.replace(/[0-9]/g, '');
  return [leet, noDigits];
}

/** Reserved or profane, judged on the skeletons. */
export function listProblem(normalized: string): 'reserved' | 'not_allowed' | null {
  const skeletons = skeletonsOf(normalized);
  for (const s of skeletons) {
    if (RESERVED_EXACT.includes(s)) return 'reserved';
    if (RESERVED_PREFIXES.some((p) => s.startsWith(p))) return 'reserved';
  }
  for (const s of skeletons) {
    if (PROFANITY_EXACT.includes(s)) return 'not_allowed';
    if (PROFANITY_ANYWHERE.some((w) => s.includes(w))) return 'not_allowed';
  }
  return null;
}

/** Every rule except "is it free": shape first, then the word lists. */
export function validateUsername(
  input: string,
): { ok: true; normalized: string; display: string } | { ok: false; reason: UsernameProblem } {
  const display = displayFormOf(input);
  const normalized = foldCase(display);
  const problem = shapeProblem(normalized) ?? listProblem(normalized);
  if (problem) return { ok: false, reason: problem };
  return { ok: true, normalized, display };
}

/**
 * Candidate handles for a display name, best first: `Elif Yılmaz` →
 * `elif.yilmaz`, `elifyilmaz`, `elif`, `elif.reads`, `elif_reads`, then
 * numbered ones. Only the shape and word lists are checked here; the caller
 * filters out the taken ones.
 */
export function suggestionBases(displayName: string, seed: number): string[] {
  const words = foldCase(displayName)
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '') // é → e, ş → s, ç → c, ğ → g, ö → o, ü → u
    .replace(/[^a-z0-9\s._-]/g, ' ')
    .split(/[\s._-]+/)
    .filter(Boolean);
  const first = words[0] ?? 'reader';
  const last = words.length > 1 ? words[words.length - 1] : '';
  const raw: string[] = [];
  if (last) raw.push(`${first}.${last}`, `${first}${last}`, `${first}_${last}`);
  raw.push(first, `${first}.reads`, `${first}_reads`, `${first}.reader`);
  // Two numbered fallbacks that differ per call, so retries find new ones.
  const n1 = 10 + (seed % 89);
  const n2 = 100 + ((seed * 7) % 899);
  raw.push(`${first}${n1}`, `${first}_${n2}`, `${first}.${n2 + 1}`);
  const out: string[] = [];
  for (const r of raw) {
    const clipped = r.slice(0, USERNAME_MAX).replace(/\.+$/, '');
    const v = validateUsername(clipped);
    if (v.ok && !out.includes(v.normalized)) out.push(v.normalized);
  }
  return out;
}
