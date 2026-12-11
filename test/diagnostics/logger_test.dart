import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/log/log.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kachaow_log_test');
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  group('LogFileSink', () {
    test('rotates into two files and never exceeds the cap', () async {
      final sink = LogFileSink(tmp, maxFileBytes: 4000, flushBytes: 1 << 30);
      for (var i = 0; i < 500; i++) {
        sink.add('line $i ${'x' * 40}');
        if (i % 25 == 0) await sink.flush();
      }
      await sink.flush();
      expect(await sink.current.exists(), isTrue);
      expect(await sink.previous.exists(), isTrue);
      expect(await sink.current.length(), lessThanOrEqualTo(4000));
      expect(await sink.previous.length(), lessThanOrEqualTo(4000));
      final files = tmp.listSync().whereType<File>().toList();
      expect(files, hasLength(2));

      // The newest lines survive, oldest first, the earliest are gone.
      final text = await sink.read();
      expect(text, contains('line 499 '));
      expect(text, isNot(contains('line 0 ')));
      final numbers = RegExp(
        r'line (\d+) ',
      ).allMatches(text).map((m) => int.parse(m[1]!)).toList();
      expect(numbers, orderedEquals([...numbers]..sort()));
    });

    test('batches lines until the interval or the size threshold', () async {
      final sink = LogFileSink(
        tmp,
        flushInterval: const Duration(milliseconds: 20),
        flushBytes: 100,
      );
      sink.add('a');
      expect(await sink.current.exists(), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(await sink.current.readAsString(), 'a\n');
      sink.add('b' * 120); // over flushBytes: written at once
      await sink.flush();
      expect(await sink.current.readAsString(), 'a\n${'b' * 120}\n');
    });

    test('read() keeps the newest part, starting on a whole line', () async {
      final sink = LogFileSink(tmp);
      for (var i = 0; i < 100; i++) {
        sink.add('entry-$i');
      }
      final text = await sink.read(maxBytes: 60);
      expect(text.length, lessThanOrEqualTo(60));
      expect(text, startsWith('entry-'));
      expect(text.trimRight(), endsWith('entry-99'));
      await sink.clear();
      expect(await sink.read(), isEmpty);
    });
  });

  group('AppLogger', () {
    test('keeps a bounded ring buffer and exports it without a file', () async {
      var t = DateTime.utc(2026, 12, 12, 10);
      final log = AppLogger(clock: () => t, ringSize: 3)..echo = false;
      for (var i = 0; i < 5; i++) {
        t = t.add(const Duration(seconds: 1));
        log.log(LogLevel.info, 'dock', 'step $i');
      }
      expect(log.recent.map((r) => r.message), ['step 2', 'step 3', 'step 4']);
      final text = await log.export();
      expect(text, contains('2026-12-12T10:00:05.000Z I dock     step 4'));
      expect(text, isNot(contains('step 1')));
    });

    test('drops lines below the minimum level', () {
      final log = AppLogger()
        ..echo = false
        ..minLevel = LogLevel.warn;
      log.log(LogLevel.info, 'a', 'quiet');
      log.log(LogLevel.error, 'a', 'loud');
      expect(log.recent.map((r) => r.message), ['loud']);
    });

    test('writes through to the file once attached', () async {
      final log = AppLogger()..echo = false;
      log.log(LogLevel.info, 'app', 'before');
      log.attachSink(LogFileSink(tmp));
      log.log(
        LogLevel.error,
        'app',
        'after',
        error: StateError('boom'),
        stack: StackTrace.current,
      );
      final text = await log.export();
      expect(text, contains('I app      before'));
      expect(text, contains('E app      after error=StateError'));
      expect(text, contains('stack='));
      expect(text.trim().split('\n'), hasLength(2));
    });
  });

  group('redaction', () {
    test('masks emails, tokens, keys and long ids', () {
      const raw =
          'user ada@example.com Authorization: Bearer abc.def.ghi '
          'jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NSJ9.c2lnbmF0dXJl '
          'token=s3cr3t-value api_key: "sk_live_1234567890abcdef" '
          'id 3f2b9c1e-8a7d-4e6f-9b0a-1c2d3e4f5a6b done';
      final s = Redact.scrub(raw);
      expect(s, isNot(contains('ada@example.com')));
      expect(s, contains('<email>'));
      expect(s, isNot(contains('abc.def.ghi')));
      expect(s, isNot(contains('eyJhbGci')));
      expect(s, isNot(contains('s3cr3t')));
      expect(s, isNot(contains('sk_live')));
      expect(s, isNot(contains('3f2b9c1e-8a7d')));
      expect(s, contains('done'));
    });

    test('keeps ordinary diagnostics readable', () {
      const raw =
          '_ReaderDockHostState._close (package:kachaow_reader/features/player/reader_dock.dart:276:5)';
      expect(Redact.scrub(raw), raw);
    });

    test('drops sensitive fields whole and hashes ids', () {
      final line = LogRecord(
        time: DateTime.utc(2026),
        level: LogLevel.info,
        tag: 'ask',
        message: 'sent',
        fields: {
          'question': 'What happens to Genly Ai?',
          'title': 'The Left Hand of Darkness',
          'bookText': 'It was a cold day',
          'book': Log.hash('book-id-1'),
          'mode': 'audio',
        },
      ).format();
      expect(line, isNot(contains('Genly')));
      expect(line, isNot(contains('Darkness')));
      expect(line, isNot(contains('cold day')));
      expect(line, contains('question=<redacted>'));
      expect(line, contains('mode=audio'));
      expect(line, contains(RegExp(r'book=#[0-9a-f]{8}')));
      expect(Log.hash('book-id-1'), Log.hash('book-id-1'));
      expect(Log.hash('book-id-1'), isNot(Log.hash('book-id-2')));
    });

    test('keeps every record on one line and caps its length', () {
      final line = LogRecord(
        time: DateTime.utc(2026),
        level: LogLevel.warn,
        tag: 'print',
        message: 'first\nsecond ${'y' * 5000}',
      ).format();
      expect(line, isNot(contains('\n')));
      expect(line, contains('first ⏎ second'));
      expect(line.length, lessThan(LogRecord.maxMessage + 100));
    });
  });
}
