// Release builds are not shrunk: WorkManager's Room database, LiteRT-LM's JNI,
// ML Kit and sqlite3mc are reached by reflection or from native code, and R8
// removed what they need (v1.0.0 crashed at start: WorkDatabase_Impl).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('release builds turn R8 and resource shrinking off', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final release = RegExp(r'release \{[^}]*\}', dotAll: true)
        .allMatches(gradle)
        .map((m) => m.group(0)!)
        .firstWhere((b) => b.contains('signingConfig'));
    expect(release, contains('isMinifyEnabled = false'));
    expect(release, contains('isShrinkResources = false'));
  });
}
