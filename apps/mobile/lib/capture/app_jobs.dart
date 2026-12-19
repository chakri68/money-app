/// The light jobs on the phone (F6): what their headless engine runs
/// (`aiJobMain(kind)`, Kotlin `AiJobWorker`) and the insights chain.
/// Device only.
library;

import 'package:flutter/foundation.dart';
import 'package:money_ingestion/money_ingestion.dart' show smsEventId;
import 'package:money_storage/money_storage.dart';

import '../app/ask_once.dart';
import '../app/backup/backup_state.dart' show BackupLog;
import '../app/card_bills.dart' show BillPaidAnswers, settledBillTags, vanishedBillTags;
import '../app/home_widget.dart';
import '../app/insights.dart' show Payment, paymentsOf;
import '../app/jobs/entries.dart';
import '../app/jobs/job_kind.dart';
import '../app/jobs/job_plan.dart';
import '../app/jobs/job_runner.dart';
import '../app/jobs/saved_insights.dart';
import '../app/nudges/nudge.dart';
import '../app/nudges/nudge_actions.dart';
import '../app/nudges/nudge_center.dart';
import '../app/payee_memory.dart' show PayeeRef;
import '../app/paybacks.dart';
import '../app/own_categories.dart' show useCategoryPrefs;
import '../app/prefs.dart';
import '../app/quick_labels.dart';
import '../app/snapshot.dart';
import '../app/unusual_charges.dart';
import 'backup_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart';
import 'ledger_snapshot.dart';
import 'receipt_jobs.dart';
import 'statement_import.dart' show runStatementImportJob;
import 'track_from.dart';

