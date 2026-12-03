// All payments, payees and nudges in this file are synthetic.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/entries.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_plan.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';

/// A test entry: one period per day, three nudges, a counter in its state.
final class _Counting extends JobEntry<int> {
  const _Counting(this.nudges);
  final List<Nudge> Function(DateTime now) nudges;

  @override
  JobKind get kind => JobKind.reminders;

  @override
  String periodOf(JobContext c) => dayKey(c.now);

  @override
  JobStep<int> run(JobContext c, int? saved) => JobStep((saved ?? 0) + 1, nudges: nudges(c.now));

  @override
  Object? encode(int state) => state;

  @override
  int? decode(Object? json) => json is int ? json : null;
}

Nudge _nudge(String key, DateTime at) =>
    Nudge(kind: NudgeKind.renewal, title: 'Synthetic renewal', body: 'Due soon', dedupeKey: key, createdAt: at);

class _CutAfter extends MemoryNudgeNotifier {
  _CutAfter(this.shows);
  int shows;

  @override
  Future<void> show(ShownNudge n) async {
    if (shows-- <= 0) throw StateError('process died');
    await super.show(n);
  }
}

class Rig {
  Rig({NudgeNotifier? notifier}) : notifier = notifier ?? MemoryNudgeNotifier();
  final kv = MemoryKeyValueStore();
  late final prefs = Prefs(kv);
  final NudgeNotifier notifier;
  late final log = JobLog(kv);
  NudgeCenter center([NudgeNotifier? n]) => NudgeCenter(prefs: prefs, store: kv, notifier: n ?? notifier);
  JobRunner runner([NudgeNotifier? n]) => JobRunner(log: log, nudges: center(n));
  Future<JobContext> at(DateTime now, {List<Payment> payments = const []}) async =>
      JobContext(now: now, prefs: await prefs.readAll(), payments: payments, insights: await log.insights());
}

Payment pay(String id, DateTime at, int minor, {String payee = 'streamco'}) => Payment(
  id: id,
  at: at,
  amountMinor: minor,
  flow: MoneyFlow.spend,
  category: 'bills',
  payeeKey: payee,
  payee: payee,
);

/// A monthly subscription of ₹649 from August.
List<Payment> monthly() => [
  for (var m = 8; m <= 11; m++) pay('s$m', DateTime(2026, m, 5, 10), 64900),
  pay('x1', DateTime(2026, 11, 20, 13), 25000, payee: 'corner shop'),
];

