import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../jobs/job_kind.dart';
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

  /// The ids of this app's notifications on screen now; null when the
  /// platform cannot tell.
  Future<Set<int>?> active();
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
    this.tag,
    this.actions = const [],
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

  /// The nudge's tag: an action's tap carries it back (with the kind), so
  /// the handler knows which nudge it answers.
  final String? tag;

  /// Its buttons (each a broadcast to the app's own receiver; one with a
  /// route opens that `money://` link, as a tap does).
  final List<NudgeAction> actions;

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'body': body,
    'lockScreen': lockScreen,
    'showDetails': showDetails,
    'priority': priority.name,
    'route': route,
    'tag': tag,
    'actions': [for (final a in actions) a.toJson()],
  };
}

/// What [NudgeCenter.post] did with a nudge.
enum NudgeOutcome {
  shown,

  /// Its kind is turned off in Settings.
  off,

  /// The same dedupe key, or one in `Nudge.coveredBy`, was shown (or is waiting) within its window.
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
/// 2. its dedupe key (and every key in `Nudge.coveredBy`) was not shown, nor is waiting, within the kind's window;
/// 3. the kind's rate limit;
/// 4. permission: a [post] from the UI engine ([interactive]) shows the
///    system dialog the first time a nudge would show (asked in context,
///    once); [flush] (app start or resume) and headless engines never ask.
///    Without it the nudge is dropped quietly, never held;
/// 5. quiet hours (`Prefs.quietHours`, for kinds they apply to): low
///    priority is dropped, the rest wait until they end: a deferral
///    schedules the `nudgeFlush` job ([JobScheduler]) for when the first
///    waiting nudge is due, and [flush] (that job, app start or resume, the
///    queue worker's end) shows them. One held past its kind's
///    `staleAfter` is dropped instead.
///
/// [cancel] takes a nudge back (shown or waiting), e.g. a question answered
/// in the app. Actions on a notification ([Nudge.actions]: T7, T11, T13)
/// never travel as `money://` links (any app can send one): they come
/// through the app's own non-exported receiver and the `nudgeAction` job
/// (`nudge_actions.dart`, decisions.md "Nudge actions").
///
/// The lock screen shows the kind's redacted line unless the user chose
/// `Prefs.lockScreenDetails`. What was shown, and what waits, is kept per
/// kind in the encrypted key-value store under `nudge:<kind>`, so every
/// engine sees the same history. Calls run one at a time in an engine;
/// across engines (the UI, the queue worker, the jobs) every change to a
/// log is a compare-and-set (`KeyValueStore.update`) retried from a fresh
/// read, so no engine's change is lost. A nudge is recorded as shown before
/// it is shown (so two engines never both show it); if showing throws, the
/// record is taken back.
class NudgeCenter {
  NudgeCenter({
    required this.prefs,
    required this._store,
    required this.notifier,
    this.interactive = false,
    this.jobs,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Prefs prefs;
  final KeyValueStore _store;
  final NudgeNotifier notifier;

  /// Schedules the flush when a nudge is held (null: nothing scheduled; it
  /// shows at the next app start or job end).
  final JobScheduler? jobs;

  /// The UI engine: may show the permission dialog.
  final bool interactive;
  final DateTime Function() _now;

  static const _prefix = 'nudge:';

  /// Bounds on what one kind's log keeps (the store caps a value's size).
  static const _maxSent = 100;
  static const _maxWaiting = 10;

  /// Compare-and-set attempts before a change gives up (other engines kept
  /// changing the same log meanwhile).
  @visibleForTesting
  static const maxAttempts = 8;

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
    await _update(kind, (log) {
      final before = log.waiting.length;
      log.waiting.removeWhere((w) => w.nudge.tag == tag);
      return (null, log.waiting.length != before);
    });
    try {
      await notifier.cancel(notificationId(kind, tag));
    } on Object catch (e) {
      // Nothing shown, or no notifications in this build.
      debugPrint('Nudge cancel failed: ${e.runtimeType}');
    }
  });

