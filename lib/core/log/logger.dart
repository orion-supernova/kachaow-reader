import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'log_file_sink.dart';
import 'log_record.dart';
import 'redact.dart';

/// The app's logger: leveled, tagged, timestamped lines with structured
/// fields, kept in a ring buffer in memory and, once [attachSink] runs, in
/// a rotating file (see [LogFileSink]). Use it through [Log].
class AppLogger {
  AppLogger({DateTime Function()? clock, this.ringSize = 1500})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Records kept in memory.
  final int ringSize;

  final ListQueue<LogRecord> _ring = ListQueue<LogRecord>();
  LogFileSink? _sink;

  /// Lines below this level are dropped.
  LogLevel minLevel = LogLevel.debug;

  /// Echo lines to the developer console (debug builds).
  bool echo = kDebugMode;

  LogFileSink? get sink => _sink;

  /// Starts writing to [sink] (the ring buffer's lines go first).
  void attachSink(LogFileSink sink) {
    _sink = sink;
    for (final r in _ring) {
      sink.add(r.format());
    }
  }

  /// The most recent records, oldest first.
  List<LogRecord> get recent => List.unmodifiable(_ring);

  void log(
    LogLevel level,
    String tag,
    String message, {
    Map<String, Object?> fields = const {},
    Object? error,
    StackTrace? stack,
  }) {
    if (level.index < minLevel.index) return;
    final all = <String, Object?>{...fields};
    if (error != null) {
      all['error'] = error.runtimeType.toString();
      all['detail'] = Redact.cap('$error', 600);
    }
    if (stack != null) all['stack'] = _topFrames(stack);
    final record = LogRecord(
      time: _clock(),
      level: level,
      tag: tag,
      message: message,
      fields: all,
    );
    _ring.addLast(record);
    while (_ring.length > ringSize) {
      _ring.removeFirst();
    }
    String? line;
    if (_sink != null) _sink!.add(line = record.format());
    if (echo) developer.log(line ?? record.format(), name: 'kachaow');
  }

  /// The first frames of [stack], one line.
  static String _topFrames(StackTrace stack, [int count = 12]) => stack
      .toString()
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(count)
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .join(' | ');

  /// The log as text, oldest first, at most [maxBytes] (the newest part):
  /// the files when attached, else the ring buffer.
  Future<String> export({int maxBytes = 1500 * 1000}) async {
    final sink = _sink;
    if (sink != null) {
      try {
        return await sink.read(maxBytes: maxBytes);
      } catch (_) {
        // Unreadable files: the ring buffer below.
      }
    }
    final lines = _ring.map((r) => r.format()).toList();
    var text = lines.isEmpty ? '' : '${lines.join('\n')}\n';
    while (text.length > maxBytes && lines.isNotEmpty) {
      lines.removeAt(0);
      text = '${lines.join('\n')}\n';
    }
    return text;
  }

  /// Drops every record (tests).
  @visibleForTesting
  void reset() {
    _ring.clear();
    _sink = null;
  }
}

/// Shorthand for the app's [AppLogger]:
/// `Log.i('dock', 'open', {'book': Log.hash(book.id)})`.
///
/// Never log book text, questions, tokens, keys, emails or names; ids go
/// through [hash].
abstract final class Log {
  static AppLogger instance = AppLogger();

  static void d(
    String tag,
    String message, [
    Map<String, Object?> f = const {},
  ]) => instance.log(LogLevel.debug, tag, message, fields: f);

  static void i(
    String tag,
    String message, [
    Map<String, Object?> f = const {},
  ]) => instance.log(LogLevel.info, tag, message, fields: f);

  static void w(
    String tag,
    String message, [
    Map<String, Object?> f = const {},
  ]) => instance.log(LogLevel.warn, tag, message, fields: f);

  static void e(
    String tag,
    String message, {
    Object? error,
    StackTrace? stack,
    Map<String, Object?> fields = const {},
  }) => instance.log(
    LogLevel.error,
    tag,
    message,
    fields: fields,
    error: error,
    stack: stack,
  );

  /// A short, stable stand-in for an id (book ids, report ids).
  static String hash(String id) => Redact.hashId(id);
}
