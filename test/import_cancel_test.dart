import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cancellable_isolate.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';

/// An extractor that never finishes on its own: it spins, sending a
/// heartbeat to [beat] every few milliseconds, so the test can see whether
/// the isolate is really gone after a cancel (and not merely ignored).
class _SpinningExtractor implements Extractor {
  const _SpinningExtractor(this.beat);

  final SendPort beat;

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final watch = Stopwatch()..start();
    var last = 0;
    // A synchronous busy loop: no awaits, so only a kill can stop it
    // (cooperative cancellation would never get a look in).
    while (true) {
      if (watch.elapsedMilliseconds - last >= 5) {
        last = watch.elapsedMilliseconds;
        beat.send(last);
      }
    }
  }
}

class _QuickExtractor implements Extractor {
  const _QuickExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async => ExtractionResult(
    blocks: [
      RawBlock(
        'A short and perfectly ordinary paragraph of text that imports '
        'without any trouble at all, long enough to count as a book.',
      ),
    ],
    title: 'Quick',
  );
}

class _FailingExtractor implements Extractor {
  const _FailingExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async => throw const ExtractionException(ImportIssueCode.pdfPassword);
}

Matcher get _cancelled => isA<ExtractionException>().having(
  (e) => e.code,
  'code',
  ImportIssueCode.importCancelled,
);

/// Counts heartbeats arriving on a port.
class _Heart {
  _Heart() {
    port.listen((_) => beats++);
  }

  final port = ReceivePort();
  var beats = 0;

  void close() => port.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('runCancellable', () {
    test('returns the computation result', () async {
      expect(await runCancellable(() => 6 * 7), 42);
      expect(
        await runCancellable(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 'done';
        }, isCancelled: () => false),
        'done',
      );
    });

    test('carries large results back intact', () async {
      final bytes = Uint8List.fromList(List.generate(1 << 20, (i) => i & 255));
      final back = await runCancellable(() => bytes.reversed.toList());
      expect(back.length, bytes.length);
      expect(back.first, 255);
      expect(back.last, 0);
    });

    test('rethrows the original exception type and code', () async {
      await expectLater(
        runCancellable<int>(
          () => throw const ExtractionException(ImportIssueCode.pdfPassword),
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.code,
            'code',
            ImportIssueCode.pdfPassword,
          ),
        ),
      );
      await expectLater(
        runCancellable<int>(() => throw StateError('boom')),
        throwsA(isA<StateError>()),
      );
    });

    test('an unsendable error still surfaces (as text)', () async {
      await expectLater(
        runCancellable<int>(() => throw _Unsendable(ReceivePort())),
        throwsA(predicate((e) => e.toString().contains('unsendable failure'))),
      );
    });

    test('already cancelled: fails at once without spawning', () async {
      var ran = false;
      await expectLater(
        runCancellable(() => ran = true, isCancelled: () => true),
        throwsA(_cancelled),
      );
      expect(ran, isFalse);
    });

