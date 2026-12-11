# Ka-Chaow API (self-hosted Convex)

The Ka-Chaow backend, on a self-hosted [Convex](https://convex.dev)
deployment at `https://kachaow-api.walhallaa.com`. Today it carries
**Studio Voices**: an ElevenLabs text-to-speech proxy that lets Pro users
narrate with cloud voices without any ElevenLabs key in the app. It replaces
the Firebase Functions proxy in `../tts-proxy` (same HTTP contract, new
paths). Cloud sync and social will live here too.

## Layout

```
convex/
  http.ts                 HTTP router (all public routes under /v1/)
  schema.ts               tables, grouped by feature
  tts/routes.ts           Studio Voices HTTP actions: env, deps, streaming
  tts/usage.ts            internal mutations/query: reserve, refund, snapshot
  tts/entitlementCache.ts internal: RevenueCat answer cache table
  lib/tts/                pure, framework-free logic (unit-tested)
    handlers.ts           request handling + error contract
    quota.ts              monthly character quota + per-minute rate limit
    entitlement.ts        RevenueCat Pro check with a pluggable cache
    elevenlabs.ts         upstream request, curated voice catalog
    types.ts
  _generated/             written by `convex deploy` / `convex codegen`
test/                     vitest (all HTTP mocked; no network, no secrets)
```

New features go in their own `convex/<feature>/` and `convex/lib/<feature>/`
folders, with tables in their own section of `schema.ts`.

## Endpoints

The Cloudflare tunnel forwards only `^/(v1/.*|\.well-known/.*)$` to the
HTTP-actions origin, so every route is under `/v1/`. The app's proxy base
URL is `https://kachaow-api.walhallaa.com/v1` (it appends `/voices`, `/tts`,
`/quota`).

| Route | Method | Auth | What |
|---|---|---|---|
| `/v1/voices` | GET | none | `{voices, models, defaultModel}`, curated list (cached) |
| `/v1/tts` | POST | Pro | `{voiceId, text, modelId?, rate?, previousText?, nextText?, languageCode?}` → NDJSON stream of `{audio_base64, alignment}` chunks (24 kHz 16-bit mono PCM, ElevenLabs `stream/with-timestamps`, passed through as it arrives) |
| `/v1/quota` | GET | Pro | `{limit, used, remaining, resetsAt, maxCharsPerRequest}` |

Headers: `X-RC-App-User-Id: <Purchases.appUserID>` (required for `tts` and
`quota`). Responses of `tts`/`quota` carry `X-Quota-Limit`, `X-Quota-Used`,
`X-Quota-Remaining`, `X-Quota-Resets-At`. Errors are
`{"error": {"code": "...", "message": "..."}}`:

| Status | code | Meaning |
|---|---|---|
| 400 | `invalid_request` | missing voiceId/text, unsupported model, bad JSON |
| 401 | `missing_app_user_id` | no/invalid customer id |
| 402 | `not_pro` | no active `pro` entitlement |
| 404 | `voice_not_found` | voice not in the curated list |
| 405 | `method_not_allowed` | wrong method (`Allow` header) |
| 413 | `text_too_long` | over `MAX_CHARS_PER_REQUEST` |
| 429 | `quota_exceeded` | monthly allowance used (`resetsAt`, `remaining` in body) |
| 429 | `rate_limited` | over `REQUESTS_PER_MINUTE` (`Retry-After`) |
| 502/503 | `upstream_error`, `upstream_busy`, `service_unavailable`, `entitlement_unavailable` | ElevenLabs / RevenueCat trouble (characters are refunded) |
| 500 | `internal` | unexpected |

`entitlement_unavailable` (503, `Retry-After: 30`) is also what `tts` and
`quota` answer while `REVENUECAT_SECRET_KEY` is unset; `voices` keeps working.

Differences from the Firebase version: no Firebase App Check
(`X-Firebase-AppCheck` is ignored; there is no `app_check_failed`), and the
RevenueCat answer cache is a table (`entitlementCache`) instead of instance
memory.

## Environment variables

All configuration is Convex deployment env vars (not files):

| Name | Secret | Default | |
|---|---|---|---|
| `ELEVENLABS_API_KEY` | yes | – | company key restricted to *Text to Speech* + *Voices (read)*, with a monthly credit limit |
| `REVENUECAT_SECRET_KEY` | yes | – | RevenueCat **secret** v1 key (`sk_…`), Project settings → API keys |
| `MONTHLY_CHAR_QUOTA` | | 50000 | characters per customer per calendar month (UTC) |
| `MAX_CHARS_PER_REQUEST` | | 2500 | longest text per `tts` call |
| `REQUESTS_PER_MINUTE` | | 30 | per customer |
| `RC_ENTITLEMENT_ID` | | pro | |
| `CURATED_VOICE_IDS` | | (built-in list) | comma-separated ElevenLabs voice ids, display order; unset uses `DEFAULT_CURATED_VOICE_IDS` in `lib/tts/elevenlabs.ts`. Missing ids are skipped and logged as a warning |
| `TTS_TEST_BYPASS_TOKEN` | yes | unset | operator smoke tests only, see below; keep unset |

The CLI talks to the self-hosted backend through two env vars; never put
the admin key in a file in the repo:

```sh
cd server/convex
export CONVEX_SELF_HOSTED_URL=https://kachaow-api.walhallaa.com
export CONVEX_SELF_HOSTED_ADMIN_KEY="$(security find-generic-password -s kachaow.convex.admin_key -w)"

npx convex env list
npx convex env set MONTHLY_CHAR_QUOTA 50000
# Secrets straight from the Keychain, never echoed:
npx convex env set ELEVENLABS_API_KEY "$(security find-generic-password -s kachaow.elevenlabs.api_key -w)"
npx convex env set REVENUECAT_SECRET_KEY "$(security find-generic-password -s kachaow.revenuecat.secret_key -w)"
```

Env changes apply to the next request; no redeploy needed. (`env list`
prints values, secrets included: don't paste its output anywhere.)

## Deploy

```sh
cd server/convex
npm ci
npm test
# with the two CONVEX_SELF_HOSTED_* vars exported as above:
npx convex deploy
```

`convex deploy` regenerates `convex/_generated` (committed), typechecks, and
pushes functions, schema and indexes.

## Smoke test

```sh
B=https://kachaow-api.walhallaa.com
curl $B/v1/voices
curl -H 'X-RC-App-User-Id: <a Pro customer id>' $B/v1/quota
curl -N -X POST -H 'Content-Type: application/json' \
     -H 'X-RC-App-User-Id: <a Pro customer id>' \
     -d '{"voiceId":"JBFqnCBsd6RMkjVDRZzb","text":"Merhaba, bu bir deneme."}' \
     $B/v1/tts
```

To test `tts` without a Pro customer, temporarily set a long random
`TTS_TEST_BYPASS_TOKEN` (≥ 16 chars, keep it in a shell variable only) and
send it as `X-Test-Bypass: <token>`; the Pro check is skipped, quota still
applies. Remove it right after:
`npx convex env remove TTS_TEST_BYPASS_TOKEN`. Unset, the header is ignored.

Note: RevenueCat's v1 `GET /v1/subscribers/{id}` creates the customer when
it doesn't exist. Real app user ids already exist (the SDK creates them), but
smoke tests with made-up ids leave customers behind: delete them with
`DELETE /v1/subscribers/{id}`. A RevenueCat v2 key (read-only
`GET /v2/projects/{project}/customers/{id}`) would avoid that; the code uses
v1 today.

## Storage

- `ttsUsage` (by `appUserId`): `{period: "YYYY-MM", chars, windowStart,
  windowCount, updatedAt}`. `reserve` is one serializable mutation
  (check-and-increment), so parallel prefetches can't overspend; failed
  syntheses are refunded.
- `entitlementCache` (by `appUserId`): `{active, expiresAt, checkedAt}`.
  Active answers are trusted 10 min (never past expiry), inactive ones 60 s,
  and a recent active answer serves for up to 1 h while RevenueCat is down.

Neither table is reachable from clients: all functions are internal.

## Cost notes

ElevenLabs bills per character (≈ $0.08 per 1k on `eleven_multilingual_v2`,
≈ $0.04 on Flash). A customer using the whole default allowance costs about
$20/month (multilingual) or $10/month (Flash). Tune `MONTHLY_CHAR_QUOTA`.
