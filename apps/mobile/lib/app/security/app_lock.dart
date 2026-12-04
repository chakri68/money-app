import 'dart:async';

import 'package:flutter/foundation.dart';

import '../prefs.dart';
import '../routes.dart';

/// Security (F9, ADR-005): the app lock. The phone's own unlock (fingerprint,
/// face or screen lock) guards the app; there is no PIN or password of the
/// app's own. [AppLock] decides when the app is locked and holds every
/// incoming route until it is not ([gate], the shell's `RouteGate`); the
/// platform ([LockPlatform], Kotlin `AppLock` on the phone) asks for the
/// unlock and keeps the window out of screenshots and Recents. Background
/// jobs and notification buttons never pass through here: they run in the
/// receiver and a job, without the UI (decisions.md, Nudge actions).

/// Whether the phone can ask for its own unlock.
enum LockAvailability {
  available,

  /// No PIN, pattern, password or biometric is set on the phone.
  noScreenLock,

  /// No platform side (the core build's store, tests).
  unsupported,
}

/// How an unlock request ended.
enum LockAuthResult {
  success,

  /// The user dismissed the prompt.
  cancelled,

  /// Not recognised, too many attempts, or an error.
  failed,

  /// The phone has no screen lock (any more).
  unavailable,
}

/// What the window must hide, pushed to the platform whenever it changes.
@immutable
class WindowPrivacy {
  const WindowPrivacy({required this.lockOn, required this.locked, required this.hideInRecents});

  /// The app lock is on: Recents never shows a thumbnail of the content.
  final bool lockOn;

  /// The lock screen (or the background cover) is showing.
  final bool locked;

  /// Settings → "Hide in Recents and screenshots".
  final bool hideInRecents;

  Map<String, Object?> toMap() => {'lockOn': lockOn, 'locked': locked, 'hideInRecents': hideInRecents};

  @override
  bool operator ==(Object other) =>
      other is WindowPrivacy && other.lockOn == lockOn && other.locked == locked && other.hideInRecents == hideInRecents;
  @override
  int get hashCode => Object.hash(lockOn, locked, hideInRecents);
}

/// The app leaving or coming back, as the phone measures it (Kotlin
/// `onStop`/`onStart`, `SystemClock.elapsedRealtime`: monotonic, counting
/// deep sleep, not settable by the user). Not Flutter's lifecycle: that
/// replays hidden/resumed around the unlock prompt's own activity and has
/// no trustworthy clock.
sealed class LockPresence {
  const LockPresence();
}

/// The app left the screen (`onStop`).
class WentAway extends LockPresence {
  const WentAway();
}

/// The app is back (`onStart`) after [away]; null when unknown (counts as
/// past any timeout, as does a negative time).
class CameBack extends LockPresence {
  const CameBack(this.away);
  final Duration? away;
}

/// The phone's side of the lock: the unlock prompt, the window flags, and
/// when the app leaves and comes back.
abstract interface class LockPlatform {
  Future<LockAvailability> availability();

  /// Asks for the phone's unlock (biometric or the screen lock).
  Future<LockAuthResult> authenticate();

  Future<void> setWindow(WindowPrivacy privacy);

  /// [WentAway] and [CameBack], never while the unlock prompt shows.
  Stream<LockPresence> get presence;
}

/// Where the app lock stands.
enum AppLockState {
  /// The app shows.
  open,

  /// In the background with the lock on (or starting): the content is
  /// covered until it is known whether to ask.
  covered,

  /// The lock screen: asks for the unlock, or "Unlock" again.
  locked,
}

/// Why turning the lock on did not happen.
enum LockEnableResult { done, noScreenLock, unsupported, notConfirmed }

/// The app lock (T15). [start] once at app start; [gate] for every route
/// from outside. Locks at start when on, and on coming back after
/// `Prefs.lock.timeout` away (zero: every time), the time away measured by
/// the phone ([LockPlatform.presence]). While it asks, leaving and coming
/// back are ignored (the screen-lock prompt is an activity of its own over
/// the app). Only an unlock opens a locked app: no setting change does.
class AppLock extends ChangeNotifier {
  AppLock({required this.prefs, required this.platform, this.autoPrompt = true});

  final Prefs prefs;
  final LockPlatform platform;

