import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Keeps personal data and secrets out of the diagnostic log.
///
/// Log calls never pass book text, questions, names, emails, tokens or
/// keys on purpose; this is the safety net for what slips through (error
/// messages, `debugPrint` output): emails, bearer tokens, JWTs, API keys and
/// long random strings (UUIDs, hex and base64 ids) are masked, and fields
/// whose names say they hold such data are dropped whole.
abstract final class Redact {
  static final _email = RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+');
  static final _bearer = RegExp(
    r'(Bearer|Basic)\s+[^\s,;"]+',
    caseSensitive: false,
  );
  static final _jwt = RegExp(r'eyJ[\w-]{6,}\.[\w-]{6,}\.[\w-]*');
  static final _assignment = RegExp(
    r'''\b(api[_-]?key|apikey|token|access[_-]?token|refresh[_-]?token|secret|password|passwd|authorization|x-rc-app-user-id|app[_-]?user[_-]?id)\b(["']?\s*[:=]\s*["']?)[^\s,;&"']+''',
    caseSensitive: false,
  );
  static final _prefixedKey = RegExp(
    r'\b(sk|pk|rk|appl|goog|key)_[A-Za-z0-9_-]{8,}',
  );
  // Long runs of letters and digits mixing both: ids, keys, hashes.
  static final _longId = RegExp(
    r'\b(?=[A-Za-z0-9_-]*\d)(?=[A-Za-z0-9_-]*[A-Za-z])[A-Za-z0-9_-]{24,}\b',
  );

  /// Field names whose values never go in the log.
  static final _sensitiveKey = RegExp(
    r'(text|question|answer|prompt|token|secret|password|email|mail|name|title|author|key|query|body|content)$',
    caseSensitive: false,
  );

  /// Masks what looks like personal data or a secret in [input].
  static String scrub(String input) {
    var s = input;
    s = s.replaceAll(_jwt, '<jwt>');
    s = s.replaceAllMapped(_bearer, (m) => '${m[1]} <redacted>');
    s = s.replaceAllMapped(_assignment, (m) => '${m[1]}${m[2]}<redacted>');
    s = s.replaceAll(_email, '<email>');
    s = s.replaceAll(_prefixedKey, '<key>');
    s = s.replaceAll(_longId, '<id>');
    return s;
  }

  /// Whether a field named [key] must be dropped.
  static bool isSensitiveKey(String key) => _sensitiveKey.hasMatch(key);

  /// A short, stable stand-in for an id: `#` and 8 hex chars of sha256.
  static String hashId(String id) =>
      '#${sha256.convert(utf8.encode(id)).toString().substring(0, 8)}';

  /// [s] cut to [max] characters with a marker.
  static String cap(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…(+${s.length - max})';
}