  /// The ids of the notifications on screen now (`notificationId`); null
  /// when the platform cannot tell. Never throws.
  Future<Set<int>?> activeIds() async {
    try {
      return await notifier.active();
    } on Object {
      return null;
    }
  }

  /// The dedupe keys of [kind] recently shown (within its dedupe window, as
  /// last pruned): what a feature may need to take back.
    Future<Set<String>> sentKeys(NudgeKind kind) => _locked(() async => (await _load(kind)).$2.sent.keys.toSet());

  /// When the first nudge of [kind] held for quiet hours is due, or null
  /// when none of that kind waits (a feature that posts one at a time, like
  /// ask once, waits for it).
  Future<DateTime?> heldUntil(NudgeKind kind) => _locked(() async {
    DateTime? first;
    for (final w in (await _load(kind)).$2.waiting) {
      if (first == null || w.until.isBefore(first)) first = w.until;
    }
    return first;
  });

  /// Shows the nudges whose quiet hours have ended, or that the current
  /// quiet hours no longer hold (turned off or shortened since), each
  /// decided again: a kind turned off meanwhile stays quiet, one held past
  /// its kind's `staleAfter` is dropped. Returns how many were shown. One
  /// that fails to show is logged and the rest still show. If some still
  /// wait, the flush job is scheduled for the first of them. Call it when
  /// the quiet hours change (the device session does).
  Future<int> flush() => _locked(() async {
    final now = _now();
    final quietNow = (await prefs.read(Prefs.quietHours)).contains(now);
    var shown = 0;
    for (final kind in NudgeKind.values) {
      final due = await _update(kind, (log) {
        final due = [for (final w in log.waiting) if (!w.until.isAfter(now) || !quietNow) w];
        log.waiting.removeWhere(due.contains);
        return (due, due.isNotEmpty);
      });
      final dueKeys = {for (final w in due) w.nudge.dedupeKey};
      for (final w in due) {
        if (now.difference(w.nudge.createdAt) > kind.staleAfter) continue;
        // Made moot by another one shown now (held 80% and 100%: only 100%).
        if (w.nudge.coveredBy.any(dueKeys.contains)) continue;
        try {
          // Never asks: a flush runs at app start and in jobs.
          if (await _post(w.nudge, mayAsk: false) == NudgeOutcome.shown) shown++;
        } on Object catch (e) {
          debugPrint('Held nudge not shown: ${e.runtimeType}');
        }
      }
    }
    await _scheduleFlush();
    return shown;
  });

  /// When the first waiting nudge (any kind) is due, or null if none waits.
  Future<DateTime?> _nextDue() async {
    DateTime? next;
    for (final kind in NudgeKind.values) {
      for (final w in (await _load(kind)).$2.waiting) {
        if (next == null || w.until.isBefore(next)) next = w.until;
      }
    }
    return next;
  }

  /// Schedules the flush job for the first waiting nudge (unique: it
  /// replaces a pending one). Never throws: the next app start flushes too.
  Future<void> _scheduleFlush() async {
    final jobs = this.jobs;
    if (jobs == null) return;
    try {
      final next = await _nextDue();
      if (next != null) await jobs.schedule(JobKind.nudgeFlush, next);
    } on Object catch (e) {
      debugPrint('Nudge flush not scheduled: ${e.runtimeType}');
    }
  }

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
    // A first look, so the permission is never asked for a nudge that
    // would be dropped anyway; decided again below on a fresh read.
    final early = _check(n, (await _load(n.kind)).$2..prune(n.kind, now), now);
    if (early != null) return early;
    var p = await _permission();
    if (p == NotifyPermission.denied && mayAsk) p = await askPermission();
    // Not held for later either: it could never show.
    if (p != NotifyPermission.granted) return NudgeOutcome.noPermission;
    final quiet = await prefs.read(Prefs.quietHours);
    final hold = n.kind.quietHours && quiet.contains(now);
    if (hold && n.priority == NudgePriority.low) return NudgeOutcome.droppedQuiet;
    final showDetails = await prefs.read(Prefs.lockScreenDetails);

