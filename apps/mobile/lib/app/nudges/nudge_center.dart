import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../kv.dart';
import '../prefs.dart';
import 'nudge.dart';

/// Whether the app may show notifications.
enum NotifyPermission {
  granted,

  /// Refused, or turned off in system settings.
  denied,

  /// This build or platform has none (the core build, the web preview
  /// without a sample notifier, tests).
  unsupported,
}

/// The platform side of nudges: on the phone Kotlin's `Notifier` over the
/// capture channel (`CaptureNotifier`, device only); in the preview and
/// tests [MemoryNudgeNotifier]. Only [NudgeCenter] calls it.
abstract interface class NudgeNotifier {
  Future<NotifyPermission> permission();

  /// Shows the system's permission dialog (UI engine only) and returns what
  /// holds after it.
  Future<NotifyPermission> request();

  /// Opens the app's notification settings (after a refusal the dialog no
  /// longer shows).
  Future<void> openSystemSettings();

  Future<void> show(ShownNudge n);

  /// Removes the notification with [id] (shown or not).
  Future<void> cancel(int id);
}

/// What the platform shows: the nudge's text, the redacted lock-screen line,
/// the link a tap opens and the notification's id (stable per tag).
@immutable
class ShownNudge {
  const ShownNudge({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.lockScreen,
    required this.showDetails,
    required this.priority,
    this.route,
  });
  final int id;
  final NudgeKind kind;
  final String title;
  final String body;
  final String lockScreen;

  /// The lock screen shows [title] and [body] too (the user chose it).
  final bool showDetails;
  final NudgePriority priority;

  /// A `money://` link, or null to open the app as it was.
  final String? route;

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'body': body,
    'lockScreen': lockScreen,
    'showDetails': showDetails,
    'priority': priority.name,
    'route': route,
  };
}

/// What [NudgeCenter.post] did with a nudge.
enum NudgeOutcome {
  shown,

  /// Its kind is turned off in Settings.
  off,

  /// The same dedupe key was shown (or is waiting) within its window.
  duplicate,

  /// Quiet hours: it waits until they end ([NudgeCenter.flush]).
  deferred,

  /// Quiet hours and low priority: dropped.
  droppedQuiet,

  /// Too many of its kind lately: dropped.
  rateLimited,

  /// Notifications are not allowed (or not in this build): dropped quietly.
  noPermission,
}

