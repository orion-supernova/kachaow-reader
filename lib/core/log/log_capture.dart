import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'hang_detector.dart';
import 'log_file_sink.dart';
import 'logger.dart';
import 'redact.dart';
import 'tap_probe.dart';

/// Where the log files live: `<app support>/logs/app.log` and `app.1.log`.
Future<Directory> logDirectory() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/logs');

/// Points the logger at its files. Failing that (no file system), the
/// in-memory ring buffer still works.
Future<void> initLogFiles() async {
  try {
    Log.instance.attachSink(LogFileSink(await logDirectory()));
  } catch (error) {
    Log.w('log', 'no log file', {'error': error.runtimeType});
  }
}

/// Records framework errors, uncaught async errors and `debugPrint` output.
/// Chains to whatever handlers were there before.
void installErrorCapture() {
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    Log.e(
      'flutter',
      details.exceptionAsString(),
      error: details.exception,
      stack: details.stack,
      fields: {
        'lib': details.library,
        'context': details.context?.toDescription(),
      },
    );
    previousFlutter?.call(details);
  };

  final dispatcher = PlatformDispatcher.instance;
  final previousPlatform = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    Log.e('uncaught', 'platform error', error: error, stack: stack);
    return previousPlatform?.call(error, stack) ?? false;
  };

  final previousPrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) Log.d('print', Redact.cap(message, 300));
    previousPrint(message, wrapWidth: wrapWidth);
  };
}

/// For `runZonedGuarded` around the app: errors no one awaited.
void logZoneError(Object error, StackTrace stack) =>
    Log.e('zone', 'uncaught error', error: error, stack: stack);

/// Lifecycle, memory pressure, the UI-thread heartbeat ([HangDetector]) and
/// the dead-tap probe ([TapProbe]). Call once after the binding is ready.
void installRuntimeDiagnostics() {
  final binding = WidgetsBinding.instance;
  final hang = HangDetector(
    onHang: (gap) => Log.w('hang', 'ui thread stalled', {
      'ms': gap.inMilliseconds,
      'lifecycle': binding.lifecycleState?.name,
    }),
  );
  binding.addObserver(_DiagnosticsObserver(hang));
  // Frames are heartbeats too (cheap: a clock read).
  binding.addPersistentFrameCallback((_) => hang.beat());
  final state = binding.lifecycleState;
  hang.foreground = state == null || state == AppLifecycleState.resumed;
  TapProbe.instance.install();
  Log.i('app', 'start', {
    'os': Platform.operatingSystem,
    'osVersion': Platform.operatingSystemVersion,
    'mode': kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug'),
    'locale': PlatformDispatcher.instance.locale.toLanguageTag(),
    'scheduler': SchedulerBinding.instance.schedulerPhase.name,
  });
}

class _DiagnosticsObserver with WidgetsBindingObserver {
  _DiagnosticsObserver(this.hang);

  final HangDetector hang;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    Log.i('lifecycle', state.name);
    hang.foreground = state == AppLifecycleState.resumed;
    // The log is on disk before the OS may suspend or end the app.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(Log.instance.sink?.flush());
    }
  }

  @override
  void didHaveMemoryPressure() => Log.w('memory', 'pressure');
}
