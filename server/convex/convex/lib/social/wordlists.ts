/**
 * Names nobody can claim as a username. Both lists are compared against the
 * *skeleton* of a handle (see `skeletonOf` in username.ts): normalized, with
 * dots, underscores and digits folded away, so `ad.min`, `a_dmin` and
 * `4dm1n` all hit `admin`.
 *
 * Kept deliberately small and boring. A name that slips through can still be
 * reported, and the list can grow without an app release.
 */

/** Brand, staff and system names. Matched exactly or as a prefix (see below). */
export const RESERVED_EXACT: readonly string[] = [
  // brand
  'kachaow', 'kachow', 'kachaowreader', 'kachowreader', 'kachaowpro', 'walhalla', 'walhallaa',
  // roles / system
  'admin', 'administrator', 'root', 'system', 'sysadmin', 'superuser', 'moderator', 'mod', 'mods',
  'support', 'help', 'helpdesk', 'info', 'contact', 'team', 'staff', 'official', 'verified',
  'security', 'abuse', 'legal', 'privacy', 'terms', 'billing', 'payments', 'pro', 'premium',
  'api', 'app', 'apps', 'www', 'mail', 'email', 'noreply', 'nobody', 'null', 'undefined',
  'anonymous', 'unknown', 'deleted', 'user', 'users', 'username', 'me', 'you', 'everyone',
  'friends', 'friend', 'invite', 'invites', 'settings', 'account', 'login', 'signin', 'signup',
  'register', 'logout', 'test', 'tester', 'demo', 'bot', 'robot',
  // vendors and stores we never want impersonated
  'apple', 'google', 'android', 'ios', 'appstore', 'playstore', 'elevenlabs', 'revenuecat',
  'convex',
  // Turkish equivalents
  'yonetici', 'yonetim', 'destek', 'yardim', 'iletisim', 'resmi', 'ekip', 'personel',
  'guvenlik', 'hesap', 'ayarlar', 'arkadas', 'arkadaslar', 'davet', 'kullanici', 'silindi',
  'bilinmiyor', 'herkes',
];

/** Prefixes no handle may start with (`kachaow.fan`, `official_elif`, `adminx`). */
export const RESERVED_PREFIXES: readonly string[] = [
  'kachaow', 'kachow', 'official', 'admin', 'support', 'moderator', 'resmi', 'destek', 'yonetici',
];

/**
 * Profanity and slurs, English and Turkish. Two lists, to avoid the
 * Scunthorpe problem: short words that occur inside innocent names
 * (Turkish "sik" sits in "musiki", "kasik", "sikke") only block on an exact
 * skeleton match; long, unambiguous ones block anywhere inside a handle.
 */
export const PROFANITY_EXACT: readonly string[] = [
  // English
  'ass', 'arse', 'cum', 'dick', 'fag', 'tit', 'tits', 'piss', 'porn', 'sex', 'sexy', 'slut',
  'sluts', 'cock', 'cunt', 'twat', 'wank', 'nazi', 'rape', 'pedo',
  // Turkish
  'sik', 'sikis', 'am', 'got', 'gote', 'yarak', 'meme', 'oc', 'pic', 'ibne', 'gavat', 'kahpe',
  'surtuk', 'kaltak', 'pust', 'amk', 'aq',
];

export const PROFANITY_ANYWHERE: readonly string[] = [
  // English
  'fuck', 'shit', 'bitch', 'bastard', 'asshole', 'motherf', 'cocksuck', 'dickhead', 'faggot',
  'nigger', 'nigga', 'retard', 'whore', 'pussy', 'blowjob', 'handjob', 'porno', 'rapist',
  'wanker', 'hitler', 'paedophil', 'pedophil',
  // Turkish (ASCII skeletons: ı→i, ş→s, ç→c are refused as handle characters anyway)
  'orospu', 'orosbu', 'siktir', 'sikerim', 'sikeyim', 'sikik', 'yarrak', 'amcik', 'aminakoy',
  'aminakoyim', 'gotveren', 'pezevenk', 'puseyim', 'yavsak', 'serefsiz', 'dalyarak', 'kahpelik',
];