/// Nudges (F3, ADR-005): the only way to show a notification. Features (and
/// jobs, in a headless engine: no BuildContext here) build a [Nudge] and
/// [post] it; the center decides:
///
/// 1. its kind's toggle (`Prefs.nudgeOn`) is on;
/// 2. its dedupe key was not shown, nor is waiting, within the kind's window;
/// 3. the kind's rate limit;
/// 4. permission: a [post] from the UI engine ([interactive]) shows the
///    system dialog the first time a nudge would show (asked in context,
///    once); [flush] (app start or resume) and headless engines never ask.
///    Without it the nudge is dropped quietly, never held;
/// 5. quiet hours (`Prefs.quietHours`, for kinds they apply to): low
///    priority is dropped, the rest wait until they end and show at the next
///    [flush] (app start or resume, a job's end; a scheduled flush at the
///    end of quiet hours is T4's).
///
/// [cancel] takes a nudge back (shown or waiting), e.g. a question answered
/// in the app. Actions on a notification (T7, T11, T13) never travel as
/// `money://` links (any app can send one): they will come through the
/// app's own non-exported receiver (decisions.md).
///
/// The lock screen shows the kind's redacted line unless the user chose
/// `Prefs.lockScreenDetails`. What was shown, and what waits, is kept per
/// kind in the encrypted key-value store under `nudge:<kind>`, so every
/// engine sees the same history. Calls run one at a time.
class NudgeCenter {
  NudgeCenter({
    required this.prefs,
    required this._store,
    required this.notifier,
    this.interactive = false,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Prefs prefs;
  final KeyValueStore _store;
  final NudgeNotifier notifier;

  /// The UI engine: may show the permission dialog.
  final bool interactive;
  final DateTime Function() _now;

  static const _prefix = 'nudge:';

  /// Bounds on what one kind's log keeps (the store caps a value's size).
  static const _maxSent = 100;
  static const _maxWaiting = 10;

  /// The call running now, if any. Idle, nothing is awaited (no future is
  /// kept across calls: a test's fake-async zone must not hold the next one).
  Future<void>? _running;

  Future<T> _locked<T>(Future<T> Function() f) async {
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      return await f();
    } finally {
      _running = null;
      done.complete();
    }
  }

  /// Decides and, when it may, shows [n].
  Future<NudgeOutcome> post(Nudge n) => _locked(() => _post(n, mayAsk: interactive));

  /// Removes the nudge of [kind] with [tag]: from the screen, and from what
  /// waits for quiet hours to end. Its dedupe entry stays (it was shown).
  Future<void> cancel(NudgeKind kind, String tag) => _locked(() async {
    final log = await _load(kind);
    final before = log.waiting.length;
    log.waiting.removeWhere((w) => w.nudge.tag == tag);
    if (log.waiting.length != before) await _save(kind, log);
    try {
      await notifier.cancel(notificationId(kind, tag));
    } on Object catch (e) {
      // Nothing shown, or no notifications in this build.
      debugPrint('Nudge cancel failed: ${e.runtimeType}');
    }
  });

  /// Shows the nudges whose quiet hours have ended (each decided again: a
  /// kind turned off meanwhile stays quiet). Returns how many were shown.
  Future<int> flush() => _locked(() async {
    final now = _now();
    var shown = 0;
    for (final kind in NudgeKind.values) {
      final log = await _load(kind);
      final due = [for (final w in log.waiting) if (!w.until.isAfter(now)) w];
      if (due.isEmpty) continue;
      log.waiting.removeWhere(due.contains);
      await _save(kind, log);
      for (final w in due) {
        // Never asks: a flush runs at app start and in jobs.
        if (await _post(w.nudge, mayAsk: false) == NudgeOutcome.shown) shown++;
      }
    }
    return shown;
  });

  Future<NotifyPermission> permission() => _permission();

  Future<NotifyPermission> _permission() async {
    try {
      return await notifier.permission();
    } on Object catch (e) {
      debugPrint('Nudge permission unknown: ${e.runtimeType}');
      return NotifyPermission.unsupported;
    }
  }

  /// UI only: asks for the permission in context (a Settings toggle turned
  /// on, the first nudge from a screen). Asked once unless [again] (the user
  /// tapped "Turn on"); after a refusal Android shows no dialog, so the
  /// system settings open instead.
  Future<NotifyPermission> askPermission({bool again = false}) async {
    final p = await _permission();
    if (p != NotifyPermission.denied || !interactive) return p;
    final asked = await prefs.read(Prefs.notificationsAsked);
    if (asked && !again) return p;
    await prefs.write(Prefs.notificationsAsked, true);
    if (asked) {
      await notifier.openSystemSettings();
      return _permission();
    }
    try {
      // A dialog that never answers (the activity went away) must not hold
      // every later call.
      return await notifier.request().timeout(_requestTimeout, onTimeout: _permission);
    } on Object catch (e) {
      debugPrint('Nudge permission request failed: ${e.runtimeType}');
      return _permission();
    }
  }

  Future<NudgeOutcome> _post(Nudge n, {required bool mayAsk}) async {
    final now = _now();
    if (!await prefs.read(Prefs.nudgeOn(n.kind))) return NudgeOutcome.off;
    final log = await _load(n.kind);
    log.prune(n.kind, now);
    final sentAt = log.sent[n.dedupeKey];
    if ((sentAt != null && now.difference(sentAt) < n.kind.dedupeFor) ||
        log.waiting.any((w) => w.nudge.dedupeKey == n.dedupeKey)) {
      return NudgeOutcome.duplicate;
    }
    if (log.shown.length >= n.kind.rateLimit) return NudgeOutcome.rateLimited;
    var p = await _permission();
    if (p == NotifyPermission.denied && mayAsk) p = await askPermission();
    // Not held for later either: it could never show.
    if (p != NotifyPermission.granted) return NudgeOutcome.noPermission;
    final quiet = await prefs.read(Prefs.quietHours);
    if (n.kind.quietHours && quiet.contains(now)) {
      if (n.priority == NudgePriority.low) return NudgeOutcome.droppedQuiet;
      log.waiting.add(_Waiting(n, quiet.endAfter(now)));
      if (log.waiting.length > _maxWaiting) log.waiting.removeAt(0);
      await _save(n.kind, log);
      return NudgeOutcome.deferred;
    }
    await notifier.show(
      ShownNudge(
        id: notificationId(n.kind, n.tag),
        kind: n.kind,
        title: n.title,
        body: n.body,
        lockScreen: n.kind.lockScreen,
        showDetails: await prefs.read(Prefs.lockScreenDetails),
        priority: n.priority,
        route: n.route?.toUri().toString(),
      ),
    );
    log.sent[n.dedupeKey] = now;
    log.shown.add(now);
    await _save(n.kind, log);
    return NudgeOutcome.shown;
  }

  static const _requestTimeout = Duration(minutes: 2);

  /// A stable notification id for [tag] of [kind]: FNV-1a, 31 bits (Dart's
  /// own string hash may change between runs).
  static int notificationId(NudgeKind kind, String tag) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode('${kind.name}:$tag')) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h & 0x7fffffff;
  }

  Future<_Log> _load(NudgeKind kind) async {
    final key = '$_prefix${kind.name}';
    try {
      final stored = (await _store.read(key))[key];
      return stored == null ? _Log() : _Log.fromJson(jsonDecode(stored) as Map<String, Object?>);
    } on FormatException {
      return _Log();
    } on TypeError {
      return _Log();
    }
  }

  Future<void> _save(NudgeKind kind, _Log log) => _store.write('$_prefix${kind.name}', jsonEncode(log.toJson()));
}

