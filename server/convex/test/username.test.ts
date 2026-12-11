import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import {
  foldCase,
  listProblem,
  normalizeUsername,
  skeletonsOf,
  suggestionBases,
  validateUsername,
} from '../convex/lib/social/username';

const problem = (s: string) => {
  const r = validateUsername(s);
  return r.ok ? null : r.reason;
};

describe('normalization', () => {
  it('folds Turkish dotted and dotless I to i, locale-independently', () => {
    assert.equal(foldCase('İ'), 'i');
    assert.equal(foldCase('I'), 'i');
    assert.equal(foldCase('ı'), 'i');
    assert.equal(normalizeUsername('Elif'), 'elif');
    assert.equal(normalizeUsername('ELIF'), 'elif');
    assert.equal(normalizeUsername('elıf'), 'elif');
    assert.equal(normalizeUsername('ELİF'), 'elif');
    assert.equal(normalizeUsername('  @Elif.Reads '), 'elif.reads');
  });

  it('keeps the typed case for display only', () => {
    const r = validateUsername('Elıf.Reads');
    assert.ok(r.ok);
    if (r.ok) {
      assert.equal(r.display, 'Elif.Reads');
      assert.equal(r.normalized, 'elif.reads');
    }
  });
});

describe('shape rules', () => {
  it('accepts a–z, 0–9, dot and underscore, 3–20 long', () => {
    assert.equal(problem('elif'), null);
    assert.equal(problem('elif_23'), null);
    assert.equal(problem('e.l.i.f'), null);
    assert.equal(problem('abc'), null);
    assert.equal(problem('a'.repeat(20)), null);
  });
  it('refuses short, long and odd characters (look-alikes are refused, not mapped)', () => {
    assert.equal(problem('ab'), 'too_short');
    assert.equal(problem('a'.repeat(21)), 'too_long');
    assert.equal(problem('elif-reads'), 'invalid_chars');
    assert.equal(problem('şule'), 'invalid_chars');
    assert.equal(problem('élif'), 'invalid_chars');
    assert.equal(problem('еlif'), 'invalid_chars'); // Cyrillic е
    assert.equal(problem('elif reads'), 'invalid_chars');
  });
  it('refuses dots at the edges and two in a row', () => {
    assert.equal(problem('.elif'), 'dot_edge');
    assert.equal(problem('elif.'), 'dot_edge');
    assert.equal(problem('el..if'), 'dot_double');
    assert.equal(problem('el._if'), null);
  });
});

describe('word lists', () => {
  it('reserves brand and staff names, folded', () => {
    assert.equal(problem('kachaow'), 'reserved');
    assert.equal(problem('KaChaow.Official'), 'reserved');
    assert.equal(problem('ad.min'), 'reserved');
    assert.equal(problem('4dm1n'), 'reserved');
    assert.equal(problem('support_2'), 'reserved');
    assert.equal(problem('destek'), 'reserved');
  });
  it('blocks English and Turkish profanity without hitting innocent names', () => {
    assert.equal(problem('fuckyou'), 'not_allowed');
    assert.equal(problem('orospu.cocugu'), 'not_allowed');
    assert.equal(problem('siktir'), 'not_allowed');
    assert.equal(problem('sik'), 'not_allowed');
    // Scunthorpe-safe: short words only block on an exact match.
    assert.equal(listProblem('musiki'), null);
    assert.equal(listProblem('kasik'), null);
    assert.equal(listProblem('sikke'), null);
    assert.equal(listProblem('amina'), null);
    assert.equal(listProblem('scunthorpe'), null);
  });
  it('skeletons drop separators and read digits', () => {
    assert.deepEqual(skeletonsOf('a.d_m1n2'), ['admin', 'admn']);
  });
});

describe('suggestions', () => {
  it('proposes valid handles from a display name, best first', () => {
    const s = suggestionBases('Elif Yılmaz', 5);
    assert.equal(s[0], 'elif.yilmaz');
    assert.ok(s.includes('elif.reads'));
    for (const h of s) assert.equal(validateUsername(h).ok, true);
  });
  it('copes with accents, emoji and empty names', () => {
    assert.equal(suggestionBases('Şule Çağ 📚', 1)[0], 'sule.cag');
    assert.ok(suggestionBases('', 1).length > 0);
    assert.ok(suggestionBases('🙂', 1).every((h) => validateUsername(h).ok));
  });
});
