import assert from 'node:assert/strict';
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';
import { afterAll, beforeAll, describe, it } from 'vitest';

import {
  appleAudiences,
  googleAudiences,
  nonceMatches,
  useKeySetsForTesting,
  verifyIdToken,
} from '../convex/lib/social/idTokens';
import { invitePage } from '../convex/social/http';

let sign: (claims: Record<string, unknown>, opts?: { iss?: string; aud?: string; exp?: string }) => Promise<string>;

beforeAll(async () => {
  const { publicKey, privateKey } = await generateKeyPair('RS256');
  const jwk = { ...(await exportJWK(publicKey)), kid: 'k1', alg: 'RS256', use: 'sig' };
  const local = createLocalJWKSet({ keys: [jwk] });
  useKeySetsForTesting({ apple: local, google: local });
  sign = (claims, opts = {}) =>
    new SignJWT(claims)
      .setProtectedHeader({ alg: 'RS256', kid: 'k1' })
      .setIssuer(opts.iss ?? 'https://appleid.apple.com')
      .setAudience(opts.aud ?? 'com.walhallaa.kachaowReader.v02')
      .setIssuedAt()
      .setExpirationTime(opts.exp ?? '5m')
      .sign(privateKey);
  process.env.GOOGLE_CLIENT_IDS = 'ios.apps.googleusercontent.com, web.apps.googleusercontent.com';
});
afterAll(() => {
  delete process.env.GOOGLE_CLIENT_IDS;
});

const sha256Hex = async (s: string) =>
  [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)))]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');

describe('ID token verification', () => {
  it('accepts a native Apple token with the hashed nonce', async () => {
    const token = await sign({ sub: 'apple-1', nonce: await sha256Hex('raw-nonce') });
    const id = await verifyIdToken('apple', token, 'raw-nonce');
    assert.deepEqual(id, { provider: 'apple', subject: 'apple-1', name: undefined });
  });

  it('refuses a wrong nonce, audience, issuer or an expired token', async () => {
    const withNonce = await sign({ sub: 'a', nonce: await sha256Hex('right') });
    await assert.rejects(verifyIdToken('apple', withNonce, 'wrong'));
    await assert.rejects(verifyIdToken('apple', withNonce));
    await assert.rejects(verifyIdToken('apple', await sign({ sub: 'a' }, { aud: 'com.other.app' })));
    await assert.rejects(verifyIdToken('apple', await sign({ sub: 'a' }, { iss: 'https://evil.example' })));
    await assert.rejects(verifyIdToken('apple', await sign({ sub: 'a' }, { exp: '-1m' })));
    await assert.rejects(verifyIdToken('apple', await sign({})));
  });

  it('accepts Google tokens for configured client ids and reads the name', async () => {
    const token = await sign(
      { sub: 'g-1', name: ' Elif Yılmaz ' },
      { iss: 'https://accounts.google.com', aud: 'web.apps.googleusercontent.com' },
    );
    assert.deepEqual(await verifyIdToken('google', token), { provider: 'google', subject: 'g-1', name: 'Elif Yılmaz' });
    const foreign = await sign({ sub: 'g' }, { iss: 'https://accounts.google.com', aud: 'x.apps.googleusercontent.com' });
    await assert.rejects(verifyIdToken('google', foreign));
  });

  it('lists audiences from the environment', () => {
    assert.deepEqual(appleAudiences({ APPLE_SERVICES_ID: 'com.x.web' } as NodeJS.ProcessEnv), [
      'com.walhallaa.kachaowReader.v02',
      'com.x.web',
    ]);
    assert.deepEqual(googleAudiences({} as NodeJS.ProcessEnv), []);
  });

  it('nonce: a token without one needs none', async () => {
    assert.equal(await nonceMatches({}, undefined), true);
    assert.equal(await nonceMatches({}, 'x'), false);
  });
});

describe('invite page', () => {
  it('escapes the name and links into the app', () => {
    const html = invitePage({ code: 'abc123def0', name: '<b>Elif</b>', turkish: false });
    assert.ok(html.includes('&#60;b&#62;Elif'));
    assert.ok(html.includes('kachaow://add/abc123def0'));
    assert.ok(!html.includes('<b>Elif'));
  });
  it('speaks Turkish and handles expired links', () => {
    const html = invitePage({ code: 'zzz', name: null, turkish: true });
    assert.ok(html.includes('Bu davet artık geçerli değil'));
    assert.ok(!html.includes('kachaow://'));
  });
});
