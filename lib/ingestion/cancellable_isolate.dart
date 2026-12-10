import 'dart:async';
import 'dart:isolate';

import 'extractors/extractor.dart';

/// How often [runCancellable] polls its `isCancelled` callback. Cheap (a
/// bool read on the main isolate) and well under the ~100 ms a tap needs
/// to feel instant.
const Duration kCancelPollInterval = Duration(milliseconds: 40);

/// Runs [computation] in a freshly spawned isolate, like [Isolate.run],
/// but one that can be killed.
///
/// [Isolate.run] gives no handle on its isolate, so a cancelled import
/// used to keep parsing in the background until it finished. Here
/// [isCancelled] is polled every [pollInterval]; once it reports true the
/// isolate is killed immediately (its heap — the copied file bytes, the
/// half-built blocks — is freed with it) and the returned future fails
/// with an [ExtractionException] carrying [ImportIssueCode.importCancelled].
///
/// The computation and everything it captures must be sendable, exactly as
/// with [Isolate.run]. Errors thrown inside the isolate are rethrown here
/// with their original type when the error object itself can cross the
/// isolate boundary (ExtractionException and friends can), else as a
/// [RemoteError].
Future<R> runCancellable<R>(
  FutureOr<R> Function() computation, {
  bool Function()? isCancelled,
  Duration pollInterval = kCancelPollInterval,
  String? debugName,
}) async {
  if (isCancelled?.call() ?? false) {
    throw const ExtractionException(ImportIssueCode.importCancelled);
  }
  final result = Completer<R>();
  final port = RawReceivePort();
  Isolate? isolate;
  Timer? poll;

  void finish() {
    poll?.cancel();
    port.close();
  }

  port.handler = (Object? message) {
    if (result.isCompleted) return;
    finish();
    switch (message) {
      // onExit without a reply: the isolate died (killed elsewhere, or
      // ran out of memory).
      case null:
        result.completeError(
          RemoteError('Computation ended without result', ''),
        );
      case _Ok(:final value):
        result.complete(value as R);
      case _Failed(:final error, :final stack):
        result.completeError(error, stack);
      case [final String error, final String? stack]:
        // An uncaught error reported through onError.
        result.completeError(
          RemoteError(error, stack ?? ''),
          StackTrace.fromString(stack ?? ''),
        );
      default:
        result.completeError(StateError('Unexpected isolate message'));
    }
  };

  try {
    isolate = await Isolate.spawn<_Job<R>>(
      _entry<R>,
      _Job<R>(computation, port.sendPort),
      onExit: port.sendPort,
      onError: port.sendPort,
      errorsAreFatal: true,
      debugName: debugName ?? 'ingest',
    );
  } catch (_) {
    finish();
    rethrow;
  }

  if (isCancelled != null) {
    poll = Timer.periodic(pollInterval, (_) {
      if (result.isCompleted || !isCancelled()) return;
      isolate?.kill(priority: Isolate.immediate);
      finish();
      result.completeError(
        const ExtractionException(ImportIssueCode.importCancelled),
      );
    });
  }
  return result.future;
}

class _Job<R> {
  const _Job(this.computation, this.reply);

  final FutureOr<R> Function() computation;
  final SendPort reply;
}

final class _Ok {
  const _Ok(this.value);
  final Object? value;
}

final class _Failed {
  const _Failed(this.error, this.stack);
  final Object error;
  final StackTrace? stack;
}

Future<void> _entry<R>(_Job<R> job) async {
  Object message;
  try {
    message = _Ok(await job.computation());
  } catch (e, s) {
    message = _Failed(e, s);
  }
  try {
    Isolate.exit(job.reply, message);
  } catch (_) {
    // The error object couldn't be sent (it holds something unsendable):
    // fall back to its text so the caller still learns what went wrong.
    final fallback = message is _Failed
        ? _Failed(RemoteError('${message.error}', '${message.stack}'), null)
        : _Failed(StateError('Result could not be sent'), null);
    Isolate.exit(job.reply, fallback);
  }
}
