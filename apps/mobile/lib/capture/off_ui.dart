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

/// A worker failed for a reason of its own (not the work's: e.g. something
/// not sendable, an isolate that ended without a result): work runs on the
/// calling isolate for the rest of the session.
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
Future<T> runOffUi<T>(FutureOr<T> Function() body, {String debugName = 'money-worker', bool? enabled}) async {
  final token = RootIsolateToken.instance;
  if (!(enabled ?? offUiAvailable) || token == null) return body();
  return Isolate.run(() {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
    return body();
  }, debugName: debugName);
}

/// [runOffUi] with a way back, for work that must not be lost to a worker
/// failing: [body] is told whether it runs on the worker. If the worker
/// fails for a reason of its own (an error [isOwnError] does not claim for
/// the work: e.g. something not sendable), workers stay off for the session
/// ([offUiFailed]) and [body] runs here once. The work's own errors (e.g. a
/// [PlatformException]) come back as they are. [body] must be made in a
/// top-level function from plain arguments (see [runOffUi]).
Future<T> runOffUiOrHere<T>(
  FutureOr<T> Function(bool inWorker) body, {
  required bool Function(Object error) isOwnError,
  String debugName = 'money-worker',
  bool? enabled,
}) async {
  if (!(enabled ?? offUiAvailable) || offUiFailed) return body(false);
  try {
    return await _onWorker(body, debugName);
  } on Object catch (e) {
    if (isOwnError(e)) rethrow;
    // The type only: never content.
    debugPrint('Worker failed: ${e.runtimeType}');
    offUiFailed = true;
    return body(false);
  }
}

/// Top-level, so the worker's closure carries [body] and nothing else.
Future<T> _onWorker<T>(FutureOr<T> Function(bool inWorker) body, String debugName) =>
    runOffUi(() => body(true), debugName: debugName, enabled: true);

/// A platform answer (the work's own outcome, not the worker's).
bool isPlatformError(Object e) => e is PlatformException || e is MissingPluginException;
