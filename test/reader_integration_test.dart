import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/reader_gesture_layer.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory token cache so the reader's FutureBuilder resolves without
/// touching the disk (real File I/O deadlocks under the widget-test clock).
class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

/// Records what the reader asks of the native TTS, and lets a test inject
/// the events the platform would send back.
class _FakeNativeTts {
  _FakeNativeTts(this.binding) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel(_channel),
      (call) async {
        if (call.method == 'speak') speakCount++;
        if (call.method == 'getAvailableLanguages') return <String>[];
        if (call.method == 'getVoices') return <dynamic>[];
        return true;
      },
    );
  }

  static const _channel = 'ka_chow_reader/tts';
  final TestWidgetsFlutterBinding binding;
  int speakCount = 0;

  Future<void> emit(String method, Object? args) =>
      binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );

  Future<void> interruptionBegan() => emit('onInterruption', {'type': 'began'});

  /// iOS sends `shouldResume` on essentially every interruption end — it
  /// means "the other app is done", NOT "you were playing".
  Future<void> interruptionEnded({bool shouldResume = true}) =>
      emit('onInterruption', {'type': 'ended', 'shouldResume': shouldResume});

  /// Audio mode has no tap-to-play surface, so drive transport the way the
  /// lock screen does.
  Future<void> remote(String command) =>
      emit('onRemoteCommand', {'command': command});

  void dispose() => binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel(_channel),
    null,
  );
}

void main() {
  // Every test needs the channel stubbed: the reader's provider teardown
  // calls TtsService.shutdown, whose MissingPluginException would otherwise
  // surface asynchronously and fail whichever test is running by then.
  late _FakeNativeTts native;
  setUp(() {
    native = _FakeNativeTts(TestWidgetsFlutterBinding.ensureInitialized());
  });
  tearDown(() => native.dispose());

  testWidgets('a seeded book loads and the reader advances words on play', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final tokens = Tokenizer(FrequencySet(const ['the', 'a', 'of', 'and']))
        .tokenize([
          RawBlock(
            '${List.generate(80, (i) => 'alpha').join(' ')}. '
            'A second sentence follows here with more words to read.',
          ),
        ]);

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(libraryRepositoryProvider)
        .insertBook(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Seeded Book',
            format: 'txt',
            tokenCount: tokens.length,
            sentenceCount: 2,
            paragraphCount: 1,
            importedAt: DateTime(2026),
          ),
        );
    final book = (await container
        .read(libraryRepositoryProvider)
        .getBook('b1'))!;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.obsidian),
          home: ReaderScreen(book: book),
        ),
      ),
    );
    await tester.pump(); // resolve the (synchronous) token future
    await tester.pump();

    // The full path worked: DB row → tokens → reader chrome, paused at 0%.
    // The running head sets the title in small capitals.
    expect(find.text('SEEDED BOOK'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Paused: the top-bar chrome is fully visible.
    double topBarOpacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(ReaderTitleLine),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(topBarOpacity(), 1.0);

    // Tapping the reading surface starts playback and drops into Focus Mode,
    // fading the chrome out. (Per-word advancement timing is covered
    // deterministically by rsvp_controller_test with a fake ticker.)
    await tester.tap(find.byType(ReaderGestureLayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(topBarOpacity(), 0.0);
    expect(tester.takeException(), isNull);

    // Tapping again pauses and brings the chrome back.
    await tester.tap(find.byType(ReaderGestureLayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(topBarOpacity(), 1.0);
    expect(tester.takeException(), isNull);
  });

  group('audio mode interruptions', () {
    /// TtsService only registers its platform-event handler after its async
    /// initialize/languages/voices chain resolves, and narration adds more
    /// awaits on top — so let the microtask queue drain across frames rather
    /// than assuming one pump is enough.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    /// Pumps the reader straight into audio mode, paused at the start.
    Future<void> pumpAudioReader(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'app_settings': const AppSettings(
          readingMode: ReaderMode.audio,
        ).encode(),
      });
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final tokens = Tokenizer(FrequencySet(const ['the', 'a', 'of']))
          .tokenize([
            RawBlock('One two three four. Five six seven eight. Nine ten.'),
          ]);

      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(libraryRepositoryProvider)
          .insertBook(
            BooksCompanion.insert(
              id: 'b1',
              title: 'Audio Book',
              format: 'txt',
              tokenCount: tokens.length,
              sentenceCount: 3,
              paragraphCount: 1,
              importedAt: DateTime(2026),
            ),
          );
      final book = (await container
          .read(libraryRepositoryProvider)
          .getBook('b1'))!;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.obsidian),
            home: ReaderScreen(book: book),
          ),
        ),
      );
      await tester.pump();
      // TtsService initializes lazily on its first speak, and only then
      // registers the handler that platform events arrive through. On device
      // that has always happened by the time a call can interrupt anything;
      // here, do it up front so injected events aren't dropped.
      await container.read(ttsServiceProvider).initialize();
      await settle(tester);
    }

    testWidgets('REGRESSION: an interruption ending does not start a reader '
        'the user had paused', (tester) async {
      await pumpAudioReader(tester);
      expect(native.speakCount, 0, reason: 'starts paused');

      // A call arrives and ends while the app sits paused. iOS says
      // shouldResume — but we were never playing, so nothing may start.
      await native.interruptionBegan();
      await settle(tester);
      await native.interruptionEnded();
      await settle(tester);

      expect(
        native.speakCount,
        0,
        reason: 'a paused reader must stay silent after a call ends',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an interruption ending DOES resume a reader that was playing',
        (tester) async {
      await pumpAudioReader(tester);

      await native.remote('play');
      await settle(tester);
      expect(native.speakCount, greaterThan(0));
      final spokenBeforeCall = native.speakCount;

      await native.interruptionBegan();
      await settle(tester);
      await native.interruptionEnded();
      await settle(tester);

      expect(
        native.speakCount,
        greaterThan(spokenBeforeCall),
        reason: 'narration was playing when the call came: resume it',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no resume when iOS withholds shouldResume', (tester) async {
      await pumpAudioReader(tester);

      await native.remote('play');
      await settle(tester);
      final spokenBeforeCall = native.speakCount;

      await native.interruptionBegan();
      await settle(tester);
      await native.interruptionEnded(shouldResume: false);
      await settle(tester);

      expect(native.speakCount, spokenBeforeCall);
      expect(tester.takeException(), isNull);
    });
  });
}
