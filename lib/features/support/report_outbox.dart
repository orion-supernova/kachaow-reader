import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/log/logger.dart';
import '../social/social_config.dart';

/// How one send went.
enum ReportSendResult {
  /// The server stored it.
  sent,

  /// Offline, a timeout, a busy server or a rate limit: try again later.
  retryLater,

  /// The server refused it for good (malformed or too large).
  rejected,
}

/// Delivers a report body to the server.
abstract interface class ReportSender {
  Future<ReportSendResult> send(Map<String, Object?> payload);
}

/// `POST <backend>/v1/report` (server/convex/convex/reports/http.ts).
class HttpReportSender implements ReportSender {
  HttpReportSender({
    Uri? endpoint,
    http.Client? client,
    this.timeout = const Duration(seconds: 45),
  }) : endpoint = endpoint ?? Uri.parse('${SocialConfig.backendUrl}/v1/report'),
       _client = client ?? http.Client();

  final Uri endpoint;
  final http.Client _client;
  final Duration timeout;

  @override
  Future<ReportSendResult> send(Map<String, Object?> payload) async {
    final http.Response res;
    try {
      res = await _client
          .post(
            endpoint,
            headers: {'content-type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);
    } catch (error) {
      Log.w('report', 'send failed', {'error': error.runtimeType});
      return ReportSendResult.retryLater;
    }
    final status = res.statusCode;
    if (status == 200) return ReportSendResult.sent;
    String? code;
    try {
      code = ((jsonDecode(res.body) as Map)['error'] as Map)['code'] as String?;
    } catch (_) {}
    Log.w('report', 'server refused', {'status': status, 'code': code});
    if (status == 429 || status == 408 || status >= 500) {
      return ReportSendResult.retryLater;
    }
    // 404 / 405: a server without the route yet; keep it for a later deploy.
    if (status == 404 || status == 405) return ReportSendResult.retryLater;
    return ReportSendResult.rejected;
  }
}

/// What happened to a submitted report.
enum ReportOutcome { sent, queued, rejected }

/// Reports waiting to be sent, one JSON file each, so a report written
/// offline (or while the server is busy) goes out later: at the next
/// launch, when the app comes back to the foreground, or on [flush].
/// Keeps at most [maxQueued] (the oldest are dropped).
class ReportOutbox {
  ReportOutbox({
    required Future<Directory> Function() directory,
    required this.sender,
    this.maxQueued = 5,
  }) : _directory = directory;

  final Future<Directory> Function() _directory;
  final ReportSender sender;
  final int maxQueued;

  Future<void>? _flushing;

  Future<Directory> _dir() async {
    final dir = await _directory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<List<File>> _queued() async {
    final dir = await _dir();
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    final stamped = [for (final f in files) (f, (await f.stat()).modified)]
      ..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final s in stamped) s.$1];
  }

  /// Reports still waiting.
  Future<int> pendingCount() async => (await _queued()).length;

  /// Saves [payload] and tries to send everything waiting. Answers how
  /// this report fared.
  Future<ReportOutcome> submit(Map<String, Object?> payload) async {
    final id = payload['reportId'] as String;
    final dir = await _dir();
    final file = File('${dir.path}/$id.json');
    await file.writeAsString(jsonEncode(payload), flush: true);
    final queued = await _queued();
    final excess = queued.length - maxQueued;
    for (final old in queued.take(excess < 0 ? 0 : excess)) {
      if (old.path != file.path) await old.delete();
    }
    Log.i('report', 'queued', {'report': Log.hash(id)});
    await flush();
    // A flush already under way may have listed the queue before this file.
    if (await file.exists() && !_lastResults.containsKey(id)) await flush();
    if (!await file.exists()) {
      return _lastResults[id] == ReportSendResult.rejected
          ? ReportOutcome.rejected
          : ReportOutcome.sent;
    }
    return ReportOutcome.queued;
  }

  final Map<String, ReportSendResult> _lastResults = {};

  /// Sends what's waiting, oldest first; stops at the first "try later".
  Future<void> flush() => _flushing ??= _flush().whenComplete(() {
    _flushing = null;
  });

  Future<void> _flush() async {
    final files = await _queued();
    for (final f in files) {
      final id = f.uri.pathSegments.last.replaceAll('.json', '');
      Map<String, Object?> payload;
      try {
        payload = (jsonDecode(await f.readAsString()) as Map)
            .cast<String, Object?>();
      } catch (_) {
        await f.delete();
        continue;
      }
      final result = await sender.send(payload);
      _lastResults[id] = result;
      switch (result) {
        case ReportSendResult.sent:
          Log.i('report', 'sent', {'report': Log.hash(id)});
          await f.delete();
        case ReportSendResult.rejected:
          Log.w('report', 'rejected', {'report': Log.hash(id)});
          await f.delete();
        case ReportSendResult.retryLater:
          return;
      }
    }
  }
}

final reportOutboxProvider = Provider<ReportOutbox>(
  (ref) => ReportOutbox(
    directory: () async => Directory(
      '${(await getApplicationSupportDirectory()).path}/report_outbox',
    ),
    sender: HttpReportSender(),
  ),
);

/// Sends queued reports a little after launch and each time the app comes
/// back to the foreground.
void installReportRetry(ReportOutbox outbox) {
  Timer(
    const Duration(seconds: 8),
    () => unawaited(outbox.flush().catchError((_) {})),
  );
  AppLifecycleListener(
    onResume: () => unawaited(outbox.flush().catchError((_) {})),
  );
}
