import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import { groupAhead, postPosition, roundPct, SPOILER_MARGIN_PCT, visibleLimit } from '../convex/lib/clubs/spoilers';
import { bookKeyOf, cleanBody, cleanSource, clubNameProblem, postProblem } from '../convex/lib/clubs/text';

describe('spoiler rules', () => {
  it('rounds and clamps positions', () => {
    assert.equal(roundPct(12.345), 12.3);
    assert.equal(roundPct(-4), 0);
    assert.equal(roundPct(140), 100);
    assert.equal(roundPct(Number.NaN), 0);
  });

  it('puts a reply at the later of its own and its parent’s place', () => {
    assert.equal(postPosition(20, 60), 60);
    assert.equal(postPosition(80, 60), 80);
    assert.equal(postPosition(33.33), 33.3);
  });

  it('lets a reader see up to their place plus the margin, more only when they ask', () => {
    assert.equal(visibleLimit({ progressPct: 40 }), 40 + SPOILER_MARGIN_PCT);
    assert.equal(visibleLimit({}), SPOILER_MARGIN_PCT);
    assert.equal(visibleLimit({ progressPct: 40 }, 75), 75);
    // Asking for less never hides what you've read.
    assert.equal(visibleLimit({ progressPct: 40 }, 10), 40.5);
    assert.equal(visibleLimit({ progressPct: 99.9 }), 100);
    assert.equal(visibleLimit({ progressPct: 5, finishedAt: 1 }), 100);
  });

  it('groups hidden posts by chapter number, or by tenths without chapters', () => {
    const groups = groupAhead([
      { positionPct: 72, chapterIndex: 9 },
      { positionPct: 55 },
      { positionPct: 70, chapterIndex: 9 },
      { positionPct: 58 },
    ]);
    assert.deepEqual(groups, [
      { chapterIndex: null, fromPct: 55, toPct: 58, count: 2 },
      { chapterIndex: 9, fromPct: 70, toPct: 72, count: 2 },
    ]);
  });
});

describe('club text rules', () => {
  it('keeps paragraphs but drops control characters and extra blank lines', () => {
    assert.equal(cleanBody('  One\r\n\r\n\r\n\r\nTwo\u0007  '), 'One\n\nTwo');
  });

  it('judges club names word by word', () => {
    assert.equal(clubNameProblem('Pazar Okurları'), null);
    assert.equal(clubNameProblem('We got this'), null);
    assert.equal(clubNameProblem('Got'), 'not_allowed');
    assert.equal(clubNameProblem('fuckers club'), 'not_allowed');
    assert.equal(clubNameProblem(''), 'empty');
  });

  it('lets posts swear but not use slurs', () => {
    assert.equal(postProblem('This chapter is shit.'), null);
    assert.equal(postProblem('f a g g o t'), 'not_allowed');
    assert.equal(postProblem('x'.repeat(1001)), 'too_long');
  });

  it('keys a book by title, author and start', () => {
    assert.equal(bookKeyOf(' Kürk  Mantolu Madonna', 'SABAHATTİN Ali', 5), 'kürk mantolu madonna|sabahattin ali|5');
  });

  it('accepts only known book sources', () => {
    assert.equal(cleanSource('gutenberg:2701'), 'gutenberg:2701');
    assert.equal(cleanSource('starter:seyfettin-kasagi'), 'starter:seyfettin-kasagi');
    assert.equal(cleanSource('https://evil.example'), undefined);
  });
});
