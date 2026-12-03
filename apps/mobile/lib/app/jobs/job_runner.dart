import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../insights.dart';
import '../kv.dart';
import '../nudges/nudge.dart';
import '../nudges/nudge_center.dart';
import '../prefs.dart';
import 'job_kind.dart';
import 'saved_insights.dart';

/// What a light job's entry sees: the time, the settings, the payments as
/// the screens list them (insights' input) and the insights saved last.
/// Built by the job's engine from saved state; entries never read storage.
@immutable
class JobContext {
  const JobContext({required this.now, required this.prefs, this.payments = const [], this.insights});
  final DateTime now;
  final PrefValues prefs;
  final List<Payment> payments;

  /// What the insights job saved last (null before its first run).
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
/// when it started and finished, the dedupe keys of the nudges it posted
/// and its entry's state. The last run per kind is kept (Settings shows it).
@immutable
class JobRun {
  const JobRun({
    required this.kind,
    required this.period,
    required this.startedAt,
    this.finishedAt,
    this.posted = const {},
    this.state,
  });

  final JobKind kind;
  final String period;
  final DateTime startedAt;

  /// Null while it runs, or when it was cut short (the next run resumes).
  final DateTime? finishedAt;
  final Set<String> posted;
  final Object? state;

  bool get finished => finishedAt != null;

  JobRun copyWith({DateTime? finishedAt, Set<String>? posted, Object? state}) => JobRun(
    kind: kind,
    period: period,
    startedAt: startedAt,
    finishedAt: finishedAt ?? this.finishedAt,
    posted: posted ?? this.posted,
    state: state ?? this.state,
  );

  Map<String, Object?> toJson() => {
    'period': period,
    'started': startedAt.millisecondsSinceEpoch,
    'finished': finishedAt?.millisecondsSinceEpoch,
    'posted': posted.toList(),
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
      posted: {
        for (final k in switch (j['posted']) {
          final List l => l,
          _ => const [],
        })
          if (k is String) k,
      },
      state: j['state'],
    ),
    _ => null,
  };
}

/// The saved runs (`job:<kind>`), in the shared encrypted store: each kind's
/// last run. Only one run of a kind is alive at a time (unique work), so a
/// plain write is enough.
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
/// 2. that period's run already finished: nothing runs (idempotent);
/// 3. the entry runs with the state saved for the period (a run cut short
///    resumes with it), and its state is saved before anything is posted;
/// 4. each nudge not yet posted in this period is posted through
///    `NudgeCenter` (which dedupes too) and recorded at once, so a run
///    cut short never posts one twice;
/// 5. the run is marked finished.
class JobRunner {
  JobRunner({required this.log, required this.nudges});
  final JobLog log;
  final NudgeCenter nudges;

  /// The run as saved, or null when no period was due.
  Future<JobRun?> run<S>(JobEntry<S> entry, JobContext context) async {
    final period = entry.periodOf(context);
    if (period == null) return null;
    final last = await log.last(entry.kind);
    if (last != null && last.period == period && last.finished) return last;
    final resumed = last?.period == period ? last : null;
    final step = entry.run(context, resumed == null ? null : entry.decode(resumed.state));
    var run = JobRun(
      kind: entry.kind,
      period: period,
      startedAt: resumed?.startedAt ?? context.now,
      posted: resumed?.posted ?? const {},
      state: entry.encode(step.state),
    );
    await log.save(run);
    for (final n in step.nudges) {
      if (run.posted.contains(n.dedupeKey)) continue;
      await nudges.post(n);
      run = run.copyWith(posted: {...run.posted, n.dedupeKey});
      await log.save(run);
    }
    run = run.copyWith(finishedAt: context.now);
    await log.save(run);
    return run;
  }
}