    final outcome = await _update(n.kind, (log) {
      log.prune(n.kind, now);
      if (_check(n, log, now) case final dropped?) return (dropped, false);
      if (hold) {
        log.waiting.add(_Waiting(n, quiet.endAfter(now)));
        if (log.waiting.length > _maxWaiting) log.waiting.removeAt(0);
        return (NudgeOutcome.deferred, true);
      }
      // Recorded before it is shown, so another engine never shows it too.
      log.sent[n.dedupeKey] = now;
      log.shown.add(now);
      return (NudgeOutcome.shown, true);
    });
    if (outcome == NudgeOutcome.deferred) await _scheduleFlush();
    if (outcome != NudgeOutcome.shown) return outcome;
    try {
      await notifier.show(
        ShownNudge(
          id: notificationId(n.kind, n.tag),
          kind: n.kind,
          title: n.title,
          body: n.body,
          lockScreen: n.kind.lockScreen,
          showDetails: showDetails,
          priority: n.priority,
          route: n.route?.toUri().toString(),
          tag: n.tag,
          actions: n.actions,
        ),
      );
    } on Object {
      // Not shown: take the record back, so it may be posted again.
      // As stored: to the millisecond.
      final at = now.millisecondsSinceEpoch;
      await _update(n.kind, (log) {
        final mine = log.sent[n.dedupeKey]?.millisecondsSinceEpoch == at;
        if (mine) {
          log.sent.remove(n.dedupeKey);
          final i = log.shown.indexWhere((t) => t.millisecondsSinceEpoch == at);
          if (i >= 0) log.shown.removeAt(i);
        }
        return (null, mine);
      });
      rethrow;
    }
    return outcome;
  }

  /// Why [n] cannot show given [log] at [now] (a duplicate, over the rate
  /// limit), or null.
  NudgeOutcome? _check(Nudge n, _Log log, DateTime now) {
    bool seen(String key) {
      final sentAt = log.sent[key];
      return (sentAt != null && now.difference(sentAt) < n.kind.dedupeFor) ||
          log.waiting.any((w) => w.nudge.dedupeKey == key);
    }

    // Its own key, or one that makes it moot (`Nudge.coveredBy`).
    if (seen(n.dedupeKey) || n.coveredBy.any(seen)) return NudgeOutcome.duplicate;
    if (log.shown.length >= n.kind.rateLimit) return NudgeOutcome.rateLimited;
    return null;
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

  /// [kind]'s log and the stored text it was read from (null: none yet),
  /// which a change compares against.
  Future<(String?, _Log)> _load(NudgeKind kind) async {
    final key = '$_prefix${kind.name}';
    final stored = (await _store.read(key))[key];
    if (stored == null) return (null, _Log());
    try {
      return (stored, _Log.fromJson(jsonDecode(stored) as Map<String, Object?>));
    } on FormatException {
      return (stored, _Log());
    } on TypeError {
      return (stored, _Log());
    }
  }

  /// Reads [kind]'s log, lets [change] decide and change it (returning its
  /// result and whether it changed the log), and writes it back only if no
  /// other engine wrote it meanwhile; else does it all again on a fresh
  /// read. [change] must only change the log it is given.
  Future<T> _update<T>(NudgeKind kind, (T, bool) Function(_Log log) change) async {
    final key = '$_prefix${kind.name}';
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final (stored, log) = await _load(kind);
      final (result, changed) = change(log);
      if (!changed || await _store.update(key, stored, jsonEncode(log.toJson()))) return result;
    }
    throw StateError('nudge log kept changing');
  }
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

  /// What [active] answers (null: cannot tell).
  Set<int>? onScreen;

  @override
  Future<Set<int>?> active() async => onScreen;

  @override
  Future<void> cancel(int id) async => cancelled.add(id);
}
