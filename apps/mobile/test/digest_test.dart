// All payments, payees and amounts in this file are synthetic.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/budgets.dart' show rupees;
import 'package:money_app/app/digest.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/entries.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/routes.dart';

Payment spend(String id, DateTime at, int minor, {String category = 'food', String? payee}) => Payment(
  id: id,
  at: at,
  amountMinor: minor,
  flow: MoneyFlow.spend,
  category: category,
  payeeKey: payee?.toLowerCase(),
  payee: payee,
);

Payment income(String id, DateTime at, int minor) =>
    Payment(id: id, at: at, amountMinor: minor, flow: MoneyFlow.income, category: 'income');

void main() {
  const daily = DigestSchedule();
  const weekly = DigestSchedule(cadence: DigestCadence.weekly);
  // 3 Dec 2026 is a Thursday; 6 Dec a Sunday.
  final at = DateTime(2026, 12, 3, 21);
  final now = DateTime(2026, 12, 3, 21, 0, 30);
  final today = [
    spend('a', DateTime(2026, 12, 3, 9), 50050, payee: 'Tea Stall'),
    spend('b', DateTime(2026, 12, 3, 13), 30000, payee: 'Lunch Place'),
    spend('c', DateTime(2026, 12, 3, 18), 43999, category: 'transport', payee: 'Cab Co'),
    income('i', DateTime(2026, 12, 3, 10), 900000),
    // After the digest's time: not in tonight's figures.
    spend('late', DateTime(2026, 12, 3, 22), 70000),
  ];

  Nudge? digest(
    List<Payment> ps, {
    DigestSchedule schedule = daily,
    DateTime? at_,
    DateTime? now_,
    List<MonthlyBudget> budgets = const [],
    int toReview = 0,
    DateTime? trackedFrom,
    QuietHours quiet = const QuietHours(),
  }) => digestNudge(
    schedule: schedule,
    at: at_ ?? at,
    now: now_ ?? now,
    payments: ps,
    budgets: budgets,
    toReview: toReview,
    trackedFrom: trackedFrom ?? DateTime(2026, 11),
    quiet: quiet,
  );

  group('daily digest', () {
    test("today's spend in whole rupees, the count, the top category; a tap opens that day's spending", () {
      final n = digest(today)!;
      expect(n.kind, NudgeKind.digest);
      expect(n.title, 'Today: ₹1,240 spent · 3 payments');
      expect(n.body, 'Most on Food: ₹800');
      expect(n.dedupeKey, 'digest:day:2026-12-03');
      expect(n.tag, 'digest');
      expect(n.route, ActivityRoute(day: DateTime(2026, 12, 3), filter: ActivityFilter.spent.name));
      expect(n.route!.toUri().toString(), 'money://activity?day=2026-12-03&filter=spent');
      expect(n.createdAt, now);
    });

    test('the lock screen line names no amount or payee', () {
      expect(NudgeKind.digest.lockScreen, 'Your spending summary');
      expect(NudgeKind.digest.lockScreen, isNot(matches(RegExp(r'[0-9₹]'))));
    });

    test('one payment: its payee and category', () {
      final n = digest([spend('a', DateTime(2026, 12, 3, 9), 50050, payee: 'Tea Stall')])!;
      expect(n.title, 'Today: ₹500 spent · 1 payment');
      expect(n.body, 'Tea Stall · Food');
    });

    test("the monthly budget's pace, as the Overview shows it (whole rupees that add up)", () {
      final ps = [...today, spend('d1', DateTime(2026, 12, 1, 12), 200000, category: 'shopping')];
      final budgets = [const MonthlyBudget(limitMinor: 1000000), const MonthlyBudget(category: 'food', limitMinor: 100)];
      final n = digest(ps, budgets: budgets)!;
      // Spent ₹3,240 (324049 paise, the 22:00 payment is later this month too: ₹3,940),
      // so the budget is the Overview's: the whole month so far.
      final shown = monthlyBudgets(monthToDate(ps, now: now), budgets, now: now).first.state.shown;
      expect((shown.spentMinor, shown.leftMinor, shown.daysLeft), (394000, 606000, 29));
      expect(n.body, 'Most on Food: ₹800\n₹6,060 left this month · ₹208/day');
      expect(606000 ~/ 29 ~/ 100, 208);

      final over = digest(ps, budgets: [const MonthlyBudget(limitMinor: 300000)])!;
      expect(over.body.split('\n').last, "₹940 over this month's budget");

      // Less than a rupee over reads ₹0 left (BudgetState.shown), never "₹0 over".
      final edge = digest(ps, budgets: [const MonthlyBudget(limitMinor: 394000)])!;
      expect(edge.body.split('\n').last, '₹0 left this month');
    });

    test('items waiting in Review', () {
      expect(digest(today, toReview: 2)!.body, 'Most on Food: ₹800\n2 to review');
      final none = digest(const [], toReview: 1)!;
      expect((none.title, none.body), ('Nothing spent today', '1 to review'));
      expect(none.route, const ReviewRoute(), reason: 'nothing spent: the tap opens Review, not an empty day');
    });

    test('quiet: nothing spent and nothing to review sends nothing (income alone is not spend)', () {
      expect(digest(const []), isNull);
      expect(digest([income('i', DateTime(2026, 12, 3, 10), 900000)]), isNull);
      expect(digest([spend('y', DateTime(2026, 12, 2, 10), 5000)]), isNull, reason: "yesterday's spend");
    });

    test('made late, or held by quiet hours: named for when it shows', () {
      final late = digest(today, now_: DateTime(2026, 12, 4, 1))!;
      expect(late.title, 'Yesterday: ₹1,940 spent · 4 payments', reason: 'the whole day, 22:00 included; shows at 08:00');
      expect(late.dedupeKey, 'digest:day:2026-12-03', reason: 'the occurrence it is for');
      final held = digest(
        today,
        at_: DateTime(2026, 12, 3, 23),
        now_: DateTime(2026, 12, 3, 23),
        quiet: const QuietHours(startMinute: 22 * 60 + 30, endMinute: 8 * 60),
      )!;
      expect(held.title, startsWith('Yesterday: '));
      final notHeld = digest(today, now_: DateTime(2026, 12, 4, 1), quiet: const QuietHours(on: false))!;
      expect(notHeld.title, startsWith('Yesterday: '));
      expect(digest(today, now_: DateTime(2026, 12, 5, 9))!.title, startsWith('Thu 3 Dec: '), reason: 'older: its date');
    });

    test('a morning time sums up the previous day (keyed by its own date, opening that day)', () {
      const morning = DigestSchedule(minute: 8 * 60);
      final n = digest(
        [...today, spend('m', DateTime(2026, 12, 4, 7), 99900)],
        schedule: morning,
        at_: DateTime(2026, 12, 4, 8),
        now_: DateTime(2026, 12, 4, 8),
      )!;
      expect(n.title, 'Yesterday: ₹1,940 spent · 4 payments', reason: "the 3rd's whole day; the 4th's 07:00 is tomorrow's");
      expect(n.dedupeKey, 'digest:day:2026-12-04');
      expect(n.route, ActivityRoute(day: DateTime(2026, 12, 3), filter: ActivityFilter.spent.name));
      expect(digestSumsUpPreviousDay(const DigestSchedule(minute: 11 * 60 + 59)), isTrue);
      expect(digestSumsUpPreviousDay(const DigestSchedule(minute: 12 * 60)), isFalse);
      final week = digestPeriodOf(const DigestSchedule(cadence: DigestCadence.weekly, minute: 9 * 60, weekday: DateTime.monday), DateTime(2026, 12, 7, 9));
      expect((week.start, lastDayOf(week)), (DateTime(2026, 11, 30), DateTime(2026, 12, 6)), reason: 'Monday morning: last Mon–Sun');
    });

    test("a summary of a day in last month gives that month's budget, not the new one's", () {
      final ps = [spend('a', DateTime(2026, 11, 30, 12), 120050), spend('b', DateTime(2026, 11, 2), 500000)];
      final n = digest(
        ps,
        schedule: const DigestSchedule(minute: 8 * 60),
        at_: DateTime(2026, 12, 1, 8),
        now_: DateTime(2026, 12, 1, 8),
        budgets: [const MonthlyBudget(limitMinor: 1000000)],
      )!;
      expect(n.body.split('\n').last, "₹3,800 left in November's budget");
      final over = digest(
        ps,
        schedule: const DigestSchedule(minute: 8 * 60),
        at_: DateTime(2026, 12, 1, 8),
        now_: DateTime(2026, 12, 1, 8),
        budgets: [const MonthlyBudget(limitMinor: 500000)],
      )!;
      expect(over.body.split('\n').last, "₹1,200 over November's budget");
    });

    test('property: the title figure is insights\' day spend up to now, floored to the rupee', () {
      final rnd = Random(9);
      for (var i = 0; i < 300; i++) {
        final ps = [
          for (var j = 0; j < 1 + rnd.nextInt(6); j++)
            spend('p$i-$j', DateTime(2026, 12, 2 + rnd.nextInt(2), rnd.nextInt(24), rnd.nextInt(60)), 1 + rnd.nextInt(900000)),
        ];
        final q = evaluate(SpendQuery(period: Period.custom(DateTime(2026, 12, 3), now)), ps).all;
        final n = digest(ps);
        if (q.count == 0) {
          expect(n, isNull);
        } else {
          expect(n!.title, startsWith('Today: ${rupees(q.totalMinor ~/ 100 * 100)} spent · ${q.count} payment'));
        }
      }
    });
  });

  group('weekly digest', () {
    final sunday = DateTime(2026, 12, 6, 21);
    final week = [
      // Last week (Mon 23 – Sun 29 Nov), up to Sunday 21:00: ₹7,540.
      spend('l1', DateTime(2026, 11, 23, 10), 500000, category: 'shopping'),
      spend('l2', DateTime(2026, 11, 29, 20), 254099),
      spend('l3', DateTime(2026, 11, 29, 22), 999900),
      // This week: ₹8,450.
      spend('t1', DateTime(2026, 11, 30, 9), 320050),
      spend('t2', DateTime(2026, 12, 2, 13), 190000, category: 'shopping'),
      spend('t3', DateTime(2026, 12, 5, 19), 150000, category: 'transport'),
      spend('t4', DateTime(2026, 12, 6, 12), 185000),
    ];

    test('this week vs last week like for like, the top two categories; a tap opens the week', () {
      final n = digest(week, schedule: weekly, at_: sunday, now_: sunday)!;
      expect(n.title, 'This week: ₹8,450 spent · 4 payments');
      expect(n.body, '₹910 more than last week (₹7,540)\nMost on Food ₹5,050 · Shopping ₹1,900');
      expect(n.dedupeKey, 'digest:week:2026-12-06');
      expect(
        n.route,
        ActivityRoute.range(DateTime(2026, 11, 30), DateTime(2026, 12, 6), filter: ActivityFilter.spent.name),
      );
      expect(n.route!.toUri().toString(), 'money://activity?from=2026-11-30&to=2026-12-06&filter=spent');
    });

    test('last week not tracked from its start: no comparison', () {
      final n = digest(week, schedule: weekly, at_: sunday, now_: sunday, trackedFrom: DateTime(2026, 11, 25))!;
      expect(n.body, 'Most on Food ₹5,050 · Shopping ₹1,900');
    });

    test('another weekday: the seven days ending on it', () {
      const wednesday = DigestSchedule(cadence: DigestCadence.weekly, weekday: DateTime.wednesday);
      final p = digestPeriodOf(wednesday, DateTime(2026, 12, 2, 21));
      expect((p.start, lastDayOf(p)), (DateTime(2026, 11, 26), DateTime(2026, 12, 2)));
      expect(digestPeriodOf(weekly, sunday).start, DateTime(2026, 11, 30));
    });

    test('made late: it names its days', () {
      final n = digest(week, schedule: weekly, at_: sunday, now_: DateTime(2026, 12, 7, 1))!;
      expect(n.title, startsWith('30 Nov – 6 Dec: '));
    });
  });

  group('the digest job', () {
    late MemoryKeyValueStore kv;
    late Prefs prefs;
    late MemoryNudgeNotifier shown;
    late DateTime clock;
    late JobLog log;
    NudgeCenter center() => NudgeCenter(prefs: prefs, store: kv, notifier: shown, now: () => clock);
    Future<JobRun?> runAt(DateTime t, List<Payment> ps, {int toReview = 0}) async {
      clock = t;
      return JobRunner(log: log, nudges: center()).run(
        const DigestEntry(),
        JobContext(now: t, prefs: await prefs.readAll(), payments: ps, toReview: toReview, trackedFrom: DateTime(2026, 11)),
      );
    }

    setUp(() {
      kv = MemoryKeyValueStore();
      prefs = Prefs(kv);
      shown = MemoryNudgeNotifier();
      log = JobLog(kv);
    });

    test('posts once per period, through NudgeCenter, redacted on the lock screen', () async {
      final ps = [...today, spend('n', DateTime(2026, 12, 4, 10), 12300)];
      final run = await runAt(now, ps);
      expect((run!.period, run.finished), ('2026-12-03', true));
      expect(run.state, {'posted': 'digest:day:2026-12-03'});
      await runAt(DateTime(2026, 12, 3, 22), ps);
      expect(shown.shown, hasLength(1));
      final n = shown.shown.single;
      expect((n.kind, n.lockScreen, n.showDetails), (NudgeKind.digest, 'Your spending summary', false));
      expect(n.route, 'money://activity?day=2026-12-03&filter=spent');

      await runAt(DateTime(2026, 12, 4, 21, 1), ps);
      expect([for (final s in shown.shown) s.title], ['Today: ₹1,240 spent · 3 payments', 'Today: ₹123 spent · 1 payment']);
    });

    test('a quiet day posts nothing and is done', () async {
      final run = await runAt(now, const []);
      expect(run!.finished, isTrue);
      expect(run.state, {'posted': null});
      expect(shown.shown, isEmpty);
    });

    test('missed days are not back-filled: a phone off for days posts only the latest, and not too late', () async {
      // Quiet hours off: 01:00 would hold it (another test).
      await prefs.write(Prefs.quietHours, const QuietHours(on: false));
      final ps = [
        for (var d = 1; d <= 4; d++) spend('d$d', DateTime(2026, 12, d, 12), 10000 * d),
      ];
      await runAt(DateTime(2026, 12, 1, 21), ps);
      // Off from the 1st's evening to the 4th at 01:00: the 3rd's digest only.
      final run = await runAt(DateTime(2026, 12, 4, 1), ps);
      expect(run!.period, '2026-12-03');
      expect([for (final s in shown.shown) s.title], ['Today: ₹100 spent · 1 payment', 'Yesterday: ₹300 spent · 1 payment']);
      // Back at 04:00 the next night (more than six hours late): nothing.
      expect(await runAt(DateTime(2026, 12, 5, 4), ps), isNull);
      expect(shown.shown, hasLength(2));
    });

    test('held by quiet hours: shown when they end that morning, dropped when stale by then', () async {
      await prefs.write(Prefs.quietHours, const QuietHours(startMinute: 20 * 60, endMinute: 8 * 60));
      final run = await runAt(now, today);
      expect(run!.outcomes, {'digest:day:2026-12-03': NudgeOutcome.deferred});
      expect(shown.shown, isEmpty);
      clock = DateTime(2026, 12, 4, 8);
      expect(await center().flush(), 1, reason: 'eleven hours later: still worth reading');
      expect(shown.shown.single.title, 'Yesterday: ₹1,240 spent · 3 payments', reason: 'named: it shows the next day');

      // The next evening's digest held, and the phone asleep past the next morning.
      final next = [spend('n', DateTime(2026, 12, 4, 10), 12300)];
      await runAt(DateTime(2026, 12, 4, 21), next);
      clock = DateTime(2026, 12, 5, 9, 30);
      expect(await center().flush(), 0, reason: 'more than 12 hours old: stale, dropped');
      expect(shown.shown, hasLength(1));
    });

    test('weekly: keyed by its occurrence, on its day only', () async {
      await prefs.write(Prefs.digest, weekly);
      expect(await runAt(now, today), isNull, reason: 'Thursday');
      final run = await runAt(DateTime(2026, 12, 6, 21), today);
      expect(run!.state, {'posted': 'digest:week:2026-12-06'});
      expect(shown.shown.single.route, 'money://activity?from=2026-11-30&to=2026-12-06&filter=spent');
      await runAt(DateTime(2026, 12, 6, 22), today);
      expect(shown.shown, hasLength(1), reason: 'the same occurrence never twice');
    });

    test('the weekly day moved within a week: both summaries come (overlap, never a gap)', () async {
      await prefs.write(Prefs.quietHours, const QuietHours(on: false));
      await prefs.write(Prefs.digest, const DigestSchedule(cadence: DigestCadence.weekly, weekday: DateTime.wednesday));
      final ps = [spend('w', DateTime(2026, 12, 1, 12), 10000), spend('s', DateTime(2026, 12, 5, 12), 20000)];
      await runAt(DateTime(2026, 12, 2, 21), ps);
      await prefs.write(Prefs.digest, weekly);
      final run = await runAt(DateTime(2026, 12, 6, 21), ps);
      expect(run!.outcomes, {'digest:week:2026-12-06': NudgeOutcome.shown});
      expect([for (final n in shown.shown) n.title], ['This week: ₹100 spent · 1 payment', 'This week: ₹300 spent · 2 payments']);
    });

    test('held every night (23:00 inside quiet hours): each one shows at 08:00, none rate-limited', () async {
      await prefs.write(Prefs.digest, const DigestSchedule(minute: 23 * 60));
      final ps = [for (var d = 1; d <= 4; d++) spend('d$d', DateTime(2026, 12, d, 12), 10000 * d)];
      for (var d = 1; d <= 4; d++) {
        final run = await runAt(DateTime(2026, 12, d, 23), ps);
        expect(run!.outcomes.values.single, NudgeOutcome.deferred, reason: 'night $d');
        clock = DateTime(2026, 12, d + 1, 8);
        expect(await center().flush(), 1, reason: 'morning ${d + 1}');
      }
      expect([for (final n in shown.shown) n.title], [
        for (var d = 1; d <= 4; d++) 'Yesterday: ₹${d * 100} spent · 1 payment',
      ]);
    });

    test('one held late (22:40, shown at 08:00) does not stop that evening\'s on-time summary', () async {
      await prefs.write(Prefs.digest, const DigestSchedule(minute: 22 * 60));
      final ps = [spend('a', DateTime(2026, 12, 3, 12), 10000), spend('b', DateTime(2026, 12, 4, 12), 20000)];
      await runAt(DateTime(2026, 12, 3, 22, 40), ps);
      clock = DateTime(2026, 12, 4, 8);
      expect(await center().flush(), 1);
      final next = await runAt(DateTime(2026, 12, 4, 22), ps);
      expect(next!.outcomes, {'digest:day:2026-12-04': NudgeOutcome.shown});
      expect(shown.shown, hasLength(2));
    });

    test("a pre-T9 run's saved state still reads: its period is not run again", () async {
      await log.save(
        JobRun(
          kind: JobKind.digest,
          period: '2026-12-03',
          startedAt: now,
          finishedAt: now,
          state: const <String, Object?>{},
        ),
      );
      expect((await runAt(DateTime(2026, 12, 3, 21, 5), today))!.state, const <String, Object?>{});
      expect(shown.shown, isEmpty);
    });
  });
}
