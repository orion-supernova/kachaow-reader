/**
 * Public HTTP pieces of social, all under /v1/ (the only prefix the tunnel
 * forwards besides /.well-known/):
 *
 *  - GET  /v1/add/<code>            invite link / QR target: a tiny page that
 *                                   opens the app (kachaow://add/<code>) or
 *                                   points to the stores.
 *  - POST /v1/auth/apple/callback   Sign in with Apple's web flow on Android
 *                                   posts here; we bounce the result into the
 *                                   app via the plugin's intent scheme.
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import { httpAction, internalQuery } from '../_generated/server';

const ANDROID_PACKAGE = 'com.walhallaa.kachaowReader.v02';
/** Set APP_STORE_URL (env) to the app's page once it is public; until then a store search. */
export const appStoreUrl = () => process.env.APP_STORE_URL || 'https://apps.apple.com/search?term=Ka-Chaow%20Reader';
export const PLAY_URL = `https://play.google.com/store/apps/details?id=${ANDROID_PACKAGE}`;

export const inviteOwner = internalQuery({
  args: { code: v.string() },
  handler: async (ctx, { code }) => {
    if (!/^[a-z0-9]{6,32}$/.test(code)) return null;
    const user = await ctx.db
      .query('users')
      .withIndex('by_inviteCode', (q) => q.eq('inviteCode', code))
      .unique();
    if (!user || user.deletedAt !== undefined || !user.username) return null;
    return { displayName: user.displayName ?? user.username };
  },
});

export function escapeHtml(s: string): string {
  return s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

export function invitePage(opts: { code: string; name: string | null; turkish: boolean }): string {
  const { code, name, turkish } = opts;
  const deepLink = `kachaow://add/${code}`;
  const t = turkish
    ? {
        title: name ? `${escapeHtml(name)} seni Ka-Chaow'da arkadaş olarak eklemek istiyor` : 'Bu davet artık geçerli değil',
        body: name
          ? 'Uygulamayı açıp daveti kabul et. Arkadaşlar yalnızca şu an okuduğun kitabı görür.'
          : 'Arkadaşından yeni bir bağlantı isteyebilirsin.',
        open: "Ka-Chaow'da aç",
        get: 'Henüz yüklü değil mi?',
      }
    : {
        title: name ? `${escapeHtml(name)} wants to be friends on Ka-Chaow` : 'This invite has expired',
        body: name
          ? 'Open the app to accept. Friends only see the book you are reading now.'
          : 'Ask your friend for a new link.',
        open: 'Open in Ka-Chaow',
        get: "Don't have it yet?",
      };
  return `<!DOCTYPE html>
<html lang="${turkish ? 'tr' : 'en'}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Ka-Chaow</title>
<style>
  body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
    font-family:-apple-system,system-ui,sans-serif;background:#f6f1e7;color:#2b2420}
  main{max-width:420px;padding:32px 24px;text-align:center}
  h1{font-size:22px;line-height:1.3;margin:0 0 12px}
  p{font-size:16px;line-height:1.5;color:#5c5249;margin:0 0 28px}
  a.btn{display:block;padding:15px;border-radius:14px;background:#2b2420;color:#f6f1e7;
    text-decoration:none;font-weight:600;margin-bottom:22px}
  .stores a{color:#2b2420;text-decoration:none;font-weight:600;margin:0 10px}
  small{display:block;color:#8a7f74;margin-bottom:8px}
  @media (prefers-color-scheme:dark){body{background:#16130f;color:#efe6d8}
    p{color:#b8ab9b} a.btn{background:#efe6d8;color:#16130f} .stores a{color:#efe6d8}}
</style></head>
<body><main>
<h1>${t.title}</h1><p>${t.body}</p>
${name ? `<a class="btn" href="${deepLink}">${t.open}</a>` : ''}
<small>${t.get}</small>
<div class="stores"><a href="${escapeHtml(appStoreUrl())}">App Store</a><a href="${PLAY_URL}">Google Play</a></div>
</main></body></html>`;
}

export const invite = httpAction(async (ctx, request) => {
  const url = new URL(request.url);
  const code = url.pathname.replace(/^\/v1\/add\//, '').replace(/\/+$/, '').toLowerCase();
  const owner = await ctx.runQuery(internal.social.http.inviteOwner, { code });
  const turkish = /^tr\b/i.test(request.headers.get('accept-language') ?? '');
  return new Response(invitePage({ code, name: owner?.displayName ?? null, turkish }), {
    status: owner ? 200 : 404,
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      'x-robots-tag': 'noindex',
    },
  });
});

/**
 * Sign in with Apple on Android runs in a browser tab; Apple form-posts the
 * result here and the sign_in_with_apple plugin listens for this intent.
 */
export const appleCallback = httpAction(async (_ctx, request) => {
  const body = await request.text();
  const params = new URLSearchParams(body);
  const intent = `intent://callback?${params.toString()}#Intent;package=${ANDROID_PACKAGE};scheme=signinwithapple;end`;
  return new Response(null, { status: 307, headers: { location: intent } });
});
