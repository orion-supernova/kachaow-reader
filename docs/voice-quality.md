# Studio Voices quality: closing the gap to ElevenReader

The founder compared our Studio Voices with ElevenReader (ElevenLabs' own
reader app) and found ours "nowhere near". This page explains why, has A/B
samples to listen to, and lists what changed. Checked on 2026-12-11 against
the ElevenLabs docs and live API calls with our key.

## Short answer

- **Wrong model.** Standard used `eleven_flash_v2_5`, ElevenLabs' model built
  for low latency, not for reading books. Premium used `eleven_multilingual_v2`,
  the previous long-form model. ElevenLabs now has Eleven v4. Its blog says
  request stitching in v4 is "significantly more reliable" and powers Studio
  and the Reader app.
- **One sentence at a time.** The app sent each sentence as its own request,
  with the sentence before as `previous_text` and never a `next_text`. Every
  sentence starts a new reading and ends with a final, falling cadence.
  Turkish prose has many short sentences (26–40 characters), so this sounds
  choppy. ElevenReader reads long blocks and stitches requests together.
- **The fix costs nothing extra.** Eleven v4 Turbo costs the same as Flash
  per character and v4 costs the same as Multilingual v2. Standard moves to
  v4 Turbo and Premium to v4, with stitching. Credit weights and plan margins
  stay as they are.

## Root causes, ranked

1. **Model (biggest).** Flash v2.5 is ElevenLabs' cheapest, lowest-latency
   model. ElevenLabs recommends it for agents, not narration: its docs call
   Multilingual v2 "most stable on long-form" and v4 "perfect for long-form
   narration". Its only advantage is price. Eleven v4 Turbo has the same
   price, is a v4-family model, and has the same API features.
2. **Prosody resets at every sentence.** The client synthesizes one sentence
   per request (`SpokenSentence.build`, prefetch two ahead). Problems:
   - There was no `next_text`, so the model always read the sentence as if
     the passage ended there.
   - There was no request stitching (`previous_request_ids`).
   - The ElevenLabs engine did not opt into the narrator's grouping of short
     sentences, which the on-device neural engines already use. So "En
     sevdiğimiz şey atlardı." (26 characters) was its own generation.
3. **No paragraph pauses (minor).** The engine ignores `breakAfter`. Between
   sentences you hear only each clip's own silence plus a 0.1 s pad. We
   measured 0.31–0.36 s with Flash, which is not a big problem. Paragraph and
   chapter breaks get no extra pause, though. This is a follow-up.
4. **Not causes:**
   - *Voice settings.* We already got ElevenLabs' defaults (stability 0.5,
     similarity 0.75, style 0, speaker boost on). These are also the stored
     settings of our premade voices.
   - *Text normalization.* It was already `on` for Flash.
   - *Sample rate.* 24 kHz PCM keeps everything up to 12 kHz, which covers
     speech. `pcm_44100` requires the ElevenLabs **Pro plan** (we tried it:
     403 `output_format_not_allowed`). On a phone speaker or earbuds it does
     not close a gap this size.

## Model facts (verified)

Docs pages read on 2026-12-11. The API calls used our key against
`/v1/text-to-speech/{voice}/stream/with-timestamps`. "Credits/char" is the
`character-cost` header that ElevenLabs returned.

| Model | Status | List price / 1k chars | Credits/char | Cost per listening hour (54k chars) | Timestamps + streaming | `previous_text`/`next_text` | Request stitching | `language_code` | Turkish |
|---|---|---|---|---|---|---|---|---|---|
| `eleven_flash_v2_5` | current Standard (old) | $0.04 | 0.5 | $2.16 | yes | yes | yes | yes | yes |
| `eleven_turbo_v2_5` | deprecated; docs say use Flash | $0.04 | 0.5 | $2.16 | yes | yes | yes | yes | yes |
| **`eleven_v4_turbo`** | **new Standard** | $0.04 | 0.5 | **$2.16** | yes | yes | yes | yes | yes (90+ langs) |
| `eleven_multilingual_v2` | current Premium (old) | $0.08 | 1 | $4.32 | yes | yes | yes | ignored | yes |
| **`eleven_v4`** | **new Premium** | $0.08 | 1 | **$4.32** | yes | yes | yes | yes | yes (90+ langs) |
| `eleven_v3` | previous generation, expressive | $0.08 | 1 | $4.32 | yes | **400: not supported** | **400: not supported** | yes | yes |
| `eleven_v3_conversational` | realtime | $0.04 | 0.5 | $2.16 | yes | **400** | **400** | yes | yes |

Notes:

- Prices are ElevenLabs' API list prices (elevenlabs.io/pricing/api). On a
  subscription the dollar value of a credit depends on the plan.
