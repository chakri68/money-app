import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../app/ask.dart';
import '../app/item_split.dart';
import '../app/model_notes.dart';
import '../app/jobs/job_plan.dart';
import '../app/jobs/job_runner.dart';
import '../app/jobs/job_kind.dart';
import '../app/nudges/nudge_actions.dart';
import '../app/nudges/nudge_center.dart';
import '../app/own_categories.dart';
import '../app/prefs.dart';
import '../app/category_actions.dart';
import 'ai_jobs.dart';
import 'app_jobs.dart';
import 'ask_job.dart';
import 'backup_device.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger_snapshot.dart';
import 'model_notes_job.dart';
import 'off_ui.dart';
import 'process_queue.dart';
import 'receipt_jobs.dart';
import 'statement_device.dart';
import 'statement_import.dart' show resumeStatementImports;
import 'receipt_read_job.dart';

/// The device app's link to capture and the jobs, for as long as the app is
/// open (device only). It owns the screens' [source] and the [jobs] watcher,
/// and tells the screens to read saved state again when it may have changed:
/// on start and resume, when a job that writes readings or the ledger ends,
/// and every 10 messages the model reads. Starting the apply job once per app
/// start lives here (it was on the old Activity screen), so it runs whether
/// or not Settings is ever opened. Starts and watches jobs only (ADR-002);
/// keeps the scheduled light jobs (digest, reminders) in line with the
/// settings (F6, [JobPlanner]).
class DeviceSession {
  DeviceSession({this.api = const CaptureApi(), LedgerMoneySource? source})
    : source =
          source ?? LedgerMoneySource(api, nudges: nudgesOf(api), taps: NudgeActionInbox(CaptureKeyValueStore(api))) {
    // A write chained insights: the job status lists the run while it waits
    // (Kotlin), so the poll sees it end and [jobFinished] reloads the screens.
    this.source.onChained = () => unawaited(jobs.reload());
  }

  final CaptureApi api;
  final LedgerMoneySource source;

  /// Settings (F5) and notifications (F3) for the UI engine; this one may
  /// ask for the notification permission, in context.
  late final Prefs prefs = prefsOf(api);
  late final NudgeCenter nudges = nudgesOf(api, prefs: prefs, interactive: true);
  late final AiJobs jobs = AiJobs(api, onFinished: jobFinished)..addListener(_onJobs);

  /// Ask (T18): questions saved for the model's job, answers for the sheet.
  late final AskService ask = AskService(store: CaptureKeyValueStore(api), model: DeviceAskModel(api, jobs));

  /// Backup and restore (T16) for Settings and first-run setup.
  late final DeviceBackup backup = DeviceBackup(api, prefs: prefs);

  /// Receipts on payments (T19): the sheets add, view and remove them; the
  /// `receipts` job adds what was picked (the job watcher sees it end).
  late final DeviceReceipts receipts = DeviceReceipts(
    api,
    source: source,
    onScheduled: () => unawaited(jobs.reload()),
    items: items,
  );

  /// Splitting by a receipt's items (F2): readings saved per receipt by the
  /// model lane's `receipt` job, and the owner's assignments.
  late final ItemSplits items = ItemSplits(store: CaptureKeyValueStore(api), job: DeviceReceiptReadJob(jobs));

  /// Notes for the model (F3): saved in the settings; tried on recent
  /// payments by the model lane's `notesTry` job; recent payments read again
  /// with them by the read job.
  late final ModelNotes modelNotes = ModelNotes(
    prefs: prefs,
    store: CaptureKeyValueStore(api),
    jobs: DeviceNotesJobs(jobs),
  );

  /// A restore finished: every screen and setting reads again.
  void restored() {
    prefs.changedElsewhere();
    source.changed();
  }

  /// The light jobs' last runs (Settings shows them).
  late final JobLog jobLog = JobLog(CaptureKeyValueStore(api));

  /// Statement import for Settings → Statements, Review and the payment
  /// sheet (F4f).
  late final DeviceStatements statements = DeviceStatements(api);
  late final JobPlanner _planner = JobPlanner(CaptureJobScheduler(api), log: jobLog);
  VoidCallback? _unwatchPrefs;

  /// The app is in the foreground. Job-driven refreshes are skipped while it
  /// is not; [catchUp] on resume reloads (set by `DeviceShell`).
  var foreground = true;

  var _applyRequested = false;
  var _readRefreshedAt = 0;

  /// App start and resume: processes the pending queue (so an open app does
  /// not wait for the worker), starts the apply job once, shows new state.
  Future<void> catchUp() async {
    await _watchCategories();
    try {
      final status = await api.capabilities();
      if (status.supported) {
        if (status.pending > 0) await _processOffUi(api);
        await jobs.reload();
        // Once per app start, the background apply job (ADR-002) recomputes
        // readings stored before kinds and reconciles the ledger with every
        // stored reading (catching up anything a ledger write missed).
        if (!_applyRequested) {
          _applyRequested = true;
          await jobs.requestApply();
          // Once per app start too: the digest and reminders scheduled from
          // the settings (and again whenever they change), and insights
          // brought up to date with edits made in the app (a no-op when
          // nothing changed).
          await _planJobs();
          // A backup or restore whose job was lost runs again; weekly
          // backups are scheduled (T16).
          await resumeBackups(api, prefs: prefs);
          // Receipts picked and not yet added are added; cached copies no
          // import needs go; the blob clean-up runs (T19).
          await resumeReceipts(api);
          // Statement imports or undos not finished (a run cut short, or a
          // restored ledger) are carried on by their job (F4e).
          await resumeStatementImports(api);
          await ledgerChanged(api);
          // The chained run is listed while it waits: the poll sees it end.
          await jobs.reload();
        }
        // Nudges held for quiet hours that have ended.
        await nudges.flush();
        // Button taps a job never applied (it could not be scheduled).
        await _applyTaps();
      }
    } on MissingPluginException {
      // No platform side (tests): nothing to catch up.
    } on PlatformException catch (e) {
      debugPrint('MoneySession catch-up failed: ${e.code}');
    }
    source.changed();
  }

