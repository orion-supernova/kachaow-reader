import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/ask/ask_controller.dart';
import 'package:kachaow_reader/features/ask/ask_engine.dart';
import 'package:kachaow_reader/features/ask/ask_models.dart';
import 'package:kachaow_reader/features/ask/ask_providers.dart';
import 'package:kachaow_reader/features/ask/ask_sheet.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/recaps/recap_cache.dart';
import 'package:kachaow_reader/features/recaps/recap_providers.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/l10n/app_localizations_en.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _tokens = Tokenizer(FrequencySet(const ['the'])).tokenize([
  for (var c = 0; c < 2; c++) ...[
    RawBlock('Chapter ${c + 1}', kind: BlockKind.heading),
    for (var p = 0; p < 6; p++)
      RawBlock('${List.generate(30, (i) => 'Word$c$p$i').join(' ')}. The end.'),
  ],
]);
final _paragraphs = ReaderContext.paragraphs(_tokens);

final _book = AskBook(
  id: 'b',
  title: 'The Book',
  tokens: _tokens,
  paragraphs: _paragraphs,
  chapters: buildChapters(_paragraphs),
);

Future<_Native> _pump(
  WidgetTester tester, {
  _Native? native,
  bool pro = false,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final model = native ?? _Native();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(sp),
      askNativeProvider.overrideWithValue(model),
      askCloudProvider.overrideWithValue(_Cloud()),
      askStoreProvider.overrideWithValue(_Store()),
      recapCacheProvider.overrideWithValue(_NoRecaps()),
    ],
  );
  addTearDown(c.dispose);
  c.read(proStatusProvider.notifier).set(pro);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
        home: Scaffold(
          body: AskSheet(book: _book, position: () => 60),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return model;
}

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

void main() {
  final l10n = AppLocalizationsEn();

  testWidgets('greets, offers the quick prompts and streams an answer', (
    tester,
  ) async {
    final native = await _pump(tester);

    expect(find.text(l10n.askGreeting), findsOneWidget);
    expect(find.text(l10n.askSpoilerNote), findsOneWidget);
    expect(find.text(l10n.askQuickSummary), findsOneWidget);
    expect(find.text(l10n.askQuickChapter), findsOneWidget);
    expect(find.text(l10n.askQuickExplainRead), findsOneWidget);
    expect(find.text(l10n.askRemaining(5)), findsOneWidget);

    await tester.tap(find.text(l10n.askQuickSummary));
    await tester.pump();
    // The question shows at once, the answer streams in.
    expect(find.text(l10n.askQuickSummary), findsOneWidget);
    expect(find.text(l10n.askQuickChapter), findsNothing);
    native.partial('So far, the');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('So far, the'), findsOneWidget);

    native.finish('So far, the story **begins**.');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Markdown is tidied away; each answer can be copied or read aloud.
    expect(find.text('So far, the story begins.'), findsOneWidget);
    expect(find.byTooltip(l10n.askCopy), findsOneWidget);
    expect(find.byTooltip(l10n.askReadAloud), findsOneWidget);
    expect(find.text(l10n.askRemaining(4)), findsOneWidget);
    // Only the pages already reached went into the prompt.
    expect(native.prompt, contains('[THE READER'));
    expect(native.prompt, isNot(contains('Word15')));
  });

  testWidgets('typed questions go out with the send button', (tester) async {
    final native = await _pump(tester, pro: true);
    expect(find.text(l10n.askRemaining(5)), findsNothing); // Pro: unlimited

    await tester.enterText(find.byType(TextField), 'Who is Word001?');
    await tester.pump();
    await tester.tap(find.byTooltip(l10n.askSend));
    await tester.pump();
    expect(find.text('Who is Word001?'), findsOneWidget);
    expect(native.prompt, contains('Who is Word001?'));
    native.finish('A word.');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A word.'), findsOneWidget);
  });

  testWidgets('Apple Intelligence off: explains, then picks up once on', (
    tester,
  ) async {
    final native = _Native()
      ..status = const AskNativeAvailability(
        apple: true,
        onDevice: AskModelStatus.off,
      );
    await _pump(tester, native: native);
    expect(find.text(l10n.askOffTitle), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    native.status = const AskNativeAvailability(
      apple: true,
      onDevice: AskModelStatus.available,
      onDeviceContext: 4096,
    );
    await tester.tap(find.text(l10n.askCheckAgain));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(l10n.askOffTitle), findsNothing);
    expect(find.text(l10n.askGreeting), findsOneWidget);
  });

  testWidgets('a free reader out of questions is pointed at Pro', (
    tester,
  ) async {
    await _pump(tester, prefs: {'ask.quota': '${_today()}:5'});
    expect(find.text(l10n.askRemaining(0)), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'One more?');
    await tester.pump();
    await tester.tap(find.byTooltip(l10n.askSend));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(l10n.askOutTitle), findsOneWidget);
    expect(find.text(l10n.askSeePro), findsOneWidget);
  });

  testWidgets('no underlined text anywhere in the sheet', (tester) async {
    await _pump(tester);
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      final style = DefaultTextStyle.of(
        tester.element(find.byWidget(t)),
      ).style.merge(t.style);
      expect(style.decoration, isNot(TextDecoration.underline));
    }
  });
}

/// A device model whose answer the test hands over piece by piece.
class _Native implements AskNativeModel {
  AskNativeAvailability status = const AskNativeAvailability(
    apple: true,
    onDevice: AskModelStatus.available,
    onDeviceContext: 4096,
  );
  String prompt = '';
  void Function(String)? _onPartial;
  Completer<String>? _answer;

  void partial(String text) => _onPartial?.call(text);
  void finish(String text) => _answer?.complete(text);

  @override
  Future<AskNativeAvailability> availability() async => status;

  @override
  Future<String> generate({
    required String id,
    required AskEngineKind engine,
    required String instructions,
    required String prompt,
    required int maxTokens,
    void Function(String text)? onPartial,
  }) {
    this.prompt = prompt;
    _onPartial = onPartial;
    return (_answer = Completer<String>()).future;
  }

  @override
  Future<void> cancel(String id) async {}
}

class _Cloud implements AskCloud {
  @override
  Future<bool> available() async => false;

  @override
  Future<String> ask(
    AskCloudRequest request, {
    void Function(String text)? onPartial,
  }) async => '';

  @override
  void cancel() {}
}

class _Store implements AskStoreLike {
  final saved = <String, List<AskMessage>>{};

  @override
  Future<List<AskMessage>> load(String bookId) async => saved[bookId] ?? [];

  @override
  Future<void> save(String bookId, List<AskMessage> messages) async =>
      saved[bookId] = List.of(messages);

  @override
  Future<void> clear(String bookId) async => saved.remove(bookId);
}

class _NoRecaps extends RecapCache {
  _NoRecaps() : super(root: () async => Directory.systemTemp);

  @override
  Future<Map<String, String>> entries(String bookId) async => const {};
}
