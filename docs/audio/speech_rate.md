# Listen mode: speech-rate calibration

The reader's speed setting is in **words per minute**. Each speech engine
has its own rate scale, and the scales are not alike. Before this change
the app sent `wpm / 350` straight to every engine, so the same setting
sounded very different on each platform. At the default 250 WPM:

| Engine | Old native value | What it actually spoke |
| --- | --- | --- |
| iOS `AVSpeechUtterance.rate` | 0.714 | ≈ 440 WPM (the scale is steep above 0.5) |
| Android `setSpeechRate` | 0.714 | ≈ 125 WPM (0.71 × normal) |
| Piper (neural) `speed` | 0.714 | ≈ 118 WPM |

## The model

Code: `lib/features/audio/speech_rate.dart`.

1. The narrator speaks in one engine-neutral unit:
   `rate = wpm / 350` (`speechRateForWpm`). So 0.5 means 175 WPM. This is
   the app-wide convention shared with the voices code
   (`naturalSpeedForRate` in `speech_engine.dart`).
2. Each engine converts that rate with the voice's **natural pace**, the
   WPM it speaks at its own "normal" setting:
   `multiplier = rate × 350 / naturalWpm`.
3. The multiplier then goes onto the engine's own scale:
   * **Android**: `setSpeechRate(multiplier)`. The scale is linear, and the
     value is clamped to 0.3–4.0.
   * **On-device voices (Piper, Kokoro, Supertonic)**: each family has a
     measured pace profile (`voicePaceFor` in
     `lib/features/audio/engines/voice_pace.dart`) — its natural WPM per
     language, how the heard pace follows the model's `speed`, and the
     fastest speed it still says every word at. See "On-device voice
     limits" below.
   * **ElevenLabs**: `naturalSpeedForRate(rate) = rate × 2`, i.e. a
     natural pace of 175 WPM, clamped to 0.5–2.5.
   * **iOS**: the scale is non-linear. The measured table below is
     inverted by piecewise-linear interpolation (`iosNativeRate`).

## iOS measurement

Method: `AVSpeechSynthesizer.write` renders a 77-word English passage at
each rate. The speech span (leading and trailing silence trimmed) gives
the WPM. Tested on the compact en-US (Samantha) and en-GB (Daniel) voices,
which gave the same curve. The natural pace at 0.5 is **206 WPM**.

| `rate` | WPM | × natural |
| ---: | ---: | ---: |
| 0.00 | 115 | 0.558 |
| 0.10 | 138 | 0.670 |
| 0.25 | 159 | 0.772 |
| 0.30 | 172 | 0.835 |
| 0.40 | 188 | 0.913 |
| **0.50** | **206** | **1.000** |
| 0.55 | 267 | 1.296 |
| 0.60 | 328 | 1.592 |
| 0.65 | 377 | 1.830 |
| 0.70 | 435 | 2.112 |
| 0.75 | 514 | 2.495 |
| 0.80 | 579 | 2.811 |
| 0.85 | 645 | 3.131 |
| 0.90 | 726 | 3.524 |
| 1.00 | 833 | 4.044 |

The compact voices quantize the rate, so the measurement had plateaus
(0.15 equals 0.20, 0.35 equals 0.30, and so on). Those points were dropped
to keep the table invertible. Below 0.5 the voice can only slow to about
0.56×, so a setting under ~115 WPM on iOS clamps there.

## Per-voice calibration on the device

Voices differ in natural pace. Premium iOS voices are slower than the
compact ones, and Samsung's engine is not Google's. So the first time a
system voice narrates in English, `SystemSpeechEngine` measures it in the
background:

* Native `measureSpeech` (TtsPlugin) renders the 40-word
  `kCalibrationPassage` silently at the native normal rate. iOS uses
  `write` at 0.5. Android uses `synthesizeToFile` at 1.0, on a separate
  engine instance so the narration queue is never flushed.
* The plugin returns the speech seconds. Dart turns them into a natural
  WPM. Readings outside 80–400 WPM are rejected.
