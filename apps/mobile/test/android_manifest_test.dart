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

  test('capture: no network (ML Kit\'s logging would add INTERNET) and no ML Kit start-up provider (F2)', () {
    final manifest = File('android/app/src/capture/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('<uses-permission android:name="android.permission.INTERNET" tools:node="remove" />'));
    expect(manifest, contains('com.google.mlkit.common.internal.MlKitInitProvider'));
    expect(RegExp(r'MlKitInitProvider"\s+android:authorities="[^"]+"\s+tools:node="remove"').hasMatch(manifest), isTrue);
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains('android.permission.INTERNET')));
  });

  // The merged release manifest, when a build has made it (run
  // `./gradlew :app:processCaptureReleaseManifest`): what the app really
  // declares, a dependency's higher-priority declaration included.
  const merged = 'build/app/intermediates/merged_manifests/captureRelease/processCaptureReleaseManifest/AndroidManifest.xml';
  test(
    'capture release, merged: no network, no ML Kit start-up provider, no usage-logging services (F2 fix wave M10)',
    () {
      final m = File(merged).readAsStringSync();
      expect(m, isNot(contains('android.permission.INTERNET')));
      expect(m, isNot(contains('MlKitInitProvider')));
      expect(m, isNot(contains('com.google.android.datatransport')));
      // ML Kit's own component discovery stays: it registers text recognition.
      expect(m, contains('MlKitComponentDiscoveryService'));
    },
    skip: File(merged).existsSync() ? false : 'no merged release manifest built',
  );
}
