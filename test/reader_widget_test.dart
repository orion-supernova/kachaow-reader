import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/constants.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/reader/orp_word_painter.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

void main() {
  final tokens = Tokenizer(
    FrequencySet(const ['the', 'a', 'of']),
  ).tokenize([RawBlock('Reading quickly requires a fixed focal point.')]);

  Widget wrap(Token token, AppSettings settings) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: CustomPaint(
        size: const Size(400, 300),
        painter: OrpWordPainter(
          token: token,
          settings: settings,
          ka: KaTheme.obsidian,
          axisFraction: kOrpAxisFraction,
        ),
      ),
    );
  }

  testWidgets('ORP painter renders every token without error', (tester) async {
    for (final token in tokens) {
      await tester.pumpWidget(wrap(token, const AppSettings()));
      expect(tester.takeException(), isNull, reason: 'token "${token.text}"');
    }
  });

  testWidgets('renders with ORP disabled, bionic on, crosshairs off', (
    tester,
  ) async {
    const settings = AppSettings(
      orpEnabled: false,
      bionicEnabled: true,
      crosshairs: false,
      readingFont: ReadingFont.openDyslexic,
    );
    await tester.pumpWidget(wrap(tokens.first, settings));
    expect(tester.takeException(), isNull);
  });

  testWidgets('handles a null token (blank canvas)', (tester) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomPaint(
          size: const Size(400, 300),
          painter: OrpWordPainter(
            token: null,
            settings: const AppSettings(),
            ka: KaTheme.velocity,
            axisFraction: kOrpAxisFraction,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
