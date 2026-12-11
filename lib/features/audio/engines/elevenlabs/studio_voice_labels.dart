import '../../../../l10n/app_localizations.dart';
import 'elevenlabs_models.dart';

/// Clean, localized labels for Studio Voices.
///
/// The server passes the voice library's own fields through (`/v1/voices`:
/// `name`, `labels.accent`, `labels.gender`, `labels.description`, …). Those
/// are written for developers, in English and in lower case: names like
/// "George - Warm, Captivating Storyteller" and accents like "british".
/// The app shows the first name only, plus a short description, accent and
/// gender in the reader's language. Known voices and known label values map
/// to translated copy; anything new falls back gracefully (the English text
/// in English, nothing rather than English in other languages).

/// "George - Warm, Captivating Storyteller" → "George". Also handles en
/// and em dashes and stray whitespace; a name without a dash is kept.
String studioVoiceDisplayName(String raw) {
  final name = raw.trim();
  final m = RegExp(r'^(.+?)\s+[-–—]\s+.+$').firstMatch(name);
  final head = (m?.group(1) ?? name).trim();
  return head.isEmpty ? name : head;
}

/// The descriptive tail of a vendor name ("Warm, Captivating Storyteller"),
/// or null.
String? studioVoiceNameTail(String raw) {
  final m = RegExp(r'^.+?\s+[-–—]\s+(.+)$').firstMatch(raw.trim());
  final tail = m?.group(1)?.trim();
  return tail == null || tail.isEmpty ? null : tail;
}

/// Short descriptions we have translated copy for. The wire names are the
/// `select` cases of the `studioVoiceStyle` message.
enum StudioVoiceStyle {
  warmStoryteller,
  clearEducator,
  deepComforting,
  calmReassuring,
  steadyBroadcaster,
  velvetyActress,
  warmBright,
  knowledgeable,
  wiseMature,
  smoothTrustworthy,
  playfulWarm,
  energetic,
}

/// The curated voices (server `DEFAULT_CURATED_VOICE_IDS`) by id.
const Map<String, StudioVoiceStyle> kStudioVoiceStyles = {
  'JBFqnCBsd6RMkjVDRZzb': StudioVoiceStyle.warmStoryteller, // George
  'Xb7hH8MSUJpSbSDYk0k2': StudioVoiceStyle.clearEducator, // Alice
  'nPczCjzI2devNBz1zQrb': StudioVoiceStyle.deepComforting, // Brian
  'EXAVITQu4vr4xnSDxMaL': StudioVoiceStyle.calmReassuring, // Sarah
  'onwK4e9ZLuTAKqWW03F9': StudioVoiceStyle.steadyBroadcaster, // Daniel
  'pFZP5JQG7iQjIQuC4Bku': StudioVoiceStyle.velvetyActress, // Lily
  'hpp4J3VqNfWAUOO0d1Us': StudioVoiceStyle.warmBright, // Bella
  'XrExE9yKIg1WjnnlVkGX': StudioVoiceStyle.knowledgeable, // Matilda
  'pqHfZKP75CvOlQylNhV4': StudioVoiceStyle.wiseMature, // Bill
  'cjVigY5qzO86Huf0OWal': StudioVoiceStyle.smoothTrustworthy, // Eric
  'cgSgspJ2msm6clMCkdW9': StudioVoiceStyle.playfulWarm, // Jessica
  'TX3LPaxmHKxFdv7VOQHJ': StudioVoiceStyle.energetic, // Liam
};