class _Waiting {
  _Waiting(this.nudge, this.until);
  final Nudge nudge;
  final DateTime until;
}

/// One kind's history: when each dedupe key was last shown, when nudges
/// were shown (rate limit), and what waits for quiet hours to end.
class _Log {
  _Log();

  final sent = <String, DateTime>{};
  final shown = <DateTime>[];
  final waiting = <_Waiting>[];

  factory _Log.fromJson(Map<String, Object?> j) {
    final log = _Log();
    for (final e in ((j['sent'] as Map?) ?? const {}).entries) {
      if (e.key is String && e.value is int) log.sent[e.key as String] = DateTime.fromMillisecondsSinceEpoch(e.value as int);
    }
    for (final t in (j['shown'] as List?) ?? const []) {
      if (t is int) log.shown.add(DateTime.fromMillisecondsSinceEpoch(t));
    }
    for (final w in (j['waiting'] as List?) ?? const []) {
      if (w case {'n': final Map<String, Object?> n, 'until': final int until}) {
        final nudge = Nudge.fromJson(n);
        if (nudge != null) log.waiting.add(_Waiting(nudge, DateTime.fromMillisecondsSinceEpoch(until)));
      }
    }
    return log;
  }

  /// Forgets what no longer matters at [now].
  void prune(NudgeKind kind, DateTime now) {
    sent.removeWhere((_, at) => now.difference(at) >= kind.dedupeFor);
    if (sent.length > NudgeCenter._maxSent) {
      final old = (sent.entries.toList()..sort((a, b) => a.value.compareTo(b.value))).take(
        sent.length - NudgeCenter._maxSent,
      );
      for (final e in old.toList()) {
        sent.remove(e.key);
      }
    }
    shown.removeWhere((at) => now.difference(at) >= kind.rateWindow);
  }

  Map<String, Object?> toJson() => {
    'sent': {for (final e in sent.entries) e.key: e.value.millisecondsSinceEpoch},
    'shown': [for (final t in shown) t.millisecondsSinceEpoch],
    'waiting': [
      for (final w in waiting) {'n': w.nudge.toJson(), 'until': w.until.millisecondsSinceEpoch},
    ],
  };
}

/// [NudgeNotifier] in memory: the preview (a sample permission) and tests.
class MemoryNudgeNotifier implements NudgeNotifier {
  MemoryNudgeNotifier({this.state = NotifyPermission.granted, this.grantOnRequest = true});
  NotifyPermission state;

  /// What the permission dialog answers.
  bool grantOnRequest;
  final shown = <ShownNudge>[];
  final cancelled = <int>[];
  var requests = 0;
  var settingsOpened = 0;

  @override
  Future<NotifyPermission> permission() async => state;

  @override
  Future<NotifyPermission> request() async {
    requests++;
    if (state == NotifyPermission.denied && grantOnRequest) state = NotifyPermission.granted;
    return state;
  }

  @override
  Future<void> openSystemSettings() async => settingsOpened++;

  @override
  Future<void> show(ShownNudge n) async => shown.add(n);

  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}
