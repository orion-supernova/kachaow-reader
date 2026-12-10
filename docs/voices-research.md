# Listen mode: voice options research

Researched 2026-12-10. Sources are linked inline. Anything marked **unverified** could not be confirmed from a primary source on that date.

Current baseline in the app: system TTS (AVSpeechSynthesizer / Android TextToSpeech) and small sherpa-onnx Piper VITS voices.
Planned additions: ElevenLabs voices (Pro; originally BYOK, now hosted through our proxy, see §7), Apple quality voices (enhanced / premium / Personal Voice), and larger "Advanced" local models through sherpa-onnx (Pro). English and Turkish are both required.

---

## 1. Apple (iOS / iPadOS / macOS 26; iOS 27 is also shipping)

### 1.1 Voice quality tiers (`AVSpeechSynthesisVoiceQuality`)

| Case | Raw | Apple doc text | Availability |
|---|---|---|---|
| `.default` | 1 | "A basic quality voice that's available on the device by default." | iOS 9+ |
| `.enhanced` | 2 | "An enhanced quality voice that you must download to use." | iOS 9+ |
| `.premium` | 3 | "A premium quality voice that you must download to use." | **iOS 16+ / macOS 13+** |

Source: [AVSpeechSynthesisVoiceQuality](https://developer.apple.com/documentation/avfaudio/avspeechsynthesisvoicequality), [.premium](https://developer.apple.com/documentation/avfaudio/avspeechsynthesisvoicequality/premium).

- Enumerate the voices with `AVSpeechSynthesisVoice.speechVoices()` and filter by `language` and `quality`. Only voices the user has already downloaded are returned. An app cannot trigger the download itself.
- Listen for `AVSpeechSynthesizer.availableVoicesDidChangeNotification` so the list refreshes after the user downloads a voice in Settings.
- **Where users download voices:** iOS Settings > Accessibility > Spoken Content > Voices > (language) > choose a voice and tap the enhanced or premium variant to download it. macOS: System Settings > Accessibility > Spoken Content > System Voice > Manage Voices. Apple notes that enhanced voices "can be 100 MB or larger" and recommends Wi-Fi ([Apple support](https://support.apple.com/en-mt/111798)).
- **Known iOS 26 regressions:** developers report that `AVSpeechSynthesisVoice(language:)` stopped honouring the voice the user picked in Settings on 26.0 and 26.1 betas ([forum 804648](https://developer.apple.com/forums/thread/804648)). Some default voices were removed around 18.6 / 26.0 ([forum 829725](https://developer.apple.com/forums/thread/829725)). IPA pronunciation differs between 26.5 and 27.0 beta 1 ([forum 835921](https://developer.apple.com/forums/thread/835921)). Always select voices explicitly by `identifier`, persist that identifier, and fall back gracefully.

### 1.2 Siri voices

Siri voices appear in Spoken Content for VoiceOver and Speak Screen, but **they are not exposed to third-party apps** through `speechVoices()`. The new expressive voices announced at WWDC26 (iOS 27) are Siri-only. An Apple engineer confirmed that no new API was released for that model: "No new API has been released specific to that model… you still have the older existing speech synthesis APIs in AV Foundation" ([forum 834149](https://developer.apple.com/forums/thread/834149)). Treat Siri voices as unavailable.

### 1.3 Personal Voice (iOS 17+, macOS 14+)

- `AVSpeechSynthesizer.requestPersonalVoiceAuthorization(completionHandler:)` returns a `PersonalVoiceAuthorizationStatus`: `.notDetermined`, `.denied`, `.unsupported`, or `.authorized`. Read the current value from `AVSpeechSynthesizer.personalVoiceAuthorizationStatus`. Both are available on iOS 17.0 and macOS 14.0 ([docs](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/requestpersonalvoiceauthorization(completionhandler:))).
- Once authorized, Personal Voices appear in `speechVoices()` with `voice.voiceTraits.contains(.isPersonalVoice)`. (`.isNoveltyVoice` marks the novelty voices.)
- The user creates the voice in Settings > Accessibility > Personal Voice by reading a series of sentences. The user must also enable "Allow Apps to Request to Use" there. Requires iOS/iPadOS 17+ ([Apple support 104993](https://support.apple.com/en-us/104993)).
- Personal Voice exists only in the languages Apple supports for it. **Turkish support is unverified**; English is supported. Apple targets the feature at AAC apps, but the API is public and not entitlement-gated.
- An iOS 26 beta bug affected Personal Voice playback through AVSpeechSynthesizer ([forum 792409](https://developer.apple.com/forums/thread/792409)).

### 1.4 Deep link to the Voices settings page

- There is **no public URL** for Accessibility > Spoken Content > Voices. `App-Prefs:root=ACCESSIBILITY&path=SPEECH` and similar URLs are an undocumented private scheme. Apps have been rejected for using them, and they are reported broken on iOS 18+ ([forum 100471](https://developer.apple.com/forums/thread/100471), [forum 759900](https://developer.apple.com/forums/thread/759900)). A developer looking for a Personal Voice deep link reported that the closest they could get was "Settings->MyApp Settings" ([forum 748471](https://developer.apple.com/forums/thread/748471)).
- **App Store-safe option:** `UIApplication.openSettingsURLString`, which opens only the app's own settings page. Pair it with in-app instructions or a short animation showing the path (Settings > Accessibility > Spoken Content > Voices > English/Turkish).

### 1.5 Turkish on Apple

- The Turkish system voice is "Yelda" (tr-TR), available as default/compact and enhanced. That comes from user reports ([AppleVis](https://applevis.com/comment/153698)); there is no official list.
- **A Turkish `.premium` voice is unverified** and probably does not exist; premium voices cover a small set of major languages. Siri Turkish voices exist but are not usable (see 1.2). Detect the best available voice at runtime and never hard-code it.

### 1.6 Apple on-device generation APIs

- **SpeechAnalyzer / SpeechTranscriber (iOS 26)** are **speech-to-text** only ([WWDC25 session 277](https://developer.apple.com/videos/play/wwdc2025/277/)).
- **Foundation Models** (iOS 26) is a text LLM framework. It does not generate audio.
- As of iOS 26 and 27 there is **no public neural TTS API** beyond AVSpeechSynthesizer: system voices, Personal Voice, and third-party voices supplied through an `AVSpeechSynthesisProviderAudioUnit` extension (iOS 17+).

### 1.7 Rendering audio and word highlighting

- `write(_:toBufferCallback:)` (iOS 13+) renders `AVAudioBuffer`s without playing them. Use it to cache audio or to route it through the app's own player (just_audio etc.).
- `write(_:toBufferCallback:toMarkerCallback:)` (**iOS 16+ / macOS 13+**) also delivers `AVSpeechSynthesisMarker`s with `mark` set to `.word`, `.sentence`, `.paragraph`, `.phoneme`, or `.bookmark`, plus `byteSampleOffset` and `textRange`. You get word timings while rendering offline ([docs](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/write(_:tobuffercallback:tomarkercallback:))).
- `AVSpeechSynthesizerDelegate.speechSynthesizer(_:willSpeakRangeOfSpeechString:utterance:)` (iOS 7+) delivers live `NSRange`s during `speak()`. This is the simplest way to highlight words. The ranges are UTF-16 offsets into `utterance.speechString`. Map them carefully from Dart, whose strings are also UTF-16.

---

## 2. Android

- Enumerate voices with `TextToSpeech.getVoices()` → `Set<Voice>`. `Voice` provides `getName()`, `getLocale()`, `getQuality()`, `getLatency()`, `isNetworkConnectionRequired()`, and `getFeatures()` ([docs](https://developer.android.com/reference/android/speech/tts/Voice)).
  - Quality constants: `QUALITY_VERY_LOW=100`, `LOW=200`, `NORMAL=300`, `HIGH=400`, `VERY_HIGH=500`.
  - Latency constants: `LATENCY_VERY_LOW=100`, `LOW=200`, `NORMAL=300`, `HIGH=400`, `VERY_HIGH=500`.
  - Features: framework keys (for example `TextToSpeech.Engine.KEY_FEATURE_NETWORK_TIMEOUT_MS`) and engine-specific keys. Google's engine marks voices that are not downloaded with the `"notInstalled"` feature (`KEY_FEATURE_NOT_INSTALLED`). Filter those out or prompt the user to install them.
- **Google Speech Services** (`com.google.android.tts`): voice names follow `xx-yy-x-<id>-local` / `-network` (for example `en-us-x-iol-local`). The network variants are the higher-quality server voices and have `isNetworkConnectionRequired()==true`. Most neural local voices report `QUALITY_HIGH`/`VERY_HIGH`, but the values are engine-defined. Rank voices by quality first, then prefer local over network. Users install more voices in Settings > System > Languages > Text-to-speech output > Google > Install voice data. You can open that screen with `Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA)`.
- **Turkish:** Google TTS ships tr-TR voices, with several local and network variants named `tr-tr-x-…`. The exact voice IDs and their count are **unverified** (no primary source found); enumerate them at runtime. Samsung devices may default to Samsung TTS, which has its own Turkish voices.
- **Word highlighting:** `UtteranceProgressListener.onRangeStart(utteranceId, start, end, frame)` (API 26+). The docs say it is "only called if the engine supplies timing information". Google TTS does supply it. Some OEM engines don't, so fall back to sentence-level highlighting. Raw PCM is available through `onBeginSynthesis` and `onAudioAvailable` (API 24+) ([docs](https://developer.android.com/reference/android/speech/tts/UtteranceProgressListener)).

---

## 3. Open on-device models (sherpa-onnx)

- **sherpa-onnx** (Apache-2.0): Flutter package `sherpa_onnx` **2.0.4** (pub.dev, 2026-12-09). The Dart API supports Kokoro, Kitten, Matcha, Piper/VITS, Supertonic, Pocket TTS, and ZipVoice.
- **Release tag:** [github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models) (656 assets).
- **URL pattern:** `https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/<archive>`.
- **Sizes:** taken from the GitHub API asset `size` field (bytes). The "unpacked" figures come from streaming each archive and summing the tar member sizes.

### 3.1 Archive sizes (exact)

| Archive | Bytes | MB (MiB) | Updated |
|---|---:|---:|---|
| `kokoro-en-v0_19.tar.bz2` | 319,625,534 | 304.8 | 2025-08-10 |
| `kokoro-int8-en-v0_19.tar.bz2` | 103,248,205 | 98.5 | 2025-08-10 |
| `kokoro-multi-lang-v1_0.tar.bz2` | 349,886,476 | 333.7 | 2026-10-26 |
| **`kokoro-int8-multi-lang-v1_0.tar.bz2`** | **132,353,410** | **126.2** | 2026-10-26 |
| `kokoro-multi-lang-v1_1.tar.bz2` | 364,855,331 | 348.0 | 2026-10-26 |
| `kokoro-int8-multi-lang-v1_1.tar.bz2` | 147,052,523 | 140.2 | 2026-10-26 |
| `kitten-nano-en-v0_1-fp16.tar.bz2` | 26,855,312 | 25.6 | 2026-05-12 |
| `kitten-nano-en-v0_2-fp16.tar.bz2` | 26,586,708 | 25.4 | 2026-05-12 |
| `kitten-nano-en-v0_8-int8.tar.bz2` | 31,220,690 | 29.8 | 2026-05-12 |
| `kitten-nano-en-v0_8-fp32.tar.bz2` | 63,815,222 | 60.9 | 2026-05-12 |
| `kitten-micro-en-v0_8.tar.bz2` | 44,423,643 | 42.4 | 2026-05-12 |
| `kitten-mini-en-v0_8.tar.bz2` | 67,547,594 | 64.4 | 2026-05-12 |
| `kitten-mini-en-v0_1-fp16.tar.bz2` | 156,630,103 | 149.4 | 2026-05-12 |
| **`sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2`** | **128,774,318** | **122.8** | 2026-05-13 |
| `sherpa-onnx-supertonic-tts-int8-2026-03-06.tar.bz2` (Supertonic 2) | 84,692,981 | 80.8 | 2026-03-06 |
| `sherpa-onnx-pocket-tts-int8-2026-01-26.tar.bz2` | 98,337,865 | 93.8 | 2026-11-21 |
| `sherpa-onnx-pocket-tts-2026-01-26.tar.bz2` | 168,148,772 | 160.4 | 2026-11-21 |
| `matcha-icefall-en_US-ljspeech.tar.bz2` | 76,764,067 | 73.2 | 2026-11-12 |
| `sherpa-onnx-zipvoice-distill-int8-zh-en-emilia.tar.bz2` | 109,162,785 | 104.1 | 2025-12-11 |
| `sherpa-onnx-zipvoice-distill-fp32-zh-en-emilia.tar.bz2` | 477,800,463 | 455.7 | 2025-12-11 |
| `vits-piper-tr_TR-dfki-medium-int8.tar.bz2` | 21,135,582 | 20.2 | 2026-04-24 |
| `vits-piper-tr_TR-dfki-medium-fp16.tar.bz2` | 35,913,883 | 34.3 | 2026-04-24 |
| `vits-piper-tr_TR-dfki-medium.tar.bz2` | 67,201,221 | 64.1 | 2026-04-24 |
| `vits-piper-tr_TR-fahrettin-medium-int8.tar.bz2` | 21,118,817 | 20.1 | 2025-12-02 |
| `vits-piper-tr_TR-fahrettin-medium-fp16.tar.bz2` | 35,935,124 | 34.3 | 2025-12-02 |
| `vits-piper-tr_TR-fahrettin-medium.tar.bz2` | 67,212,827 | 64.1 | 2025-12-02 |
| `vits-piper-tr_TR-fettah-medium-int8.tar.bz2` | 21,186,168 | 20.2 | 2025-06-17 |
| `vits-piper-tr_TR-fettah-medium-fp16.tar.bz2` | 35,869,882 | 34.2 | 2025-06-17 |
| `vits-piper-tr_TR-fettah-medium.tar.bz2` | 67,174,342 | 64.1 | 2025-06-17 |

Not in the release: Chatterbox and NeuTTS (no sherpa-onnx archive exists). Neither model supports Turkish anyway. The release also contains `nabra-82m-arabic-int8`, `vits-melo-tts-*`, and `vits-mimic3-*`; none of them cover Turkish.

### 3.2 Model comparison

| Model | Languages | Turkish? | Speakers | Weights licence | Phonemizer | Notes |
|---|---|---|---|---|---|---|
| **Supertonic 3** (Supertone, ~99M params, released 2026-04-29) | 31: en, ko, ja, ar, bg, cs, da, de, el, es, et, fi, fr, hi, hr, hu, id, it, lt, lv, nl, pl, pt, ro, ru, sk, sl, sv, **tr**, uk, vi | **Yes** | **10** (sid 0–9) | **OpenRAIL-M** (use-based restrictions); sample code is MIT | none (character-level `unicode_indexer.bin`) → **no espeak-ng** | 24 kHz. Flow-matching model; `num_steps` is adjustable (8 in the sherpa example, 2–5 in upstream benchmarks). Upstream RTF on M4 Pro CPU is 0.012–0.023 ([HF card](https://huggingface.co/Supertone/supertonic)). **The upstream repo was archived in Sept 2026** after Supertone [announced it was ending its services](https://www.supertone.ai/ko/sunset); the weights stay on [HF](https://huggingface.co/Supertone/supertonic-3) and in the sherpa release. |
| Supertonic 2 | en, ko, es, pt, fr | No | 10 | OpenRAIL-M | none | 80.8 MB; superseded by v3. |
| **Kokoro v1.0** (hexgrad, 82M) | en-US, en-GB, es, fr, hi, it, ja, pt-BR, zh | **No** | **54** (`voices.bin` 28,200,960 B = 54 × 510×256 float32) | **Apache-2.0** ([HF](https://huggingface.co/hexgrad/Kokoro-82M)) | lexicon (en/zh) plus espeak-ng fallback | Best English quality among the small open models. The sherpa docs demonstrate en+zh. Selecting es/fr/hi/it/ja/pt through sherpa's `lang` option is **unverified**. RTF on a Raspberry Pi 4 (fp32) is 7.6 at 1 thread and 3.2 at 4 threads ([sherpa docs](https://k2-fsa.github.io/sherpa/onnx/tts/pretrained_models/kokoro.html)). |
| Kokoro v1.1(-zh) | zh plus a few en voices | No | **103** | Apache-2.0 | same | Chinese-focused; v1.0 is better for English. |
| Kokoro v0.19 | en | No | 11 | Apache-2.0 | espeak-ng | Legacy. |
| **Kitten TTS v0.8** (KittenML) nano 15M / micro 40M / mini 80M | en only | No | 8 (Bella, Jasper, Luna, Bruno, Rosie, Hugo, Kiki, Leo) | **Apache-2.0** ([HF](https://huggingface.co/KittenML/kitten-tts-mini-0.8)) | espeak-ng | 24 kHz. Very small and CPU-friendly; quality is below Kokoro. |
| Piper `tr_TR-dfki-medium` | tr | Yes | 1 | **Dataset CC BY-NC-SA 4.0 → non-commercial** ([model card](https://huggingface.co/rhasspy/piper-voices/raw/main/tr/tr_TR/dfki/medium/MODEL_CARD)) | espeak-ng (`tr`) | 22.05 kHz. **Do not sell this one in Pro.** It is also questionable even as a free voice inside a paid app. |
| Piper `tr_TR-fahrettin-medium`, `tr_TR-fettah-medium` | tr | Yes | 1 each | Dataset **CC0** (NabuCasa voice-datasets). Both are fine-tuned from the en-US *lessac* checkpoint, whose upstream dataset licence is **unverified**. | espeak-ng | 22.05 kHz. Safest Turkish Piper voices. |
| Matcha (icefall) | en (LJSpeech), zh, zh-en, fa-en | No | 1 | LJSpeech is public domain; vocoder licence varies | espeak-ng / lexicon | Needs a separate vocoder (vocos). Not compelling. |
| Pocket TTS (Kyutai, ONNX export) | en (a French sample is included; multilingual status **unverified**) | No | voice cloning from a reference wav | **CC-BY-4.0** weights, Apache-2.0 code | none | 93.8 MB int8; 203 MB unpacked. Five ONNX files. Needs a reference audio prompt. |
| ZipVoice (distill) | zh, en | No | zero-shot cloning | Apache-2.0 (**unverified** for weights) | — | Too large for mobile and needs a prompt. |
| Chatterbox, NeuTTS | — | — | — | — | — | No sherpa-onnx archive exists; not viable here. |

**iPhone RTF:** there are no published iPhone 15–17 benchmarks for any of these models (**unverified**). Order-of-magnitude expectations on A17/A18/A19 CPUs with 2–4 threads:

- Kitten nano and Piper medium: RTF well below 0.1.
- Supertonic 3 int8: well below real time.
- Kokoro int8 (82M): roughly 0.2–0.5.

Benchmark on-device before shipping, and always synthesize at least one sentence ahead of playback.

### 3.3 Archive layouts (verified by listing the archives)

**`sherpa-onnx-supertonic-3-tts-int8-2026-05-11/`** (145.3 MB unpacked; no espeak-ng-data):

```
duration_predictor.int8.onnx   3,700,147
text_encoder.int8.onnx        36,416,150
vector_estimator.int8.onnx    78,400,833
vocoder.int8.onnx             25,991,073
tts.json                           8,253
unicode_indexer.bin              262,144
voice.bin                        517,168   (10 speakers)
LICENSE (MIT, code)  README.md
```

- Config fields: `config.model.supertonic.{duration_predictor,text_encoder,vector_estimator,vocoder,tts_json,unicode_indexer,voice}`.
- Generation: `GenerationConfig(sid=0..9, num_steps=8, speed=1.0, extra={"lang":"tr"|"en"})`. **Pass `lang` per call.**

Source: [sherpa Turkish supertonic-3 page](https://k2-fsa.github.io/sherpa/onnx/tts/all/Turkish/supertonic-3-tr.html).

**`kokoro-int8-multi-lang-v1_0/`** (189.9 MB unpacked):

```
model.int8.onnx      114,202,993
voices.bin            28,200,960   (54 speakers)
tokens.txt                   687
lexicon-us-en.txt      5,956,885
lexicon-gb-en.txt      6,366,635
lexicon-zh.txt         2,365,182
date-zh.fst / number-zh.fst / phone-zh.fst   (~0.2 MB total)
dict/                 (jieba: jieba.dict.utf8, hmm_model.utf8, idf.utf8, user.dict.utf8, stop_words.utf8, pos_dict/*  ~14.6 MB)
espeak-ng-data/       (391 entries, ~18.0 MB)
LICENSE (Apache-2.0)  README.md
```

- Config: `--kokoro-model`, `--kokoro-voices`, `--kokoro-tokens`, `--kokoro-data-dir=espeak-ng-data`, `--kokoro-dict-dir=dict`, `--kokoro-lexicon=lexicon-us-en.txt,lexicon-zh.txt`.
- The `--tts-rule-fsts` files are only needed for Chinese.
- For an English-only product, you can delete `dict/`, `lexicon-zh.txt`, and `*.fst` after extracting to save about 17 MB.

**`kokoro-int8-multi-lang-v1_1/`** has the same layout, but `voices.bin` is 53,790,720 B (103 speakers) and the model is `model.int8.onnx` (114,203,914 B). 215.2 MB unpacked.

**`kitten-nano-en-v0_8-int8/`**: `model.int8.onnx` (24.4 MB), `voices.bin` (3.3 MB, 8 voices), `tokens.txt`, `espeak-ng-data/`. 45.7 MB unpacked.

**`kitten-mini-en-v0_8/`**: `model.onnx` (78.3 MB) plus the same files. 99.6 MB unpacked.

**`vits-piper-tr_TR-*-medium-int8/`**: `tr_TR-<name>-medium.onnx` (~18.7 MB), `.onnx.json`, `tokens.txt`, `MODEL_CARD`, `espeak-ng-data/`. 36.7 MB unpacked.

### 3.4 Licensing notes

- **espeak-ng is GPL-3.0.** sherpa-onnx links it (through piper-phonemize) for Piper, Kitten, Kokoro, and Matcha. GPLv3 code in an App Store binary is a known compatibility concern. The app **already carries this exposure** through its existing Piper voices. Supertonic 3 and Pocket TTS do not *need* espeak-ng at runtime. Whether a sherpa-onnx iOS build without espeak-ng is practical is **unverified**. Have legal review this.
- **The OpenRAIL-M licence (Supertonic)** allows commercial use and redistribution, but it carries use-based restrictions: no impersonation without consent, no undisclosed machine-generated content passed off as human, no harassment. The restrictions must be passed on to end users, so include them in the Pro terms / EULA.
- **Kokoro and Kitten:** Apache-2.0, so commercial use is fine.
- **Pocket TTS:** CC-BY-4.0 requires attribution.
- **Piper dfki:** non-commercial (CC BY-NC-SA 4.0).

---

## 4. ElevenLabs API (as called by our proxy)

Base URL `https://api.elevenlabs.io`. Regional hosts also exist: `api.us.elevenlabs.io`, `api.eu.residency.elevenlabs.io`, `api.in.residency…`, `api.sg.residency…`. Authenticate with the header **`xi-api-key: <key>`**.

### 4.1 Endpoints

| Purpose | Request | Notes |
|---|---|---|
| List voices | `GET /v2/voices?page_size=100&next_page_token=…&search=&voice_type=&category=&include_total_count=false` | Response: `{voices:[{voice_id,name,category,labels,preview_url,verified_languages,high_quality_base_model_ids,…}], has_more, next_page_token, total_count}`. `page_size` is at most 100. `/v1/voices` still exists (legacy) ([docs](https://elevenlabs.io/docs/api-reference/voices/search)). |
| Quota / validate key | `GET /v1/user/subscription` | Fields: `tier`, `status`, `character_count`, `character_limit`, `next_character_count_reset_unix`, `can_extend_character_limit`, `current_overage`, `voice_limit`, … ([docs](https://elevenlabs.io/docs/api-reference/user/subscription/get)). Remaining credits = `character_limit - character_count`. **Unverified:** a key scoped without user-read permission may get a 401 here, so handle that case. |
| Models | `GET /v1/models` | Use `maximum_text_length_per_request`. The `max_characters_request_*` fields are deprecated. |
| TTS + timestamps | `POST /v1/text-to-speech/{voice_id}/with-timestamps?output_format=mp3_44100_128` | JSON body (below). Response is JSON. |
| Streaming + timestamps | `POST /v1/text-to-speech/{voice_id}/stream/with-timestamps` | Response is a stream of JSON objects with the same shape per chunk ([docs](https://elevenlabs.io/docs/api-reference/text-to-speech/stream-with-timestamps)). Parse it incrementally. Whether the chunks are newline-delimited is not documented (**unverified**). |

**Request body** ([docs](https://elevenlabs.io/docs/api-reference/text-to-speech/convert-with-timestamps)):

```json
{
  "text": "…",
  "model_id": "eleven_multilingual_v2",
  "voice_settings": {"stability":0.5,"similarity_boost":0.75,"style":0,"use_speaker_boost":true,"speed":1.0},
  "previous_text": "…preceding sentence(s)…",
  "next_text": "…following sentence(s)…",
  "previous_request_ids": ["…"],
  "next_request_ids": ["…"],
  "language_code": "tr",
  "seed": 123,
  "apply_text_normalization": "auto"
}
```

- `previous_request_ids` and `next_request_ids` accept at most 3 IDs each, and are ignored if `previous_text` / `next_text` are also sent.
- `language_code` is **not supported by multilingual_v2**. It works with Flash v2.5 and v3.
- `apply_text_normalization` takes `auto`, `on`, or `off`.
- The default model is `eleven_multilingual_v2`.
- `previous_request_ids` require logging (`enable_logging=true`, the default).
- Request IDs come back in the `request-id` response header (**unverified** header name; check it).

**Response 200:**

```json
{
  "audio_base64": "<base64 audio in output_format>",
  "alignment": {
    "characters": ["H","e","l","l","o"],
    "character_start_times_seconds": [0,0.1,0.2,0.3,0.4],
    "character_end_times_seconds":   [0.1,0.2,0.3,0.4,0.5]
  },
  "normalized_alignment": { "characters": […], "character_start_times_seconds": […], "character_end_times_seconds": […] }
}
```

- `alignment` maps onto the original `text`. Use it for highlighting by grouping characters into words.
- `normalized_alignment` maps onto the normalized text (numbers spelled out, etc.).
- Both fields are nullable.

**`output_format`** values (`codec_samplerate_bitrate`):

- `mp3_22050_32`, `mp3_24000_48`, `mp3_44100_32|64|96|128|192`
- `opus_48000_32|64|96|128|192`
- `pcm_8000|16000|22050|24000|32000|44100|48000`
- `wav_*` (same sample rates)
- `ulaw_8000`, `alaw_8000`

The default is `mp3_44100_128`. `mp3_44100_192` requires the Creator plan or higher; `pcm_44100` requires Pro or higher. Recommended: `mp3_44100_128`, or `mp3_22050_32` for low-bandwidth mode.

### 4.2 Models (from [docs/models](https://elevenlabs.io/docs/models) and the [2026-09-28 changelog](https://elevenlabs.io/docs/changelog/2026/9/28))

| model_id | Langs | Turkish | Max chars/request | Price (API list, per 1K chars) | Works on `/text-to-speech/*/with-timestamps` | Status |
|---|---|---|---|---|---|---|
| `eleven_v4` | 90+ | yes | 100,000 (models page) / 10,000 (elsewhere, conflicting) | $0.08 | **unverified.** The changelog says to use it via the **Text to Dialogue** API; a help-center page says Create/Stream speech. | newest (2026-09-28) |
| `eleven_v4_turbo` | 90+ | yes | n/a | $0.04 | **unverified** (Text to Dialogue WebSocket) | newest, ~100 ms |
| `eleven_v3` | 70+ | yes | 5,000 | $0.08 | yes (**unverified** for v3 specifically; endpoint is model-agnostic) | "previous generation" |
| **`eleven_multilingual_v2`** | 29 | **yes** | 10,000 | $0.08 (1 credit/char) | **yes** (endpoint default model) | stable, long-form narration |
| **`eleven_flash_v2_5`** | 32 | **yes** | 40,000 | $0.04 (0.5 credit/char on paid plans) | yes | recommended low-cost/low-latency. Text normalization is **off by default**, so send `apply_text_normalization:"on"`. |
| `eleven_turbo_v2_5` | 32 | yes | — | $0.04 | yes | **deprecated** in favour of Flash v2.5 |

**Plans** ([pricing/api](https://elevenlabs.io/pricing/api), Dec 2026):

| Plan | Price | v4/multilingual chars | Flash chars |
|---|---|---:|---:|
| Free | $0 | 10k | 20k |
| Starter | $6 | 75k | 150k |
| Creator | $22 | 275k | 550k |
| Pro | $99 | 1.238M | 2.475M |
| Scale | $299 | 3.738M | 7.475M |
| Business | $990 | 12.375M | 24.75M |

- **Free tier: Voice Library voices cannot be used via the API.** Only premade and the user's own voices work. Filter the voice list accordingly when `tier == "free"`.
- **Concurrency** ([help](https://elevenlabs.io/docs/help-center/technical/how-many-text-to-speech-requests-can-i-make-and-can-i-increase-it)):

  | Model family | Free | Starter | Creator | Pro | Scale / Business |
  |---|---:|---:|---:|---:|---:|
  | Non-Flash | 2 | 3 | 5 | 10 | 15 |
  | Flash/Turbo | 4 | 6 | 10 | 20 | n/a |

  Limits apply per model family. Prefetch at most 1–2 chunks ahead.

### 4.3 Errors ([docs](https://elevenlabs.io/docs/developers/resources/errors))

**Shape:**

```json
{"detail":{"type":"…","code":"…","message":"…","status":"<legacy>","request_id":"…","param":"…"}}
```

Key on `detail.code`, falling back to `detail.status` (the older responses used `status`, for example `"invalid_api_key"` / `"quota_exceeded"`). 422 validation errors use FastAPI's `detail:[{loc,msg,type}]` instead. Handle **both** shapes.

| HTTP | codes | App action |
|---|---|---|
| 401 | `invalid_api_key`, `missing_api_key`, `unauthorized` (legacy `quota_exceeded` was also 401) | Prompt for a new key |
| 402 | `insufficient_credits` | Show "out of credits" and offer to fall back to a local voice |
| 403 | `voice_access_denied`, `model_access_denied`, `subscription_required`, `insufficient_permissions` | Explain the tier or permission problem |
| 404 | `voice_not_found`, `model_not_found` | Re-sync voices |
| 429 | `concurrent_limit_exceeded` (legacy `too_many_concurrent_requests`), `rate_limit_exceeded`, `system_busy` | Exponential backoff |
| 400 | `text_too_long`, `invalid_output_format`, `unsupported_model`, … | — |
| 5xx | `internal_error`, `service_unavailable`, `maintenance` | Retry, then fall back |

### 4.4 Keys, BYOK and terms (historical: BYOK was removed, see §7)

- The [ElevenAPI Terms](https://elevenlabs.io/elevenapi-terms) (updated 2026-12-08, §2.1) say: "You shall not share credentials outside your organization… expose them in third-party-accessible clients or artifacts", and "use API keys only in environments you control." §2.2 attributes activity to the account whose credential is used. The [Authentication docs](https://elevenlabs.io/docs/api-reference/authentication) say: do not "expose it in any client-side code (browsers, apps)."
- **Never ship our own key in the app.** For a **user-supplied key** stored only on that user's device (Keychain / Android Keystore via `flutter_secure_storage`), the user is the account holder using the key on a device they control. No clause addresses BYOK explicitly, so this is **not explicitly permitted or forbidden (gray area)**. In practice BYOK consumer apps exist.
- **Mitigations:**
  - Tell users to create a **dedicated key** with endpoint restrictions (Text to Speech plus Voices read and User read) and a **custom credit limit** ([API keys docs](https://elevenlabs.io/docs/overview/administration/workspaces/api-keys)).
  - Never log the key, never sync it to our backend, and offer a "Remove key" option.
- **Single-use tokens:** `POST /v1/single-use-token/{token_type}` with `token_type` ∈ `realtime_scribe`, `batch_scribe`, `tts_websocket`. Tokens expire after 15 minutes and are consumed on use ([docs](https://elevenlabs.io/docs/api-reference/tokens/create)). They only cover the **TTS WebSocket**, not the REST with-timestamps endpoint, and minting them requires a server that holds the key. They are only relevant if we ever sell ElevenLabs access through our own account, in which case a backend proxy is required anyway.

---

## 5. Recommendations

### 5.1 Free vs Pro

| Tier | Voices | Why |
|---|---|---|
| **Free** | All system voices: Apple default/enhanced/premium, Personal Voice, and Android Google local and network voices. Existing small Piper voices (EN, plus TR `fahrettin` / `fettah`). | The OS provides them at zero marginal cost, and Turkish is covered on both platforms. Gating OS voices feels hostile and adds no value. Personal Voice is the user's own voice, so keep it free and offer it as a delight feature. |
| **Pro** | "Advanced" local models (Supertonic 3, Kokoro), ElevenLabs voices ("Studio Voices" in the UI) hosted by us with a monthly allowance, plus offline pre-rendering / export if offered. | Large downloads, noticeably better prosody, and real engineering and support cost. Cloud voices cost us per character, hence the allowance (§7). |
| **Remove / never sell** | Piper `tr_TR-dfki` | CC BY-NC-SA 4.0 dataset, so non-commercial. |

Show a one-time tip explaining how to download Apple enhanced/premium voices (Settings > Accessibility > Spoken Content > Voices), with an `openSettingsURLString` fallback. Do not use `App-Prefs:`.

### 5.2 Advanced local models to ship (Pro)

**1. Supertonic 3 (primary: the only open model with English and Turkish in one file)**

| | |
|---|---|
| URL | `https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2` |
| Size | 128,774,318 B (122.8 MiB) archive; ~145 MB unpacked |
| Languages | 31, including en and tr; pass `extra.lang` per call |
| Speakers | 10 |
| Sample rate | 24 kHz |
| Licence | Weights OpenRAIL-M (commercial OK, with use restrictions to pass through); code MIT; no espeak-ng needed |
| Risk | Upstream discontinued and repo archived (Sept 2026). Mirror the archive to our own CDN and pin its SHA-256. |

**2. Kokoro v1.0 int8 (English quality pick)**

| | |
|---|---|
| URL | `https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_0.tar.bz2` |
| Size | 132,353,410 B (126.2 MiB) archive; ~190 MB unpacked (~173 MB after pruning the zh files) |
| Speakers | 54 |
| Languages | en-US, en-GB, zh via sherpa; es, fr, hi, it, ja, pt via espeak (**unverified** in sherpa) |
| Turkish | **No** |
| Licence | Apache-2.0 weights; espeak-ng GPL caveat applies (as for the existing Piper voices) |

Prefer it over v1.1 (103 speakers, zh-centric, 140.2 MiB) for an English and Turkish audience.

If the size budget matters more, use `kitten-nano-en-v0_8-int8.tar.bz2` instead (31,220,690 B / 29.8 MiB, 8 voices, Apache-2.0, en only) as a "Lite Advanced" English option.

**Word highlighting:** sherpa-onnx returns no word timings for these models. Highlight per synthesized sentence, or estimate word times proportionally to character count within each sentence.

### 5.3 ElevenLabs default

- **Default model: `eleven_multilingual_v2`** with `POST /v1/text-to-speech/{voice_id}/with-timestamps?output_format=mp3_44100_128`. It supports Turkish and English, character-level `alignment` timestamps, `previous_text` / `next_text` continuity, and up to 10k characters per request. It is the endpoint's documented default and the most stable choice for long-form narration. Send chunks of one or two paragraphs (about 500–1,500 characters) with `previous_text` / `next_text` (or `previous_request_ids`).
- **"Economy" option: `eleven_flash_v2_5`.** It costs half as much per character, supports Turkish, supports `language_code:"tr"`, and allows 40k characters per request. Set `apply_text_normalization:"on"`.
- **`eleven_v4`:** best quality, but whether it works on the TTS with-timestamps endpoint is **unverified**; ElevenLabs steers it toward Text to Dialogue. Expose it as an opt-in once a live test confirms that it returns `alignment`.
- **Key check:** validate the key with `GET /v1/user/subscription` and show `character_limit - character_count` remaining.

---

## 6. What shipped (implementation notes, Dec 2026)

- **Advanced (Pro):** Supertonic 3 int8 (4 curated speakers, EN + TR, 31 languages) and Kokoro v1.0 int8 (6 curated English speakers, US + GB), both through the existing sherpa-onnx isolate (`sherpa_onnx` 1.13.4 already supports both families; no package upgrade). Downloads are resumable (HTTP `Range`), verified against the exact archive size and the bzip2 magic, extracted off the UI isolate; Kokoro's Chinese front end (`dict/`, `lexicon-zh.txt`, `*.fst`) is pruned after unpacking.
- **Speaker mapping, verified locally** by rendering every speaker and measuring median F0: Supertonic 3 `sid` 0–4 are female (F0 157–200 Hz), 5–9 male (86–131 Hz). Kokoro v1.0 speakers are alphabetical (af_bella 2, af_heart 3, am_michael 16, am_onyx 17, bf_emma 21, bm_george 26 all matched their expected pitch range).
- **Sample rates:** Supertonic 3 outputs 44.1 kHz (not 24 kHz as the model card suggests); Kokoro 24 kHz.
- **Speed, measured on an M1 under heavy load (load average ~27 on 8 cores, so pessimistic):** Supertonic 3 (5 steps, 2 threads) RTF 0.6–1.2; Kokoro int8 (2 threads) RTF 1.8–4. Unloaded numbers will be several times better, but Kokoro int8 is the one to benchmark on a real iPhone 15 before marketing it: if its RTF is not comfortably below 1 the reader will hear gaps between sentences. The engine exposes `SpeechPrefetch.prefetch(nextSentence)` so the narrator can synthesize one sentence ahead.
- **Preview clips** for every Advanced voice are rendered from the models themselves (`assets/voice_samples/advanced/<voice>_<en|tr>.wav`, 22.05 kHz, ~1.3 MB total).
- **ElevenLabs:** `POST /v1/text-to-speech/{voice}/stream/with-timestamps?output_format=pcm_24000` (raw PCM streams straight into SoLoud with no decoder, and 24 kHz PCM is allowed on every plan), default model `eleven_multilingual_v2`, optional `eleven_flash_v2_5`. Synthesis always runs at natural speed and the reading rate is applied at playback (pitch-compensated), so cached sentences stay valid at any rate. Cache: 200 MB LRU in the OS cache dir.

---

## 7. Hosted cloud voices: the proxy model (Dec 2026)

Product decision: ElevenLabs voices are no longer bring-your-own-key. Ka-Chaow provides them as a Pro feature and pays ElevenLabs per character. **Our ElevenLabs key never ships in the app** (ElevenAPI Terms §2.1, §4.4 above): it lives in Google Secret Manager and is only used by our proxy.

In the UI these voices are called **Studio Voices** (TR: **Stüdyo Sesler**); "ElevenLabs" appears only in code, docs and the server.

### 7.1 Architecture

```
app ──(X-RC-App-User-Id, optional X-Firebase-AppCheck)──▶ Cloud Functions v2 (server/tts-proxy)
                                                            ├─ RevenueCat REST v1  GET /v1/subscribers/{id}  (secret key; `pro` entitlement)
                                                            ├─ Firestore ttsUsage/{id}  (monthly chars + per-minute window, in a transaction)
                                                            └─ ElevenLabs POST /v1/text-to-speech/{voice}/stream/with-timestamps?output_format=pcm_24000
```

| Endpoint | Auth | Returns |
|---|---|---|
| `GET /voices` | none (it's a menu) | `{voices:[{voice_id,name,category,preview_url,labels}], models, defaultModel}`; curated by `CURATED_VOICE_IDS`, cached 6 h per instance, `Cache-Control: public, max-age=3600` |
| `POST /tts` | Pro | `{voiceId, text, modelId?, rate?, previousText?, nextText?, languageCode?}` → NDJSON stream of `{audio_base64, alignment}` (24 kHz 16-bit PCM), the same shape the app parsed from ElevenLabs before, so the player, alignment and cache code are unchanged |
| `GET /quota` | Pro | `{limit, used, remaining, resetsAt, maxCharsPerRequest}` |

Every `/tts` and `/quota` response carries `X-Quota-Limit`, `X-Quota-Used`, `X-Quota-Remaining`, `X-Quota-Resets-At`. Errors are `{"error":{"code",…}}`: `not_pro` (402), `quota_exceeded` (429, with `resetsAt`), `rate_limited` (429, `Retry-After`), `text_too_long` (413), `voice_not_found` (404), `missing_app_user_id` / `app_check_failed` (401), `entitlement_unavailable` / `upstream_busy` / `service_unavailable` (503), `upstream_error` (502).

### 7.2 Limits (Firebase params, `server/tts-proxy/.env`)

| Param | Default | Notes |
|---|---|---|
| `MONTHLY_CHAR_QUOTA` | 250,000 | per RevenueCat customer per calendar month (UTC); resets on the 1st |
| `MAX_CHARS_PER_REQUEST` | 2,500 | one sentence per request; longer run-on "sentences" are narrated on-device |
| `REQUESTS_PER_MINUTE` | 30 | per customer (prefetch makes ~1 request per sentence) |
| `APP_CHECK_ENFORCE` | false | verify App Check tokens when sent; require them when true |
| `CURATED_VOICE_IDS` | 12 premade voices | empty = every premade voice in the account |
| `RC_ENTITLEMENT_ID` | `pro` | |

Entitlement answers are cached per instance: active for 10 minutes (never past the expiry), inactive for 60 s (so a new purchase gets in fast), and a recent active answer keeps serving for up to an hour if RevenueCat is down. Characters are reserved before calling ElevenLabs and refunded if ElevenLabs fails before streaming. `previous_text` / `next_text` are forwarded (≤1,000 chars each) and not counted.

### 7.3 Cost

At the API prices in docs/premium.html (≈ $0.08 per 1k characters for `eleven_multilingual_v2`, ≈ $0.04 for Flash), a user who uses the full default allowance costs **≈ $20/month (multilingual) or ≈ $10/month (Flash)**, against a Pro price of a few dollars a month. The allowance counts characters regardless of model, so a model-weighted quota or a Flash default would halve the worst case. Most listeners will use a fraction of it (250k characters ≈ half a novel), but measure real usage (Firestore `ttsUsage`) before keeping the default, and consider a lower allowance or a separate "voice hours" add-on. `maxInstances: 10` caps concurrency (and runaway cost) on the function side; also set a usage limit on the ElevenLabs workspace.

### 7.4 App behaviour

- The voice picker lists Studio Voices for everyone (previews are ElevenLabs' public CDN clips, free); choosing one goes through `ProPaywall.ensure(…, ProFeature.elevenLabsVoices)`. Pro users see "Monthly allowance: X of Y characters left · renews <date>" (from `/quota` and the `X-Quota-*` headers).
- `ElevenLabsSpeechEngine` keeps `LiveRateControl` (rate applied at playback) and `SpeechPrefetch`; the narrator now prefetches two sentences ahead.
- Fallbacks never stop narration: `not_pro` → device voice plus a "Get Pro" action; `quota_exceeded` → friendly message with the reset date and device voice until that date (no requests in between); offline / 5xx / busy → device voice, retry after 30 s–10 min; a stream that breaks mid-sentence re-speaks that sentence on the device voice. The reader shows a one-time toast for lasting fallbacks.
- Base URL: `--dart-define=TTS_PROXY_URL=…` (default `https://us-central1-kachaow-reader.cloudfunctions.net`).
- Migration: the old BYOK key (`elevenlabs_api_key` in the keychain) is deleted once on first launch after upgrade.
- Identity caveat: the RevenueCat app user id is not a secret. Anyone who learns a Pro user's id could spend that user's allowance (never more). App Check (`APP_CHECK_ENFORCE=true` once the app sends tokens) closes this; it needs `firebase_core` + `firebase_app_check` and the Firebase app config files, which were left out until the Firebase project exists.
