import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/nudges/nudge_center.dart';
import '../app/prefs.dart';
import 'ai_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger_snapshot.dart';
import 'process_queue.dart';

/// The device app's link to capture and the jobs, for as long as the app is
/// open (device only). It owns the screens' [source] and the [jobs] watcher,
/// and tells the screens to read saved state again when it may have changed:
/// on start and resume, when a job that writes readings or the ledger ends,
/// and every 10 messages the model reads. Starting the apply job once per app
/// start lives here (it was on the old Activity screen), so it runs whether
/// or not Settings is ever opened. Starts and watches jobs only (ADR-002).
class DeviceSession {
  DeviceSession({this.api = const CaptureApi(), LedgerMoneySource? source})
    : source = source ?? LedgerMoneySource(api);

  final CaptureApi api;
  final LedgerMoneySource source;

  /// Settings (F5) and notifications (F3) for the UI engine; this one may
  /// ask for the notification permission, in context.
  late final Prefs prefs = prefsOf(api);
  late final NudgeCenter nudges = nudgesOf(api, prefs: prefs, interactive: true);
  late final AiJobs jobs = AiJobs(api, onFinished: jobFinished)..addListener(_onJobs);

  /// The app is in the foreground. Job-driven refreshes are skipped while it
  /// is not; [catchUp] on resume reloads (set by `DeviceShell`).
  var foreground = true;

  var _applyRequested = false;
  var _readRefreshedAt = 0;

  /// App start and resume: processes the pending queue (so an open app does
  /// not wait for the worker), starts the apply job once, shows new state.
  Future<void> catchUp() async {
    try {
      final status = await api.capabilities();
      if (status.supported) {
        if (status.pending > 0) await processPendingQueue(api);
        await jobs.reload();
        // Once per app start, the background apply job (ADR-002) recomputes
        // readings stored before kinds and reconciles the ledger with every
        // stored reading (catching up anything a ledger write missed).
        if (!_applyRequested) {
          _applyRequested = true;
          await jobs.requestApply();
        }
        // Nudges held for quiet hours that have ended.
        await nudges.flush();
      }
    } on MissingPluginException {
      // No platform side (tests): nothing to catch up.
    } on PlatformException catch (e) {
      debugPrint('MoneySession catch-up failed: ${e.code}');
    }
    source.changed();
  }

  /// A job ended (called by [jobs]).
  @visibleForTesting
  void jobFinished(String kind) {
    if (!foreground) return;
    // These jobs change stored readings and the ledger.
    if (kind == 'apply' || kind == 'applyVerified' || kind == 'read') source.changed();
  }

  /// While the model reads, show its readings every 10 messages.
  void _onJobs() {
    if (!foreground) return;
    final done = jobs.progress('read')?.done ?? 0;
    // A new run counts from 0 again.
    if (done < _readRefreshedAt) _readRefreshedAt = 0;
    if (done >= _readRefreshedAt + 10) {
      _readRefreshedAt = done;
      source.changed();
    }
  }

  void dispose() {
    jobs.dispose();
    source.dispose();
  }
}
