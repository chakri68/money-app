import 'package:flutter/foundation.dart';

import '../nudges/nudge.dart';
import '../prefs.dart';
import 'job_kind.dart';
import 'job_runner.dart';

/// When the scheduled light jobs run (F6): the digest at the time in
/// `Prefs.digest` (daily 21:00 by default; weekly on its weekday), the
/// reminders every morning at [remindersMinute]. Pure: callers pass `now`.

/// Reminders run daily at 09:00 local: after the default quiet hours, so
/// they are not held.
const remindersMinute = 9 * 60;

/// A scheduled run may start this much before its time and still count as
/// it (clocks; WorkManager itself never runs early).
const earlyBy = Duration(minutes: 2);

/// How late a digest may still run for its time (a phone off at 21:00 sends
/// it when it is back, up to here); later it is skipped.
const digestLateBy = Duration(hours: 6);

/// How late a morning's reminders may still run.
const remindersLateBy = Duration(hours: 12);

/// `yyyy-mm-dd` of [at]'s local date: a period key (`digest:2026-12-03`).
String dayKey(DateTime at) {
  final l = at.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}

DateTime _at(DateTime day, int minute) => DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

/// The digest times on [day]'s local date: one, or none on a weekly
/// schedule's other days.
DateTime? _digestOn(DigestSchedule s, DateTime day) =>
    s.cadence == DigestCadence.weekly && day.weekday != s.weekday ? null : _at(day, s.minute);

/// The first digest time after [now].
DateTime nextDigestAt(DigestSchedule s, DateTime now) {
  now = now.toLocal();
  for (var d = 0; d <= 8; d++) {
    final at = _digestOn(s, DateTime(now.year, now.month, now.day + d));
    if (at != null && at.isAfter(now)) return at;
  }
  throw StateError('no digest time within a week');
}

/// The latest digest time at or before [now] (allowing [earlyBy]), or null
/// when it is more than [digestLateBy] ago: what a digest run at [now] is for.
DateTime? dueDigestAt(DigestSchedule s, DateTime now) {
  now = now.toLocal();
  final until = now.add(earlyBy);
  for (var d = 0; d <= 8; d++) {
    final at = _digestOn(s, DateTime(now.year, now.month, now.day - d + 1));
    if (at == null || at.isAfter(until)) continue;
    return now.difference(at) > digestLateBy ? null : at;
  }
  return null;
}

/// The first reminders time after [now].
DateTime nextRemindersAt(DateTime now) {
  now = now.toLocal();
  final today = _at(now, remindersMinute);
  return today.isAfter(now) ? today : _at(DateTime(now.year, now.month, now.day + 1), remindersMinute);
}

/// The morning a reminders run at [now] is for, or null when the latest is
/// more than [remindersLateBy] ago.
DateTime? dueRemindersAt(DateTime now) {
  now = now.toLocal();
  var at = _at(now, remindersMinute);
  if (at.isAfter(now.add(earlyBy))) at = _at(DateTime(now.year, now.month, now.day - 1), remindersMinute);
  return now.difference(at) > remindersLateBy ? null : at;
}

/// The nudge kinds the reminders job posts: with all of them off, it is not
/// scheduled.
const reminderKinds = [NudgeKind.renewal, NudgeKind.billDue, NudgeKind.settled, NudgeKind.backup];

/// What the schedule depends on: when it changes, the jobs are scheduled
/// again.
@immutable
class JobPlan {
  const JobPlan({required this.digest, required this.reminders});

  /// From the settings: the digest's schedule (null: its nudges are off),
  /// and whether reminders run.
  factory JobPlan.of(PrefValues prefs) => JobPlan(
    digest: prefs.get(Prefs.nudgeOn(NudgeKind.digest)) ? prefs.get(Prefs.digest) : null,
    reminders: reminderKinds.any((k) => prefs.get(Prefs.nudgeOn(k))),
  );

  final DigestSchedule? digest;
  final bool reminders;

  @override
  bool operator ==(Object other) => other is JobPlan && other.digest == digest && other.reminders == reminders;
  @override
  int get hashCode => Object.hash(digest, reminders);
}

/// Keeps the scheduled jobs in line with the settings: [apply] at app start
/// and after each run of a scheduled job; [watch] reschedules when a
/// setting it depends on changes (UI engine). A job that runs for a time no
/// longer in the settings finds nothing due and schedules the right one.
///
/// With a [log] (the UI engine), a time that is due and not yet run (a
/// digest held back by Doze when the app opens at 21:05) runs now instead
/// of being pushed to the next day. A job's own engine plans without one:
/// a run that could not finish then waits for its next time, never loops.
class JobPlanner {
  JobPlanner(this.scheduler, {this.log, DateTime Function()? now}) : _now = now ?? DateTime.now;
  final JobScheduler scheduler;
  final JobLog? log;
  final DateTime Function() _now;

  JobPlan? _last;

  /// Schedules (or cancels) the digest and reminders for [plan]; with
  /// [only], just that kind (a scheduled job's engine plans only its own
  /// next run: planning the other kind without the log could push its
  /// overdue, not yet started run to tomorrow).
  Future<void> apply(JobPlan plan, {JobKind? only}) async {
    final now = _now();
    final runs = await log?.all();
    DateTime when(JobKind kind, DateTime? due, DateTime next) {
      if (runs == null || due == null) return next;
      final run = runs[kind];
      return run != null && run.period == dayKey(due) && run.finished ? next : now;
    }

    final digest = plan.digest;
    if (only != null && only != JobKind.digest) {
      // Not this one.
    } else if (digest == null) {
      await scheduler.cancel(JobKind.digest);
    } else {
      await scheduler.schedule(
        JobKind.digest,
        when(JobKind.digest, dueDigestAt(digest, now), nextDigestAt(digest, now)),
      );
    }
    if (only != null && only != JobKind.reminders) {
      // Not this one.
    } else if (plan.reminders) {
      await scheduler.schedule(JobKind.reminders, when(JobKind.reminders, dueRemindersAt(now), nextRemindersAt(now)));
    } else {
      await scheduler.cancel(JobKind.reminders);
    }
    // Only once it is all scheduled: a failure is tried again at the next
    // change of a setting.
    if (only == null) _last = plan;
  }

  /// Reschedules whenever [prefs] change what the schedule depends on.
  /// Returns a function that stops watching.
  VoidCallback watch(Prefs prefs) {
    Future<void> changed() async {
      try {
        final plan = JobPlan.of(await prefs.readAll());
        if (plan != _last) await apply(plan);
      } on Object catch (e) {
        debugPrint('Jobs not rescheduled: ${e.runtimeType}');
      }
    }

    prefs.addListener(changed);
    return () => prefs.removeListener(changed);
  }
}
