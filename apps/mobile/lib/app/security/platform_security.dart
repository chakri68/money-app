import 'package:flutter/services.dart';

import 'app_lock.dart';

/// The phone's [LockPlatform]: Kotlin `AppLock` over `money/security`
/// (both builds). It also hears that a setting was written outside Dart
/// (the privacy tile: `prefsChanged`), so a running app shows it at once.
class PlatformSecurity implements LockPlatform {
  PlatformSecurity({VoidCallback? onPrefsChanged}) {
    if (onPrefsChanged != null) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'prefsChanged') onPrefsChanged();
      });
    }
  }

  static const _channel = MethodChannel('money/security');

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
