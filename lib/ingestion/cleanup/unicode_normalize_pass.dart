import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Character-level repair: ligature expansion, soft hyphens, zero-width
/// characters, exotic spaces, canonical dashes, whitespace runs. Applied
/// segment-wise so style spans stay aligned.
class UnicodeNormalizePass implements CleanupPass {
  const UnicodeNormalizePass();

  // All escapes are written as \uXXXX so this file stays free of
  // invisible characters.
  static const Map<String, String> _replacements = {
    // Ligatures
    'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl',
    'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st',
    // Soft hyphen, zero-width chars, BOM, word joiner: removed
    '­': '', '​': '', '‌': '', '‍': '',
    '﻿': '', '⁠': '',
    // Space variants -> plain space
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', '　': ' ',
    // Broken quote forms -> canonical typographic quotes
    '‛': '‘', '‟': '“',
    // Hyphen variants -> ASCII hyphen; horizontal bar -> em dash
    '‐': '-', '‑': '-', '−': '-',
    '―': '—',
  };

  static final RegExp _replaceable = RegExp('[${_replacements.keys.join()}]');
  static final RegExp _controlChars = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]',
  );
  static final RegExp _whitespaceRuns = RegExp(r' {2,}');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    return [
      for (final block in blocks)
        block.mapSegments(
          (segment) => segment
              .replaceAllMapped(
                _replaceable,
                (m) => _replacements[m.group(0)!] ?? '',
              )
              .replaceAll(_controlChars, '')
              .replaceAll(_whitespaceRuns, ' '),
        ),
    ];
  }
}
