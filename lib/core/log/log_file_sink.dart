import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The log on disk: two files that rotate (`app.log`, then `app.1.log`
/// once it fills), so the total stays under 2 × [maxFileBytes].
///
/// Lines are batched in memory and appended every [flushInterval] (or once
/// [flushBytes] pile up); dart:io does the writing on its own threads, so
/// logging never blocks a frame. Writes are chained, never interleaved.
class LogFileSink {
  LogFileSink(
    this.directory, {
    this.maxFileBytes = 750 * 1024,
    this.flushInterval = const Duration(seconds: 2),
    this.flushBytes = 32 * 1024,
  });

  final Directory directory;
  final int maxFileBytes;
  final Duration flushInterval;
  final int flushBytes;

  File get current => File('${directory.path}/app.log');
  File get previous => File('${directory.path}/app.1.log');

  final List<String> _pending = [];
  int _pendingBytes = 0;
  int? _currentSize;
  Timer? _timer;
  Future<void> _chain = Future<void>.value();

  /// Queues one line (without its newline).
  void add(String line) {
    _pending.add(line);
    _pendingBytes += line.length + 1;
    if (_pendingBytes >= flushBytes) {
      unawaited(flush());
    } else {
      _timer ??= Timer(flushInterval, () => unawaited(flush()));
    }
  }

  /// Writes what's queued; completes once it is on disk.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (_pending.isEmpty) return _chain;
    final data = utf8.encode('${_pending.join('\n')}\n');
    _pending.clear();
    _pendingBytes = 0;
    return _chain = _chain.then((_) => _write(data)).catchError((_) {});
  }

  Future<void> _write(List<int> data) async {
    if (!await directory.exists()) await directory.create(recursive: true);
    var size = _currentSize ??= await current.exists()
        ? await current.length()
        : 0;
    if (size > 0 && size + data.length > maxFileBytes) {
      if (await previous.exists()) await previous.delete();
      await current.rename(previous.path);
      size = 0;
    }
    // A single batch larger than a file keeps only its tail.
    final bytes = data.length > maxFileBytes
        ? data.sublist(data.length - maxFileBytes)
        : data;
    await current.writeAsBytes(bytes, mode: FileMode.append, flush: true);
    _currentSize = size + bytes.length;
  }

  /// Both files, oldest first, at most [maxBytes] (the newest part).
  Future<String> read({int? maxBytes}) async {
    await flush();
    await _chain;
    final out = BytesBuilder(copy: false);
    for (final f in [previous, current]) {
      if (await f.exists()) out.add(await f.readAsBytes());
    }
    var bytes = out.takeBytes();
    if (maxBytes != null && bytes.length > maxBytes) {
      bytes = bytes.sublist(bytes.length - maxBytes);
      // Start on a whole line.
      final nl = bytes.indexOf(10);
      if (nl >= 0 && nl < bytes.length - 1) bytes = bytes.sublist(nl + 1);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Deletes both files.
  Future<void> clear() async {
    _pending.clear();
    _pendingBytes = 0;
    await _chain;
    for (final f in [previous, current]) {
      if (await f.exists()) await f.delete();
    }
    _currentSize = 0;
  }
}
