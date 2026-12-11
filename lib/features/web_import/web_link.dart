/// Finding and tidying web links in what people paste or share.
library;

final RegExp _urlInText = RegExp(
  r'''https?://[^\s<>"'`{}|\\^\[\]]+''',
  caseSensitive: false,
);

final RegExp _bareDomain = RegExp(
  r'''^(?:www\.)?[\p{L}\p{N}](?:[\p{L}\p{N}-]*[\p{L}\p{N}])?(?:\.[\p{L}\p{N}](?:[\p{L}\p{N}-]*[\p{L}\p{N}])?)*\.[\p{L}]{2,}(?:[/?#][^\s]*)?$''',
  unicode: true,
);

/// The first web (http/https) link in [text] — a shared "Title https://…"
/// from a browser, a pasted address — or null. A bare "example.com/x"
/// typed or pasted on its own counts too (as https).
Uri? findWebLink(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  final m = _urlInText.firstMatch(t);
  String? candidate;
  if (m != null) {
    candidate = m.group(0)!;
    // Sentence punctuation that followed the link isn't part of it.
    while (candidate!.isNotEmpty && '.,;:!?)»”’'.contains(candidate[candidate.length - 1])) {
      final last = candidate[candidate.length - 1];
      // Keep a closing paren that has its opening one (Wikipedia links).
      if (last == ')' && '('.allMatches(candidate).length >= ')'.allMatches(candidate).length) {
        break;
      }
      candidate = candidate.substring(0, candidate.length - 1);
    }
  } else if (!t.contains(RegExp(r'\s')) && _bareDomain.hasMatch(t)) {
    candidate = 'https://$t';
  }
  if (candidate == null) return null;
  final uri = Uri.tryParse(candidate);
  if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
    return null;
  }
  if (uri.host.isEmpty || !uri.host.contains('.')) return null;
  return uri;
}

/// Query parameters that only track where a click came from.
bool _isTrackingParam(String key) {
  final k = key.toLowerCase();
  return k.startsWith('utm_') ||
      const {
        'fbclid', 'gclid', 'dclid', 'msclkid', 'mc_cid', 'mc_eid', 'igshid', //
        'ref_src', 'ref_url', 'cmpid', 'ocid', 'smid', 'smtyp', '_ga',
        'guccounter', 'guce_referrer', 'guce_referrer_sig', 'share',
      }.contains(k);
}

/// [url] in a stable form for recognising the same article twice: https,
/// no `www.`, no fragment, no tracking parameters, no trailing slash.
String canonicalArticleUrl(Uri url) {
  var host = url.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  if (host.startsWith('m.') || host.startsWith('amp.')) {
    host = host.substring(host.indexOf('.') + 1);
  }
  final params = <String, String>{
    for (final e in url.queryParameters.entries)
      if (!_isTrackingParam(e.key)) e.key: e.value,
  };
  var path = url.path;
  if (path.endsWith('/amp')) path = path.substring(0, path.length - 4);
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  final keys = params.keys.toList()..sort();
  final query = keys.isEmpty
      ? ''
      : '?${keys.map((k) => '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(params[k]!)}').join('&')}';
  return 'https://$host${path == '/' ? '' : path}$query';
}

/// A safe file name for an article titled [title] (the import flow keys
/// the stored format off its extension).
String webArticleFileName(String title, String extension) {
  var base = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (base.length > 80) base = base.substring(0, 80).trim();
  if (base.isEmpty || base.startsWith('.')) base = 'article';
  return '$base.$extension';
}
