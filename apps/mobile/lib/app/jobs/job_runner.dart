import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../card_bills.dart' show CardBillView;
import '../insights.dart';
import '../kv.dart';
import '../nudges/nudge.dart';
import '../nudges/nudge_center.dart';
import '../payee_memory.dart';
import '../prefs.dart';
import 'job_kind.dart';
import 'saved_insights.dart';

/// What a light job's entry sees: the time, the settings, the payments as
/// the screens list them (insights' input), the insights saved last, the
/// Track-from date and how many items wait in Review. Built by the job's
/// engine from saved state; entries never read storage.
@immutable
class JobContext {
  const JobContext({
    required this.now,
    required this.prefs,
    this.payments = const [],
    this.insights,
    this.trackedFrom,
    this.toReview = 0,
    this.payeeChoices = const {},
    this.cardBills = const [],
    this.lastBackupAt,
    this.quietPaymentIds = const {},
  });
  final DateTime now;
  final PrefValues prefs;
  final List<Payment> payments;

  /// The Track-from date ([payments] start there): a comparison with an
  /// earlier period is made only when it was tracked from its start.
  final DateTime? trackedFrom;

  /// Items to check in Review, as the Review tab counts them (`toCheck`).
  final int toReview;

  /// Payee memory's stored choices for the payees of [payments] (as the
  /// screens' snapshot has them): "Not a subscription" (T10).
  final Map<PayeeRef, PayeeChoices> payeeChoices;

  /// The card bills, with what was paid and the user's marks (T11), as the
  /// screens' snapshot has them: the reminders job's card bill reminders.
  final List<CardBillView> cardBills;

  /// When the last good backup was made (T16), or null: never.
  final DateTime? lastBackupAt;

  /// The ids of [payments] only a statement backs: counted in figures, but
  /// never what sets off a nudge (owner answer 4, F4f review M6).
  final Set<String> quietPaymentIds;

  /// What the insights job saved last (null before its first run). For the
  /// other jobs; the insights entry must not compare with it (it may be its
  /// own period's state, saved before a cut).
  final SavedInsights? insights;
}

/// What one run of an entry gives: the [state] to save for its period, and
/// the [nudges] to post (each once per period, through `NudgeCenter`).
@immutable
class JobStep<S> {
  const JobStep(this.state, {this.nudges = const []});
  final S state;
  final List<Nudge> nudges;
}

/// One light job's body (F6): a function from what it saved (null the
/// first time in a period) to what it saves next and the nudges to post.
/// Features (T8–T17) fill in [run]; [JobRunner] does the rest (periods,
/// saving as it goes, resuming, posting once).
abstract base class JobEntry<S> {
  const JobEntry();

  JobKind get kind;

  /// The period a run at `context.now` is for (`2026-12-03`), or null when
  /// none is due. A period finished once is not run again.
  String? periodOf(JobContext context);

  JobStep<S> run(JobContext context, S? saved);

  Object? encode(S state);

  /// Null when [json] is not a state this build reads (the run starts over).
  S? decode(Object? json);
}

/// One run of a job kind, saved under `job:<kind>` as it goes: its period,
/// when it started and finished, what `NudgeCenter` did with each nudge it
/// posted (by dedupe key) and its entry's state. The last run per kind is
/// kept (Settings shows it).
@immutable
class JobRun {
  const JobRun({
    required this.kind,
    required this.period,
    required this.startedAt,
    this.finishedAt,
    this.outcomes = const {},
    this.state,
  });

  final JobKind kind;
  final String period;
  final DateTime startedAt;

  /// Null while it runs, or when it was cut short (the next run resumes).
  final DateTime? finishedAt;

  /// Each nudge's outcome, as `NudgeCenter.post` returned it (shown,
  /// deferred, duplicate, off, rateLimited, …), by dedupe key.
  final Map<String, NudgeOutcome> outcomes;
  final Object? state;

  bool get finished => finishedAt != null;

  /// The dedupe keys posted (whatever the outcome).
  Set<String> get posted => outcomes.keys.toSet();

  JobRun copyWith({DateTime? finishedAt, Map<String, NudgeOutcome>? outcomes, Object? state}) => JobRun(
    kind: kind,
    period: period,
    startedAt: startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    outcomes: outcomes ?? this.outcomes,
    state: state ?? this.state,
  );

  Map<String, Object?> toJson() => {
    'period': period,
    'started': startedAt.millisecondsSinceEpoch,
    'finished': finishedAt?.millisecondsSinceEpoch,
    'outcomes': {for (final e in outcomes.entries) e.key: e.value.name},
    'state': state,
  };

