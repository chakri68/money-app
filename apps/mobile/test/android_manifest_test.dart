import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app lock (T15) asks for the phone's unlock with BiometricPrompt in
/// both flavors (`AppLock.kt`). Android refuses that prompt to an app that
/// does not declare USE_BIOMETRIC, and the refusal reads as "not unlocked",
/// so the lock could never be turned on. Keep it in the shared manifest.
void main() {
  test('the shared manifest declares USE_BIOMETRIC for the app lock', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('<uses-permission android:name="android.permission.USE_BIOMETRIC" />'));
    expect(File('android/app/src/main/kotlin/app/money/money_app/AppLock.kt').readAsStringSync(), contains('BiometricPrompt'));
  });
}
