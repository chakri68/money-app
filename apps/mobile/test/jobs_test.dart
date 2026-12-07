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
  /// NudgeCenter's clock: the time of the last context made by [at] (never
  /// the real clock: quiet hours would hold the nudges late in the evening).
  DateTime clock = DateTime(2026, 12, 3, 12);
  NudgeCenter center([NudgeNotifier? n]) =>
      NudgeCenter(prefs: prefs, store: kv, notifier: n ?? notifier, now: () => clock);
  JobRunner runner([NudgeNotifier? n]) => JobRunner(log: log, nudges: center(n));
  Future<JobContext> at(DateTime now, {List<Payment> payments = const [], Set<String> quiet = const {}}) async {
    clock = now;
    return JobContext(
      now: now,
      prefs: await prefs.readAll(),
      payments: payments,
      insights: await log.insights(),
      quietPaymentIds: quiet,
    );
  }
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

    test('records each nudge\'s real outcome; a resumed run posts again only what could not show', () async {
      final r = Rig();
      await r.prefs.write(Prefs.nudgeOn(NudgeKind.budget), false);
      final entry = _Counting(
        (now) => [
          _nudge('r:shown', now),
          Nudge(kind: NudgeKind.budget, title: 'Synthetic', body: 'Off', dedupeKey: 'b:off', createdAt: now),
        ],
      );
      final run = (await r.runner().run(entry, await r.at(noon)))!;
      expect(run.outcomes, {'r:shown': NudgeOutcome.shown, 'b:off': NudgeOutcome.off});

      // A cut run whose nudge was rate-limited posts it again on resume.
      final cut = JobRun(
        kind: JobKind.reminders,
        period: '2026-12-04',
        startedAt: noon,
        outcomes: const {'r:later': NudgeOutcome.rateLimited, 'r:done': NudgeOutcome.shown},
        state: 1,
      );
      await r.log.save(cut);
      final shown = MemoryNudgeNotifier();
      final resumed = await r
          .runner(shown)
          .run(
            _Counting((now) => [_nudge('r:later', now), _nudge('r:done', now)]),
            await r.at(DateTime(2026, 12, 4, 12)),
          );
      expect(resumed!.outcomes['r:later'], NudgeOutcome.shown);
      expect(shown.shown, hasLength(1), reason: 'r:done was shown before the cut');
    });

    test('a finished period whose saved state no longer decodes runs again', () async {
      final r = Rig();
      await r.log.save(
        JobRun(kind: JobKind.reminders, period: '2026-12-03', startedAt: noon, finishedAt: noon, state: 'old shape'),
      );
      final run = (await r.runner().run(_Counting((_) => const []), await r.at(noon.add(const Duration(hours: 1)))))!;
      expect(run.state, 1, reason: 'run again from scratch with the new code');
      final again = (await r.runner().run(_Counting((_) => const []), await r.at(noon.add(const Duration(hours: 2)))))!;
      expect(again.state, 1, reason: 'then idempotent');
    });

    test(
      'a stateless alert still posts after a death between the save and the post, and once per real period',
      () async {
        final store = _DyingStore();
        final prefs = Prefs(store);
        final log = JobLog(store);
        final notifier = MemoryNudgeNotifier();
        var clock = DateTime(2026, 12, 1, 12);
        JobRunner runner() => JobRunner(
          log: log,
          nudges: NudgeCenter(prefs: prefs, store: store, notifier: notifier, now: () => clock),
        );
        Future<JobContext> at(DateTime now, List<Payment> ps) async {
          clock = now;
          return JobContext(now: now, prefs: await prefs.readAll(), payments: ps, insights: await log.insights());
        }
        final spent = [pay('a', DateTime(2026, 12, 1), 450000)];

        store.dieOnNudge = true;
        await expectLater(runner().run(const _BudgetLike(), await at(noon, spent)), throwsStateError);
        expect((await log.last(JobKind.insights))!.state, isNotNull, reason: 'state saved before the death');
        expect(notifier.shown, isEmpty);

        store.dieOnNudge = false;
        await runner().run(const _BudgetLike(), await at(noon.add(const Duration(minutes: 1)), spent));
        expect(notifier.shown.single.title, 'Over 80% of the month');

        // The ledger changed (a new insights period): the alert is the same
        // real-world one, so NudgeCenter does not show it again.
        final more = [...spent, pay('b', DateTime(2026, 12, 2), 1000)];
        final run = (await runner().run(const _BudgetLike(), await at(noon.add(const Duration(hours: 1)), more)))!;
        expect(run.outcomes.values.single, NudgeOutcome.duplicate);
        expect(notifier.shown, hasLength(1));
      },
    );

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

    test('the period carries the saved shape\'s version', () async {
      final r = Rig();
      expect(const InsightsEntry().periodOf(await r.at(noon)), startsWith('v${SavedInsights.version}:2026-12-03:'));
    });

    test('the cap keeps live series before lapsed ones', () async {
      final r = Rig();
      final ps = [
        // 45 series that ended in 2025: lapsed, and soonest by "next".
        for (var i = 0; i < 45; i++)
          for (var m = 1; m <= 3; m++) pay('old$i-$m', DateTime(2025, m, 1 + i % 20), 10000 + i, payee: 'old $i'),
        ...monthly(),
      ];
      await r.runner().run(const InsightsEntry(), await r.at(noon, payments: ps));
      final saved = (await r.log.insights())!.recurrences;
      expect(saved, hasLength(SavedInsights.maxRecurrences));
      expect(saved.first.payeeKey, 'streamco', reason: 'the live one is kept, first');
      expect(saved.skip(1).every((x) => x.lapsed), isTrue);
    });

    test('the cap keeps subscriptions before other live series (weekly habits)', () async {
      final r = Rig();
      final ps = [
        // 45 weekly series (no mandate: not subscriptions), all due sooner.
        for (var i = 0; i < 45; i++)
          for (var w = 0; w < 4; w++)
            pay('wk$i-$w', DateTime(2026, 11, 8 + w * 7, 8).add(Duration(minutes: i)), 20000 + i * 100, payee: 'cafe $i'),
        pay('y1', DateTime(2025, 2, 10, 9), 149900, payee: 'cloudbox'),
        pay('y2', DateTime(2026, 2, 10, 9), 149900, payee: 'cloudbox'),
      ];
      await r.runner().run(const InsightsEntry(), await r.at(noon, payments: ps));
      final saved = (await r.log.insights())!.recurrences;
      expect(saved, hasLength(SavedInsights.maxRecurrences));
      expect((saved.first.payeeKey, saved.first.subscription), ('cloudbox', true));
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

  group('budget alerts (insights entry)', () {
    // Synthetic December: a ₹10,000 monthly budget, ₹2,000 for food.
    Future<Rig> rig({List<int>? thresholds}) async {
      final r = Rig();
      await r.prefs.setBudget(null, 1000000);
      await r.prefs.setBudget('food', 200000);
      if (thresholds != null) await r.prefs.write(Prefs.alertThresholds, thresholds);
      return r;
    }

    Payment spend(String id, DateTime at, int minor, {String category = 'shopping'}) => Payment(
      id: id,
      at: at,
      amountMinor: minor,
      flow: MoneyFlow.spend,
      category: category,
    );

    Future<List<String>> shown(Rig r, DateTime at, List<Payment> ps) async {
      final run = (await r.runner().run(const InsightsEntry(), await r.at(at, payments: ps)))!;
      return [for (final e in run.outcomes.entries) if (e.value == NudgeOutcome.shown) e.key];
    }

    test('F4f M6: a threshold crossed only by statement-only payments is quiet; the next message tells it', () async {
      final r = await rig();
      final ps = [spend('a', DateTime(2026, 12, 1), 500000), spend('stmt', DateTime(2026, 12, 2), 400000)];
      var run = (await r.runner().run(const InsightsEntry(), await r.at(noon, payments: ps, quiet: {'stmt'})))!;
      expect(run.outcomes, isEmpty, reason: 'counted (90% spent) but quiet');
      // A message-backed payment then reaches 80% on its own: told, with all the figures.
      final later = noon.add(const Duration(hours: 2));
      run = (await r.runner().run(
        const InsightsEntry(),
        await r.at(later, payments: [...ps, spend('b', DateTime(2026, 12, 3), 300000)], quiet: {'stmt'}),
      ))!;
      expect(run.outcomes.keys, ['budget:2026-12:total:1000000:80']);
      expect((r.notifier as MemoryNudgeNotifier).shown.single.body, '₹2,000 over ₹10,000 this month.');
    });

    test('no budget: no alerts; under 80%: none', () async {
      final r = Rig();
      expect(await shown(r, noon, [spend('a', DateTime(2026, 12, 1), 5000000)]), isEmpty);
      final b = await rig();
      expect(await shown(b, noon, [spend('a', DateTime(2026, 12, 1), 799999)]), isEmpty);
    });

    test('80% posts once, with no amount in the title, a tap to the budget page, and the month in its key', () async {
      final r = await rig();
      final mem = r.notifier as MemoryNudgeNotifier;
      expect(await shown(r, noon, [spend('a', DateTime(2026, 12, 1), 800000)]), ['budget:2026-12:total:1000000:80']);
      final n = mem.shown.single;
      expect(n.title, '80% of your monthly budget used');
      expect(n.title, isNot(contains('₹')));
      expect(n.body, '₹2,000 left of ₹10,000 this month.', reason: 'no days: a held one would go stale');
      expect(n.route, 'money://budget');
      expect(n.lockScreen, NudgeKind.budget.lockScreen);
      expect(n.showDetails, isFalse, reason: 'amounts stay off the lock screen');

      // More spend, still under 100%: the same alert, not shown again.
      final again = await shown(r, noon.add(const Duration(hours: 2)), [
        spend('a', DateTime(2026, 12, 1), 800000),
        spend('b', DateTime(2026, 12, 3), 10000),
      ]);
      expect(again, isEmpty);
      expect(mem.shown, hasLength(1));
    });

    test('80% and 100% crossed at once: only 100% posts', () async {
      final r = await rig();
      final keys = await shown(r, noon, [spend('a', DateTime(2026, 12, 1), 1050000)]);
      expect(keys, ['budget:2026-12:total:1000000:100']);
      final n = (r.notifier as MemoryNudgeNotifier).shown.single;
      expect(n.title, 'Monthly budget used up');
      expect(n.body, '₹500 over ₹10,000 this month.');
    });

    test('a category budget alerts on its own, keyed by category', () async {
      final r = await rig();
      final keys = await shown(r, noon, [spend('f', DateTime(2026, 12, 2), 170000, category: 'food')]);
      expect(keys, ['budget:2026-12:cat:food:200000:80']);
      expect((r.notifier as MemoryNudgeNotifier).shown.single.title, '80% of your Food budget used');
    });

    test('a new month starts again: the same threshold alerts again', () async {
      final r = await rig();
      expect(await shown(r, noon, [spend('a', DateTime(2026, 12, 1), 900000)]), ['budget:2026-12:total:1000000:80']);
      final jan = [spend('a', DateTime(2026, 12, 1), 900000), spend('j', DateTime(2027, 1, 2), 850000)];
      expect(await shown(r, DateTime(2027, 1, 1, 12), jan.take(1).toList()), isEmpty, reason: 'nothing spent yet');
      expect(await shown(r, DateTime(2027, 1, 2, 12), jan), ['budget:2027-01:total:1000000:80']);
    });

    test('thresholds come from Prefs', () async {
      final r = await rig(thresholds: [50]);
      expect(await shown(r, noon, [spend('a', DateTime(2026, 12, 1), 500000)]), ['budget:2026-12:total:1000000:50']);
    });

    test('quiet hours hold it (not dropped)', () async {
      final r = await rig();
      final run = (await r.runner().run(
        const InsightsEntry(),
        await r.at(DateTime(2026, 12, 3, 23), payments: [spend('a', DateTime(2026, 12, 1), 800000)]),
      ))!;
      expect(run.outcomes, {'budget:2026-12:total:1000000:80': NudgeOutcome.deferred});
    });

    test('never backwards: after 100%, spend moved out of a category budget posts no 80%', () async {
      final r = await rig();
      final mem = r.notifier as MemoryNudgeNotifier;
      final food = [
        spend('f1', DateTime(2026, 12, 1), 150000, category: 'food'),
        spend('f2', DateTime(2026, 12, 2), 60000, category: 'food'),
      ];
      expect(await shown(r, noon, food), ['budget:2026-12:cat:food:200000:100']);
      // f2 recategorised: food is at 75%, then back over 80% with a new payment.
      final moved = [food[0], spend('f2', DateTime(2026, 12, 2), 60000)];
      expect(await shown(r, noon.add(const Duration(hours: 1)), moved), isEmpty);
      final more = [...moved, spend('f3', DateTime(2026, 12, 3), 20000, category: 'food')];
      final run = (await r.runner().run(const InsightsEntry(), await r.at(noon.add(const Duration(hours: 2)), payments: more)))!;
      expect(run.outcomes['budget:2026-12:cat:food:200000:80'], NudgeOutcome.duplicate);
      expect(mem.shown.single.title, 'Food budget used up', reason: 'the 100% one stays on screen');
    });

    test('a raised limit re-arms: 80% of the new limit alerts, then never 80% again for it', () async {
      final r = await rig();
      final ps = [spend('a', DateTime(2026, 12, 1), 1050000)];
      expect(await shown(r, noon, ps), ['budget:2026-12:total:1000000:100']);
      await r.prefs.setBudget(null, 1200000);
      expect(await shown(r, noon.add(const Duration(hours: 1)), ps), ['budget:2026-12:total:1200000:80']);
      final mem = r.notifier as MemoryNudgeNotifier;
      expect(mem.shown.last.title, '80% of your monthly budget used');
      expect(mem.shown.last.body, '₹1,500 left of ₹12,000 this month.');
      final more = [...ps, spend('b', DateTime(2026, 12, 3), 200000)];
      expect(await shown(r, noon.add(const Duration(hours: 2)), more), ['budget:2026-12:total:1200000:100']);
    });

    test('80% held in quiet hours, then 100% held too: the flush shows only 100%', () async {
      final r = await rig();
      final night = DateTime(2026, 12, 3, 23);
      await r.runner().run(const InsightsEntry(), await r.at(night, payments: [spend('a', DateTime(2026, 12, 1), 850000)]));
      await r.runner().run(
        const InsightsEntry(),
        await r.at(night.add(const Duration(minutes: 30)), payments: [
          spend('a', DateTime(2026, 12, 1), 850000),
          spend('b', DateTime(2026, 12, 3, 23), 200000),
        ]),
      );
      final mem = r.notifier as MemoryNudgeNotifier;
      expect(mem.shown, isEmpty);
      r.clock = DateTime(2026, 12, 4, 8, 5);
      expect(await r.center().flush(), 1);
      expect(mem.shown.single.title, 'Monthly budget used up');
    });

    test('stateless after a cut: a death between the save and the post still posts on resume', () async {
      final store = _DyingStore();
      final prefs = Prefs(store);
      await prefs.setBudget(null, 1000000);
      final log = JobLog(store);
      final notifier = MemoryNudgeNotifier();
      var clock = noon;
      JobRunner runner() => JobRunner(
        log: log,
        nudges: NudgeCenter(prefs: prefs, store: store, notifier: notifier, now: () => clock),
      );
      final ps = [spend('a', DateTime(2026, 12, 1), 850000)];
      Future<JobContext> at(DateTime now) async {
        clock = now;
        return JobContext(now: now, prefs: await prefs.readAll(), payments: ps, insights: await log.insights());
      }

      store.dieOnNudge = true;
      await expectLater(runner().run(const InsightsEntry(), await at(noon)), throwsStateError);
      expect(notifier.shown, isEmpty);
      store.dieOnNudge = false;
      await runner().run(const InsightsEntry(), await at(noon.add(const Duration(minutes: 1))));
      expect(notifier.shown.single.tag, 'budget:2026-12:total');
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

/// Budget-like, as T8 will be: an alert from the absolute state (this
/// month's spend over 80% of a ₹5,000 limit), keyed by the month.
final class _BudgetLike extends JobEntry<int> {
  const _BudgetLike();

  @override
  JobKind get kind => JobKind.insights;

  @override
  String periodOf(JobContext c) => InsightsEntry.fingerprint(c);

  @override
  JobStep<int> run(JobContext c, int? saved) {
    final spent = c.payments.fold(0, (t, p) => t + p.amountMinor);
    return JobStep(
      spent,
      nudges: [
        if (spent * 100 >= 500000 * 80)
          Nudge(
            kind: NudgeKind.budget,
            title: 'Over 80% of the month',
            body: 'Synthetic budget',
            dedupeKey: 'budget:${c.now.year}-${c.now.month}:total:80',
            createdAt: c.now,
          ),
      ],
    );
  }

  @override
  Object? encode(int state) => state;

  @override
  int? decode(Object? json) => json is int ? json : null;
}

/// A store whose nudge-log writes fail while [dieOnNudge]: the process
/// "dies" after the job saved its state and before any nudge is recorded.
class _DyingStore extends MemoryKeyValueStore {
  var dieOnNudge = false;

  @override
  Future<bool> update(String key, String? expected, String json) async {
    if (dieOnNudge && key.startsWith('nudge:')) throw StateError('process died');
    return super.update(key, expected, json);
  }
}
