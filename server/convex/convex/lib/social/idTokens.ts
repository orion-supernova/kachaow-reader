/**
 * Verification of native sign-in tokens, and Apple token revocation.
 *
 * The app signs in with the platform's own sheet (Sign in with Apple on
 * iOS, Google's Credential Manager / GIDSignIn) and hands us the signed ID
 * token. There is no browser redirect: the self-hosted deployment only
 * forwards `/v1/*` and `/.well-known/*` to HTTP actions, so the redirect
 * OAuth routes of Convex Auth would not be reachable anyway.
 *
 * Accounts are keyed on the token's `sub` (stable per app). We never store
 * an email address: Apple's relay works, and nothing needs one.
 *
 * Configuration (Convex env vars, none secret except SIWA_PRIVATE_KEY):
 *   APPLE_BUNDLE_ID     audience of native Apple tokens (default below)
 *   APPLE_SERVICES_ID   audience of web-flow Apple tokens (Android), optional
 *   GOOGLE_CLIENT_IDS   comma-separated OAuth client ids whose tokens we accept
 *                       (the iOS client id and the web/server client id)
 *   SIWA_KEY_ID, SIWA_TEAM_ID, SIWA_PRIVATE_KEY   for revoking at deletion
 */
import {
  createRemoteJWKSet,
  importPKCS8,
  jwtVerify,
  SignJWT,
  type JWTPayload,
  type JWTVerifyGetKey,
} from 'jose';

export const DEFAULT_APPLE_BUNDLE_ID = 'com.walhallaa.kachaowReader.v02';

const APPLE_ISSUER = 'https://appleid.apple.com';
const GOOGLE_ISSUERS = ['https://accounts.google.com', 'accounts.google.com'];

// jose caches each key set and refetches only for an unknown `kid`.
let appleJwks: JWTVerifyGetKey = createRemoteJWKSet(new URL('https://appleid.apple.com/auth/keys'));
let googleJwks: JWTVerifyGetKey = createRemoteJWKSet(new URL('https://www.googleapis.com/oauth2/v3/certs'));

/** Tests sign their own tokens; this points verification at their keys. */
export function useKeySetsForTesting(keys: { apple: JWTVerifyGetKey; google: JWTVerifyGetKey }): void {
  appleJwks = keys.apple;
  googleJwks = keys.google;
}

export type Provider = 'apple' | 'google';

export interface VerifiedIdentity {
  provider: Provider;
  /** Stable per-app account id (`sub`). */
  subject: string;
  /** Name, when the provider shares one (Google always, Apple never in the token). */
  name?: string;
}

