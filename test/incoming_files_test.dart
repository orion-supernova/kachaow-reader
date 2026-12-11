import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/incoming_files.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A channel whose queue the test fills by hand.
class _FakeChannel implements IncomingFilesChannel {
  final queue = <IncomingFile>[];
  final _available = StreamController<void>.broadcast();

  void send(List<IncomingFile> files) {
    queue.addAll(files);
    _available.add(null);
  }

  @override
  Stream<void> get onAvailable => _available.stream;

  @override
  Future<List<IncomingFile>> takePending() async {
    final out = List.of(queue);
    queue.clear();
    return out;
  }

  @override
  void dispose() => _available.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final en = lookupAppLocalizations(const Locale('en'));

  group('IncomingFile', () {
    test('supported formats follow kSupportedExtensions', () {
      expect(const IncomingFile(name: 'Dune.EPUB').isSupported, isTrue);
      expect(const IncomingFile(name: 'a.b.azw3').isSupported, isTrue);
      expect(const IncomingFile(name: 'notes.md').isSupported, isTrue);
      expect(const IncomingFile(name: 'photo.jpg').isSupported, isFalse);
      expect(const IncomingFile(name: 'README').isSupported, isFalse);
    });
  });

  group('incomingProblemText', () {
    test('nothing wrong, no toast', () {
      expect(
        incomingProblemText(en, unsupported: const [], unreadable: const []),
        isNull,
      );
    });

    test('one unsupported file is named', () {
      final text = incomingProblemText(
        en,
        unsupported: const [IncomingFile(name: 'photo.jpg', path: '/x')],
        unreadable: const [],
      )!;
      expect(text, contains('photo.jpg'));
      expect(text, contains('EPUB'));
    });

    test('several are counted', () {
      final text = incomingProblemText(
        en,
        unsupported: const [
          IncomingFile(name: 'a.jpg', path: '/a'),
          IncomingFile(name: 'b.png', path: '/b'),
        ],
        unreadable: const [IncomingFile(name: 'c.epub')],
      )!;
      expect(text, contains('2 files'));
      expect(text, contains('1 file'));
    });
  });

  group('IncomingFilesChannel', () {
    const name = 'kachaow/incoming_files';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(
      () => messenger.setMockMethodCallHandler(const MethodChannel(name), null),
    );

    test('decodes the native queue', () async {
      messenger.setMockMethodCallHandler(const MethodChannel(name), (
        call,
      ) async {
        expect(call.method, 'takePending');
        return [
          {'name': 'Dune.epub', 'path': '/tmp/x/Dune.epub'},
          {'name': 'broken.pdf', 'path': null},
          'garbage',
        ];
      });
      final channel = IncomingFilesChannel();
      addTearDown(channel.dispose);
      final files = await channel.takePending();
      expect(files.map((f) => f.name), ['Dune.epub', 'broken.pdf']);
      expect(files.first.path, '/tmp/x/Dune.epub');
      expect(files.last.path, isNull);
    });

    test('no plugin (desktop, tests) means no files', () async {
      final channel = IncomingFilesChannel();
      addTearDown(channel.dispose);
      expect(await channel.takePending(), isEmpty);
    });
  });

  testWidgets('an unsupported file from another app gets a friendly toast', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final channel = _FakeChannel();
    final dir = Directory.systemTemp.createTempSync('incoming_test');
    final file = File('${dir.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
    addTearDown(() async {
      await db.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.obsidian),
          home: IncomingFilesListener(
            channel: channel,
            enabled: true,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.runAsync(() async {
      channel.send([IncomingFile(name: 'photo.jpg', path: file.path)]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('photo.jpg'), findsOneWidget);
    expect(channel.queue, isEmpty);
    // Handled, so its copy (the folder the native side made) is removed:
    // that's what takes it off the native queue.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(dir.existsSync(), isFalse);

    // Let the toast time out before the tree goes away.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
