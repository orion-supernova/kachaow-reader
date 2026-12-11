/**
 * HTTP router. Every public route lives under /v1/: the Cloudflare tunnel
 * in front of the self-hosted backend only forwards `/v1/*` and
 * `/.well-known/*` to the HTTP-actions origin.
 */
import { httpRouter } from 'convex/server';

import * as tts from './tts/routes';

const http = httpRouter();

// Both methods are routed so the handlers answer a wrong method with the
// contract's 405 `method_not_allowed` rather than a bare 404.
for (const method of ['GET', 'POST'] as const) {
  http.route({ path: '/v1/voices', method, handler: tts.voicesEndpoint });
  http.route({ path: '/v1/tts', method, handler: tts.tts });
  http.route({ path: '/v1/quota', method, handler: tts.quota });
}

export default http;