  static JobRun? fromJson(JobKind kind, Object? j) => switch (j) {
    {'period': final String period, 'started': final int started} => JobRun(
      kind: kind,
      period: period,
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      finishedAt: switch ((j as Map)['finished']) {
        final int f => DateTime.fromMillisecondsSinceEpoch(f),
        _ => null,
      },
      outcomes: {
        if (j['outcomes'] case final Map m)
          for (final e in m.entries)
            if ((e.key, NudgeOutcome.values.asNameMap()[e.value]) case (final String k, final NudgeOutcome o)) k: o,
      },
      state: j['state'],
    ),
    _ => null,
  };
}

/// The saved runs (`job:<kind>`), in the shared encrypted store: each kind's
/// last run. Only one run of a kind is alive at a time (unique work), so a
/// plain write is enough: each kind is written only by its own lane (the
/// digest and reminders compute insights for themselves without saving
/// them, `app_jobs.dart`).
class JobLog {
  const JobLog(this._store);
  final KeyValueStore _store;

  static const prefix = 'job:';
  static String keyOf(JobKind kind) => '$prefix${kind.name}';

  Future<JobRun?> last(JobKind kind) async {
    final key = keyOf(kind);
    final stored = (await _store.read(key))[key];
    if (stored == null) return null;
    try {
      return JobRun.fromJson(kind, jsonDecode(stored));
    } on FormatException {
      return null;
    }
  }

  /// Every kind's last run (Settings).
  Future<Map<JobKind, JobRun>> all() async {
    final stored = await _store.read(prefix);
    final out = <JobKind, JobRun>{};
    for (final kind in JobKind.values) {
      try {
        final run = JobRun.fromJson(kind, jsonDecode(stored[keyOf(kind)] ?? 'null'));
        if (run != null) out[kind] = run;
      } on FormatException {
        continue;
      }
    }
    return out;
  }

  Future<void> save(JobRun run) => _store.write(keyOf(run.kind), jsonEncode(run.toJson()));

  /// The insights saved last, for screens and the other jobs.
  Future<SavedInsights?> insights() async => SavedInsights.fromJson((await last(JobKind.insights))?.state);
}

/// Runs entries: idempotent per period, saving as it goes, resumable.
///
/// 1. the entry's period at `now`; none due: nothing runs;
/// 2. that period's run already finished: nothing runs (idempotent), unless
///    its saved state no longer decodes (a new build changed the state's
///    shape: the period runs again with the new code);
/// 3. the entry runs with the state saved for the period (a run cut short
///    resumes with it), and its state is saved before anything is posted;
/// 4. each nudge not yet posted in this period is posted through
///    `NudgeCenter` (which dedupes too) and its real outcome recorded at
///    once, so a run cut short never posts one twice; a resumed run posts
///    again only those that were rate-limited or lacked the permission;
/// 5. the run is marked finished.
///
/// The state saved before posting is what a resumed run gets, so an entry
/// must not derive "what is new" from comparing it with the state it saves
/// (a cut between the save and the post would lose the nudge). Derive
/// nudges from the absolute state, with a dedupe key for the real-world
/// period (`budget:2026-12:80`): `NudgeCenter` then shows each once.
class JobRunner {
  JobRunner({required this.log, required this.nudges});

  /// Outcomes a resumed run posts again: they may show now.
  static const _retry = {NudgeOutcome.rateLimited, NudgeOutcome.noPermission};

  final JobLog log;
  final NudgeCenter nudges;

  /// The run as saved, or null when no period was due.
  Future<JobRun?> run<S>(JobEntry<S> entry, JobContext context) async {
    final period = entry.periodOf(context);
    if (period == null) return null;
    final last = await log.last(entry.kind);
    final same = last != null && last.period == period;
    final saved = same ? entry.decode(last.state) : null;
    if (same && last.finished && saved != null) return last;
    // Resumed: what it saved and posted. A state this build cannot read
    // starts the period over (its posts are kept: NudgeCenter dedupes).
    final resumed = same ? last : null;
    final step = entry.run(context, saved);
    var run = JobRun(
      kind: entry.kind,
      period: period,
      startedAt: resumed?.startedAt ?? context.now,
      outcomes: resumed?.outcomes ?? const {},
      state: entry.encode(step.state),
    );
    await log.save(run);
    for (final n in step.nudges) {
      final before = run.outcomes[n.dedupeKey];
      if (before != null && !_retry.contains(before)) continue;
      final outcome = await nudges.post(n);
      run = run.copyWith(outcomes: {...run.outcomes, n.dedupeKey: outcome});
      await log.save(run);
    }
    run = run.copyWith(finishedAt: context.now);
    await log.save(run);
    return run;
  }
}