  /// Taps on notification buttons still stored (the receiver could not
  /// schedule the job, or a run ended early): the `nudgeAction` job runs
  /// now. The job applies them; the screen only starts it (ADR-002).
  Future<void> _applyTaps() async {
    try {
      if ((await NudgeActionInbox(CaptureKeyValueStore(api)).pending()).taps.isEmpty) return;
      await CaptureJobScheduler(api).schedule(JobKind.nudgeAction, DateTime.now());
    } on Object catch (e) {
      debugPrint('Notification answers not scheduled: ${e.runtimeType}');
    }
  }

  Future<void> _planJobs() async {
    try {
      await _planner.apply(JobPlan.of(await prefs.readAll()));
    } on Object catch (e) {
      debugPrint('Jobs not scheduled: ${e.runtimeType}');
    }
    _unwatchPrefs ??= _planner.watch(prefs);
    if (!_watchingQuiet) {
      _watchingQuiet = true;
      try {
        _quiet = await prefs.read(Prefs.quietHours);
      } on Object catch (e) {
        debugPrint('Quiet hours unreadable: ${e.runtimeType}');
      }
      prefs.addListener(_quietChanged);
      // The home-screen widget hides or shows today's spend at once (T5).
      prefs.addListener(_widget.publish);
    }
  }

  late final _widget = homeWidgetOf(api, prefs: prefs);

  /// Settings → Categories (owner 2026-12-20).
  late final CategoryActions categories = CategoryActions(prefs: prefs, forgetting: source);

  /// The owner's categories in this (the UI) isolate, now and whenever they
  /// change; a change reloads the screens (the worker reads them itself).
  Future<void> _watchCategories() async {
    _categories = await useCategoryPrefs(prefs);
    if (_watchingCategories) return;
    _watchingCategories = true;
    prefs.addListener(_categoriesChanged);
  }

  var _watchingCategories = false;
  CategorySettings? _categories;

  void _categoriesChanged() {
    unawaited(() async {
      final before = _categories;
      _categories = await useCategoryPrefs(prefs);
      if (_categories != before) source.changed();
    }());
  }

  var _watchingQuiet = false;
  QuietHours? _quiet;

  /// Quiet hours changed: held nudges they no longer cover show now, and
  /// the flush is scheduled again for the rest.
  Future<void> _quietChanged() async {
    try {
      final q = await prefs.read(Prefs.quietHours);
      final before = _quiet;
      _quiet = q;
      if (before != null && before != q) await nudges.flush();
    } on Object catch (e) {
      debugPrint('Held nudges not flushed: ${e.runtimeType}');
    }
  }

  /// A job ended (called by [jobs]).
  @visibleForTesting
  void jobFinished(String kind) {
    // The sheet shows the question's answer (it may be open in the
    // background too: it reads the saved run when it shows again); a
    // question the job did not read (stopped, engine failed) leaves waiting.
    if (kind == questionJob) unawaited(ask.jobEnded());
    // A receipt's reading ended (or was cut): the sheet shows what was
    // saved. Any other model job ending frees the model for a receipt
    // that waited behind it.
    if (kind == receiptReadJob) unawaited(items.jobEnded());
    if (const {'read', 'formats', 'selftest', questionJob, notesTryJob}.contains(kind)) unawaited(items.resume());
    // Notes being tried (F3): the page shows what the job saved; a try that
    // waited behind another model job starts now.
    if (kind == notesTryJob) unawaited(modelNotes.jobEnded());
    if (const {'read', 'formats', 'selftest', questionJob, receiptReadJob}.contains(kind)) {
      unawaited(modelNotes.resume());
    }
    // A re-read with the owner's notes that found the model busy starts now.
    if (const {'read', 'formats', 'selftest', questionJob, receiptReadJob, notesTryJob}.contains(kind)) {
      unawaited(modelNotes.resumeReread());
    }
    if (!foreground) return;
    // These jobs change stored readings and the ledger; the insights job
    // saves what Upcoming and Subscriptions show.
    if (kind == 'apply' || kind == 'applyVerified' || kind == 'read' || kind == JobKind.insights.name) {
      source.changed();
    }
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
    _unwatchPrefs?.call();
    if (_watchingCategories) prefs.removeListener(_categoriesChanged);
    if (_watchingQuiet) {
      prefs.removeListener(_quietChanged);
      prefs.removeListener(_widget.publish);
    }
    ask.dispose();
    jobs.dispose();
    source.dispose();
  }
}

/// The pending queue's pass for an open app, on a worker isolate on the
/// phone (PERF-1: parsing each message and recording it held up frames at
/// start and resume), SQLite opened in that worker; here if the worker
/// fails. Top-level, so the worker gets only [api].
Future<int> _processOffUi(CaptureApi api) => runOffUiOrHere(
  (inWorker) => processPendingQueue(api, sameIsolate: inWorker),
  debugName: 'money-queue',
);
