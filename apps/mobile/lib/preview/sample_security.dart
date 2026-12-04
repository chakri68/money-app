import '../app/prefs.dart';
import '../app/security/app_lock.dart';

/// The preview's [LockPlatform]: the phone always has a screen lock and
/// every unlock succeeds after a moment (nothing is asked for real).
class SampleLockPlatform implements LockPlatform {
  @override
  Future<LockAvailability> availability() async => LockAvailability.available;

  @override
  Future<LockAuthResult> authenticate() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return LockAuthResult.success;
  }

  @override
  Future<void> setWindow(WindowPrivacy privacy) async {}

  /// The preview never leaves the screen.
  @override
  Stream<LockPresence> get presence => const Stream.empty();
}

/// The app lock turned on in the preview's settings when [locked]
/// (`?state=locked`: the preview opens on the lock screen).
Map<String, String> sampleLock({required bool locked}) =>
    locked ? {Prefs.lock.key: Prefs.lock.encode(const LockPref(on: true))!} : const {};