/// Keywords of the vendor's description (label or name tail), most
/// specific first.
const List<(String, StudioVoiceStyle)> _styleKeywords = [
  ('storytell', StudioVoiceStyle.warmStoryteller),
  ('narrat', StudioVoiceStyle.warmStoryteller),
  ('educat', StudioVoiceStyle.clearEducator),
  ('broadcast', StudioVoiceStyle.steadyBroadcaster),
  ('news', StudioVoiceStyle.steadyBroadcaster),
  ('velvet', StudioVoiceStyle.velvetyActress),
  ('actress', StudioVoiceStyle.velvetyActress),
  ('comfort', StudioVoiceStyle.deepComforting),
  ('deep', StudioVoiceStyle.deepComforting),
  ('reassur', StudioVoiceStyle.calmReassuring),
  ('calm', StudioVoiceStyle.calmReassuring),
  ('knowledg', StudioVoiceStyle.knowledgeable),
  ('professional', StudioVoiceStyle.knowledgeable),
  ('wise', StudioVoiceStyle.wiseMature),
  ('mature', StudioVoiceStyle.wiseMature),
  ('trustworth', StudioVoiceStyle.smoothTrustworthy),
  ('smooth', StudioVoiceStyle.smoothTrustworthy),
  ('playful', StudioVoiceStyle.playfulWarm),
  ('energetic', StudioVoiceStyle.energetic),
  ('warm', StudioVoiceStyle.warmBright),
];

/// The translated description for [voice], if we have one.
StudioVoiceStyle? studioVoiceStyle(ElevenLabsVoice voice) {
  final known = kStudioVoiceStyles[voice.id];
  if (known != null) return known;
  final text = [
    voice.description,
    studioVoiceNameTail(voice.name),
  ].whereType<String>().join(' ').toLowerCase();
  if (text.isEmpty) return null;
  for (final (word, style) in _styleKeywords) {
    if (text.contains(word)) return style;
  }
  return null;
}

/// Accents with translated copy (the `studioVoiceAccent` select cases).
const Set<String> kStudioAccents = {
  'british',
  'american',
  'australian',
  'irish',
  'scottish',
  'indian',
  'swedish',
  'transatlantic',
};

/// Normalized accent key ("British", "british-essex", "en-british" →
/// "british"), or null when unknown.
String? studioAccentKey(String? accent) {
  final a = accent?.trim().toLowerCase();
  if (a == null || a.isEmpty) return null;
  for (final k in kStudioAccents) {
    if (a.contains(k)) return k;
  }
  if (a.contains('us') && a.length <= 5) return 'american';
  if (a.contains('uk') && a.length <= 5) return 'british';
  return null;
}

/// 'male' | 'female' | 'neutral', or null.
String? studioGenderKey(String? gender) {
  final g = gender?.trim().toLowerCase();
  if (g == null || g.isEmpty) return null;
  if (g.startsWith('f') || g.contains('woman')) return 'female';
  if (g.startsWith('m') || g == 'man') return 'male';
  if (g.startsWith('n') || g.contains('non')) return 'neutral';
  return null;
}

String _capitalized(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

bool _isEnglish(AppLocalizations l10n) =>
    l10n.localeName.toLowerCase().startsWith('en');

/// The localized short description of [voice] ("Warm storyteller"), or
/// null.
String? studioVoiceDescription(ElevenLabsVoice voice, AppLocalizations l10n) {
  final style = studioVoiceStyle(voice);
  if (style != null) return l10n.studioVoiceStyle(style.name);
  // English readers still get the vendor's own wording.
  if (_isEnglish(l10n)) {
    final tail = studioVoiceNameTail(voice.name) ?? voice.description;
    if (tail != null && tail.isNotEmpty) return _capitalized(tail);
  }
  return null;
}

/// "British · Male" / "İngiliz aksanı · Erkek", or null.
String? studioVoiceTraits(ElevenLabsVoice voice, AppLocalizations l10n) {
  final english = _isEnglish(l10n);
  final accentKey = studioAccentKey(voice.accent);
  final accent = accentKey != null
      ? l10n.studioVoiceAccent(accentKey)
      : (english && voice.accent != null ? _capitalized(voice.accent!) : null);
  final genderKey = studioGenderKey(voice.gender);
  final gender = genderKey == null ? null : l10n.studioVoiceGender(genderKey);
  final parts = [?accent, ?gender].where((s) => s.isNotEmpty).toList();
  return parts.isEmpty ? null : parts.join(' · ');
}

/// The voice row's subtitle: description, then accent and gender.
String? studioVoiceSubtitle(ElevenLabsVoice voice, AppLocalizations l10n) {
  final parts = [
    ?studioVoiceDescription(voice, l10n),
    ?studioVoiceTraits(voice, l10n),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
