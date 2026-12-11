import assert from 'node:assert/strict';
import { describe, it } from 'vitest';

import {
  ALLOWED_MODELS,
  buildTtsRequest,
  NARRATION_VOICE_SETTINGS,
  supportsContext,
} from '../convex/lib/tts/elevenlabs';

const sent = (modelId: string, extra: Record<string, unknown> = {}) =>
  JSON.parse(
    String(
      buildTtsRequest(
        {
          voiceId: 'v1',
          text: 'Hello.',
          modelId,
          previousText: 'Before.',
          nextText: 'After.',
          previousRequestIds: ['abcdefghij'],
          languageCode: 'tr',
          ...extra,
        },
        'key',
      ).init.body,
    ),
  ) as Record<string, unknown>;

describe('buildTtsRequest per model', () => {
  it('v4 models get context, stitching, language and pinned settings', () => {
    for (const m of ['eleven_v4', 'eleven_v4_turbo']) {
      const b = sent(m);
      assert.equal(b.previous_text, 'Before.');
      assert.equal(b.next_text, 'After.');
      assert.deepEqual(b.previous_request_ids, ['abcdefghij']);
      assert.equal(b.language_code, 'tr');
      assert.deepEqual(b.voice_settings, NARRATION_VOICE_SETTINGS);
    }
    assert.equal(sent('eleven_v4_turbo').apply_text_normalization, 'on', 'low-latency model: normalise numbers');
    assert.equal(sent('eleven_v4').apply_text_normalization, undefined, 'full model: upstream auto');
  });

  it('Multilingual v2 gets context but no language code', () => {
    const b = sent('eleven_multilingual_v2');
    assert.equal(b.previous_text, 'Before.');
    assert.equal(b.language_code, undefined);
  });

  it('v3-family models never get context (upstream answers 400)', () => {
    assert.equal(supportsContext('eleven_v3'), false);
    assert.equal(supportsContext('eleven_v3_conversational'), false);
    const b = sent('eleven_v3');
    assert.equal(b.previous_text, undefined);
    assert.equal(b.next_text, undefined);
    assert.equal(b.previous_request_ids, undefined);
  });

  it('the allow-list has the v4 pair and the old models for rollback, not v3', () => {
    assert.deepEqual([...ALLOWED_MODELS].sort(), [
      'eleven_flash_v2_5',
      'eleven_multilingual_v2',
      'eleven_turbo_v2_5',
      'eleven_v4',
      'eleven_v4_turbo',
    ]);
  });

  it('always asks for 24 kHz PCM with timestamps', () => {
    const { url } = buildTtsRequest({ voiceId: 'a b', text: 'x', modelId: 'eleven_v4' }, 'k');
    assert.equal(url, 'https://api.elevenlabs.io/v1/text-to-speech/a%20b/stream/with-timestamps?output_format=pcm_24000');
  });
});
