import 'redact.dart';

/// How much a log line matters.
enum LogLevel {
  debug('D'),
  info('I'),
  warn('W'),
  error('E');

  const LogLevel(this.letter);

  /// One-letter tag in the formatted line.
  final String letter;
}

/// One log entry: when, how bad, which area ([tag]), what, and structured
/// fields (`key=value`). Formatting scrubs everything (see [Redact]).
class LogRecord {
  LogRecord({
    required this.time,
    required this.level,
    required this.tag,
    required this.message,
    this.fields = const {},
  });

  final DateTime time;
  final LogLevel level;
  final String tag;
  final String message;
  final Map<String, Object?> fields;

  /// Longest message kept per line.
  static const maxMessage = 1500;

  /// Longest field value kept.
  static const maxValue = 400;

  /// `2026-12-12T10:00:00.123Z I dock     open book=#1a2b3c4d state=expanded`
  String format() {
    final b = StringBuffer()
      ..write(time.toUtc().toIso8601String())
      ..write(' ')
      ..write(level.letter)
      ..write(' ')
      ..write(tag.padRight(8))
      ..write(' ')
      ..write(_oneLine(Redact.cap(Redact.scrub(message), maxMessage)));
    fields.forEach((k, v) {
      if (v == null) return;
      b
        ..write(' ')
        ..write(k)
        ..write('=');
      if (Redact.isSensitiveKey(k)) {
        b.write('<redacted>');
        return;
      }
      final value = _oneLine(Redact.cap(Redact.scrub('$v'), maxValue));
      b.write(
        value.contains(' ') || value.isEmpty
            ? '"${value.replaceAll('"', "'")}"'
            : value,
      );
    });
    return b.toString();
  }

  /// Multi-line text (stack traces) stays one log line: `⏎` between lines.
  static String _oneLine(String s) =>
      s.replaceAll('\r', '').replaceAll('\n', ' ⏎ ');
}