void main() {
  final noon = DateTime(2026, 12, 3, 12);

  group('JobRunner', () {
    test('idempotent per period: a second run in the period does nothing', () async {
      final r = Rig();
      final entry = _Counting((now) => [_nudge('r:a', now), _nudge('r:b', now)]);
      final first = await r.runner().run(entry, await r.at(noon));
      expect((first!.period, first.finished, first.state), ('2026-12-03', true, 1));
      final again = await r.runner().run(entry, await r.at(noon.add(const Duration(hours: 3))));
      expect(again!.state, 1, reason: 'not run again');
      expect((r.notifier as MemoryNudgeNotifier).shown, hasLength(2));

      final tomorrow = await r.runner().run(entry, await r.at(noon.add(const Duration(days: 1))));
      expect((tomorrow!.period, tomorrow.state), ('2026-12-04', 1), reason: 'a new period starts over');
    });

    test('resumes after a cut: what was posted is not posted again, the rest is', () async {
      final r = Rig();
      final entry = _Counting(
        (now) => [
          for (final k in ['r:1', 'r:2', 'r:3']) _nudge(k, now),
        ],
      );
      final cut = _CutAfter(1);
      await expectLater(r.runner(cut).run(entry, await r.at(noon)), throwsStateError);
      final saved = await r.log.last(JobKind.reminders);
      expect(saved!.finished, isFalse);
      expect(saved.posted, {'r:1'}, reason: 'saved as it went');

      final shown = MemoryNudgeNotifier();
      final resumed = await r.runner(shown).run(entry, await r.at(noon.add(const Duration(minutes: 5))));
      expect(resumed!.finished, isTrue);
      expect(resumed.posted, {'r:1', 'r:2', 'r:3'});
      expect(resumed.state, 2, reason: 'resumed with its saved state');
      expect(resumed.startedAt, noon);
      expect([...cut.shown, ...shown.shown].map((s) => s.id).toSet(), hasLength(3), reason: 'each once');
    });

    test('nothing due: nothing runs or is saved', () async {
      final r = Rig();
      expect(await r.runner().run(const DigestEntry(), await r.at(DateTime(2026, 12, 3, 9))), isNull);
      expect(await r.log.all(), isEmpty);
    });

    test('runs survive an unreadable saved value', () async {
      final r = Rig();
      r.kv.entries[JobLog.keyOf(JobKind.reminders)] = '{oops';
      final run = await r.runner().run(_Counting((_) => const []), await r.at(noon));
      expect(run!.finished, isTrue);
    });
  });

  group('insights entry', () {
    test('computes and saves recurrences; reruns only when the ledger changes', () async {
      final r = Rig();
      final run = await r.runner().run(const InsightsEntry(), await r.at(noon, payments: monthly()));
      final saved = (await r.log.insights())!;
      expect(saved.computedAt, noon);
      final sub = saved.recurrences.single;
      expect((sub.payeeKey, sub.cadence, sub.currentMinor, sub.count), ('streamco', Cadence.monthly, 64900, 4));
      expect(sub.nextAt, DateTime(2026, 12, 5, 10));

      final same = await r.runner().run(
        const InsightsEntry(),
        await r.at(noon.add(const Duration(hours: 1)), payments: monthly()),
      );
      expect(same!.period, run!.period, reason: 'same ledger, same day: a no-op');
      expect((await r.log.insights())!.computedAt, noon);

      final more = [...monthly(), pay('s12', DateTime(2026, 12, 5, 10), 64900)];
      final changed = await r.runner().run(const InsightsEntry(), await r.at(DateTime(2026, 12, 6), payments: more));
      expect(changed!.period, isNot(run.period));
      final after = (await r.log.insights())!.recurrences.single;
      expect((after.count, after.nextAt), (5, DateTime(2027, 1, 5, 10)));
    });

    test('payment order does not change the period', () async {
      final r = Rig();
      final a = await r.at(noon, payments: monthly());
      final b = await r.at(noon, payments: monthly().reversed.toList());
      expect(const InsightsEntry().periodOf(a), const InsightsEntry().periodOf(b));
    });

    test('saved insights stay well under the store limit and read back', () {
      final many = [
        for (var i = 0; i < 60; i++)
          SavedRecurrence(
            payeeKey: 'payee number $i with a long synthetic name',
            payee: 'Payee Number $i With A Long Synthetic Name',
            category: 'subscriptions',
            flow: MoneyFlow.spend,
            cadence: Cadence.monthly,
            currentMinor: 1234500,
            previousMinor: 1100000,
            lastMinor: 1234500,
            lastAt: noon,
            nextAt: noon,
            priceChanged: true,
            spreadPercent: 12,
            mandate: true,
            lapsed: false,
            confidence: 88,
            count: 24,
          ),
      ];
      final json = jsonEncode(SavedInsights(computedAt: noon, recurrences: many).toJson());
      expect(json.length, lessThan(20000));
      final back = SavedInsights.fromJson(jsonDecode(json))!;
      expect(back.recurrences, hasLength(SavedInsights.maxRecurrences));
      expect(back.recurrences.first.previousMinor, 1100000);
      expect(SavedInsights.fromJson({...jsonDecode(json) as Map, 'v': 0}), isNull, reason: 'another version');
    });
  });

  group('digest and reminders entries', () {
    test('the digest is due at its time (default 21:00), keyed by date, once', () async {
      final r = Rig();
      expect(await r.runner().run(const DigestEntry(), await r.at(DateTime(2026, 12, 3, 20))), isNull);
      final run = await r.runner().run(const DigestEntry(), await r.at(DateTime(2026, 12, 3, 21, 0, 30)));
      expect(run!.period, '2026-12-03');
      final late = await r.runner().run(const DigestEntry(), await r.at(DateTime(2026, 12, 4, 2)));
      expect(late!.period, '2026-12-03', reason: 'a late run is the same period: done already');
      expect(late.startedAt, DateTime(2026, 12, 3, 21, 0, 30));
      expect(
        await r.runner().run(const DigestEntry(), await r.at(DateTime(2026, 12, 4, 4))),
        isNull,
        reason: 'too late',
      );
    });

    test('the reminders are due each morning, keyed by date', () async {
      final r = Rig();
      expect(const RemindersEntry().periodOf(await r.at(DateTime(2026, 12, 3, 8, 59))), '2026-12-03', reason: 'early');
      expect(const RemindersEntry().periodOf(await r.at(DateTime(2026, 12, 3, 20))), '2026-12-03');
      expect(const RemindersEntry().periodOf(await r.at(DateTime(2026, 12, 3, 22))), isNull, reason: 'too late');
      expect(const RemindersEntry().periodOf(await r.at(DateTime(2026, 12, 4, 8))), isNull, reason: 'not yet');
      final run = await r.runner().run(const RemindersEntry(), await r.at(DateTime(2026, 12, 3, 9, 1)));
      expect((run!.period, run.finished), ('2026-12-03', true));
    });
  });

  group('schedule', () {
    const daily = DigestSchedule();
    const weekly = DigestSchedule(cadence: DigestCadence.weekly, weekday: DateTime.sunday, minute: 20 * 60);

    test('next digest: today at its time, else tomorrow; weekly on its day', () {
      expect(nextDigestAt(daily, DateTime(2026, 12, 3, 12)), DateTime(2026, 12, 3, 21));
      expect(nextDigestAt(daily, DateTime(2026, 12, 3, 21)), DateTime(2026, 12, 4, 21));
      // 3 Dec 2026 is a Thursday.
      expect(nextDigestAt(weekly, DateTime(2026, 12, 3, 12)), DateTime(2026, 12, 6, 20));
      expect(nextDigestAt(weekly, DateTime(2026, 12, 6, 20, 1)), DateTime(2026, 12, 13, 20));
    });

    test('a due digest: the latest time, a little early allowed, not too late', () {
      expect(dueDigestAt(daily, DateTime(2026, 12, 3, 20, 59)), DateTime(2026, 12, 3, 21), reason: 'early by a minute');
      expect(dueDigestAt(daily, DateTime(2026, 12, 4, 1)), DateTime(2026, 12, 3, 21));
      expect(dueDigestAt(daily, DateTime(2026, 12, 4, 12)), isNull);
      expect(dueDigestAt(weekly, DateTime(2026, 12, 6, 21)), DateTime(2026, 12, 6, 20));
      expect(dueDigestAt(weekly, DateTime(2026, 12, 8, 20)), isNull);
    });

    test('next reminders: 09:00 today, else tomorrow', () {
      expect(nextRemindersAt(DateTime(2026, 12, 3, 8)), DateTime(2026, 12, 3, 9));
      expect(nextRemindersAt(DateTime(2026, 12, 3, 9)), DateTime(2026, 12, 4, 9));
      expect(nextRemindersAt(DateTime(2026, 12, 31, 10)), DateTime(2027, 1, 1, 9));
    });
  });

  group('JobPlanner', () {
    test('schedules the digest and the reminders from the settings', () async {
      final r = Rig();
      final jobs = MemoryJobScheduler();
      await JobPlanner(jobs, now: () => noon).apply(JobPlan.of(await r.prefs.readAll()));
      expect(jobs.scheduled, {JobKind.digest: DateTime(2026, 12, 3, 21), JobKind.reminders: DateTime(2026, 12, 4, 9)});
    });

    test('with the log (UI): a time due and not yet run runs now; one done waits for the next', () async {
      final r = Rig();
      final jobs = MemoryJobScheduler();
      final late = DateTime(2026, 12, 3, 21, 5);
      final planner = JobPlanner(jobs, log: r.log, now: () => late);
      await planner.apply(JobPlan.of(await r.prefs.readAll()));
      expect(jobs.scheduled[JobKind.digest], late, reason: 'Doze held it: run it now');
      expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 4, 9), reason: "this morning's is too late now");
      await JobPlanner(
        jobs,
        log: r.log,
        now: () => DateTime(2026, 12, 3, 13),
      ).apply(JobPlan.of(await r.prefs.readAll()));
      expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 3, 13), reason: "this morning's did not run");

      await r.runner().run(const DigestEntry(), await r.at(late));
      await r.runner().run(const RemindersEntry(), await r.at(late));
      await planner.apply(JobPlan.of(await r.prefs.readAll()));
      expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 4, 21));
      expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 4, 9));

      // A job's own engine plans without the log: never "now" (no loop).
      await JobPlanner(jobs, now: () => DateTime(2026, 12, 4, 21, 1)).apply(JobPlan.of(await r.prefs.readAll()));
      expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 5, 21));
    });

    test('reschedules when the digest time or its toggle changes, and only then', () async {
      final r = Rig();
      final jobs = MemoryJobScheduler();
      final planner = JobPlanner(jobs, now: () => noon);
      await planner.apply(JobPlan.of(await r.prefs.readAll()));
      final stop = planner.watch(r.prefs);

      await r.prefs.write(Prefs.digest, const DigestSchedule(minute: 19 * 60 + 30));
      await pumpEventQueue();
      expect(jobs.scheduled[JobKind.digest], DateTime(2026, 12, 3, 19, 30));

      jobs.scheduled.clear();
      await r.prefs.write(Prefs.lockScreenDetails, true);
      await pumpEventQueue();
      expect(jobs.scheduled, isEmpty, reason: 'nothing the schedule depends on');

      await r.prefs.write(Prefs.nudgeOn(NudgeKind.digest), false);
      await pumpEventQueue();
      expect(jobs.scheduled.containsKey(JobKind.digest), isFalse, reason: 'off: not scheduled');
      expect(jobs.scheduled[JobKind.reminders], DateTime(2026, 12, 4, 9));

      for (final k in reminderKinds) {
        await r.prefs.write(Prefs.nudgeOn(k), false);
      }
      await pumpEventQueue();
      expect(jobs.scheduled, isEmpty, reason: 'every reminder kind off');

      stop();
      await r.prefs.write(Prefs.nudgeOn(NudgeKind.digest), true);
      await pumpEventQueue();
      expect(jobs.scheduled, isEmpty, reason: 'no longer watching');
    });
  });
}
