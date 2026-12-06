import 'dart:async';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/services.dart';

/// Whether [runOffUi] moves work to a worker isolate: on the phone only.
/// Tests and the preview keep it on the calling isolate (their fake channels
/// live there).
bool get offUiAvailable => Platform.isAndroid && RootIsolateToken.instance != null;

/// Runs [body] on a short-lived worker isolate that can still call the app's
/// platform channels (`CaptureApi`: the root isolate's token is registered
/// with [BackgroundIsolateBinaryMessenger] there), and returns its result.
/// Long synchronous Dart (mapping the ledger's rows, decoding stored
/// readings, building the screens' snapshot, parsing messages) then never
/// holds up a frame (PERF-1). [body] and what it returns must be sendable
/// (no open ledger, sockets or closures over widgets): pass plain values and
/// open what it needs inside it. Without a worker ([enabled] false: tests,
/// the preview, no root token) it runs here.
Future<T> runOffUi<T>(FutureOr<T> Function() body, {String debugName = 'money-worker', bool? enabled}) async {
  final token = RootIsolateToken.instance;
  if (!(enabled ?? offUiAvailable) || token == null) return body();
  return Isolate.run(() {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
    return body();
  }, debugName: debugName);
}
