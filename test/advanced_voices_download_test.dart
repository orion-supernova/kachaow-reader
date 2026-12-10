import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/resumable_download.dart';

void main() {
  late Directory tmp;
  final payload = List<int>.generate(1000, (i) => i % 251);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('resumable_test');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  /// A server that honours Range like GitHub's CDN.
  http.Client server({bool honourRange = true, List<String>? ranges}) =>
      MockClient.streaming((req, _) async {
        final range = req.headers['Range'];
        ranges?.add(range ?? '');
        if (range != null && honourRange) {
          final from = int.parse(range.substring(6, range.length - 1));
          return http.StreamedResponse(
            Stream.value(payload.sublist(from)),
            206,
            contentLength: payload.length - from,
            headers: {
              'content-range':
                  'bytes $from-${payload.length - 1}/'
                  '${payload.length}',
            },
          );
        }
        return http.StreamedResponse(
          Stream.value(payload),
          200,
          contentLength: payload.length,
        );
      });

  test('resumes a partial file with a Range request', () async {
    final part = File('${tmp.path}/m.part')
      ..writeAsBytesSync(payload.sublist(0, 400));
    final ranges = <String>[];
    final progress = <int>[];
    await downloadResumable(
      client: server(ranges: ranges),
      url: Uri.parse('https://example.invalid/m.tar.bz2'),
      part: part,
      expectedBytes: payload.length,
      onProgress: (r, _) => progress.add(r),
    );
    expect(ranges, ['bytes=400-']);
    expect(part.readAsBytesSync(), payload);
    expect(progress.last, payload.length);
  });

  test('a server ignoring Range restarts the file cleanly', () async {
    final part = File('${tmp.path}/m.part')
      ..writeAsBytesSync(List<int>.filled(300, 9));
    await downloadResumable(
      client: server(honourRange: false),
      url: Uri.parse('https://example.invalid/m'),
      part: part,
      expectedBytes: payload.length,
    );
    expect(part.readAsBytesSync(), payload);
  });

  test('an already complete part needs no request', () async {
    final part = File('${tmp.path}/m.part')..writeAsBytesSync(payload);
    final ranges = <String>[];
    await downloadResumable(
      client: server(ranges: ranges),
      url: Uri.parse('https://example.invalid/m'),
      part: part,
      expectedBytes: payload.length,
    );
    expect(ranges, isEmpty);
  });

  test('a short stream fails but keeps the bytes for the next try', () async {
    final part = File('${tmp.path}/m.part');
    final client = MockClient.streaming(
      (req, _) async => http.StreamedResponse(
        Stream.value(payload.sublist(0, 600)),
        200,
        contentLength: payload.length,
      ),
    );
    await expectLater(
      downloadResumable(
        client: client,
        url: Uri.parse('https://example.invalid/m'),
        part: part,
        expectedBytes: payload.length,
      ),
      throwsA(isA<HttpException>()),
    );
    expect(part.lengthSync(), 600);
  });

  test('cancel pauses and keeps the partial file', () async {
    final part = File('${tmp.path}/m.part');
    final gate = StreamController<List<int>>();
    final client = MockClient.streaming(
      (req, _) async => http.StreamedResponse(
        gate.stream,
        200,
        contentLength: payload.length,
      ),
    );
    final token = DownloadCancelToken();
    final future = downloadResumable(
      client: client,
      url: Uri.parse('https://example.invalid/m'),
      part: part,
      expectedBytes: payload.length,
      cancel: token,
    );
    await Future<void>.delayed(Duration.zero);
    gate.add(payload.sublist(0, 250));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    token.cancel();
    await expectLater(future, throwsA(isA<DownloadCancelled>()));
    expect(part.lengthSync(), 250);
    await gate.close();
  });

  group('AdvancedVoiceStore', () {
    test('catalog sizes and voices are consistent', () {
      for (final m in kAdvancedModels) {
        expect(m.archiveUrl, startsWith('https://'));
        expect(m.archiveBytes, greaterThan(100 * 1024 * 1024));
        expect(kAdvancedVoices.where((v) => v.modelId == m.id), isNotEmpty);
      }
      final ids = kAdvancedVoices.map((v) => v.id).toSet();
      expect(ids.length, kAdvancedVoices.length);
      expect(advancedModelById('supertonic3')!.speaks('tr-TR'), isTrue);
      expect(advancedModelById('kokoro1')!.speaks('tr'), isFalse);
    });

    test('a pause leaves the model resumable; init sees the part', () async {
      final model = kAdvancedModels.first;
      final gate = StreamController<List<int>>();
      final store = AdvancedVoiceStore(
        rootPath: () async => tmp.path,
        httpClient: () => MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            gate.stream,
            200,
            contentLength: model.archiveBytes,
          ),
        ),
        extract: (_, _) async {},
      );
      await store.init();
      expect(store.statusOf(model.id), AdvancedModelStatus.notDownloaded);
      final run = store.download(model.id);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(store.statusOf(model.id), AdvancedModelStatus.downloading);
      gate.add(List<int>.filled(4096, 1));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      store.pause(model.id);
      await run;
      expect(store.statusOf(model.id), AdvancedModelStatus.paused);
      expect(store.receivedBytesOf(model.id), 4096);
      expect(store.progressOf(model.id), greaterThan(0));
      await gate.close();

      final fresh = AdvancedVoiceStore(rootPath: () async => tmp.path);
      await fresh.init();
      expect(fresh.statusOf(model.id), AdvancedModelStatus.paused);
      expect(fresh.receivedBytesOf(model.id), 4096);

      await fresh.delete(model.id);
      expect(fresh.statusOf(model.id), AdvancedModelStatus.notDownloaded);
      expect(
        File('${tmp.path}/${model.id}.tar.bz2.part').existsSync(),
        isFalse,
      );
    });

    test('a ready model on disk is found and yields specs', () async {
      final model = advancedModelById('supertonic3')!;
      final dir = Directory('${tmp.path}/${model.id}/${model.dirName}')
        ..createSync(recursive: true);
      for (final f in model.requiredFiles) {
        File('${dir.path}/$f').createSync(recursive: true);
      }
      final store = AdvancedVoiceStore(rootPath: () async => tmp.path);
      await store.init();
      expect(store.statusOf(model.id), AdvancedModelStatus.ready);
      expect(store.specFor('supertonic3-3')?.sid, 3);
      expect(store.specFor('kokoro-3'), isNull, reason: 'not downloaded');
    });
  });
}
