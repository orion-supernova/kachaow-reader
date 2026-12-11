import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/support/report_outbox.dart';

class _FakeSender implements ReportSender {
  final List<String> sent = [];
  ReportSendResult next = ReportSendResult.sent;

  @override
  Future<ReportSendResult> send(Map<String, Object?> payload) async {
    if (next == ReportSendResult.sent) sent.add(payload['reportId']! as String);
    return next;
  }
}

Map<String, Object?> _report(String id) => {
  'reportId': id,
  'deviceId': 'd' * 32,
  'description': 'Stuck after closing a book.',
};

void main() {
  late Directory tmp;
  late _FakeSender sender;
  late ReportOutbox outbox;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('kachaow_outbox_test');
    sender = _FakeSender();
    outbox = ReportOutbox(directory: () async => tmp, sender: sender);
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('online: sent at once and nothing stays queued', () async {
    expect(await outbox.submit(_report('report-0001')), ReportOutcome.sent);
    expect(sender.sent, ['report-0001']);
    expect(await outbox.pendingCount(), 0);
  });

  test('offline: queued, then sent oldest first on a later flush', () async {
    sender.next = ReportSendResult.retryLater;
    expect(await outbox.submit(_report('report-0001')), ReportOutcome.queued);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await outbox.submit(_report('report-0002')), ReportOutcome.queued);
    expect(await outbox.pendingCount(), 2);

    sender.next = ReportSendResult.sent;
    await outbox.flush();
    expect(sender.sent, ['report-0001', 'report-0002']);
    expect(await outbox.pendingCount(), 0);
  });

  test('a refused report is dropped, not retried forever', () async {
    sender.next = ReportSendResult.rejected;
    expect(await outbox.submit(_report('report-0001')), ReportOutcome.rejected);
    expect(await outbox.pendingCount(), 0);
  });

  test('keeps at most five waiting', () async {
    sender.next = ReportSendResult.retryLater;
    for (var i = 0; i < 7; i++) {
      await outbox.submit(_report('report-000$i'));
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    expect(await outbox.pendingCount(), 5);
    sender.next = ReportSendResult.sent;
    await outbox.flush();
    expect(sender.sent.first, 'report-0002');
    expect(sender.sent.last, 'report-0006');
  });

  group('HttpReportSender', () {
    Future<ReportSendResult> send(http.Response Function(http.Request) answer) {
      final client = MockClient((req) async => answer(req));
      return HttpReportSender(
        endpoint: Uri.parse('https://api.example/v1/report'),
        client: client,
      ).send(_report('report-0001'));
    }

    test('posts JSON and maps the answers', () async {
      late http.Request seen;
      expect(
        await send((r) {
          seen = r;
          return http.Response('{"ok":true}', 200);
        }),
        ReportSendResult.sent,
      );
      expect(seen.method, 'POST');
      expect(seen.url.path, '/v1/report');
      expect((jsonDecode(seen.body) as Map)['reportId'], 'report-0001');

      String err(String code) => jsonEncode({
        'error': {'code': code},
      });
      expect(
        await send((_) => http.Response(err('rate_limited'), 429)),
        ReportSendResult.retryLater,
      );
      expect(
        await send((_) => http.Response('busy', 503)),
        ReportSendResult.retryLater,
      );
      expect(
        await send((_) => http.Response(err('logs_too_large'), 413)),
        ReportSendResult.rejected,
      );
      expect(
        await send((_) => http.Response(err('invalid_request'), 400)),
        ReportSendResult.rejected,
      );
      expect(
        await send((_) => throw const SocketException('offline')),
        ReportSendResult.retryLater,
      );
    });
  });
}
