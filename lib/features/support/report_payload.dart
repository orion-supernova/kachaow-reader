import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Limits shared with the server (server/convex/convex/lib/reports/validate.ts).
abstract final class ReportLimits {
  static const maxDescriptionChars = 5000;
  static const maxLogBytes = 1500 * 1000;
  static const maxScreenshots = 3;
  static const maxScreenshotBytes = 600 * 1024;

  /// Screenshots are scaled to at most this many pixels on the long side.
  static const maxScreenshotSide = 1600;
}

/// What a report says about the app and device: version, OS, model,
/// locale, theme, reading mode and plan. Nothing about the person.
class ReportMeta {
  const ReportMeta({
    required this.appVersion,
    required this.build,
    required this.platform,
    required this.osVersion,
    required this.deviceModel,
    required this.locale,
    required this.theme,
    required this.readingMode,
    required this.plan,
    this.textScale,
  });

  final String appVersion;
  final String build;
  final String platform;
  final String osVersion;
  final String deviceModel;
  final String locale;
  final String theme;
  final String readingMode;
  final String plan;
  final double? textScale;

  Map<String, String> toJson() => {
    'appVersion': appVersion,
    'build': build,
    'platform': platform,
    'osVersion': _cut(osVersion, 120),
    'deviceModel': _cut(deviceModel, 60),
    'locale': locale,
    'theme': theme,
    'readingMode': readingMode,
    'plan': plan,
    if (textScale != null) 'textScale': textScale!.toStringAsFixed(2),
  };

  static String _cut(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}

/// The id the server rate-limits on: a hash of the install id (the raw id
/// never leaves the device through a report).
String reportDeviceId(String installId) => sha256
    .convert(utf8.encode('kachaow-report:$installId'))
    .toString()
    .substring(0, 32);

/// The newest part of [logs] that fits in [maxBytes] of UTF-8, starting on
/// a whole line.
String tailLogs(String logs, {int maxBytes = ReportLimits.maxLogBytes}) {
  final bytes = utf8.encode(logs);
  if (bytes.length <= maxBytes) return logs;
  var tail = bytes.sublist(bytes.length - maxBytes);
  final nl = tail.indexOf(10);
  if (nl >= 0 && nl < tail.length - 1) tail = tail.sublist(nl + 1);
  return utf8.decode(tail, allowMalformed: true);
}

/// The JSON body of `POST /v1/report`. Trims the description to the
/// server's limit, keeps the newest logs that fit, and at most three
/// screenshots (already compressed, see `compressScreenshot`).
Map<String, Object?> buildReportPayload({
  required String reportId,
  required String deviceId,
  required String description,
  required ReportMeta meta,
  String? logs,
  List<Uint8List> screenshots = const [],
}) {
  var text = description.trim();
  if (text.length > ReportLimits.maxDescriptionChars) {
    text = text.substring(0, ReportLimits.maxDescriptionChars);
  }
  return {
    'reportId': reportId,
    'deviceId': deviceId,
    'description': text,
    'meta': meta.toJson(),
    if (logs != null && logs.isNotEmpty) 'logs': tailLogs(logs),
    'screenshots': [
      for (final s in screenshots.take(ReportLimits.maxScreenshots))
        base64Encode(s),
    ],
  };
}

/// "320 KB", "1.4 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
