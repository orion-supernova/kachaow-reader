# Ka-Chaow API (self-hosted Convex)

The Ka-Chaow backend, on a self-hosted [Convex](https://convex.dev)
deployment at `https://kachaow-api.walhallaa.com`. Today it carries
**Studio Voices**: an ElevenLabs text-to-speech proxy that lets Pro users
narrate with cloud voices without any ElevenLabs key in the app. It replaces
the Firebase Functions proxy in `../tts-proxy` (same HTTP contract, new
paths). It also carries **accounts and friends** (Convex Auth, usernames,
friend requests, friend activity); cloud sync will live here too.

## Layout

```
convex/
  http.ts                 HTTP router (all public routes under /v1/)
  schema.ts               tables, grouped by feature
  tts/routes.ts           Studio Voices HTTP actions: env, deps, streaming
  tts/usage.ts            internal mutations/query: reserve, refund, snapshot
  tts/entitlementCache.ts internal: RevenueCat answer cache table
  tts/devices.ts          internal: device rows (touch, list, remove)
  tts/alerts.ts           internal: alert de-dup + send
  lib/tts/                pure, framework-free logic (unit-tested)
    handlers.ts           request handling + error contract
    quota.ts              monthly credit allowance (per purchase) + per-minute rate limit
    tiers.ts              Standard / Premium tiers: model, credit weight, minutes
    devices.ts            soft device limit (rules), device hashes
    alerts.ts             abuse alert rules and the ntfy POST
    entitlement.ts        RevenueCat Pro check (plan + purchase key) with a pluggable cache
    elevenlabs.ts         upstream request, curated voice catalog
    types.ts
  auth.ts, auth.config.ts Convex Auth: native Sign in with Apple / Google
  social/                 accounts & friends (public functions, auth-checked)
    profile.ts            me, username check/claim/suggest, setup, privacy, RC link
    friends.ts            find by handle, invites, requests, mute, block, report, list
    activity.ts           heartbeat upsert, end, clear, friends' feed
    account.ts            link a 2nd provider, delete account (batched cascade)
    http.ts               /v1/add/<code> invite page, Android Apple callback
    helpers.ts            auth helpers, error codes, rate limits, caps
  lib/social/             pure logic (unit-tested)
    username.ts           normalization (Turkish I), shape rules, word lists, suggestions
    wordlists.ts          reserved names + EN/TR profanity
    idTokens.ts           Apple / Google ID-token verification, Apple revocation
  clubs/                  book clubs (public functions, membership-checked)
    clubs.ts              mine, preview, create, join, leave, rename, setBook,
                          resetInvite, roles, remove, delete, progress
    posts.ts              page (spoiler filter runs here), create, remove,
                          markRead, report
    http.ts               /v1/club/<code> invite page (rate-limited per IP)
    shared.ts             caps, membership checks, ownership hand-over, purge
  lib/clubs/              pure logic (unit-tested)
    spoilers.ts           positions, visible limit, reply position, ahead groups
    text.ts               name / post / book text rules
  maintenance.ts          nightly retention sweep (crons.ts)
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
| `/v1/tts` | POST | Pro | `{voiceId, text, tier?: "standard"\|"premium", rate?, previousText?, nextText?, languageCode?}` → NDJSON stream of `{audio_base64, alignment}` chunks (24 kHz 16-bit mono PCM, ElevenLabs `stream/with-timestamps`, passed through as it arrives). A legacy `modelId` is ignored (Standard). |
| `/v1/quota` | GET | Pro | `{plan, unit: "credits", limit, used, remaining, resetsAt, periodStart, maxCharsPerRequest, charsPerMinute, defaultTier, tiers: [{id, weight, minutesLeft, minutesTotal}]}` |
| `/v1/devices` | GET | Pro | `{devices: [{id, name, lastSeenAt, current}], max, activeWindowDays}` (works for a refused device too) |
| `/v1/devices/remove` | POST | Pro + active device | `{id}` → `{devices, max}` |
| `/v1/ask` | GET | none | `{available: true}`, or 503 `ask_unavailable` when `ANTHROPIC_API_KEY` is unset (the app then hides the cloud option) |
| `/v1/ask` | POST | Pro for now (Ultra planned, see `lib/ask/handlers.ts`) | `{question, context, book: {title, author?}, history?: [{role, text}]}` → NDJSON stream of `{"type":"text","text"}` lines, then `{"type":"done"}` or `{"type":"error","code"}`. Ask's cloud fallback (`claude-haiku-5-5`); `context` is the spoiler-safe book text the app built |
| `/v1/report` | POST | none (rate-limited per device) | "Report an issue": `{reportId, deviceId, description, meta?, logs?, screenshots?: [base64]}` → `{ok, id}`. See *Issue reports* below |

Headers: `X-RC-App-User-Id: <Purchases.appUserID>` (required for `tts`,
`quota`, `devices`), `X-Device-Id: <random install id>` and
`X-Device-Name: <model>` (device limit; required only when
`REQUIRE_DEVICE_ID` is on). Responses of `tts`/`quota` carry `X-Quota-Limit`,
`X-Quota-Used`, `X-Quota-Remaining`, `X-Quota-Resets-At` (credits); `tts`
also `X-Tts-Tier` and `X-Tts-Credits`. Errors are
`{"error": {"code": "...", "message": "..."}}`:

| Status | code | Meaning |
|---|---|---|
| 400 | `invalid_request` | missing voiceId/text, unknown tier, bad JSON |
| 400 | `missing_device_id` | no `X-Device-Id` while `REQUIRE_DEVICE_ID` is on |
| 403 | `device_removed` | this device was removed from the purchase (`retryAt`) |
| 403 | `device_not_allowed` | remove asked by a device that isn't active on the purchase |
| 404 | `device_not_found` | no such device |
| 409 | `device_limit` | `MAX_PRO_DEVICES` devices already active (`devices`, `max` in body) |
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

## Accounts and friends

Design: `docs/next-steps.html#accounts` and `#schema`. The app calls the
public functions over Convex's HTTP API (`POST /api/query|mutation|action`,
`Authorization: Bearer <jwt>`); there are no extra HTTP routes besides the
invite page.

