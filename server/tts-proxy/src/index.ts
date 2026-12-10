/**
 * Ka-Chaow Pro cloud voices: an ElevenLabs proxy.
 *
 * The app never holds an ElevenLabs key. It calls these functions with the
 * RevenueCat app user id; they check the `pro` entitlement with RevenueCat,
 * meter characters per user per month in Firestore, and stream ElevenLabs
 * speech back. See README.md for deployment.
 *
 *   GET  /voices  curated voice list (public, cached)
 *   POST /tts     {voiceId, text, modelId?, rate?, previousText?, nextText?,
 *                 languageCode?} → NDJSON stream of
 *                 {audio_base64, alignment} chunks (24 kHz 16-bit PCM)
 *   GET  /quota   {limit, used, remaining, resetsAt, maxCharsPerRequest}
 */
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import type { ReadableStream as NodeReadableStream } from 'node:stream/web';

import { initializeApp } from 'firebase-admin/app';
import { getAppCheck } from 'firebase-admin/app-check';
import { getFirestore } from 'firebase-admin/firestore';
import { setGlobalOptions } from 'firebase-functions/v2';
import { onRequest, Request } from 'firebase-functions/v2/https';
import * as logger from 'firebase-functions/logger';
import {
  defineBoolean,
  defineInt,
  defineSecret,
  defineString,
} from 'firebase-functions/params';
import type { Response as ExpressResponse } from 'express';

import { parseVoiceIds, VoiceCatalog } from './elevenlabs';
import { EntitlementChecker } from './entitlement';
import { FirestoreQuotaStore } from './firestoreQuota';
import {
  handleQuota,
  handleTts,
  handleVoices,
  ProxyDeps,
  ProxyRequest,
  ProxyResponse,
} from './handlers';

// Secrets: set with `firebase functions:secrets:set NAME`. Never in code.
const ELEVENLABS_API_KEY = defineSecret('ELEVENLABS_API_KEY');
const REVENUECAT_SECRET_KEY = defineSecret('REVENUECAT_SECRET_KEY');

// Plain parameters (values in .env; change and redeploy).
const MONTHLY_CHAR_QUOTA = defineInt('MONTHLY_CHAR_QUOTA', {
  default: 250_000,
  description: 'Characters each Pro user may synthesize per calendar month.',
});
const MAX_CHARS_PER_REQUEST = defineInt('MAX_CHARS_PER_REQUEST', {
  default: 2_500,
  description: 'Longest text accepted by one /tts request.',
});
const REQUESTS_PER_MINUTE = defineInt('REQUESTS_PER_MINUTE', {
  default: 30,
  description: 'Synthesis requests per user per minute.',
});
const APP_CHECK_ENFORCE = defineBoolean('APP_CHECK_ENFORCE', {
  default: false,
  description: 'Reject requests without a valid Firebase App Check token.',
});
const CURATED_VOICE_IDS = defineString('CURATED_VOICE_IDS', {
  default: '',
  description: 'Comma-separated ElevenLabs voice ids to offer (empty: all premade).',
});
const RC_ENTITLEMENT_ID = defineString('RC_ENTITLEMENT_ID', {
  default: 'pro',
  description: 'RevenueCat entitlement identifier that unlocks cloud voices.',
});

setGlobalOptions({ region: 'us-central1', maxInstances: 10 });

initializeApp();

let deps: ProxyDeps | null = null;

/** Built once per instance, on first request (secrets exist only then). */
function getDeps(): ProxyDeps {
  if (deps) return deps;
  const fetchFn = (input: string, init?: RequestInit) => fetch(input, init);
  deps = {
    fetch: fetchFn,
    elevenLabsKey: () => ELEVENLABS_API_KEY.value(),
    entitlements: new EntitlementChecker({
      fetch: fetchFn,
      apiKey: () => REVENUECAT_SECRET_KEY.value(),
      entitlementId: RC_ENTITLEMENT_ID.value(),
    }),
    quota: new FirestoreQuotaStore(getFirestore()),
    voices: new VoiceCatalog({
      fetch: fetchFn,
      apiKey: () => ELEVENLABS_API_KEY.value(),
      allowIds: () => parseVoiceIds(CURATED_VOICE_IDS.value()),
    }),
    limits: () => ({
      monthlyChars: MONTHLY_CHAR_QUOTA.value(),
      requestsPerMinute: REQUESTS_PER_MINUTE.value(),
    }),
    maxCharsPerRequest: () => MAX_CHARS_PER_REQUEST.value(),
    appCheck: {
      enforce: () => APP_CHECK_ENFORCE.value(),
      verify: async (token) => {
        try {
          await getAppCheck().verifyToken(token);
          return true;
        } catch {
          return false;
        }
      },
    },
    now: Date.now,
    logger,
  };
  return deps;
}

function adapt(req: Request): ProxyRequest {
  return {
    method: req.method,
    header: (name) => req.get(name) ?? undefined,
    body: req.body,
  };
}

async function send(res: ExpressResponse, out: ProxyResponse): Promise<void> {
  res.status(out.status);
  for (const [k, v] of Object.entries(out.headers)) res.set(k, v);
  if ('json' in out) {
    res.json(out.json);
    return;
  }
  res.flushHeaders();
  try {
    await pipeline(
      Readable.fromWeb(out.stream as unknown as NodeReadableStream<Uint8Array>),
      res,
    );
  } catch (e) {
    // The app hung up (skipped ahead) or ElevenLabs broke mid-stream.
    logger.info('tts stream ended early', { message: (e as Error).message });
    if (!res.writableEnded) res.destroy();
  }
}

function endpoint(
  handler: (req: ProxyRequest, deps: ProxyDeps) => Promise<ProxyResponse>,
  secrets: Array<typeof ELEVENLABS_API_KEY>,
) {
  return onRequest(
    {
      secrets,
      cors: false,
      timeoutSeconds: 60,
      memory: '256MiB',
      concurrency: 80,
    },
    async (req, res) => {
      try {
        await send(res, await handler(adapt(req), getDeps()));
      } catch (e) {
        logger.error('unhandled', { message: (e as Error).message });
        if (!res.headersSent) {
          res.status(500).json({ error: { code: 'internal', message: 'Internal error.' } });
        } else if (!res.writableEnded) {
          res.destroy();
        }
      }
    },
  );
}

export const tts = endpoint(handleTts, [ELEVENLABS_API_KEY, REVENUECAT_SECRET_KEY]);
export const voices = endpoint(handleVoices, [ELEVENLABS_API_KEY]);
export const quota = endpoint(handleQuota, [REVENUECAT_SECRET_KEY]);