- The docs list v4 under Text to Dialogue and v4 Turbo under the dialogue
  WebSocket. Both also work on the plain text-to-speech
  `stream/with-timestamps` endpoint we use: alignment is returned and stitching
  and context are accepted. If that ever changes, roll back with
  `TTS_MODEL_STANDARD=eleven_flash_v2_5` and
  `TTS_MODEL_PREMIUM=eleven_multilingual_v2`. Both stay in the allow-list.
- v3 stays out of the allow-list. It rejects context and stitching, and its
  delivery is dramatic, which suits dialogue more than prose.
- Request ids for stitching come back in the `request-id` header. Upstream
  takes at most 3 ids, each under 2 hours old. Unknown ids are ignored
  (tested), and when ids are sent, `previous_text` is ignored.

## A/B samples

Passages:

- **EN:** opening of *Alice's Adventures in Wonderland* (Lewis Carroll,
  Project Gutenberg #11). 593 characters in two paragraphs.
- **TR:** opening of *Kaşağı* (Ömer Seyfettin, Vikikaynak). 553 characters
  in one paragraph of nine sentences.

All samples are 24 kHz mono from `stream/with-timestamps`, saved as 96 kbps
MP3. Use earbuds and listen to the Turkish ones first, because short
sentences show the problem best.

How each variant was made:

- **a: now (Standard).** What the app did until now: Flash v2.5, one request
  per sentence, `previous_text` = the sentence before, no `next_text`,
  `language_code`, normalization on, 0.12 s between clips.
- **b: Flash, fixed.** The same model, one request per paragraph, stitched
  with `previous_request_ids` plus `next_text`. This isolates the chunking.
- **c: v4 Turbo per sentence.** The new Standard model with the same
  sentence-by-sentence chunking as the app, plus previous and next text. This
  is close to what the server change alone gives older app builds.
- **d: v4 Turbo per paragraph.** The new Standard model, one stitched request
  per paragraph. This is the ElevenReader-style target.
- **e: now (Premium).** Multilingual v2, one request per sentence with the
  previous text (no language code).
- **f: v4 per paragraph.** The new Premium model, stitched.
- **g: v3 per paragraph.** For reference only: no context or stitching
  possible.

| Variant | Model | Chunking / context | Cost per hour | Sarah EN | Sarah TR | George EN | George TR |
|---|---|---|---|---|---|---|---|
| a: now (Standard) | `eleven_flash_v2_5` | sentence, previous text | $2.16 | [▶ a](audio/voice-ab/sarah-en-a-flash-now.mp3) | [▶ a](audio/voice-ab/sarah-tr-a-flash-now.mp3) | [▶ a](audio/voice-ab/george-en-a-flash-now.mp3) | [▶ a](audio/voice-ab/george-tr-a-flash-now.mp3) |
| b: Flash, fixed | `eleven_flash_v2_5` | paragraph, stitched + next text | $2.16 | [▶ b](audio/voice-ab/sarah-en-b-flash-fixed.mp3) | [▶ b](audio/voice-ab/sarah-tr-b-flash-fixed.mp3) | | |
| c: v4 Turbo per sentence | `eleven_v4_turbo` | sentence, previous + next text | $2.16 | [▶ c](audio/voice-ab/sarah-en-c-v4turbo-sent.mp3) | [▶ c](audio/voice-ab/sarah-tr-c-v4turbo-sent.mp3) | | |
| **d: v4 Turbo per paragraph** | `eleven_v4_turbo` | paragraph, stitched + next text | $2.16 | [▶ d](audio/voice-ab/sarah-en-d-v4turbo-para.mp3) | [▶ d](audio/voice-ab/sarah-tr-d-v4turbo-para.mp3) | [▶ d](audio/voice-ab/george-en-d-v4turbo-para.mp3) | [▶ d](audio/voice-ab/george-tr-d-v4turbo-para.mp3) |
| e: now (Premium) | `eleven_multilingual_v2` | sentence, previous text | $4.32 | [▶ e](audio/voice-ab/sarah-en-e-mlv2-now.mp3) | [▶ e](audio/voice-ab/sarah-tr-e-mlv2-now.mp3) | [▶ e](audio/voice-ab/george-en-e-mlv2-now.mp3) | [▶ e](audio/voice-ab/george-tr-e-mlv2-now.mp3) |
| **f: v4 per paragraph** | `eleven_v4` | paragraph, stitched + next text | $4.32 | [▶ f](audio/voice-ab/sarah-en-f-v4-para.mp3) | [▶ f](audio/voice-ab/sarah-tr-f-v4-para.mp3) | | |
| g: v3 per paragraph | `eleven_v3` | paragraph, no context possible | $4.32 | [▶ g](audio/voice-ab/sarah-en-g-v3-para.mp3) | [▶ g](audio/voice-ab/sarah-tr-g-v3-para.mp3) | | |

