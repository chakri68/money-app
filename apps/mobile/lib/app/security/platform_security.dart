import 'dart:async';

import 'package:flutter/services.dart';

import 'app_lock.dart';

/// The phone's [LockPlatform]: Kotlin `AppLock` over `money/security`
/// (both builds). Kotlin also says when the app leaves and comes back
/// (`wentAway`, `cameBack` with the time away by `elapsedRealtime`, -1 when
/// unknown) and that a setting was written outside Dart (the privacy tile:
/// `prefsChanged`), so a running app shows it at once.
class PlatformSecurity implements LockPlatform {
  PlatformSecurity({VoidCallback? onPrefsChanged}) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'prefsChanged':
          onPrefsChanged?.call();
        case 'wentAway':
          _presence.add(const WentAway());
        case 'cameBack':
          final ms = call.arguments;
          _presence.add(CameBack(ms is int && ms >= 0 ? Duration(milliseconds: ms) : null));
      }
    });
  }

  static const _channel = MethodChannel('money/security');
  final _presence = StreamController<LockPresence>.broadcast();

  @override
  Stream<LockPresence> get presence => _presence.stream;

  @override
  Future<LockAvailability> availability() async {
    try {
      final a = await _channel.invokeMethod<String>('availability');
      return LockAvailability.values.asNameMap()[a] ?? LockAvailability.unsupported;
    } on MissingPluginException {
      return LockAvailability.unsupported;
    }
  }

  @override
  Future<LockAuthResult> authenticate() async {
    final r = await _channel.invokeMethod<String>('authenticate');
    return LockAuthResult.values.asNameMap()[r] ?? LockAuthResult.failed;
  }

  @override
  Future<void> setWindow(WindowPrivacy privacy) async {
    try {
      await _channel.invokeMethod<void>('window', privacy.toMap());
    } on MissingPluginException {
      // Tests: no window.
    }
  }
}