  /// Ask for the unlock as soon as the app locks (the preview does not: it
  /// waits for "Unlock").
  final bool autoPrompt;

  var _state = AppLockState.covered;
  var _pref = const LockPref();
  var _hideInRecents = false;
  var _authenticating = false;
  var _started = false;
  LockAuthResult? _lastResult;
  var _away = false;

  /// What happened while the prompt was up: the app left ([WentAway]),
  /// and came back ([CameBack], with its time away). Applied after the
  /// answer (see [_ask]).
  var _promptLeft = false;
  var _promptCameBack = false;
  Duration? _promptAway;
  StreamSubscription<LockPresence>? _presence;
  Completer<bool>? _waiting;
  WindowPrivacy? _window;

  AppLockState get state => _state;
  bool get locked => _state != AppLockState.open;

  /// The lock setting as last read.
  LockPref get setting => _pref;

  /// The unlock prompt is showing.
  bool get authenticating => _authenticating;

  /// How the last unlock on the lock screen ended (null: none yet).
  LockAuthResult? get lastResult => _lastResult;

  /// Reads the settings and locks if the lock is on (asking at once); else
  /// opens. Until then the content is covered and routes wait.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _read();
    prefs.addListener(_prefsChanged);
    _presence = platform.presence.listen(
      (p) => switch (p) {
        WentAway() => background(),
        CameBack(:final away) => foreground(away: away),
      },
    );
    if (_pref.on) {
      _set(AppLockState.locked);
      if (autoPrompt) unawaited(unlock());
    } else {
      _set(AppLockState.open);
    }
  }

  /// The app left the screen ([WentAway]).
  @visibleForTesting
  void background() {
    if (!_started) return;
    if (_authenticating) {
      _promptLeft = true;
      return;
    }
    _away = true;
    if (_pref.on && _state == AppLockState.open) _set(AppLockState.covered);
  }

  /// The app is back after [away] ([CameBack]). Locks (and asks) when that
  /// is unknown, negative (a clock gone wrong) or at least the timeout, else
  /// opens; on a lock screen left in the background, asks again.
  @visibleForTesting
  void foreground({required Duration? away}) {
    if (!_started) return;
    if (_authenticating) {
      if (_promptLeft) {
        _promptCameBack = true;
        _promptAway = away;
      }
      return;
    }
    if (!_away) return;
    _away = false;
    switch (_state) {
      case AppLockState.open:
        return;
      case AppLockState.covered:
        if (away == null || away.isNegative || away >= _pref.timeout) {
          _set(AppLockState.locked);
          if (autoPrompt) unawaited(unlock());
        } else {
          _set(AppLockState.open);
        }
      case AppLockState.locked:
        if (autoPrompt) unawaited(unlock());
    }
  }

  /// Whether [route] may open: at once when open; else it waits for the
  /// unlock. Only the newest waiting route opens (an older one answers
  /// false): the last tap is what the user wants. Never opens a route behind
  /// the lock.
  Future<bool> gate(AppRoute route) {
    if (_state == AppLockState.open) return Future.value(true);
    _waiting?.complete(false);
    final waiting = _waiting = Completer<bool>();
    return waiting.future;
  }

  /// Asks for the phone's unlock; opens on success. A cancel or failure
  /// stays locked ([lastResult]; the lock screen offers "Unlock" again). A
  /// phone whose screen lock was removed opens and turns the lock off: the
  /// phone itself is no longer locked, and there is no app PIN to fall
  /// back on.
  Future<bool> unlock() async {
    if (_state == AppLockState.open) return true;
    if (_authenticating) return false;
    final r = await _ask();
    _lastResult = r;
    switch (r) {
      case LockAuthResult.success:
        _set(AppLockState.open);
        return true;
      case LockAuthResult.unavailable:
        await _writeLock(_pref.copyWith(on: false));
        _set(AppLockState.open);
        return true;
      case LockAuthResult.cancelled || LockAuthResult.failed:
        notifyListeners();
        return false;
    }
  }

  /// Turns the lock on, with [timeout] if given: only on a phone with a
  /// screen lock, and only after a successful unlock now.
  Future<LockEnableResult> turnOn({Duration? timeout}) async {
    final a = await _availability();
    if (a == LockAvailability.noScreenLock) return LockEnableResult.noScreenLock;
    if (a == LockAvailability.unsupported) return LockEnableResult.unsupported;
    if (await _ask() != LockAuthResult.success) return LockEnableResult.notConfirmed;
    await _writeLock(LockPref(on: true, timeout: timeout ?? _pref.timeout));
    return LockEnableResult.done;
  }

  /// Turns the lock off, only after the phone's unlock now (or on a phone
  /// with no screen lock left to ask with). False: it stays on.
  Future<bool> turnOff() async {
    final r = await _ask();
    if (r != LockAuthResult.success && r != LockAuthResult.unavailable) return false;
    await _writeLock(_pref.copyWith(on: false));
    return true;
  }

  Future<void> setTimeout(Duration timeout) => _writeLock(_pref.copyWith(timeout: timeout));

  Future<LockAvailability> availability() => _availability();

  Future<LockAvailability> _availability() async {
    try {
      return await platform.availability();
    } on Object catch (e) {
      debugPrint('Lock availability unknown: ${e.runtimeType}');
      return LockAvailability.unsupported;
    }
  }

  /// Asks for the phone's unlock. Leaving and coming back while it is up
  /// are recorded, then applied once it answers, if it was cancelled or
  /// failed:
  /// - asked from the lock screen ([unlock]): the prompt's own screen (an
  ///   activity over the app on API 24–29) is not a trip away; but a prompt
  ///   left and not yet back makes the next return ask again;
  /// - asked from the open app (turning the lock off or on): a real trip
  ///   away, decided by its time like any other (a cancelled or abandoned
  ///   prompt never leaves the app open past the timeout).
  Future<LockAuthResult> _ask() async {
    final fromOpen = _state == AppLockState.open;
    _authenticating = true;
    _promptLeft = false;
    _promptCameBack = false;
    _promptAway = null;
    _away = false;
    notifyListeners();
    LockAuthResult r;
    try {
      r = await platform.authenticate();
    } on Object catch (e) {
      debugPrint('Unlock failed: ${e.runtimeType}');
      r = LockAuthResult.failed;
    }
    _authenticating = false;
    final left = _promptLeft;
    final back = _promptCameBack;
    final away = _promptAway;
    _promptLeft = false;
    _promptCameBack = false;
    _promptAway = null;
    notifyListeners();
    if ((r == LockAuthResult.cancelled || r == LockAuthResult.failed) && left) {
      if (fromOpen) {
        background();
        if (back) foreground(away: away);
      } else if (!back) {
        _away = true;
      }
    }
    return r;
  }

  Future<void> _writeLock(LockPref value) async {
    try {
      await prefs.write(Prefs.lock, value);
    } on Object catch (e) {
      debugPrint('Lock setting not saved: ${e.runtimeType}');
    }
  }

  Future<void> _read() async {
    try {
      final all = await prefs.readAll();
      _pref = all.get(Prefs.lock);
      _hideInRecents = all.get(Prefs.hideInRecents);
    } on Object catch (e) {
      // No store (the core build, tests): the lock is off.
      debugPrint('Lock settings unreadable: ${e.runtimeType}');
    }
  }

  /// A setting changed: the window and Settings follow. Never opens a
  /// locked or covered app: only [unlock] (or a short time away) does.
  Future<void> _prefsChanged() async {
    await _read();
    _pushWindow();
    notifyListeners();
  }

  void _set(AppLockState s) {
    _state = s;
    if (s == AppLockState.open) {
      _lastResult = null;
      final w = _waiting;
      _waiting = null;
      w?.complete(true);
    }
    _pushWindow();
    notifyListeners();
  }

  void _pushWindow() {
    final w = WindowPrivacy(lockOn: _pref.on, locked: locked, hideInRecents: _hideInRecents);
    if (w == _window) return;
    unawaited(_sendWindow(w));
  }

  /// Remembered only once the platform took it, so a failed push is sent
  /// again at the next change.
  Future<void> _sendWindow(WindowPrivacy w) async {
    try {
      await platform.setWindow(w);
      _window = w;
    } on Object catch (e) {
      debugPrint('Window privacy not set: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    if (_started) prefs.removeListener(_prefsChanged);
    _presence?.cancel();
    _waiting?.complete(false);
    _waiting = null;
    super.dispose();
  }
}