/// How long taps on notification buttons wait when they could not be
/// applied (the ledger could not be opened, a write failed).
const nudgeActionRetry = Duration(minutes: 15);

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
  // The owner's categories, before anything names one (a snapshot, a
  // notification button's "cat:<name>").
  await useCategoryPrefs(prefs);
  final center = nudges ?? nudgesOf(api, prefs: prefs);
  final log = JobLog(CaptureKeyValueStore(api));
  switch (kind) {
    case JobKind.nudgeFlush:
      await center.flush();
      await _saveRun(log, kind, clock());
    case JobKind.insights:
      await _withSnapshot(api, ledger, clock, (s, store) async {
        await JobRunner(
          log: log,
          nudges: center,
        ).run(const InsightsEntry(), await _context(prefs, log, clock(), paymentsOf(s.txns)));
        // Unusual charges (T17): new payments scored once, alerts posted.
        await _unusual(api, s, prefs: prefs, log: log, center: center, jobs: jobs, now: clock());
        // Ask once: a question about the newest new payee in Other.
        await _ask(api, store, s, center: center, jobs: jobs, now: clock());
        // Quick labels (T20): a settled live payment to a person.
        await _quickLabels(api, store, s, center: center, now: clock());
        // A bill payment that posted takes its reminder back (T11).
        await _clearPaidBills(s, center, now: clock());
        // A friend's payment settles their share (T13).
        await _settlePaybacks(api, store, s, prefs: prefs, center: center, jobs: jobs, clock: clock);
      });
      // The widget's figure from what insights saved (chained update).
      await homeWidgetOf(api, prefs: prefs).publish();
    case JobKind.unusual:
      // Scheduled when a payment's reading was still settling: quick labels
      // (T20) wait for the same hour, so they are asked here too.
      await _withSnapshot(api, ledger, clock, (s, store) async {
        await _unusual(api, s, prefs: prefs, log: log, center: center, jobs: jobs, now: clock());
        await _quickLabels(api, store, s, center: center, now: clock());
      });
      await _saveRun(log, kind, clock());
    case JobKind.ask:
      await _withSnapshot(
        api,
        ledger,
        clock,
        (s, store) => _ask(api, store, s, center: center, jobs: jobs, now: clock()),
      );
      await _saveRun(log, kind, clock());
    case JobKind.nudgeAction:
      final inbox = NudgeActionInbox(CaptureKeyValueStore(api));
      try {
        final startedAt = clock();
        await withLedger(api, ledger, (store) async {
          // Without a ledger (it cannot be opened now) the taps wait.
          if (store == null) return;
          final payees = LedgerMoneySource(api, ledger: store, jobs: jobs, nudges: center, now: clock);
          // The payments as listed, read once for this run's label taps.
          Future<MoneySnapshot>? listed;
          await applyNudgeActions(
            inbox,
            center: center,
            handlers: {
              NudgeKind.billDue: BillPaidAnswers(payees),
              NudgeKind.settled: PaybackUndoAnswers(payees.paybacks),
              NudgeKind.unusual: UnusualFineAnswers(
                payees,
                UnusualLog(CaptureKeyValueStore(api)),
                choicesOf: (p) async => (await payeeChoicesOf(store, [p]))[p],
              ),
              NudgeKind.askCategory: AskCategoryAnswers(
                payees,
                choicesOf: (p) async => (await payeeChoicesOf(store, [p]))[p],
                startedAt: startedAt,
              ),
              NudgeKind.quickLabel: QuickLabelAnswers(
                labels: () => prefs.read(Prefs.quickLabels),
                txnOf: (id) async =>
                    (await (listed ??= _snapshotOf(api, store, clock))).txns.where((t) => t.id == id).firstOrNull,
                recordOf: PaymentLabels(CaptureKeyValueStore(api)).of,
                label: payees.labelPayment,
                startedAt: startedAt,
              ),
            },
            now: startedAt,
          );
          // Categories changed: the handlers write through the ledger
          // source, which chains insights (budgets, saved figures).
        });
      } finally {
        // Taps left (no ledger now, a write failed, the run threw): tried
        // again later (and at the next app start).
        try {
          if ((await inbox.pending()).taps.isNotEmpty) {
            await jobs.schedule(JobKind.nudgeAction, clock().add(nudgeActionRetry));
          }
        } on Object catch (e) {
          debugPrint('Notification answers not rescheduled: ${e.runtimeType}');
        }
      }
      await _saveRun(log, kind, clock());
    case JobKind.widget:
      await homeWidgetOf(api, prefs: prefs).publish();
      await _saveRun(log, kind, clock());
    case JobKind.backup:
      await runBackupJob(api, clock: clock, scheduler: jobs);
      await _saveRun(log, kind, clock());
    case JobKind.restore:
      await runRestoreJob(api, clock: clock, scheduler: jobs);
      await _saveRun(log, kind, clock());
    case JobKind.receipts:
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      await _saveRun(log, kind, clock());
    case JobKind.receiptsCleanup:
      await runReceiptsCleanupJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      await _saveRun(log, kind, clock());
    case JobKind.statementImport:
      await runStatementImportJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      await _saveRun(log, kind, clock());
    case JobKind.digest || JobKind.reminders:
      try {
        await _withSnapshot(api, ledger, clock, countReview: kind == JobKind.digest, (s, _) async {
          final runner = JobRunner(log: log, nudges: center);
          final c = await _freshContext(prefs, log, clock(), s, lastBackupAt: (await BackupLog(CaptureKeyValueStore(api)).last())?.at);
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

Future<JobContext> _context(
  Prefs prefs,
  JobLog log,
  DateTime now,
  List<Payment> payments, {
  MoneySnapshot? from,
  DateTime? lastBackupAt,
}) async =>
    JobContext(
      now: now,
      prefs: await prefs.readAll(),
      payments: payments,
      insights: await log.insights(),
      trackedFrom: from?.trackedFrom,
      toReview: from?.review.where(toCheck).length ?? 0,
      payeeChoices: from?.payeeChoices ?? const {},
      cardBills: from?.cardBills ?? const [],
      lastBackupAt: lastBackupAt,
      quietPaymentIds: {
        for (final t in from?.txns ?? const <Txn>[])
          if (t.statementOnly) ?t.id,
      },
    );

/// The context for the digest and reminders: insights computed now for
/// their own use ("lapsed" and "next" depend on the date), never saved and
/// posting nothing, so `job:insights` keeps one writer (the insights lane;
/// T4 re-review R2) and budget alerts come only from it. A bug in the
/// insights entry falls back to the insights saved last, so it can never
/// stop a digest or a reminder (R1).
Future<JobContext> _freshContext(Prefs prefs, JobLog log, DateTime now, MoneySnapshot s, {DateTime? lastBackupAt}) async =>
    withFreshInsights(await _context(prefs, log, now, paymentsOf(s.txns), from: s, lastBackupAt: lastBackupAt));

/// [saved] with insights computed by [entry] now (not saved, nothing
/// posted); [saved] itself when the entry throws (logged by type only).
@visibleForTesting
JobContext withFreshInsights(JobContext saved, {JobEntry<SavedInsights> entry = const InsightsEntry()}) {
  try {
    final fresh = entry.run(saved, null).state;
    return JobContext(
      now: saved.now,
      prefs: saved.prefs,
      payments: saved.payments,
      insights: fresh,
      trackedFrom: saved.trackedFrom,
      toReview: saved.toReview,
      payeeChoices: saved.payeeChoices,
      cardBills: saved.cardBills,
      lastBackupAt: saved.lastBackupAt,
      quietPaymentIds: saved.quietPaymentIds,
    );
  } on Object catch (e) {
    debugPrint('Insights for the digest not computed: ${e.runtimeType}');
    return saved;
  }
}

/// The screens' snapshot (`snapshotFromLedger`, from the Track-from date
/// on: payments, payee memory's stored choices, Review) and the open
/// ledger, after payee memory's upkeep. Without a ledger (the core build,
/// or it cannot be opened now) [body] does not run: no payments is not
/// "nothing happened", and saved insights stay. With [countReview], Review's items are
/// counted as the Review tab counts them (a hold the model has not read yet
/// waits apart): the digest's "to review".
Future<void> _withSnapshot(
  CaptureApi api,
  LedgerStore? ledger,
  DateTime Function() clock,
  Future<void> Function(MoneySnapshot, LedgerStore) body, {
  bool countReview = false,
}) => withLedger(api, ledger, (ledger) async {
  if (ledger == null) return;
  return body(await _snapshotOf(api, ledger, clock, countReview: countReview), ledger);
});

/// The screens' snapshot in a job (as `LedgerMoneySource.load` builds it:
/// quick labels too), after payee memory's upkeep.
Future<MoneySnapshot> _snapshotOf(
  CaptureApi api,
  LedgerStore ledger,
  DateTime Function() clock, {
  bool countReview = false,
}) async {
  final from = await loadTrackFrom(api, now: clock);
  await notePostedPayees(ledger, trackFrom: from);
  final model = countReview && await modelInstalled(api);
  final (:labels, :quickLabels, :ownUpiId) = await quickLabelState(api);
  await useCategoryPrefs(prefsOf(api));
  return snapshotFromLedger(
    ledger,
    trackFrom: from,
    now: clock(),
    modelInstalled: model,
    labels: labels,
    quickLabels: quickLabels,
    ownUpiId: ownUpiId,
  );
}

/// Whether payment [txnId] was captured live: one of its messages came as
/// an SMS (`sms-live`, never a history import) queued within
/// [askLiveWindow] of [now] (an old one read late from the backlog is not).
/// Reads the messages' metadata from the capture queue; logs nothing.
Future<bool> capturedLive(CaptureApi api, LedgerStore store, String txnId, {required DateTime now}) async =>
    (await liveEventsOf(api, store, txnId, now: now)).isNotEmpty;

/// The capture queue events of payment [txnId] that came as a live SMS
/// queued within [askLiveWindow] of [now] (empty: not captured live), by
/// event id: their new-payment notifications' tags (`newPaymentTag`).
Future<List<int>> liveEventsOf(CaptureApi api, LedgerStore store, String txnId, {required DateTime now}) async {
  final ids = [for (final e in await store.evidenceOf(txnId)) ?smsEventId(e.messageId)];
  if (ids.isEmpty) return const [];
  return [
    for (final m in await api.messages(ids.take(maxLinkedMessages).toList()))
      if (m.source == 'sms-live' && m.receivedAt != null && now.difference(m.receivedAt!) < askLiveWindow) m.id,
  ];
}

/// Takes back the reminders of bills now settled (`settledBillTags`: a
/// payment posted, or the user said paid) and of bills gone since (the
/// model later disagreed: `vanishedBillTags`). Never fails the insights job;
/// logs nothing about the bills.
Future<void> _clearPaidBills(MoneySnapshot s, NudgeCenter center, {required DateTime now}) async {
  var gone = const <String>[];
  try {
    gone = vanishedBillTags(await center.sentKeys(NudgeKind.billDue), s.cardBills, now);
  } on Object catch (e) {
    debugPrint('Bill reminders not read: ${e.runtimeType}');
  }
  for (final tag in {...settledBillTags(s.cardBills, now), ...gone}) {
    try {
      await center.cancel(NudgeKind.billDue, tag);
    } on Object catch (e) {
      debugPrint('Bill reminder not taken back: ${e.runtimeType}');
    }
  }
}

/// Auto-settle (T13) over [s]: friends' recent payments settle their
/// shares (exact matches, when `Prefs.autoSettle` is on) or become
/// suggestions. Never fails the insights job; logs nothing about them.
Future<void> _settlePaybacks(
  CaptureApi api,
  LedgerStore store,
  MoneySnapshot s, {
  required Prefs prefs,
  required NudgeCenter center,
  required JobScheduler jobs,
  required DateTime Function() clock,
}) async {
  try {
    final source = LedgerMoneySource(api, ledger: store, jobs: jobs, nudges: center, now: clock);
    await source.paybacks.run(s, auto: await prefs.read(Prefs.autoSettle));
  } on Object catch (e) {
    debugPrint('Auto-settle failed: ${e.runtimeType}');
  }
}

/// Unusual charges (T17) over [s]: the payments of the last 48 hours not
/// scored yet, by insights with the thresholds in Prefs, what the owner
/// accepted (payee memory, in [s]) and the subscriptions' price steps the
/// insights run just saved. Never fails the insights job; logs no payee or
/// amount.
Future<void> _unusual(
  CaptureApi api,
  MoneySnapshot s, {
  required Prefs prefs,
  required JobLog log,
  required NudgeCenter center,
  required JobScheduler jobs,
  required DateTime now,
}) async {
  try {
    final saved = await log.insights();
    await UnusualAlerts(log: UnusualLog(CaptureKeyValueStore(api)), center: center, jobs: jobs).run(
      s.txns,
      s.payeeChoices,
      rules: unusualRulesOf(await prefs.readAll()),
      priceSteps: priceStepsOf(saved?.recurrences ?? const []),
      modelInstalled: await modelInstalled(api),
      now: now,
    );
  } on Object catch (e) {
    debugPrint('Unusual charges not scored: ${e.runtimeType}');
  }
}

/// Quick labels (T20, T21) over [s]: a settled, live payment to a person,
/// or a spend left as Other, gets its question, in place of its
/// new-payment notification; never one ask once has (a new business in
/// Other: its question sorts every payment to them; `askCovers`). Never
/// fails the job that runs it; logs no payee.
Future<void> _quickLabels(
  CaptureApi api,
  LedgerStore store,
  MoneySnapshot s, {
  required NudgeCenter center,
  required DateTime now,
}) async {
  try {
    // Payees ask once will ask about: candidates whose newest payment came
    // live, as `AskOnce.run` checks (re-review R2: never leave a payment
    // with neither question).
    final asks = <PayeeRef>{
      if (await center.prefs.read(Prefs.nudgeOn(NudgeKind.askCategory)))
        for (final c in askCandidates(s.txns, s.payeeChoices, now: now))
          if (await capturedLive(api, store, c.txnId, now: now)) c.payee,
    };
    // A payee whose ask-once question is still on screen (review M4): no
    // second question about that shop beside it.
    final active = await center.activeIds() ?? const <int>{};
    final showing = {
      for (final t in s.txns)
        if (t.payeeRef case final p?
            when !t.credit && active.contains(NudgeCenter.notificationId(NudgeKind.askCategory, askTag(p))))
          p,
    };
    await QuickLabelAsk(
      center: center,
      liveEvents: (txnId) => liveEventsOf(api, store, txnId, now: now),
      skip: (t) => askCovers(t, asks, s.payeeChoices, showing: showing),
    ).run(s.txns, now: now, modelInstalled: await modelInstalled(api));
  } on Object catch (e) {
    debugPrint('Quick labels not asked: ${e.runtimeType}');
  }
}

/// A run of a job with no period of its own (Settings shows when it ran).
Future<void> _saveRun(JobLog log, JobKind kind, DateTime now) =>
    log.save(JobRun(kind: kind, period: dayKey(now), startedAt: now, finishedAt: now));

/// Ask once (T7) over [s]: never fails the job that runs it (insights'
/// saved state and the widget come first); logs no payee.
Future<void> _ask(
  CaptureApi api,
  LedgerStore store,
  MoneySnapshot s, {
  required NudgeCenter center,
  required JobScheduler jobs,
  required DateTime now,
}) async {
  try {
    await AskOnce(
      center: center,
      payees: LedgerMoneySource(api, ledger: store, jobs: jobs, nudges: center),
      jobs: jobs,
      liveEvents: (txnId) => liveEventsOf(api, store, txnId, now: now),
    ).run(s.txns, s.payeeChoices, now: now);
  } on Object catch (e) {
    debugPrint('Ask once failed: ${e.runtimeType}');
  }
}
