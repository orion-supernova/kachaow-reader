# Ka-Chaow TTS proxy (Studio Voices)

> **Superseded.** Studio Voices now run on the self-hosted Convex backend in
> [`../convex`](../convex/README.md) (`https://kachaow-api.walhallaa.com/v1/…`,
> same HTTP contract minus App Check). This Firebase project was never
> deployed; the code is kept for reference only.

Firebase Cloud Functions v2 (Node 20, TypeScript) that let Ka-Chaow Pro users
narrate with ElevenLabs voices **without any ElevenLabs key in the app**. The
app sends the RevenueCat app user id; the proxy checks the `pro` entitlement
with RevenueCat, meters characters per user per month in Firestore, and
streams ElevenLabs speech back.

| Function | Method | Auth | What |
|---|---|---|---|
| `voices` | GET | none | curated voice list (cached) |
| `tts` | POST | Pro | `{voiceId, text, modelId?, rate?, previousText?, nextText?, languageCode?}` → NDJSON stream of `{audio_base64, alignment}` chunks (24 kHz 16-bit mono PCM, ElevenLabs `stream/with-timestamps`) |
| `quota` | GET | Pro | `{limit, used, remaining, resetsAt, maxCharsPerRequest}` |

Headers: `X-RC-App-User-Id: <Purchases.appUserID>` (required for `tts` and
`quota`), `X-Firebase-AppCheck: <token>` (optional unless enforced).
Responses of `tts`/`quota` carry `X-Quota-Limit`, `X-Quota-Used`,
`X-Quota-Remaining`, `X-Quota-Resets-At`. Errors are
`{"error": {"code": "...", "message": "..."}}`:

| Status | code | Meaning |
|---|---|---|
| 400 | `invalid_request` | missing voiceId/text, unsupported model |
| 401 | `missing_app_user_id`, `app_check_failed` | no/invalid customer id; App Check refused |
| 402 | `not_pro` | no active `pro` entitlement |
| 404 | `voice_not_found` | voice not in the curated list |
| 413 | `text_too_long` | over `MAX_CHARS_PER_REQUEST` |
| 429 | `quota_exceeded` | monthly allowance used (`resetsAt`, `remaining` in body) |
| 429 | `rate_limited` | over `REQUESTS_PER_MINUTE` (`Retry-After`) |
| 502/503 | `upstream_error`, `upstream_busy`, `service_unavailable`, `entitlement_unavailable` | ElevenLabs / RevenueCat trouble (characters are refunded) |

## Configuration

Secrets (Google Secret Manager; never in code or `.env`):

- `ELEVENLABS_API_KEY`: an ElevenLabs API key of the company account. Create a
  dedicated key restricted to *Text to Speech* and *Voices (read)*, and set a
  monthly credit limit on it.
- `REVENUECAT_SECRET_KEY`: RevenueCat **secret** API key (v1, `sk_…`),
  RevenueCat dashboard → Project settings → API keys → *+ New secret API key*.
  Read-only access to customer information is enough.

Parameters (`.env`, committed; edit and redeploy):

| Param | Default | |
|---|---|---|
| `MONTHLY_CHAR_QUOTA` | 50000 | characters per customer per calendar month (UTC) |
| `MAX_CHARS_PER_REQUEST` | 2500 | longest text per `tts` call |
| `REQUESTS_PER_MINUTE` | 30 | per customer |
| `APP_CHECK_ENFORCE` | false | `true` rejects requests without a valid App Check token |
| `CURATED_VOICE_IDS` | 12 premade voices | comma-separated, in display order; empty = all premade voices |
| `RC_ENTITLEMENT_ID` | pro | |

Usage counters live in Firestore at `ttsUsage/{appUserId}`
(`{period: "YYYY-MM", chars, windowStart, windowCount}`). `firestore.rules`
denies all client access; only the functions (Admin SDK) touch it.

## Founder checklist (deploy)

