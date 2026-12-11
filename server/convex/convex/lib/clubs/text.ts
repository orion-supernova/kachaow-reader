/**
 * Text rules for clubs: names, book metadata and posts. Plain text only
 * (no links or images in 1.x), control characters stripped, lengths
 * counted in user-perceived code points.
 */
import { foldCase, skeletonsOf } from '../social/username';
import { PROFANITY_ANYWHERE, PROFANITY_EXACT } from '../social/wordlists';

export const CLUB_NAME_MAX = 40;
export const POST_MAX = 1000;
export const QUOTE_MAX = 280;
export const BOOK_TITLE_MAX = 200;
export const BOOK_AUTHOR_MAX = 120;
export const CHAPTER_TITLE_MAX = 120;

/** One line: control characters and runs of whitespace become one space. */
export function cleanLine(input: string): string {
  return input.replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/\s+/g, ' ').trim();
}

/** Paragraphs kept (at most one blank line in a row), other control characters dropped. */
export function cleanBody(input: string): string {
  return input
    .replace(/\r\n?/g, '\n')
    .replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '')
    .split('\n')
    .map((line) => line.replace(/[ \t ]+/g, ' ').trimEnd())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

export function length(s: string): number {
  return [...s].length;
}

/** Cuts to [max] code points with an ellipsis (book metadata from files can be long). */
export function clip(s: string, max: number): string {
  const chars = [...s];
  return chars.length > max ? chars.slice(0, max - 1).join('') + '…' : s;
}

/**
 * Slurs never allowed in a post. Ordinary swearing is left alone: people
 * discuss books with mature themes, and members chose to be in the club.
 */
const POST_SLURS = ['nigger', 'nigga', 'faggot'];

function skeletons(text: string): string[] {
  const folded = foldCase(text);
  const words = folded.split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  const out: string[] = [];
  for (const w of words) out.push(...skeletonsOf(w.replace(/[^a-z0-9]/g, '')));
  return out;
}

/**
 * Words from the username lists that real book titles use ("The Bastard of
 * Istanbul", a history club reading about Hitler): fine in a club name.
 */
const NAME_ALLOWED = new Set(['bastard', 'hitler']);
const NAME_ANYWHERE = PROFANITY_ANYWHERE.filter((w) => !NAME_ALLOWED.has(w));

/**
 * A club name is shown on the invite page to anyone holding the link, so
 * it gets the username word lists, judged word by word. The exact-match
 * list only applies to a one-word name: in a sentence its short entries
 * are ordinary words ("I am", "we got").
 */
export function clubNameProblem(name: string): 'empty' | 'too_long' | 'not_allowed' | null {
  if (length(name) === 0) return 'empty';
  if (length(name) > CLUB_NAME_MAX) return 'too_long';
  const words = skeletons(name);
  const oneWord = foldCase(name).split(/[^\p{L}\p{N}]+/u).filter(Boolean).length === 1;
  if (oneWord && words.some((w) => PROFANITY_EXACT.includes(w))) return 'not_allowed';
  if (words.some((w) => NAME_ANYWHERE.some((bad) => w.includes(bad)))) return 'not_allowed';
  return null;
}

export function postProblem(body: string): 'empty' | 'too_long' | 'not_allowed' | null {
  if (length(body) === 0) return 'empty';
  if (length(body) > POST_MAX) return 'too_long';
  const joined = foldCase(body).replace(/[^a-z0-9]/g, '');
  if (POST_SLURS.some((s) => joined.includes(s))) return 'not_allowed';
  return null;
}

/** The key that tells one club book from the next (posts belong to one). */
export function bookKeyOf(title: string, author: string, startedAt: number): string {
  const norm = (s: string) => foldCase(s).replace(/\s+/g, ' ').trim();
  return `${norm(title)}|${norm(author)}|${startedAt}`;
}

/** A book's source, when known: `starter:<id>`, `gutenberg:<n>`, `wikisource:<page>`, `isbn:<n>`. */
export function cleanSource(source: string | undefined): string | undefined {
  if (!source) return undefined;
  const s = cleanLine(source);
  return /^(starter|gutenberg|wikisource|isbn):.{1,160}$/u.test(s) ? s : undefined;
}
