import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Thrown when a download was cancelled on purpose (the part file is kept).
class DownloadCancelled implements Exception {
  const DownloadCancelled();
  @override
  String toString() => 'Download paused';
}

/// A cancel switch for [downloadResumable].
class DownloadCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// Streams [url] into [part], resuming from whatever [part] already holds
/// with an HTTP `Range` request. A server that ignores the range (200
/// instead of 206) restarts the file from zero; a part that is already
/// complete (416, or [expectedBytes] reached) returns immediately.
///
/// [onProgress] gets (bytes on disk, total or -1), throttled to ~0.5% steps.
/// A connection that drops mid-stream leaves the part on disk for the next
/// attempt and throws; so does [cancel] (as [DownloadCancelled]).
Future<void> downloadResumable({
  required http.Client client,
  required Uri url,
  required File part,
  int? expectedBytes,
  DownloadCancelToken? cancel,
  void Function(int received, int total)? onProgress,
}) async {
  var existing = part.existsSync() ? part.lengthSync() : 0;
  if (expectedBytes != null && existing > expectedBytes) {
    part.deleteSync();
    existing = 0;
  }
  if (expectedBytes != null && existing == expectedBytes) {
    onProgress?.call(existing, expectedBytes);
    return;
  }

  final request = http.Request('GET', url);
  if (existing > 0) request.headers['Range'] = 'bytes=$existing-';
  final response = await client.send(request);

  if (response.statusCode == 416) {
    // Range not satisfiable: the part is already the whole file.
    await response.stream.drain<void>();
    if (expectedBytes == null || existing == expectedBytes) return;
    part.deleteSync();
    throw const HttpException('Download restarted (stale partial file)');
  }
  final resumed = response.statusCode == 206 && existing > 0;
  if (response.statusCode != 200 && !resumed) {
    await response.stream.drain<void>();
    throw HttpException('HTTP ${response.statusCode}', uri: url);
  }

  var received = resumed ? existing : 0;
  var total = -1;
  if (resumed) {
    // "bytes 1000-1999/2000"
    final range = response.headers['content-range'];
    final slash = range?.lastIndexOf('/') ?? -1;
    total =
        (slash >= 0 ? int.tryParse(range!.substring(slash + 1)) : null) ??
        (response.contentLength != null
            ? existing + response.contentLength!
            : -1);
  } else {
    total = response.contentLength ?? -1;
  }
  if (total <= 0 && expectedBytes != null) total = expectedBytes;

  part.parent.createSync(recursive: true);
  final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
  final done = Completer<void>();
  var lastReported = -1.0;
  late final StreamSubscription<List<int>> sub;
  sub = response.stream.listen(
    (chunk) {
      sink.add(chunk);
      received += chunk.length;
      if (onProgress != null) {
        final fraction = total > 0 ? received / total : 0.0;
        if (total <= 0 || fraction - lastReported >= 0.005) {
          lastReported = fraction;
          onProgress(received, total);
        }
      }
    },
    onError: (Object e) {
      if (!done.isCompleted) done.completeError(e);
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    cancelOnError: true,
  );
  cancel?._onCancel = () {
    unawaited(sub.cancel());
    if (!done.isCompleted) done.completeError(const DownloadCancelled());
  };
  if (cancel?.isCancelled ?? false) cancel!._onCancel!();

  try {
    await done.future;
  } finally {
    cancel?._onCancel = null;
    await sink.flush();
    await sink.close();
  }
  onProgress?.call(received, total);

  // A dropped connection can end the stream "cleanly"; never treat a short
  // file as complete.
  if (total > 0 && received < total) {
    throw HttpException('Download incomplete ($received of $total bytes)');
  }
}