    test('kills a busy isolate promptly and it stops working', () async {
      final heart = _Heart();
      addTearDown(heart.close);
      final beat = heart.port.sendPort;
      var cancelled = false;
      final future = runCancellable<int>(() {
        final watch = Stopwatch()..start();
        var last = 0;
        while (true) {
          if (watch.elapsedMilliseconds - last >= 5) {
            last = watch.elapsedMilliseconds;
            beat.send(last);
          }
        }
      }, isCancelled: () => cancelled);

      // Wait until it is demonstrably running.
      while (heart.beats < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final watch = Stopwatch()..start();
      cancelled = true;
      await expectLater(future, throwsA(_cancelled));
      // Returns within a couple of poll intervals.
      expect(watch.elapsedMilliseconds, lessThan(500));

      // Give any in-flight message time to land, then prove silence.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final after = heart.beats;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(heart.beats, after, reason: 'the isolate kept running');
    });

    test('a cancel after completion changes nothing', () async {
      var cancelled = false;
      final value = await runCancellable(
        () => 'ok',
        isCancelled: () => cancelled,
      );
      cancelled = true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(value, 'ok');
    });

    test('many concurrent jobs cancel independently', () async {
      final flags = List.filled(6, false);
      final futures = [
        for (var i = 0; i < 6; i++)
          runCancellable<int>(() async {
            if (i.isEven) {
              await Future<void>.delayed(const Duration(days: 1));
            }
            return i;
          }, isCancelled: () => flags[i]),
      ];
      for (var i = 0; i < 6; i += 2) {
        flags[i] = true;
      }
      // Settle every future at once so no error goes unhandled.
      final outcomes = await Future.wait([
        for (final f in futures) f.then<Object>((v) => v, onError: (e) => e),
      ]);
      for (var i = 0; i < 6; i++) {
        if (i.isEven) {
          expect(outcomes[i], _cancelled);
        } else {
          expect(outcomes[i], i);
        }
      }
    });
  });

  group('IngestionService cancel (every format path)', () {
    setUpAll(() {
      IngestionService.registerExtractor('quicktest', () {
        return const _QuickExtractor();
      });
      IngestionService.registerExtractor('failtest', () {
        return const _FailingExtractor();
      });
    });

    test('a normal import still completes', () async {
      final result = await IngestionService().ingest(
        fileName: 'a.quicktest',
        bytes: Uint8List.fromList(utf8.encode('x')),
        isCancelled: () => false,
      );
      expect(result.title, 'Quick');
      expect(result.tokens, isNotEmpty);
    });

    test('extractor errors keep their code through the isolate', () async {
      await expectLater(
        IngestionService().ingest(
          fileName: 'a.failtest',
          bytes: Uint8List(1),
          isCancelled: () => false,
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.code,
            'code',
            ImportIssueCode.pdfPassword,
          ),
        ),
      );
    });

    test('cancel stops a runaway extraction and returns promptly', () async {
      final heart = _Heart();
      addTearDown(heart.close);
      final beat = heart.port.sendPort;
      IngestionService.registerExtractor(
        'spintest',
        () => _SpinningExtractor(beat),
      );
      var cancelled = false;
      final future = IngestionService().ingest(
        fileName: 'big.spintest',
        bytes: Uint8List(1 << 16),
        isCancelled: () => cancelled,
      );
      while (heart.beats < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final watch = Stopwatch()..start();
      cancelled = true;
      await expectLater(future, throwsA(_cancelled));
      expect(watch.elapsedMilliseconds, lessThan(500));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final after = heart.beats;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(heart.beats, after, reason: 'extraction kept running');
    });

    test('cancelled before start never extracts', () async {
      final heart = _Heart();
      addTearDown(heart.close);
      final beat = heart.port.sendPort;
      IngestionService.registerExtractor(
        'spintest2',
        () => _SpinningExtractor(beat),
      );
      await expectLater(
        IngestionService().ingest(
          fileName: 'big.spintest2',
          bytes: Uint8List(8),
          isCancelled: () => true,
        ),
        throwsA(_cancelled),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(heart.beats, 0);
    });

    test('real TXT import: cancel mid-way and import again', () async {
      final text = List.filled(
        20000,
        'It was a bright cold day in April, and the clocks were striking '
        'thirteen. ',
      ).join();
      final bytes = Uint8List.fromList(utf8.encode(text));
      var cancelled = false;
      final future = IngestionService().ingest(
        fileName: 'long.txt',
        bytes: bytes,
        isCancelled: () => cancelled,
      );
      cancelled = true;
      await expectLater(future, throwsA(_cancelled));
      // The service is reusable afterwards.
      final again = await IngestionService().ingest(
        fileName: 'short.txt',
        bytes: Uint8List.fromList(utf8.encode(text.substring(0, 4000))),
        isCancelled: () => false,
      );
      expect(again.tokens.length, greaterThan(500));
    });
  });
}

class _Unsendable implements Exception {
  _Unsendable(this.port);

  // A ReceivePort can't be sent between isolates.
  final ReceivePort port;

  @override
  String toString() => 'unsendable failure';
}
