# Ask AI: modes, plan limits and provider

Status: proposal, 2026-12-11. Quick mode is built (1.0.32). Smart and Deep
modes and the provider comparison are next.

## What Ask is

Readers ask questions about the book they're reading. Ask is spoiler-safe:
the model only ever gets text up to the reader's position (the last word on
the visible page in Read mode, the spoken word in Listen mode), plus recaps of
chapters that end before it.

In-app copy never names an AI vendor or model. Users see modes, not models.

## Modes

| Mode | What runs it | Cost to us per question | Best for |
|---|---|---|---|
| Quick | The phone's own model: Apple Foundation Models (iOS 26+), Gemini Nano (Android), Apple Private Cloud Compute (iOS 27, once Apple grants the entitlement) | $0 | Who is this character? What just happened? |
| Smart | Cloud, a fast model reading the whole book up to the reader's position | ~$0.002–0.01 | Long books, phones without on-device AI |
| Deep | Cloud, a stronger model | ~$0.05–0.20 | Themes, essay help, comparing chapters |

The costs assume 20k–100k tokens of book text per question at Claude list
prices: Haiku 5.5 is $0.10 / $0.50 and Sonnet 5.5 is $2 / $10 per million
input / output tokens (prompts up to 100K tokens). Follow-up questions on the
same book cost less because the book text is cached.

## Limits per plan

| | Free | Pro | Ultra |
|---|---|---|---|
| Quick | 5 a day | Unlimited (fair use) | Unlimited |
| Smart | None | 100 a month | 1,000 a month |
| Deep | None | None | 2 Studio Voices credits per question |

- **Quick:** costs us nothing, so it can be generous for everyone.
- **Smart:** 100 questions cost us about $1, which makes it a selling point for
  Pro, especially on Android phones without on-device AI.
- **Deep:** draws on the same credits as Studio Voices (1 credit = 1 Standard
  minute, about $0.04), so Ultra's worst case stays fixed at about $12 a month
  (300 credits) however someone splits listening and asking.
- **Before a Deep question:** the app shows "2 credits" and the remaining
  balance.
- **Limits are server env vars**, tuned without an app update. Today only
  `ULTRA_MONTHLY_ASKS` (300) exists; Smart and Deep would add their own.
- **Counting:** questions are counted per purchase (the same purchase key as
  Studio Voices), not per device.

## Provider

**Recommendation:** Claude for the cloud modes, Haiku 5.5 for Smart and
Sonnet 5.5 for Deep, pending the comparison below.

### Why Claude

- **Already built:** `POST /v1/ask` streams from `claude-haiku-5-5`, with 15
  server tests.
- **Cheap Smart tier:** Smart costs a fraction of a cent per question.
- **Whole book so far:** the 1M-token context fits even long novels, so the
  book never has to be cut down.
- **Literary reading:** close reading, themes and essay help suit the Deep mode.
- **No training on API data by default:** a simple line for the privacy page.

The recommendation comes from Claude (the assistant writing this doc), so
verify it with the comparison below rather than trusting it.

### Where the others could win

- **Gemini:** the cheapest Flash tiers and strong multilingual quality. We
  already use Gemini Nano on Android for Quick.
- **ChatGPT:** brand recognition, which doesn't help us because the app never
  names vendors.
- **Prices:** Gemini and OpenAI prices haven't been checked yet. Fill them in
  when the comparison runs.

### Not locked in

The app only calls our server (`/v1/ask`), never a provider directly. Changing
providers is a server change with no app update, and Smart and Deep can use
different providers.

## Provider comparison (to run)

The test set:
- 30 questions, half English and half Turkish.
- Two or three books from the library.
- Each question asked at a fixed reading position.

Candidates:
- Claude Haiku 5.5
- Gemini Flash (current cheapest strong tier)
- A small OpenAI model

Scored per answer:

| Criterion | How |
|---|---|
| Answer quality | 1–5, judged blind (provider hidden) |
| Spoiler leaks | Any mention of events after the position counts as a fail |
| Turkish fluency | Native word order, no translated feel, no devrik cümle |
| Speed | Time to first word and total time |
| Cost | Measured tokens × list price |

Turkish fluency weighs most: a model that sounds translated undercuts the
native-Turkish copy everywhere else in the app.

Keys needed in macOS Keychain (never committed or bundled):

- `kachaow.anthropic.api_key`: also needed by the server for cloud Ask
- `kachaow.gemini.api_key`
- `kachaow.openai.api_key`

## Open items

- **Private Cloud Compute:** request Apple's managed entitlement
  `com.apple.developer.private-cloud-compute`. Once granted, add it to
  `Runner.entitlements` and set Info.plist `KCPrivateCloudCompute` to true.
- **Cloud Ask:** set `ANTHROPIC_API_KEY` on the Convex server; until then
  `/v1/ask` answers 503 and the app hides the cloud option.
- **Smart and Deep:** build both modes, with a mode field on `/v1/ask`,
  separate Smart and Deep counters, a mode switch in the Ask sheet, and paywall
  rows.
- **Test on real devices:** iOS 26 and 27, and an Android phone with Gemini
  Nano.
