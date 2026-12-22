/// Google Play in-app updates: the app asks for its own update, so testers
/// need no message to update. Only a copy installed from Play gets one; a
/// GitHub copy (same package, same key) hears "unavailable" from Play or an
/// error, and nothing shows. The capture app's `InAppUpdates.kt` asks Play;
/// the core build and the preview have no Play side ([UpdatePlatform]).
///
/// - A **flexible** update: a quiet bar over the tabs ([UpdateBar]), "Update
///   ready". Its Update starts Play's download; when it is done the bar
///   offers Restart. Restart is always the user's tap, so nothing typed in an
///   open sheet is lost (the bar sits under sheets and pages).
/// - A **forced** (immediate) update when Play's priority for the release is
///   at least [urgentPriority] or the update has waited [staleDays] days:
///   Play's own full-screen flow, started only while nothing is open over
///   the tabs. Cancelled, it asks again the next time the app comes back.
///
/// Checked when the tabs first show and on resume, at most once per
/// [checkEvery]. Session state only: nothing is saved (no setting, no
/// notification, ADR-005).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

/// Play's priority (0–5, set per release through the Play Developer API's
/// `inAppUpdatePriority`) from which an update is forced.
const urgentPriority = 4;

/// Days since Play first offered the update (`clientVersionStalenessDays`)
/// from which it is forced.
const staleDays = 3;

/// The least time between two checks with Play.
const checkEvery = Duration(hours: 1);

/// How often a forced update waiting for a sheet or page to close looks
/// again.
const forcedRetry = Duration(seconds: 30);

/// Play's `UpdateAvailability` and `InstallStatus` codes.
abstract final class PlayCodes {
  static const updateAvailable = 2;
  static const inProgress = 3;

  static const pending = 1;
  static const downloading = 2;
  static const installed = 4;
  static const failed = 5;
  static const canceled = 6;
  static const downloaded = 11;
}

/// What Play says about an update ([UpdatePlatform.check]).
class PlayUpdate {
  const PlayUpdate({
    required this.availability,
    this.status = 0,
    this.flexible = false,
    this.immediate = false,
    this.priority = 0,
    this.staleness,
    this.bytes = 0,
    this.total = 0,
  });

  /// From the channel's map; null when it is not one.
  static PlayUpdate? fromMap(Object? m) {
    if (m is! Map) return null;
    int i(String k) => switch (m[k]) {
      final int v => v,
      _ => 0,
    };
    bool b(String k) => m[k] == true;
    return PlayUpdate(
      availability: i('availability'),
      status: i('status'),
      flexible: b('flexible'),
      immediate: b('immediate'),
      priority: i('priority'),
      staleness: m['staleness'] is int ? m['staleness'] as int : null,
      bytes: i('bytes'),
      total: i('total'),
    );
  }

  final int availability;
  final int status;

  /// Whether Play allows each kind of flow for this update.
  final bool flexible;
  final bool immediate;
  final int priority;

  /// Days since Play learnt of the update; null: unknown.
  final int? staleness;
  final int bytes;
  final int total;

  bool get hasUpdate => availability == PlayCodes.updateAvailable || availability == PlayCodes.inProgress;
  bool get downloaded => status == PlayCodes.downloaded;
  bool get downloading => status == PlayCodes.pending || status == PlayCodes.downloading;
}

/// Whether [u] is forced: Play allows the immediate flow, and the release is
/// urgent ([urgentPriority]) or has waited [staleDays] days.
bool shouldForce(PlayUpdate u) =>
    u.hasUpdate && u.immediate && (u.priority >= urgentPriority || (u.staleness ?? -1) >= staleDays);

/// A flexible download's progress, pushed by Play.
class InstallProgress {
  const InstallProgress(this.status, {this.bytes = 0, this.total = 0});
  final int status;
  final int bytes;
  final int total;
}

/// Play's side. Every method answers quietly: null or false when there is
/// no Play (core, preview, tests, a GitHub install) or Play refuses.
abstract interface class UpdatePlatform {
  Future<PlayUpdate?> check();
  Future<bool> startFlexible();
  Future<bool> startImmediate();

  /// Installs a downloaded flexible update; Play restarts the app.
  Future<bool> complete();
  Stream<InstallProgress> get progress;
}

/// What the bar shows.
enum UpdateStage { none, available, downloading, downloaded }

/// Decides what to ask Play and what the bar shows. [start] once the tabs
/// show; the owner disposes it.
class AppUpdates extends ChangeNotifier {
  AppUpdates(this.platform, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    _sub = platform.progress.listen(_onProgress);
  }

