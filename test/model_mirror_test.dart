import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/resumable_download.dart';
import 'package:kachaow_reader/features/audio/model_downloads/model_mirror.dart';
import 'package:kachaow_reader/features/reader/neural_voices.dart';

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('model_mirror_test');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  final good = utf8.encode('BZh9 the real archive');
  final goodSha = sha256.convert(good).toString();
  final mirror = Uri.parse('https://mirror.invalid/a.tar.bz2');
  final origin = Uri.parse('https://origin.invalid/a.tar.bz2');

  group('catalog', () {
    test('every archive the app downloads has a hash and a mirror', () {
      final names = [
        for (final v in kNeuralVoiceCatalog) v.archiveFileName,
        for (final m in kAdvancedModels) m.archiveFileName,
      ];
      expect(names.toSet(), kModelArchiveSha256.keys.toSet());
      for (final sha in kModelArchiveSha256.values) {
        expect(sha, matches(RegExp(r'^[0-9a-f]{64}$')));
      }
      for (final v in kNeuralVoiceCatalog) {
        expect(v.sources.first.host, 'kachaow-models.walhallaa.com');
        expect(v.sources.last.toString(), v.archiveUrl);
        expect(v.sha256, hasLength(64));
      }
      for (final m in kAdvancedModels) {
        expect(m.sources.first.toString(), startsWith(kModelMirrorBase));
        expect(m.sources.last.toString(), m.archiveUrl);
        expect(m.sha256, hasLength(64));
      }
    });
  });

  test('sha256OfFile hashes on a background isolate', () async {
    final f = File('${tmp.path}/x')..writeAsBytesSync(good);
    expect(await sha256OfFile(f.path), goodSha);
  });

  group('fetchVerifiedArchive', () {
    Future<void> Function(Uri, File) server(
      Map<Uri, Object> bySource,
      List<Uri> calls,
    ) => (url, part) async {
      calls.add(url);
      final r = bySource[url]!;
      if (r is Exception) throw r;
      part.writeAsBytesSync(r as List<int>);
    };

    test('uses the mirror when it serves the right bytes', () async {
      final part = File('${tmp.path}/a.part');
      final calls = <Uri>[];
      await fetchVerifiedArchive(
        sources: [mirror, origin],
        part: part,
        fileName: 'a.tar.bz2',
        expectedSha256: goodSha,
        fetch: server({mirror: good, origin: good}, calls),
      );
      expect(calls, [mirror]);
      expect(part.readAsBytesSync(), good);
    });

    test('falls back to the original when the mirror is down', () async {
      final part = File('${tmp.path}/a.part');
      final calls = <Uri>[];
      await fetchVerifiedArchive(
        sources: [mirror, origin],
        part: part,
        fileName: 'a.tar.bz2',
        expectedSha256: goodSha,
        fetch: server({
          mirror: const SocketException('down'),
          origin: good,
        }, calls),
      );
      expect(calls, [mirror, origin]);
      expect(part.readAsBytesSync(), good);
    });

    test('a wrong mirror file is deleted and the original used', () async {
      final part = File('${tmp.path}/a.part');
      final calls = <Uri>[];
      final seenAtOrigin = <bool>[];
      await fetchVerifiedArchive(
        sources: [mirror, origin],
        part: part,
        fileName: 'a.tar.bz2',
        expectedSha256: goodSha,
        fetch: (url, p) async {
          calls.add(url);
          if (url == origin) {
            seenAtOrigin.add(p.existsSync());
            p.writeAsBytesSync(good);
          } else {
            p.writeAsBytesSync(utf8.encode('BZh9 tampered'));
          }
        },
      );
      expect(calls, [mirror, origin]);
      expect(seenAtOrigin, [false], reason: 'origin starts from a clean part');
      expect(part.readAsBytesSync(), good);
    });

    test('a mismatch everywhere deletes the file and says so', () async {
      final part = File('${tmp.path}/a.part');
      await expectLater(
        fetchVerifiedArchive(
          sources: [mirror, origin],
          part: part,
          fileName: 'a.tar.bz2',
          expectedSha256: goodSha,
          fetch: server({
            mirror: utf8.encode('BZh9 nope'),
            origin: utf8.encode('BZh9 nope either'),
          }, []),
        ),
        throwsA(isA<ArchiveIntegrityException>()),
      );
      expect(part.existsSync(), isFalse);
    });

    test('when every source is unreachable, the last error surfaces', () async {
      await expectLater(
        fetchVerifiedArchive(
          sources: [mirror, origin],
          part: File('${tmp.path}/a.part'),
          fileName: 'a.tar.bz2',
          expectedSha256: goodSha,
          fetch: server({
            mirror: const HttpException('HTTP 502'),
            origin: const SocketException('offline'),
          }, []),
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('a pause is never retried on another source', () async {
      final calls = <Uri>[];
      await expectLater(
        fetchVerifiedArchive(
          sources: [mirror, origin],
          part: File('${tmp.path}/a.part'),
          fileName: 'a.tar.bz2',
          expectedSha256: goodSha,
          fetch: server({mirror: const DownloadCancelled()}, calls),
        ),
        throwsA(isA<DownloadCancelled>()),
      );
      expect(calls, [mirror]);
    });
  });

  group('AdvancedVoiceStore with the mirror', () {
    final model = advancedModelById('supertonic3')!;
    final mirrorUrl = model.sources.first;
    final originUrl = model.sources.last;

    /// Streams a fake archive of exactly the model's size (starts "BZh")
    /// in 1 MB chunks, without holding it all in memory.
    http.StreamedResponse archiveResponse() {
      const chunk = 1024 * 1024;
      final buf = Uint8List(chunk)..setAll(0, utf8.encode('BZh9'));
      final rest = Uint8List(chunk);
      Stream<List<int>> body() async* {
        var left = model.archiveBytes;
        var first = true;
        while (left > 0) {
          final n = left < chunk ? left : chunk;
          final src = first ? buf : rest;
          yield n == chunk ? src : Uint8List.sublistView(src, 0, n);
          first = false;
          left -= n;
        }
      }

      return http.StreamedResponse(
        body(),
        200,
        contentLength: model.archiveBytes,
      );
    }

    Future<void> fakeExtract(String _, String dest) async {
      final dir = Directory('$dest/${model.dirName}')
        ..createSync(recursive: true);
      for (final f in model.requiredFiles) {
        File('${dir.path}/$f').createSync(recursive: true);
      }
    }

    test('falls back to the original release when the mirror fails', () async {
      final hosts = <String>[];
      final store = AdvancedVoiceStore(
        rootPath: () async => tmp.path,
        httpClient: () => MockClient.streaming((req, _) async {
          hosts.add(req.url.host);
          if (req.url == mirrorUrl) {
            return http.StreamedResponse(const Stream.empty(), 503);
          }
          expect(req.url, originUrl);
          return archiveResponse();
        }),
        hash: (_) async => model.sha256,
        extract: fakeExtract,
      );
      await store.init();
      await store.download(model.id);
      expect(store.statusOf(model.id), AdvancedModelStatus.ready);
      expect(hosts, [mirrorUrl.host, originUrl.host]);
    });

    test(
      'a hash mismatch fails with the integrity code and cleans up',
      () async {
        var extracted = false;
        final store = AdvancedVoiceStore(
          rootPath: () async => tmp.path,
          sources: (m) => [m.sources.first],
          httpClient: () =>
              MockClient.streaming((req, _) async => archiveResponse()),
          hash: (_) async => '0' * 64,
          extract: (a, d) async => extracted = true,
        );
        await store.init();
        await store.download(model.id);
        expect(store.statusOf(model.id), AdvancedModelStatus.failed);
        expect(store.errorOf(model.id), ArchiveIntegrityException.code);
        expect(store.receivedBytesOf(model.id), 0);
        expect(extracted, isFalse);
        expect(
          File('${tmp.path}/${model.id}.tar.bz2.part').existsSync(),
          isFalse,
        );
      },
    );
  });
}