function csv(value: string | undefined): string[] {
  return (value ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
}

export function appleAudiences(env: NodeJS.ProcessEnv = process.env): string[] {
  return [env.APPLE_BUNDLE_ID || DEFAULT_APPLE_BUNDLE_ID, ...csv(env.APPLE_SERVICES_ID)];
}

export function googleAudiences(env: NodeJS.ProcessEnv = process.env): string[] {
  return csv(env.GOOGLE_CLIENT_IDS);
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/**
 * Checks a nonce claim. The app sends the raw nonce; Apple embeds its
 * SHA-256 (hex), Google embeds it as given. A token minted with a nonce must
 * come with the matching raw nonce, so a stolen token can't be replayed
 * without it.
 */
export async function nonceMatches(payload: JWTPayload, rawNonce: string | undefined): Promise<boolean> {
  const claim = typeof payload.nonce === 'string' ? payload.nonce : undefined;
  if (!claim) return rawNonce === undefined || rawNonce === '';
  if (!rawNonce) return false;
  return claim === rawNonce || claim === (await sha256Hex(rawNonce));
}

export class IdTokenError extends Error {
  constructor(public code: 'not_configured' | 'invalid_token') {
    super(code);
  }
}

export async function verifyIdToken(
  provider: Provider,
  idToken: string,
  rawNonce?: string,
): Promise<VerifiedIdentity> {
  if (!idToken) throw new IdTokenError('invalid_token');
  let payload: JWTPayload;
  try {
    if (provider === 'apple') {
      ({ payload } = await jwtVerify(idToken, appleJwks, {
        issuer: APPLE_ISSUER,
        audience: appleAudiences(),
        algorithms: ['RS256'],
      }));
    } else {
      const audience = googleAudiences();
      if (audience.length === 0) throw new IdTokenError('not_configured');
      ({ payload } = await jwtVerify(idToken, googleJwks, {
        issuer: GOOGLE_ISSUERS,
        audience,
        algorithms: ['RS256'],
      }));
    }
  } catch (e) {
    if (e instanceof IdTokenError) throw e;
    throw new IdTokenError('invalid_token');
  }
  const subject = typeof payload.sub === 'string' ? payload.sub : '';
  if (!subject) throw new IdTokenError('invalid_token');
  if (!(await nonceMatches(payload, rawNonce))) throw new IdTokenError('invalid_token');
  const name = typeof payload.name === 'string' ? payload.name.trim() : undefined;
  return { provider, subject, name: name || undefined };
}

// ---- Revoking Sign in with Apple at account deletion (App Store 5.1.1(v)) ----

const APPLE_TOKEN_URL = 'https://appleid.apple.com/auth/token';
const APPLE_REVOKE_URL = 'https://appleid.apple.com/auth/revoke';

export function canRevokeApple(env: NodeJS.ProcessEnv = process.env): boolean {
  return Boolean(env.SIWA_KEY_ID && env.SIWA_TEAM_ID && env.SIWA_PRIVATE_KEY);
}

export type AppleRevocation = 'revoked' | 'failed' | 'mismatch' | 'not_configured';

/**
 * Exchanges a fresh native authorization code for a refresh token and
 * revokes it, so the app disappears from the person's "Sign in with Apple"
 * list. Returns instead of throwing: a deletion never hinges on Apple.
 * Nothing is revoked when the code belongs to another Apple ID than
 * [expectedSubject]. Neither codes nor tokens are ever logged.
 */
export async function revokeAppleAuthorization(
  code: string,
  expectedSubject: string,
): Promise<AppleRevocation> {
  if (!canRevokeApple()) return 'not_configured';
  const clientId = process.env.APPLE_BUNDLE_ID || DEFAULT_APPLE_BUNDLE_ID;
  try {
    const key = await importPKCS8(process.env.SIWA_PRIVATE_KEY!, 'ES256');
    const clientSecret = await new SignJWT({})
      .setProtectedHeader({ alg: 'ES256', kid: process.env.SIWA_KEY_ID! })
      .setIssuer(process.env.SIWA_TEAM_ID!)
      .setIssuedAt()
      .setExpirationTime('5m')
      .setAudience(APPLE_ISSUER)
      .setSubject(clientId)
      .sign(key);
    const form = (fields: Record<string, string>): RequestInit => ({
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(fields).toString(),
    });
    const exchanged = await fetch(
      APPLE_TOKEN_URL,
      form({ client_id: clientId, client_secret: clientSecret, code, grant_type: 'authorization_code' }),
    );
    if (!exchanged.ok) {
      console.warn(`Sign in with Apple code exchange: ${exchanged.status}`);
      return 'failed';
    }
    const tokens = (await exchanged.json()) as {
      refresh_token?: string;
      access_token?: string;
      id_token?: string;
    };
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token || !tokens.id_token) return 'failed';
    const { payload } = await jwtVerify(tokens.id_token, appleJwks, {
      issuer: APPLE_ISSUER,
      audience: clientId,
      algorithms: ['RS256'],
    });
    if (payload.sub !== expectedSubject) return 'mismatch';
    const revoked = await fetch(
      APPLE_REVOKE_URL,
      form({
        client_id: clientId,
        client_secret: clientSecret,
        token,
        token_type_hint: tokens.refresh_token ? 'refresh_token' : 'access_token',
      }),
    );
    if (!revoked.ok) {
      console.warn(`Sign in with Apple revoke: ${revoked.status}`);
      return 'failed';
    }
    return 'revoked';
  } catch {
    return 'failed';
  }
}
