import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/neural_voices.dart';

/// Exercises the REAL isolate extraction path against a real (tiny) .tar.bz2
/// built by system tar, mirroring the sherpa-onnx Piper bundle layout:
///
///   vits-piper-test-voice/test-voice.onnx
///                        /tokens.txt
///                        /espeak-ng-data/phontab
///
/// Every neural voice download used to die the instant its bytes landed with
/// "Illegal argument in isolate message: object is unsendable", because the
/// Isolate.run closure sat in the same scope as a callback capturing `this`
/// and so carried the whole NeuralVoiceStore (and the riverpod element
/// holding a _Future) into the isolate message. Nothing caught it because
/// none of this path ran under test. It does now: if the hand-off is ever
/// moved back inside a method, this test throws.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('neural_voices_test');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('extractVoiceArchive crosses the isolate boundary and unpacks', () async {
    final archive = File('test/fixtures/voice_fixture.tar.bz2');
    expect(archive.existsSync(), isTrue, reason: 'fixture must be checked in');

    final dest = '${tmp.path}/test-voice';
    await extractVoiceArchive(archive.path, dest);

    final modelDir = '$dest/vits-piper-test-voice';
    expect(File('$modelDir/test-voice.onnx').existsSync(), isTrue);
    expect(File('$modelDir/tokens.txt').existsSync(), isTrue);
    expect(Directory('$modelDir/espeak-ng-data').existsSync(), isTrue);
    // Contents survive the round trip, not just the file names.
    expect(
      File('$modelDir/test-voice.onnx').readAsStringSync().trim(),
      'fake onnx model bytes',
    );
    // The intermediate .tar is cleaned up rather than left behind.
    expect(File('${archive.path}.tar').existsSync(), isFalse);
  });

  test('a corrupt archive fails loudly instead of silently unpacking nothing',
      () async {
    // BZip2Decoder.decodeBytes returns EMPTY rather than throwing on a bad
    // stream, which is how a corrupt download used to surface three steps
    // later as a mystery "missing .onnx".
    final bogus = File('${tmp.path}/bogus.tar.bz2')
      ..writeAsBytesSync(List<int>.filled(500, 0x41));
    await expectLater(
      extractVoiceArchive(bogus.path, '${tmp.path}/out'),
      throwsA(isA<StateError>()),
    );
  });
}
