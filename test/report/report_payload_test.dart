import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/features/support/report_payload.dart';
import 'package:kachaow_reader/features/support/screenshot_compress.dart';

const _meta = ReportMeta(
  appVersion: '1.0.35',
  build: '35',
  platform: 'iOS',
  osVersion: 'Version 26.1 (Build 23B85)',
  deviceModel: 'iPhone17,1',
  locale: 'tr-TR',
  theme: 'obsidian',
  readingMode: 'kaChaow.book',
  plan: 'pro',
  textScale: 1.15,
);

Uint8List _jpeg() => Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

/// A photo-like image (noise compresses badly, the worst case).
img.Image _noise(int w, int h) {
  final r = Random(7);
  final image = img.Image(width: w, height: h);
  for (final p in image) {
    p
      ..r = r.nextInt(256)
      ..g = r.nextInt(256)
      ..b = r.nextInt(256);
  }
  return image;
}

void main() {
  group('buildReportPayload', () {
    test('carries the report, meta and base64 screenshots', () {
      final p = buildReportPayload(
        reportId: 'r-123456789',
        deviceId: reportDeviceId('install-uuid'),
        description: '  The app froze after closing a book.  ',
        meta: _meta,
        logs: 'I dock open\n',
        screenshots: [_jpeg()],
      );
      expect(p['reportId'], 'r-123456789');
      expect(p['description'], 'The app froze after closing a book.');
      expect(p['logs'], 'I dock open\n');
      final meta = p['meta']! as Map<String, String>;
      expect(meta['appVersion'], '1.0.35');
      expect(meta['build'], '35');
      expect(meta['platform'], 'iOS');
      expect(meta['readingMode'], 'kaChaow.book');
      expect(meta['plan'], 'pro');
      expect(meta['textScale'], '1.15');
      expect(
        base64Decode((p['screenshots']! as List).single as String),
        _jpeg(),
      );
      // Valid JSON as sent.
      expect(() => jsonEncode(p), returnsNormally);
    });

    test('hashes the install id and never sends it', () {
      final id = reportDeviceId('install-uuid');
      expect(id, hasLength(32));
      expect(id, isNot(contains('install')));
      expect(reportDeviceId('install-uuid'), id);
      final p = buildReportPayload(
        reportId: 'r-123456789',
        deviceId: id,
        description: 'x',
        meta: _meta,
      );
      expect(jsonEncode(p), isNot(contains('install-uuid')));
    });

    test('enforces the server limits', () {
      final p = buildReportPayload(
        reportId: 'r-123456789',
        deviceId: 'd' * 32,
        description: 'a' * 6000,
        meta: _meta,
        logs: List.generate(40000, (i) => 'line $i ${'z' * 40}').join('\n'),
        screenshots: List.generate(5, (_) => _jpeg()),
      );
      expect(
        (p['description']! as String).length,
        ReportLimits.maxDescriptionChars,
      );
      final logs = p['logs']! as String;
      expect(
        utf8.encode(logs).length,
        lessThanOrEqualTo(ReportLimits.maxLogBytes),
      );
      expect(logs, startsWith('line '));
      expect(logs, endsWith('line 39999 ${'z' * 40}'));
      expect(p['screenshots'], hasLength(ReportLimits.maxScreenshots));
    });

    test('leaves logs out when turned off', () {
      final p = buildReportPayload(
        reportId: 'r-123456789',
        deviceId: 'd' * 32,
        description: 'x',
        meta: _meta,
      );
      expect(p.containsKey('logs'), isFalse);
      expect(p['screenshots'], isEmpty);
    });
  });

  group('screenshots', () {
    test('at most three are kept', () {
      final shots = ReportScreenshots();
      expect(shots.addAll([_jpeg(), _jpeg()]), 2);
      expect(shots.room, 1);
      expect(shots.addAll([_jpeg(), _jpeg(), _jpeg()]), 1);
      expect(shots.isFull, isTrue);
      expect(shots.add(_jpeg()), isFalse);
      expect(shots.length, 3);
      shots.removeAt(0);
      expect(shots.isFull, isFalse);
      expect(ReportScreenshots(List.generate(5, (_) => _jpeg())).length, 3);
    });

    test('fitWithin scales the long side to 1600 and never enlarges', () {
      expect(fitWithin(1179, 2556), (738, 1600));
      expect(fitWithin(4032, 3024), (1600, 1200));
      expect(fitWithin(800, 600), (800, 600));
      expect(fitWithin(1600, 10), (1600, 10));
    });

    test('a large photo becomes a JPEG within 1600 px and 600 KB', () {
      final png = img.encodePng(_noise(2400, 1800));
      final out = compressImageBytesSync(png)!;
      expect(out.length, lessThanOrEqualTo(ReportLimits.maxScreenshotBytes));
      expect(out.sublist(0, 3), [0xff, 0xd8, 0xff]);
      final decoded = img.decodeJpg(out)!;
      expect(max(decoded.width, decoded.height), lessThanOrEqualTo(1600));
      expect(decoded.width / decoded.height, closeTo(4 / 3, 0.02));
    });

    test('a small screenshot keeps its size', () {
      final out = encodeForReport(_noise(300, 500));
      final decoded = img.decodeJpg(out)!;
      expect((decoded.width, decoded.height), (300, 500));
    });

    test('undecodable bytes are refused', () {
      expect(compressImageBytesSync(Uint8List.fromList([1, 2, 3])), isNull);
    });
  });

  test('formatBytes', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(320 * 1024), '320 KB');
    expect(formatBytes(1500000), '1.4 MB');
  });
}
