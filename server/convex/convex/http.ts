/**
 * HTTP router. Every public route lives under /v1/: the Cloudflare tunnel
 * in front of the self-hosted backend only forwards `/v1/*` and
 * `/.well-known/*` to the HTTP-actions origin. Convex Auth adds its
 * `/.well-known/openid-configuration` and `/.well-known/jwks.json` here.
 */
import { httpRouter } from 'convex/server';

import * as ask from './ask/routes';
import { auth } from './auth';
import * as clubs from './clubs/http';
import * as reports from './reports/http';
import * as social from './social/http';
import * as tts from './tts/routes';

const http = httpRouter();

// Both methods are routed so the handlers answer a wrong method with the
// contract's 405 `method_not_allowed` rather than a bare 404.
for (const method of ['GET', 'POST'] as const) {
  http.route({ path: '/v1/voices', method, handler: tts.voicesEndpoint });
  http.route({ path: '/v1/tts', method, handler: tts.tts });
  http.route({ path: '/v1/quota', method, handler: tts.quota });
  http.route({ path: '/v1/devices', method, handler: tts.devices });
  http.route({ path: '/v1/devices/remove', method, handler: tts.removeDevice });
  // Ask about the book (cloud fallback; see convex/ask/routes.ts).
  http.route({ path: '/v1/ask', method, handler: ask.ask });
  // "Report an issue" from the app (see convex/reports/http.ts).
  http.route({ path: '/v1/report', method, handler: reports.report });
}

// Social: friend invite links / QR codes, and Android's Sign in with Apple bounce.
http.route({ pathPrefix: '/v1/add/', method: 'GET', handler: social.invite });
// Book clubs: club invite links / QR codes.
http.route({ pathPrefix: '/v1/club/', method: 'GET', handler: clubs.invite });
http.route({ path: '/v1/auth/apple/callback', method: 'POST', handler: social.appleCallback });

auth.addHttpRoutes(http);

export default http;