Nothing has been deployed. The only Firebase project visible to the CLI today
is an unrelated one, so `.firebaserc` names a placeholder project
`kachaow-reader`.

1. **Create the project** (console or CLI), ideally with the id
   `kachaow-reader` so the app's default URL works:
   `firebase projects:create kachaow-reader --display-name "Ka-Chaow Reader"`.
   If the id is taken, use another and update `.firebaserc` and the app's
   `TTS_PROXY_URL` (step 8).
2. **Upgrade it to the Blaze (pay-as-you-go) plan.** Required: Cloud
   Functions v2, Secret Manager and outbound calls to ElevenLabs/RevenueCat do
   not work on Spark. Set a budget alert in Google Cloud Billing.
3. **Create the Firestore database** (Native mode):
   `firebase firestore:databases:create "(default)" --location=nam5 --project kachaow-reader`
4. **Install and test:**
   ```sh
   cd server/tts-proxy
   npm ci
   npm test
   ```
5. **Set the secrets** (paste the values when prompted):
   ```sh
   firebase functions:secrets:set ELEVENLABS_API_KEY --project kachaow-reader
   firebase functions:secrets:set REVENUECAT_SECRET_KEY --project kachaow-reader
   ```
6. **Deploy:**
   ```sh
   firebase deploy --only functions,firestore:rules --project kachaow-reader
   ```
   The first deploy enables the needed Google APIs (Cloud Functions, Cloud
   Build, Artifact Registry, Cloud Run, Secret Manager, Eventarc); accept the
   prompts. The functions are public HTTPS endpoints (`invoker: public`, the
   v2 default); access control is the RevenueCat check.
7. **Smoke test:**
   ```sh
   curl https://us-central1-kachaow-reader.cloudfunctions.net/voices
   curl -H 'X-RC-App-User-Id: <a Pro customer id from RevenueCat>' \
        https://us-central1-kachaow-reader.cloudfunctions.net/quota
   ```
8. **Point the app at it.** The app's default base URL is
   `https://us-central1-kachaow-reader.cloudfunctions.net`. For any other
   project id build with
   `--dart-define=TTS_PROXY_URL=https://us-central1-<project-id>.cloudfunctions.net`
   (no trailing path; the app appends `/voices`, `/tts`, `/quota`).
9. **Later, App Check:** register the iOS (App Attest/DeviceCheck) and
   Android (Play Integrity) apps in Firebase App Check, add `firebase_core` +
   `firebase_app_check` to the app and send the token in
   `X-Firebase-AppCheck` (the app's `ProxyAuth` already has an
   `appCheckToken` hook), then set `APP_CHECK_ENFORCE=true` and redeploy.
   Until then a leaked RevenueCat customer id can spend that customer's
   allowance, but never more.

Logs: `firebase functions:log --project kachaow-reader`.
Local run: `npm run serve` (Functions + Firestore emulators; put test secret
values in `.secret.local`, which is git-ignored).

## Cost notes

ElevenLabs bills per character (≈ $0.08 per 1k on `eleven_multilingual_v2`,
≈ $0.04 on Flash at the published API rates). A customer who uses the whole
default allowance costs about **$20/month (multilingual) or $10/month
(Flash)**. Watch `ttsUsage` in Firestore and tune `MONTHLY_CHAR_QUOTA`.
Cloud Functions/Firestore costs are negligible next to that (one transaction
and one function call per sentence). `maxInstances` is 10 per function.

## Development

```sh
npm run build   # tsc → lib/
npm test        # node:test, all HTTP mocked (no network, no secrets)
```

Code: `src/handlers.ts` (framework-free handlers), `src/entitlement.ts`
(RevenueCat check + cache), `src/quota.ts` (pure quota/rate-limit logic),
`src/firestoreQuota.ts` (transactional store), `src/elevenlabs.ts` (upstream
request, curated catalog), `src/index.ts` (Functions wiring, params, secrets).
