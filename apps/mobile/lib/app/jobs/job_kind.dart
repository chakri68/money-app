/// Jobs (F6, ADR-002, ADR-005): the light job kinds that features fill in,
/// and the one way to schedule them. They run in the app's one job system
/// (Kotlin `AiJobWorker`, a headless engine running `aiJobMain(kind)`), next
/// to the model and rules jobs; there is no second scheduler.
library;

/// A light job: seconds of Dart over saved state, no model, no foreground
/// notification. Each is idempotent per period and saves as it goes
/// (`JobRunner`); nudges go through `NudgeCenter` only.
enum JobKind {
  /// Recurrences, budget state and anomalies from the ledger, saved for the
  /// screens (`SavedInsights`). Chained after a pass that changed the ledger.
  insights(label: 'Recurring payments'),

  /// The spending summary, at the time in `Prefs.digest` (T9, `digest.dart`).
  digest(label: 'Summary check'),

  /// Renewals, card bills and splits due, each morning (T10–T12 fill it in).
  reminders(label: 'Reminder check'),

  /// Shows the nudges held for quiet hours when they end (`NudgeCenter`).
  nudgeFlush(label: 'Held notifications'),

  /// Ask once (T7): the next new payee's category question, when the last
  /// one's hour is up (the insights job asks the first itself).
  ask(label: 'Next payment question'),

  /// Applies the buttons tapped on notifications (`nudge_actions.dart`),
  /// started by Kotlin's `NudgeActionReceiver`.
  nudgeAction(label: 'Notification answers'),

  /// Unusual charges (T17): scores payments the insights job held back
  /// while the model might still read them, once their wait is over.
  unusual(label: 'Unusual charge check'),

  /// Writes the home-screen widget's figure from saved state
  /// (`HomeWidget.publish`): started by the privacy tile (T15), whose
  /// setting it reads, when no app is open to do it.
  widget(label: 'Home-screen widget', listed: false),

  /// Writes an encrypted backup and copies it to the place the owner picked
  /// (T16, `backup_jobs.dart`): on "Back up now" and, when on, weekly.
  backup(label: 'Automatic backup'),

  /// Restores a backup the owner confirmed (T16): a new ledger, switched in
  /// only once whole.
  restore(label: 'Restore', listed: false),

  /// Adds the receipts the owner picked (T19, `receipt_jobs.dart`): each
  /// photo prepared (downscaled, no location), encrypted into the blob
  /// store (F8) and attached to its payment; resumable.
  receipts(label: 'Adding receipts', listed: false),

  /// Deletes receipts no payment has used for a week (the blob store's
  /// clean-up, F8): after a removal, and at each app start.
  receiptsCleanup(label: 'Receipt clean-up', listed: false),

  /// Decides the rows of a staged statement import, or undoes one (F4e,
  /// `statement_import.dart`): resumable, in batches, its work found in the
  /// ledger (never in WorkManager input: no file and no password reach it).
  statementImport(label: 'Statement import', listed: false);

  // Never rename a value: the name is the Kotlin job kind and a store key
  // (`job:<name>`).
  const JobKind({required this.label, this.listed = true});

  /// Its line in Settings → Notifications.
  final String label;

  /// Shown under Settings → Background checks (the widget's republish is
  /// plumbing the user cannot act on).
  final bool listed;
}

/// The one way to schedule a light job (device: `CaptureJobScheduler` over
/// WorkManager; tests and the preview: [MemoryJobScheduler]). Times are
/// inexact: WorkManager may run a job later (Doze), never much earlier;
/// pending work survives a reboot.
abstract interface class JobScheduler {
  /// Runs [kind] at [at] (now if past), replacing a pending run of it.
  Future<void> schedule(JobKind kind, DateTime at);

  /// Runs [kind] soon (after a few seconds, so a burst of changes makes one
  /// run): a pass that changed the ledger chains [JobKind.insights].
  Future<void> chain(JobKind kind);

  /// Drops a pending run of [kind] (its kind of nudge was turned off).
  Future<void> cancel(JobKind kind);
}

/// [JobScheduler] in memory: what was scheduled, chained and cancelled.
class MemoryJobScheduler implements JobScheduler {
  final scheduled = <JobKind, DateTime>{};
  final chained = <JobKind>[];

  @override
  Future<void> schedule(JobKind kind, DateTime at) async => scheduled[kind] = at;

  @override
  Future<void> chain(JobKind kind) async => chained.add(kind);

  @override
  Future<void> cancel(JobKind kind) async => scheduled.remove(kind);
}