- **Sign-in**: the app gets an ID token from the platform sheet and calls
  `auth:signIn {provider: "apple"|"google", params: {idToken, nonce?, name?}}`.
  The token is verified (signature, issuer, audience, expiry, nonce) and the
  account keyed on `sub`. No email is stored. Sessions last up to a year
  (90 days idle); JWTs an hour, renewed with `auth:signIn {refreshToken}`.
  A second provider is linked with `social/account:linkProvider`.
- **Usernames**: `usernames` table with a unique normalized key; the claim
  is one mutation; availability (`social/profile:checkUsername`) is a
  mutation only so it can record its rate limit (40/min and 600/day per
  account, 40/min per device id) and answers available / yours / taken /
  invalid+reason. Changes once per 30 days; the old name is held 30 days
  for its owner; deleted accounts' names are held 30 days, then freed.
- **Friends**: pair rows (`userA < userB`), pending → accepted, cap 200,
  50 pending outgoing, 30 requests/day, pending expire after 30 days.
  Blocks hide you completely (lookups answer "not found").
- **Activity**: one row per user, upserted by a heartbeat every ~2 min
  (beats closer than 45 s don't write). Only accepted, unmuted friends
  see it, never strangers; gone 24 h after the last beat.
  `shareActivity` defaults to on and is set explicitly at profile setup.
- **Delete account**: `social/account:deleteAccount {appleAuthorizationCode?}`
  revokes the Apple grant (when the SIWA_* vars are set), marks the user
  deleted at once, then a scheduled batch mutation removes sessions, refresh
  tokens, friendships, blocks, activity and auth accounts, anonymizes
  reports, and finally the user row.

Errors are `ConvexError({code})`: `not_signed_in`, `account_deleted`,
`age_not_confirmed`, `invalid_username` (+`reason`), `username_taken`,
`username_cooldown` (+`retryAt`), `not_found`, `not_allowed`, `friend_limit`,
`their_friend_limit`, `rate_limited` (+`retryAfterMs`), `invalid_argument`,
`not_configured`, `invalid_token`, `already_linked`.

## Environment variables

All configuration is Convex deployment env vars (not files):

| Name | Secret | Default | |
|---|---|---|---|
| `ANTHROPIC_API_KEY` | no | – | Ask's cloud fallback (`/v1/ask`); unset turns it off (503) |
| `ELEVENLABS_API_KEY` | yes | – | company key restricted to *Text to Speech* + *Voices (read)*, with a monthly credit limit |
| `REVENUECAT_SECRET_KEY` | yes | – | RevenueCat **secret** v1 key (`sk_…`), Project settings → API keys (fallback when v2 isn't set) |
| `REVENUECAT_V2_SECRET_KEY` | yes | – | v2 secret key (read-only: customer_information subscriptions / purchases / entitlements read). Needed for per-purchase allowances of subscriptions |
| `REVENUECAT_PROJECT_ID` | | – | `projc61eea3b` |
| `REVENUECAT_PRO_ENTITLEMENT_INTERNAL_ID` | | – | the `pro` entitlement's internal id (`entl…`) |
| `RC_ULTRA_ENTITLEMENT_INTERNAL_ID` | | unset | the `ultra` entitlement's internal id (`entl…`); unset = no Ultra, everyone is Pro |
| `RC_ULTRA_ENTITLEMENT_ID` | | unset | v1 only: the `ultra` lookup key |
| `RC_LIFETIME_PRODUCT_IDS` | | kachaow_pro_lifetime | v1 only: which products are lifetime |
| `PRO_MONTHLY_CREDITS` | | 30 | Studio Voices credits per purchase per calendar month (UTC) for Pro (monthly, yearly, lifetime). 1 credit = 1 Standard minute = 900 characters |
| `ULTRA_MONTHLY_CREDITS` | | 300 | the same for Ultra |
| `ULTRA_MONTHLY_ASKS` | | 300 | cloud Ask questions per month for Ultra (Pro: 0) |
| `TTS_MODEL_STANDARD` (alias `TTS_MODEL`) | | eleven_v4_turbo | Standard tier model (must be in the allow-list; `eleven_flash_v2_5` to roll back) |
| `TTS_MODEL_PREMIUM` | | eleven_v4 | Premium tier model (`eleven_multilingual_v2` to roll back) |
| `TTS_PREMIUM_WEIGHT` | | 2 | credits per Premium character (1–10) |
| `MAX_PRO_DEVICES` | | 5 | devices active in the last 30 days per purchase |
| `REQUIRE_DEVICE_ID` | | off | refuse requests without `X-Device-Id` (turn on once older app versions are gone) |
| `ALERT_NTFY_URL` | yes | unset | abuse alerts are POSTed here as one plain-text line; unset = no alerts |
| `MAX_CHARS_PER_REQUEST` | | 2500 | longest text per `tts` call |
| `REQUESTS_PER_MINUTE` | | 30 | per customer |
| `RC_ENTITLEMENT_ID` | | pro | |
| `CURATED_VOICE_IDS` | | (built-in list) | comma-separated ElevenLabs voice ids, display order; unset uses `DEFAULT_CURATED_VOICE_IDS` in `lib/tts/elevenlabs.ts`. Missing ids are skipped and logged as a warning |
| `TTS_TEST_BYPASS_TOKEN` | yes | unset | operator smoke tests only, see below; keep unset |
| `JWT_PRIVATE_KEY` | yes | – | Convex Auth signing key (PKCS#8, newlines as spaces); set |
| `JWKS` | | – | its public half, served at `/.well-known/jwks.json`; set |
| `APPLE_BUNDLE_ID` | | com.walhallaa.kachaowReader.v02 | audience of native Apple tokens |
| `APPLE_SERVICES_ID` | | unset | Services ID for Sign in with Apple on Android (web flow) |
| `GOOGLE_CLIENT_IDS` | | unset | comma-separated Google OAuth client ids (iOS + web); Google sign-in answers `not_configured` until set |
| `SIWA_KEY_ID`, `SIWA_TEAM_ID` | | unset | Sign in with Apple key, for revoking at account deletion |
| `SIWA_PRIVATE_KEY` | yes | unset | that key's `.p8` contents |
| `APP_STORE_URL` | | store search | App Store page linked from the invite page |

The CLI talks to the self-hosted backend through two env vars; never put
the admin key in a file in the repo:

```sh
cd server/convex
export CONVEX_SELF_HOSTED_URL=https://kachaow-api.walhallaa.com
export CONVEX_SELF_HOSTED_ADMIN_KEY="$(security find-generic-password -s kachaow.convex.admin_key -w)"

npx convex env list
npx convex env set PRO_MONTHLY_CREDITS 30
# Secrets straight from the Keychain, never echoed:
npx convex env set ELEVENLABS_API_KEY "$(security find-generic-password -s kachaow.elevenlabs.api_key -w)"
npx convex env set REVENUECAT_SECRET_KEY "$(security find-generic-password -s kachaow.revenuecat.secret_key -w)"
```

Env changes apply to the next request; no redeploy needed. (`env list`
prints values, secrets included: don't paste its output anywhere.)

## Issue reports

Testers send reports from Settings → Support → *Report an issue* (also in
the reader's menu). `POST /v1/report` (`convex/reports/http.ts`, contract
and limits in `lib/reports/validate.ts`):

- `description` 1–5,000 characters, `logs` (the app's redacted diagnostic
  log) at most 1.5 MB, `screenshots` at most 3 JPEG/PNG images of at most
  600 KB each (the app sends JPEG, ≤ 1600 px on the long side), `meta`
  string fields only (version, build, OS, device model, locale, theme,
  reading mode, plan). No account and no personal data; `deviceId` is a hash
  of the install id, and the server stores a hash of that.
- Rate limits per device: 5 an hour and 20 a day (`rateLimits`, keys
  `report:hour:<hash>` / `report:day:<hash>`), plus 300 an hour overall.
  Over the limit: 429 `rate_limited` with `retryAfterMs`; the app keeps the
  report queued and retries later. A retried `reportId` is stored once.
- Stored in `issueReports`; screenshots, and logs over 100 KB, live in
  Convex file storage (`screenshotIds`, `logsStorageId`).
- Each new report POSTs `New issue report: <first 80 chars>, app 1.0.x (build),
  iOS|Android` to `ALERT_NTFY_URL` (title *Ka-Chaow issue report*); unset,
  nothing is sent.

Reading them (admin key from the Keychain, never printed):

```sh
scripts/reports.sh                # latest 20: id, time, version, OS, device, sizes, text
scripts/reports.sh list 50
scripts/reports.sh get <id>       # ./tmp-reports/<id>/report.json, logs.txt, screenshot-N.jpg
```

Log lines read `time level tag message key=value…`; `W hang`, `W tap dead`
and `I tap afterNav` lines (with the hit-test path and the route that took
the tap) are the freeze diagnostics.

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

- `ttsMeters` (by `key`): `{plan, period: "YYYY-MM", credits, windowStart,
  windowCount, updatedAt}`. The key is the purchase behind Pro: RevenueCat
  v2's subscription `id` (`sub:…`) or one-time purchase `id`
  (`purchase:…`), which stay the same across renewals and restores to new
  installs; else `user:<app user id>`. `reserve` is one serializable
  mutation (check-and-increment), so parallel prefetches can't overspend;
  failed syntheses are refunded. Kept 400 days after the last use.
- `ttsUsage`: legacy per-install meters; the nightly sweep empties it.
- `entitlementCache` (by `appUserId`): `{active, expiresAt, plan,
  purchaseKey, checkedAt}`. Active answers are trusted 10 min (never past
  expiry), inactive ones 60 s, and a recent active answer serves for up to
  1 h while RevenueCat is down. Rows without `plan` are re-checked.
- `proDevices` (by purchase key + device hash): `{name, status, firstSeenAt,
  lastSeenAt, removedAt?, pruneAt}`. The hash is sha256(purchase key +
  install id); the raw install id is never stored. Deleted 30 days after the
  last request (or after removal).
- `abuseAlerts`: last time each alert fired; deleted after 2 days.
- `askMeters` (by `key`): cloud Ask questions this month; `cloud/asks.ts`
  exports `consumeAsk(ctx, key, limit)` for the Ask endpoint. Kept 400 days.

Tiers: RevenueCat entitlement `pro` (kachaow_pro_monthly / yearly /
lifetime) and `ultra` (kachaow_ultra_monthly / yearly, subscriptions only;
attached to both entitlements). Ultra is metered on the subscription that
grants Ultra. Top-up packs (future `kachaow_credits_120/300`) plug in via
`QuotaLimits.bonusUnits` / `bonusUnitsFrom` (granted to the purchase key,
used after the monthly allowance, valid 12 months); not built yet.

Abuse alerts (`ALERT_NTFY_URL`): `devices` when a purchase sees more than 5
distinct devices in 24 h, `quota_early` when it uses its whole allowance in
the first 3 days of the month. Once per kind and key per day; the line holds
only a hash prefix of the key, the plan and counts.

Neither table is reachable from clients: all functions are internal.

## Cost notes

ElevenLabs bills per character (≈ $0.08 per 1k on `eleven_v4` and
`eleven_multilingual_v2`, ≈ $0.04 on `eleven_v4_turbo` and Flash). Credits
make both cost the same per credit: Standard (v4 Turbo) 1 credit per
character, Premium (v4) 2. Model choice and A/B samples:
`docs/voice-quality.md`. A subscription
using its whole 100k credits costs about $4/month, a lifetime about
$1.60/month. 900 characters ≈ 1 minute of speech, so 100k credits ≈ 1 h 50 min
Standard or 55 min Premium.
