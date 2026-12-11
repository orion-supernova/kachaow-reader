/**
 * GET /v1/club/<code>: the club invite link and QR target. A tiny public
 * page that opens the app on the "Join this club?" card
 * (`kachaow://club/<code>`) or points to the stores. It shows the club's
 * name, book and size, nothing about members or posts, and is
 * rate-limited per IP since anyone can open it.
 */
import { v } from 'convex/values';

import { internal } from '../_generated/api';
import { httpAction, internalMutation } from '../_generated/server';
import { hit, LIMITS } from '../social/helpers';
import { appStoreUrl, escapeHtml, PLAY_URL } from '../social/http';
import { normalizeCode } from './clubs';

export const landing = internalMutation({
  args: { code: v.string(), ip: v.optional(v.string()) },
  handler: async (ctx, { code, ip }) => {
    if (ip) {
      try {
        await hit(ctx, `clubLanding:ip:${ip.slice(0, 64)}`, LIMITS.clubLanding);
      } catch {
        return { limited: true as const };
      }
    }
    const clean = normalizeCode(code);
    if (!clean) return { limited: false as const, club: null };
    const club = await ctx.db
      .query('clubs')
      .withIndex('by_inviteCode', (q) => q.eq('inviteCode', clean))
      .unique();
    if (!club || club.deletedAt !== undefined) return { limited: false as const, club: null };
    return {
      limited: false as const,
      club: { name: club.name, book: club.book?.title ?? null, members: club.memberCount },
    };
  },
});

export function clubPage(opts: {
  code: string;
  club: { name: string; book: string | null; members: number } | null;
  turkish: boolean;
}): string {
  const { code, club, turkish } = opts;
  const deepLink = `kachaow://club/${code}`;
  const name = club ? escapeHtml(club.name) : '';
  const book = club?.book ? escapeHtml(club.book) : null;
  const t = turkish
    ? {
        title: club ? `${name} kitap kulübüne davet edildin` : 'Bu davet artık geçerli değil',
        body: club
          ? book
            ? `Kulüp şu sıralar ${book} kitabını okuyor. Uygulamayı açıp kulübe katılabilirsin.`
            : 'Uygulamayı açıp kulübe katılabilirsin.'
          : 'Kulüpten yeni bir bağlantı isteyebilirsin.',
        open: "Ka-Chaow'da aç",
        get: 'Henüz yüklü değil mi?',
      }
    : {
        title: club ? `You're invited to ${name}, a book club` : 'This invite has expired',
        body: club
          ? book
            ? `The club is reading ${book} right now. Open the app to join.`
            : 'Open the app to join.'
          : 'Ask the club for a new link.',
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
${club ? `<a class="btn" href="${deepLink}">${t.open}</a>` : ''}
<small>${t.get}</small>
<div class="stores"><a href="${escapeHtml(appStoreUrl())}">App Store</a><a href="${PLAY_URL}">Google Play</a></div>
</main></body></html>`;
}

export const invite = httpAction(async (ctx, request) => {
  const url = new URL(request.url);
  const raw = url.pathname.replace(/^\/v1\/club\//, '').replace(/\/+$/, '');
  const code = normalizeCode(decodeURIComponent(raw)) ?? '';
  const ip =
    request.headers.get('cf-connecting-ip') ??
    request.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ??
    undefined;
  const result = await ctx.runMutation(internal.clubs.http.landing, { code, ip: ip || undefined });
  const headers = {
    'content-type': 'text/html; charset=utf-8',
    'cache-control': 'no-store',
    'x-robots-tag': 'noindex',
  };
  if (result.limited) {
    return new Response('Too many requests', { status: 429, headers: { ...headers, 'retry-after': '3600' } });
  }
  const turkish = /^tr\b/i.test(request.headers.get('accept-language') ?? '');
  return new Response(clubPage({ code, club: result.club, turkish }), {
    status: result.club ? 200 : 404,
    headers,
  });
});