  final UpdatePlatform platform;
  final DateTime Function() _now;

  UpdateStage _stage = UpdateStage.none;
  UpdateStage get stage => _stage;

  /// A flexible download's progress, 0–1; null: not known.
  double? get progress => _total > 0 ? (_bytes / _total).clamp(0.0, 1.0) : null;
  int _bytes = 0;
  int _total = 0;

  /// The stage the bar was closed at (this session): it shows again only
  /// for a later stage.
  UpdateStage? _dismissed;
  bool get visible => _stage != UpdateStage.none && _stage != _dismissed;

  /// Whether a forced update may start now: false while a sheet or page is
  /// open over the tabs (set by the bar).
  bool Function() canInterrupt = _always;
  static bool _always() => true;

  DateTime? _lastCheck;
  bool _checking = false;
  bool _started = false;
  bool _disposed = false;

  /// Play's flow was started: the resume when it closes is skipped (a
  /// cancelled forced update is not asked again at once), and the next one
  /// checks whatever the hour.
  bool _skipResume = false;
  bool _recheck = false;

  Timer? _retry;
  late final StreamSubscription<InstallProgress> _sub;
  AppLifecycleListener? _lifecycle;

  /// Checks now and on each resume. Idempotent.
  void start({bool listenToLifecycle = true}) {
    if (_started || _disposed) return;
    _started = true;
    if (listenToLifecycle) _lifecycle = AppLifecycleListener(onResume: onResume);
    unawaited(check());
  }

  /// The app came back to the foreground.
  void onResume() {
    if (_skipResume) {
      _skipResume = false;
      return;
    }
    unawaited(check(force: _recheck || _stage == UpdateStage.downloading));
  }

  /// Asks Play, at most once per [checkEvery] unless [force].
  Future<void> check({bool force = false}) async {
    if (_checking || _disposed) return;
    final now = _now();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < checkEvery) return;
    _checking = true;
    _lastCheck = now;
    _recheck = false;
    PlayUpdate? u;
    try {
      u = await platform.check();
    } on Object {
      u = null;
    } finally {
      _checking = false;
    }
    if (_disposed) return;
    if (u == null || !u.hasUpdate && !u.downloaded) {
      _set(UpdateStage.none);
      return;
    }
    _bytes = u.bytes;
    _total = u.total;
    if (u.downloaded) {
      _set(UpdateStage.downloaded);
    } else if (shouldForce(u)) {
      await _force();
    } else if (u.downloading) {
      _set(UpdateStage.downloading);
    } else if (u.flexible) {
      _set(UpdateStage.available);
    } else {
      _set(UpdateStage.none);
    }
  }

  /// Play's immediate flow, once nothing is open over the tabs.
  Future<void> _force() async {
    _retry?.cancel();
    if (!canInterrupt()) {
      _retry = Timer(forcedRetry, () {
        if (!_disposed) unawaited(_force());
      });
      return;
    }
    _skipResume = true;
    _recheck = true;
    var ok = false;
    try {
      ok = await platform.startImmediate();
    } on Object {
      ok = false;
    }
    if (!ok) _skipResume = false;
  }

  /// The bar's Update: Play asks to download, in the background.
  Future<void> update() async {
    var ok = false;
    try {
      ok = await platform.startFlexible();
    } on Object {
      ok = false;
    }
    if (!ok || _disposed) return;
    // Play's consent sheet comes and goes over the app: the resume when it
    // closes checks whether the download started.
    _recheck = true;
    _set(UpdateStage.downloading);
  }

  /// The bar's Restart: Play installs and restarts the app.
  Future<void> restart() async {
    try {
      await platform.complete();
    } on Object {
      // Nothing to show: the bar stays, Restart can be tapped again.
    }
  }

  /// Hides the bar until a later stage (this session).
  void dismiss() {
    _dismissed = _stage;
    notifyListeners();
  }

  void _onProgress(InstallProgress p) {
    if (_disposed) return;
    _bytes = p.bytes;
    _total = p.total;
    switch (p.status) {
      case PlayCodes.downloaded:
        _set(UpdateStage.downloaded);
      case PlayCodes.pending || PlayCodes.downloading:
        _set(UpdateStage.downloading, always: true);
      case PlayCodes.failed || PlayCodes.canceled:
        _set(UpdateStage.available);
      case PlayCodes.installed:
        _set(UpdateStage.none);
    }
  }

  void _set(UpdateStage s, {bool always = false}) {
    if (s == _stage && !always) return;
    _stage = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _sub.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}
