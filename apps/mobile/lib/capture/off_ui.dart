import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// Whether [runOffUi] moves work to a worker isolate: on the phone only
/// (`Platform.isAndroid`), and not after a worker failed ([offUiFailed]).
/// Tests (they have a root token, but not Android) and the preview keep work
/// on the calling isolate, where their fake channels live.
bool get offUiAvailable => Platform.isAndroid && !offUiFailed && RootIsolateToken.instance != null;

/// A worker failed for a reason of its own ([WorkerFailed], not the work's:
/// e.g. something not sendable, an isolate that ended without a result):
/// work runs on the calling isolate for the rest of the session.
bool offUiFailed = false;

/// Runs [body] on a short-lived worker isolate that can still call the app's
/// platform channels (`CaptureApi`: the worker calls
/// `BackgroundIsolateBinaryMessenger.ensureInitialized` with the root
/// isolate's token), and returns its result.
/// Long synchronous Dart (mapping the ledger's rows, decoding stored
/// readings, building the screens' snapshot, parsing messages) then never
/// holds up a frame (PERF-1). [body] and what it returns must be sendable
/// (no open ledger, sockets or closures over widgets): pass plain values and
/// open what it needs inside it. Without a worker ([enabled] false, by
/// default off the phone; or no root token) it runs here.
///
/// [body]'s own errors (a [PlatformException], a `FormatException` from a
/// stored reading, ...) are caught on the worker, sent back and rethrown
/// here as they are. Only the worker itself failing (`Isolate.run`: a result
/// that cannot be sent, the isolate ending without one, a spawn that failed)
/// throws [WorkerFailed].
Future<T> runOffUi<T>(FutureOr<T> Function() body, {String debugName = 'money-worker', bool? enabled}) async {
  final token = RootIsolateToken.instance;
  if (!(enabled ?? offUiAvailable) || token == null) return body();
  final _Outcome<T> outcome;
  try {
    outcome = await Isolate.run(() async {
      BackgroundIsolateBinaryMessenger.ensureInitialized(token);
      try {
        return _Done<T>(await body());
      } on Object catch (e, stack) {
        return _Failed<T>(e, stack.toString());
      }
    }, debugName: debugName);
  } on Object catch (e) {
    throw WorkerFailed(e.runtimeType);
  }
  return switch (outcome) {
    _Done(:final value) => value,
    _Failed(:final error, :final stack) => Error.throwWithStackTrace(error, StackTrace.fromString(stack)),
  };
}

/// The worker isolate itself failed (not the work it ran): [cause] is the
/// error's type only (never its message, which may quote what was sent).
class WorkerFailed implements Exception {
  const WorkerFailed(this.cause);
  final Type cause;

  @override
  String toString() => 'WorkerFailed($cause)';
}

/// What the worker sends back: the value, or the body's own error (its
/// stack as text: a `StackTrace` is not always sendable).
sealed class _Outcome<T> {
  const _Outcome();
}

final class _Done<T> extends _Outcome<T> {
  const _Done(this.value);
  final T value;
}

final class _Failed<T> extends _Outcome<T> {
  const _Failed(this.error, this.stack);
  final Object error;
  final String stack;
}

/// [runOffUi] with a way back, for work that must not be lost to a worker
/// failing: [body] is told whether it runs on the worker. If the worker
/// itself fails ([WorkerFailed]), workers stay off for the session
/// ([offUiFailed]) and [body] runs here once. The work's own errors come
/// back as they are, with no retry and no latch. [body] must be made in a
/// top-level function from plain arguments (see [runOffUi]).
Future<T> runOffUiOrHere<T>(
  FutureOr<T> Function(bool inWorker) body, {
  String debugName = 'money-worker',
  bool? enabled,
}) async {
  if (!(enabled ?? offUiAvailable) || offUiFailed) return body(false);
  try {
    return await _onWorker(body, debugName);
  } on WorkerFailed catch (e) {
    // The type only: never content.
    debugPrint('Worker failed: ${e.cause}');
    offUiFailed = true;
    return body(false);
  }
}

/// Top-level, so the worker's closure carries [body] and nothing else.
Future<T> _onWorker<T>(FutureOr<T> Function(bool inWorker) body, String debugName) =>
    runOffUi(() => body(true), debugName: debugName, enabled: true);
