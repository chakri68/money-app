import 'dart:async';

import 'package:flutter/services.dart';

import 'app_updates.dart';

/// The phone's [UpdatePlatform]: the `money/updates` channel from the
/// capture app's `InAppUpdates.kt`. The core build has no such channel
/// (it is not on Play): the first call finds it missing and every later one
/// answers at once. Nothing is logged: a GitHub install's refusal from Play
/// is normal, not an error.
class PlayUpdates implements UpdatePlatform {
  PlayUpdates() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'state' && call.arguments is Map) {
        final m = call.arguments as Map;
        final status = m['status'];
        if (status is int) {
          _progress.add(
            InstallProgress(
              status,
              bytes: m['bytes'] is int ? m['bytes'] as int : 0,
              total: m['total'] is int ? m['total'] as int : 0,
            ),
          );
        }
      }
      return null;
    });
  }

  static const _ch = MethodChannel('money/updates');
  final _progress = StreamController<InstallProgress>.broadcast();

  /// No Play side in this build.
  bool _missing = false;

  Future<T?> _call<T>(String method) async {
    if (_missing) return null;
    try {
      return await _ch.invokeMethod<T>(method);
    } on MissingPluginException {
      _missing = true;
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<PlayUpdate?> check() async => PlayUpdate.fromMap(await _call<Object>('check'));

  @override
  Future<bool> startFlexible() async => await _call<bool>('startFlexible') ?? false;

  @override
  Future<bool> startImmediate() async => await _call<bool>('startImmediate') ?? false;

  @override
  Future<bool> complete() async => await _call<bool>('complete') ?? false;

  @override
  Stream<InstallProgress> get progress => _progress.stream;

  void dispose() {
    _ch.setMethodCallHandler(null);
    _progress.close();
  }
}