Some cells are empty because the API key's monthly credit limit (10,000)
ran out while the George v4 sample was being made. The samples use about
12,500 characters (about 9,000 ElevenLabs credits). See
[Before deploying](#before-deploying).

What to compare:

- **a vs d:** the whole fix at the same price.
- **a vs b:** chunking alone.
- **a vs c:** the model alone.
- **e vs f:** Premium, old against new.
- **d vs f:** whether Premium is worth twice the credits.

## Recommendation per tier

| Tier | Model | Weight | Cost per listening hour | Why |
|---|---|---|---|---|
| Standard | `eleven_v4_turbo` | 1 (unchanged) | $2.16 (unchanged) | v4 voice quality at Flash price; full context and stitching support |
| Premium | `eleven_v4` | 2 (unchanged) | $4.32 (unchanged) | ElevenLabs' long-form narration model, the closest to ElevenReader |

Both stay inside the current credit system: 1 credit = 900 characters of
Standard, and Premium costs 2 credits per Standard minute. The weights still
match the upstream cost ratio, which is 0.5 against 1 ElevenLabs credit per
character.

Cost per plan at full use, at list prices. This is unchanged from today:
the old models had the same prices.

| Plan | We keep / month | Credits | Listening | Voice cost at full use | Left after voices |
|---|---|---|---|---|---|
| Pro monthly | $4.24 | 30 | 30 min Standard or 15 min Premium | $1.08 | $3.16 |
| Pro yearly | $2.12 | 30 | same | $1.08 | $1.04 |
| Ultra monthly | $8.49 | 300 | 5 h Standard or 2.5 h Premium | $10.80 | −$2.31 |
| Ultra yearly | $5.67 | 300 | same | $10.80 | −$5.13 |

If v4 (not v4 Turbo) were used for Standard at weight 1, the voice cost per
plan would double: Pro $2.16, Ultra $21.60. Pro yearly would then lose money
at full use. Don't do that without halving the Standard minutes.

## What changed

Server (`server/convex/convex/lib/tts/`):

- `tiers.ts`: the defaults are now Standard = `eleven_v4_turbo` and
  Premium = `eleven_v4`. The weights stay at 1 and 2.
- `elevenlabs.ts`:
  - The allow-list adds `eleven_v4` and `eleven_v4_turbo` and keeps the old
    models for rollback. v3 stays out on purpose.
  - Context (`previous_text`, `next_text`, `previous_request_ids`) is only
    sent to models that accept it.
  - `language_code` goes to every model except Multilingual v2.
  - Number normalization is `on` for the Flash/Turbo class.
  - The voice settings are pinned to the narration defaults, so every chunk
    of a book sounds the same even if a voice's stored settings change.
- `handlers.ts`: `/tts` accepts `previousRequestIds` (up to 3 well-formed
  ids) and returns ElevenLabs' id as `X-Tts-Request-Id`.

App (`lib/features/audio/engines/elevenlabs/`):

- `ElevenLabsSpeechEngine` implements `UtterancePlanning`. Short sentences
  of one paragraph are joined into one request, up to 240 characters, as the
  neural engines already do.
- The engine remembers recent request ids and sends the id of the utterance
  before as `previousRequestIds`, along with its text. Ids older than 2 hours
  are dropped.
- `ElevenLabsClient.streamWithTimestamps` gains `previousRequestIds` and
  `onRequestId`.

Older app builds get the new models from the server alone (variant c).
Builds with the client change also get grouping and stitching.

## Follow-ups

- **Paragraph-sized utterances for Studio Voices** (variant d). This needs a
  per-engine group size in `SpokenSentence.build` (narrator code). It is
  worth doing after the founder's listening test.
- **Next text in the app.** The narrator knows the next utterance but the
  engine interface doesn't pass it. Request stitching covers most of the
  benefit in the meantime.
- **Pauses after paragraphs and chapters** for Studio Voices (`breakAfter`).
  This needs the narrator's end-of-voice marker, like the neural engine has.

## Before deploying

- **Raise the ElevenLabs key's monthly credit limit.** The key has a
  10,000-credit cap. That is about 20,000 characters of Standard, or roughly
  22 minutes of listening for all users together. After these samples it has
  about 260 credits left. Until the cap is raised or resets, `/tts` answers
  503 `service_unavailable` and the app falls back to the device voice.
- Check that `TTS_MODEL_STANDARD`, `TTS_MODEL`, `TTS_MODEL_PREMIUM` and
  `TTS_PREMIUM_WEIGHT` are **unset** on the deployment, or the old models
  stay in force: `npx convex env list`.
- Deploy the server (`npx convex deploy`). Then smoke-test one Standard and
  one Premium `/tts` request with the operator bypass token. The response
  should include `X-Tts-Request-Id`.
- On-device caches are keyed by tier and text, not by model. Sentences
  already cached from Flash keep playing until evicted. Grouped utterances
  have new keys and synthesize fresh.
