import 'package:flutter/services.dart';

import '../app/jobs/job_kind.dart';
import '../app/kv.dart';
import '../app/nudges/nudge_center.dart';
import '../app/prefs.dart';
import 'capture_api.dart';

/// The capture queue's encrypted key-value store (`aiGet`/`aiPut`), shared by
/// the UI and the headless job engines (device only).
class CaptureKeyValueStore implements KeyValueStore {
  const CaptureKeyValueStore(this.api);
  final CaptureApi api;

  @override
  Future<Map<String, String>> read(String prefix) => api.aiGet(prefix);

  @override
  Future<void> write(String key, String json) => api.aiPut(key, json);

  @override
  Future<void> delete(String key) => api.aiDelete(key);

  @override
  Future<bool> update(String key, String? expected, String json) => api.aiUpdate(key, expected, json);
}

/// The phone's settings (F5) over [api]'s store: one [Prefs] per api in an
/// engine, so a screen listening to it hears every write (UI code uses
/// `DeviceSession.prefs`, the same instance).
Prefs prefsOf(CaptureApi api) => _prefs[api] ??= Prefs(CaptureKeyValueStore(api));
final _prefs = Expando<Prefs>('prefs');

/// The phone's [NudgeCenter] (F3): the UI engine's is [interactive] (it may
/// ask for the permission); a headless job's is not. A held nudge schedules
/// the flush job ([CaptureJobScheduler]).
NudgeCenter nudgesOf(CaptureApi api, {Prefs? prefs, bool interactive = false}) => NudgeCenter(
  prefs: prefs ?? prefsOf(api),
  store: CaptureKeyValueStore(api),
  notifier: CaptureNotifier(api),
  interactive: interactive,
  jobs: CaptureJobScheduler(api),
);

/// [JobScheduler] over the capture channel (Kotlin `AiJobWorker.schedule`:
/// unique work per kind; replaces a pending run, queues one after a running
/// one). The core build has no jobs: calls fail with UNSUPPORTED and the
/// callers log it.
class CaptureJobScheduler implements JobScheduler {
  const CaptureJobScheduler(this.api);
  final CaptureApi api;

  @override
  Future<void> schedule(JobKind kind, DateTime at) => api.jobSchedule(kind.name, at: at);

  @override
  Future<void> chain(JobKind kind) => api.jobSchedule(kind.name);

  @override
  Future<void> cancel(JobKind kind) => api.jobUnschedule(kind.name);
}


/// Kotlin's `Notifier` over the capture channel. The core build answers
/// UNSUPPORTED: it has no notifications.
class CaptureNotifier implements NudgeNotifier {
  const CaptureNotifier(this.api);
  final CaptureApi api;

  @override
  Future<NotifyPermission> permission() async {
    try {
      final s = await api.capabilities();
      if (!s.supported) return NotifyPermission.unsupported;
      return s.notificationsGranted ? NotifyPermission.granted : NotifyPermission.denied;
    } on MissingPluginException {
      return NotifyPermission.unsupported;
    }
  }

  @override
  Future<NotifyPermission> request() async {
    await api.requestNotifications();
    return permission();
  }

  @override
  Future<void> openSystemSettings() => api.openNotificationSettings();

  @override
  Future<void> show(ShownNudge n) => api.nudgePost(n.toMap());

  @override
  Future<void> cancel(int id) => api.nudgeCancel(id);

  @override
  Future<Set<int>?> active() async {
    try {
      return await api.nudgeActive();
    } on Object {
      // The core build, or an older platform side: cannot tell.
      return null;
    }
  }
}
