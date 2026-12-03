/// The light jobs on the phone (F6): what their headless engine runs
/// (`aiJobMain(kind)`, Kotlin `AiJobWorker`) and the insights chain.
/// Device only.
library;

import 'package:flutter/foundation.dart';
import 'package:money_storage/money_storage.dart';

import '../app/home_widget.dart';
import '../app/insights.dart' show Payment, paymentsOf;
import '../app/jobs/entries.dart';
import '../app/jobs/job_kind.dart';
import '../app/jobs/job_plan.dart';
import '../app/jobs/job_runner.dart';
import '../app/nudges/nudge_center.dart';
import '../app/prefs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart';
import 'ledger_snapshot.dart';
import 'track_from.dart';

/// After a pass that changed the ledger (the queue worker, a read, apply):
/// the insights job runs soon. Never throws (no job system in tests and the
/// core build); a missed chain is caught up at the next app start.
Future<void> ledgerChanged(CaptureApi api) async {
  try {
    await CaptureJobScheduler(api).chain(JobKind.insights);
  } on Object catch (e) {
    debugPrint('Insights not chained: ${e.runtimeType}');
  }
}

/// The phone's home-screen widget figure (T5) over [api]'s store; Kotlin
/// redraws the widget (`widgetRefresh`).
HomeWidget homeWidgetOf(CaptureApi api, {Prefs? prefs}) =>
    HomeWidget(store: CaptureKeyValueStore(api), prefs: prefs ?? prefsOf(api), refresh: api.widgetRefresh);

/// Runs the light job [kind] in a job's engine: reads saved state (the
/// settings, the ledger's payments as the screens list them, the insights
/// saved last), runs its entry through [JobRunner] and, for a scheduled
/// kind, schedules its next run. [ledger] if given (tests), else one opened
/// for this run.
Future<void> runAppJob(
  CaptureApi api,
  JobKind kind, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  JobScheduler? scheduler,
  NudgeCenter? nudges,
}) async {
  final jobs = scheduler ?? CaptureJobScheduler(api);
  final prefs = prefsOf(api);
  final center = nudges ?? nudgesOf(api, prefs: prefs);
  final log = JobLog(CaptureKeyValueStore(api));
  switch (kind) {
    case JobKind.nudgeFlush:
      await center.flush();
      final now = clock();
      await log.save(JobRun(kind: kind, period: dayKey(now), startedAt: now, finishedAt: now));
    case JobKind.insights:
      await _withPayments(api, ledger, clock, (payments) async {
        await JobRunner(
          log: log,
          nudges: center,
        ).run(const InsightsEntry(), await _context(prefs, log, clock(), payments));
      });
      // The widget's figure from what insights saved (chained update).
      await homeWidgetOf(api, prefs: prefs).publish();
    case JobKind.digest || JobKind.reminders:
      try {
        await _withPayments(api, ledger, clock, (payments) async {
          final runner = JobRunner(log: log, nudges: center);
          // Insights up to date first (a no-op on the same day and ledger):
          // "lapsed" and "next" depend on the date.
          await runner.run(const InsightsEntry(), await _context(prefs, log, clock(), payments));
          final c = await _context(prefs, log, clock(), payments);
          if (kind == JobKind.digest) {
            await runner.run(const DigestEntry(), c);
          } else {
            await runner.run(const RemindersEntry(), c);
          }
        });
        await homeWidgetOf(api, prefs: prefs).publish();
      } finally {
        // Its own next run, from the settings as they are now (the job runs
        // while scheduled, so this queues it after this run). Only its own:
        // the other kind may be due and not started yet.
        await JobPlanner(jobs, now: clock).apply(JobPlan.of(await prefs.readAll()), only: kind);
      }
  }
}

Future<JobContext> _context(Prefs prefs, JobLog log, DateTime now, List<Payment> payments) async =>
    JobContext(now: now, prefs: await prefs.readAll(), payments: payments, insights: await log.insights());

/// The ledger's payments as the screens list them (`snapshotFromLedger`,
/// from the Track-from date on), after payee memory's upkeep. Without a
/// ledger (the core build, or it cannot be opened now) [body] does not run:
/// no payments is not "nothing happened", and saved insights stay.
Future<void> _withPayments(
  CaptureApi api,
  LedgerStore? ledger,
  DateTime Function() clock,
  Future<void> Function(List<Payment>) body,
) => withLedger(api, ledger, (ledger) async {
  if (ledger == null) return;
  final from = await loadTrackFrom(api, now: clock);
  await notePostedPayees(ledger, trackFrom: from);
  final s = await snapshotFromLedger(ledger, trackFrom: from, now: clock());
  return body(paymentsOf(s.txns));
});
