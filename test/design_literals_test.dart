// One source of truth for the look of the app: colours, type, spacing,
// durations and icons come from the theme and tokens (lib/core/theme,
// lib/core/ui), never from literals in feature code. This test is the
// ratchet that holds that line.
//
// It counts design literals in every file under lib/features/ and compares
// them with a recorded baseline (test/fixtures/design_literals_baseline.json):
//  * a count above the baseline fails: use a token or a shared component
//    instead (see docs/design-direction.md);
//  * a count below the baseline passes and asks you to lower the baseline,
//    so a migrated file can't slip back.
// To re-record after migrating literals away:
//   UPDATE_DESIGN_BASELINE=1 flutter test test/design_literals_test.dart
//
// The baseline is the documented allowlist of literals not migrated yet;
// it only ever shrinks. New files start at zero.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What counts as a design literal, by name.
final _patterns = <String, RegExp>{
  // A colour written out instead of a theme colour.
  'color': RegExp(r'Color\(0x'),
  // Text styled by hand instead of through the type scale.
  'textStyle': RegExp(r'\bTextStyle\('),
  'fontSize': RegExp(r'\bfontSize:'),
  // Padding written as a bare number instead of a KaSpace step.
  'edgeInsetsAll': RegExp(r'EdgeInsets\.all\(\s*\d'),
  // Material icons instead of the app's registry (context.icons, KaMark).
  'materialIcon': RegExp(r'\bIcons\.\w'),
  // Durations written out instead of KaMotion.
  'duration': RegExp(r'Duration\(milliseconds:'),
};

const _baselinePath = 'test/fixtures/design_literals_baseline.json';

Map<String, Map<String, int>> _count() {
  final out = <String, Map<String, int>>{};
  final files =
      Directory('lib/features')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    // Comments may name what not to do.
    final code = f
        .readAsLinesSync()
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    final counts = <String, int>{};
    _patterns.forEach((name, re) {
      final n = re.allMatches(code).length;
      if (n > 0) counts[name] = n;
    });
    if (counts.isNotEmpty) out[f.path.replaceAll(r'\', '/')] = counts;
  }
  return out;
}

void main() {
  test('feature code takes its design from tokens, not literals', () {
    final now = _count();
    final file = File(_baselinePath);
    if (Platform.environment['UPDATE_DESIGN_BASELINE'] == '1') {
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(now)}\n',
      );
      return;
    }
    final base = (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)
        .map(
          (k, v) => MapEntry(k, (v as Map<String, dynamic>).cast<String, int>()),
        );

    final grew = <String>[];
    final shrank = <String>[];
    for (final MapEntry(key: path, value: counts) in now.entries) {
      for (final MapEntry(key: kind, value: n) in counts.entries) {
        final allowed = base[path]?[kind] ?? 0;
        if (n > allowed) grew.add('$path: $kind $allowed → $n');
      }
    }
    for (final MapEntry(key: path, value: counts) in base.entries) {
      for (final MapEntry(key: kind, value: allowed) in counts.entries) {
        final n = now[path]?[kind] ?? 0;
        if (n < allowed) shrank.add('$path: $kind $allowed → $n');
      }
    }
    if (shrank.isNotEmpty) {
      // ignore: avoid_print
      print(
        'Design literals went down (thank you). Lower the baseline with\n'
        '  UPDATE_DESIGN_BASELINE=1 flutter test test/design_literals_test.dart\n'
        '${shrank.join('\n')}',
      );
    }
    expect(
      grew,
      isEmpty,
      reason:
          'New design literals in feature code. Use the theme and tokens '
          '(KaTheme colours, ka.display/ui/serif/smallCaps, KaSpace, '
          'KaMotion, context.icons / KaMark) or a shared component from '
          'lib/core/ui instead. See docs/design-direction.md.',
    );
  });
}
