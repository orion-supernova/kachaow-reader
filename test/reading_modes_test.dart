import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/features/reader/sentence_flash_view.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopTicker implements RsvpTicker {
  @override
  bool get isActive => false;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void dispose() {}
}

List<Token> _tokens(String text) =>
    Tokenizer(FrequencySet.empty()).tokenize([RawBlock(text)]);

Widget _wrap(Widget child) => MaterialApp(
  theme: buildThemeData(KaTheme.obsidian),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('SentenceFlashView shows the whole current sentence', (
    tester,
  ) async {
    final tokens = _tokens('One two three. Four five six seven.');
    await tester.pumpWidget(
      _wrap(
        SentenceFlashView(
          tokens: tokens,
          currentIndex: 4, // "five", inside the second sentence
          settings: const AppSettings(),
        ),
      ),
    );

    final rich = tester.widget<RichText>(find.byType(RichText));
    final plain = (rich.text as TextSpan).toPlainText();
    expect(plain, 'Four five six seven.');
    expect(plain, isNot(contains('One')));
  });

  testWidgets('GuidedBookView renders paragraphs and follows the cursor', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final controller = RsvpController(
      tokens: _tokens('Alpha bravo charlie. Delta echo foxtrot golf.'),
      settings: const AppSettings(),
      tickerFactory: (_) => _NoopTicker(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: buildThemeData(KaTheme.obsidian),
          home: Scaffold(body: GuidedBookView(controller: controller)),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(GuidedBookView), findsOneWidget);
    // The active paragraph renders per-token (Text.rich) so it can highlight.
    expect(find.byType(RichText), findsWidgets);

    // Moving the cursor updates the highlighted word without throwing.
    controller.seekTo(5);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