* The result is stored per `platform|voice` in SharedPreferences
  (`au4.paceCalibration.v1`, `paceCalibrationProvider`), and from then on
  it replaces the default.

Until a measurement lands, the defaults apply: iOS 206 WPM (measured),
Android 172 WPM (the typical pace of Google's speech services voices,
not yet measured on a device), neural voices 175 WPM. Non-English voices keep the defaults, because the passage
is English.

## Live rate changes (the speed bug)

`AudioNarrator` used to read the rate only when it started an utterance.
The +/− buttons therefore changed nothing until the next sentence, and in
long sentences that felt like "until I pause and play". Now:

* **System TTS** (AVSpeechSynthesizer and Android TextToSpeech can't
  change speed mid-utterance): a rate change is parked until the **next
  word boundary**. At that point the previous word has finished and the
  next one is just starting, so the narrator re-speaks the rest of the
  sentence from that word at the new rate. Nothing is repeated and nothing
  is skipped. A burst of taps settles first (150 ms), so the voice
  restarts once.
* **Engines that can retime live audio** (`LiveRateControl`, via
  `trySetLiveRate`): the narrator hands them the new rate at once. The
  neural and ElevenLabs engines change the clip's play speed and their
  word timing follows the audio clock. If the engine declines (returns
  false), the narrator falls back to the word-boundary re-queue above.
* **Gapless sentences** (`SpeechPrefetch`): while a sentence plays, the
  narrator passes the next sentence (built exactly as it will be spoken)
  to engines that synthesize audio, so the advance starts without a
  synthesis gap.

Tests: `test/audio_rate_change_test.dart` and `test/speech_rate_test.dart`.

## On-device voice limits

The models take a length scale (`speed`). Past a point they stop speeding
up cleanly and start swallowing syllables, then whole words: at 450 WPM the
old mapping asked Supertonic for 2.5x, and it said only the first words of
each sentence. Measured (Dec 2026, sherpa-onnx 1.13.4 on an M1, int8
models from the catalog): book sentences synthesized at 0.7x to 2.5x and
transcribed back with a speech recognizer; the share of words recovered:

| Model | 1.0x | 1.2-1.25x | 1.3x | 1.5x | 2.0x | 2.5x |
| --- | --- | --- | --- | --- | --- | --- |
| Supertonic EN | 0.98 | 0.98-1.0 | 0.93 | 0.77-0.80 | 0.18 | 0.17 |
| Supertonic TR | 0.60-0.76 | 0.72 | 0.66 | 0.34-0.40 | 0.12 | 0.14 |
| Kokoro EN | 1.0 | 0.98 | 0.92 | 0.77 | 0.65 | 0.43 |
| Piper EN (lessac) | 1.0 | 0.98 | 0.97 | 0.95 | | |
| Piper TR (fahrettin) | 0.70-0.80 | 0.76 | 0.64 | 0.52-0.56 | 0.36 | 0.30 |

(Turkish baselines are lower because the recognizer is weaker in Turkish;
what matters is the drop from each row's own 1.0x.) The safe ceilings are
Supertonic 1.25x, Kokoro 1.3x, Piper 1.2x.

The heard pace isn't linear in `speed` (Piper barely speeds up), so it is
modelled as `wpm = naturalWpm × speed^k`, fitted with the app's pauses
between sentences included: Supertonic 174 WPM EN / 111 WPM TR (k 0.93),
Kokoro 186 (k 0.64), Piper 207 EN (k 0.52) / 131 TR (k 0.6). Turkish words
are long, so the same speech is fewer words a minute.

That gives the Listen ceilings: Supertonic 210 WPM in English and 135 in
Turkish, Kokoro 220, Piper 225 in English and 145 in Turkish. In Listen
mode the speed controls and gauge stop at the selected voice's ceiling
and say so ("This voice reads up to N words per minute"); the reader's own
target WPM, shared with the other modes, is left alone.
