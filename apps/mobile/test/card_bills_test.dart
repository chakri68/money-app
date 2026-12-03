// Card bills (T11). Every bill, card and payment here is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/card_bills.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/entries.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_actions.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/subscriptions.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/route_focus.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/overview/bill_sheet.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/preview/sample_snapshot.dart';
import 'package:money_app/preview/sample_source.dart';

BillSeen seen(String card, int total, DateTime due, DateTime at, {int? min, String id = 'm', String? issuer = 'Acme'}) =>
    BillSeen(messageId: id, card: card, totalMinor: total, minimumMinor: min, dueOn: due, at: at, issuer: issuer);

Payment paid(String id, DateTime at, int amount, {String card = '2391', String? account}) =>
    Payment(id: id, at: at, amountMinor: amount, flow: MoneyFlow.transfer, category: 'bills', account: account, paysCard: card);

class _Marks implements CardBillActions {
  final calls = <(String, DateTime, bool)>[];
  @override
  Future<void> setBillPaid(String card, DateTime dueOn, {required bool paid}) async => calls.add((card, dueOn, paid));
}

void main() {
  final due = DateTime(2026, 12, 15);
  final came = DateTime(2026, 11, 21, 10);

  group('cardBillsOf', () {
    test('one bill per card and due date; the first message starts its cycle; payments counted once', () {
      final bills = cardBillsOf(
        [
          seen('2391', 1234000, due, came, min: 62000, id: 'statement'),
          seen('2391', 1234000, due, DateTime(2026, 12, 12, 9), min: 62000, id: 'reminder'),
          seen('2391', 900000, DateTime(2027, 1, 15), DateTime(2026, 12, 21, 10), id: 'next'),
          seen('9876', 500000, DateTime(2026, 12, 20), DateTime(2026, 11, 28), issuer: null, id: 'other'),
        ],
        [
          paid('bank', DateTime(2026, 12, 10, 12), 1234000, account: 'Bank ••1111'),
          paid('card', DateTime(2026, 12, 11, 9), 1234000, account: 'Card ••2391'),
          paid('later', DateTime(2026, 12, 22), 100000, account: 'Bank ••1111'),
        ],
        marks: {'9876:2026-12-20': DateTime(2026, 12, 1)},
      );
      expect([for (final b in bills) b.key], ['2391:2027-01-15', '9876:2026-12-20', '2391:2026-12-15']);
      final dec = bills.last;
      expect(dec.messageIds, ['statement', 'reminder']);
      expect(dec.from, came);
      expect(dec.status.paidMinor, 1234000, reason: 'the bank debit and the card credit are one payment');
      expect(dec.status.state, BillState.paid);
      expect(dec.settled, isTrue);
      expect(dec.latest, isFalse, reason: 'the card\'s next bill came');
      expect(dec.title, 'Acme card ••2391');
      final jan = bills.first;
      expect(jan.status.paidMinor, 100000, reason: 'paid after the next bill came: counts for that one');
      expect(jan.settled, isFalse);
      expect(jan.leftMinor, 800000);
      final other = bills[1];
      expect(other.title, 'Card ••9876');
      expect(other.markedPaid, isTrue);
      expect(other.settled, isTrue);
      expect(other.status.paidMinor, 0);
    });

    test('a reminder after a part payment restarts the cycle with what is left (T11 review M10)', () {
      final bills = cardBillsOf(
        [
          seen('2391', 1234000, due, came, min: 62000, id: 'statement'),
          seen('2391', 1234000, due, DateTime(2026, 11, 28), min: 62000, id: 'same'),
          seen('2391', 734000, due, DateTime(2026, 12, 8), min: 62000, id: 'left'),
        ],
        [
          paid('part', DateTime(2026, 12, 5), 500000, account: 'Bank ••1111'),
          paid('rest', DateTime(2026, 12, 10), 734000, account: 'Bank ••1111'),
        ],
      );
      final b = bills.single;
      expect(b.from, DateTime(2026, 12, 8));
      expect((b.totalMinor, b.status.paidMinor, b.status.state), (734000, 734000, BillState.paid));
      // A repeated reminder does not restart it.
      final same = cardBillsOf(
        [seen('2391', 1234000, due, came, id: 'a'), seen('2391', 1234000, due, DateTime(2026, 12, 12), id: 'b')],
        [paid('all', DateTime(2026, 12, 10), 1234000, account: 'Bank ••1111')],
      ).single;
      expect((same.from, same.settled), (came, true));
    });

    test('statement, full payment, then an "ignore if paid" reminder without a minimum: still paid (T11 re-review R1)', () {
      final b = cardBillsOf(
        [
          seen('2391', 1234000, due, came, min: 62000, id: 'statement'),
          seen('2391', 1234000, due, DateTime(2026, 12, 12, 9), id: 'reminder'),
        ],
        [paid('all', DateTime(2026, 12, 10), 1234000, account: 'Bank ••1111')],
      ).single;
      expect((b.from, b.status.state, b.settled), (came, BillState.paid, true));
      expect(b.minimumMinor, 62000, reason: 'the statement\'s minimum is kept');
      // A higher total is a new statement: the cycle restarts.
      final higher = cardBillsOf(
        [seen('2391', 1234000, due, came, id: 'a'), seen('2391', 1500000, due, DateTime(2026, 12, 12, 9), id: 'b')],
        [paid('all', DateTime(2026, 12, 10), 1234000, account: 'Bank ••1111')],
      ).single;
      expect((higher.from, higher.settled), (DateTime(2026, 12, 12, 9), false));
    });

    test('reminders of bills that are gone (the model later disagreed) are taken back', () {
      final now = DateTime(2026, 12, 14, 12);
      final live = cardBillsOf([seen('1111', 1000, due, came)], const []);
      expect(
        vanishedBillTags(['bill:1111:2026-12-15', 'bill:2391:2026-12-15', 'bill:2391:2026-12-15:day', 'bill:9999:2026-11-01', 'ask:x'],
            live, now),
        ['bill:2391:2026-12-15'],
      );
    });

    test('a hand-marked bill stays under Upcoming until its due date; a paid one leaves (T11 review I2)', () {
      final b = cardBillsOf([seen('2391', 1000, due, came)], const [], marks: {'2391:2026-12-15': came});
      expect(upcomingBills(b, DateTime(2026, 12, 15, 20)), hasLength(1));
      expect(upcomingBills(b, DateTime(2026, 12, 16, 8)), isEmpty);
      expect(UpcomingCharge.bill(b.single).via, 'Marked paid');
    });

    test('Upcoming: each card\'s newest unpaid bill, overdue up to 30 days, soonest first', () {
      final bills = cardBillsOf([
        seen('1111', 1000, DateTime(2026, 12, 20), came, id: 'a'),
        seen('2222', 1000, DateTime(2026, 12, 2), came, id: 'b'),
        seen('3333', 1000, DateTime(2026, 10, 30), DateTime(2026, 10, 5), id: 'c'),
        seen('4444', 1000, DateTime(2026, 12, 25), came, id: 'd'),
      ], [paid('x', DateTime(2026, 12, 1), 1000, card: '4444')]);
      final now = DateTime(2026, 12, 5, 9);
      expect([for (final b in upcomingBills(bills, now)) b.card], ['2222', '1111']);
    });

    test('tags round-trip; an unreadable tag is no bill', () {
      expect(billTagOf('2391', due), 'bill:2391:2026-12-15');
      expect(billOfTag('bill:2391:2026-12-15'), ('2391', due));
      expect(billOfTag('bill:2391:2026-02-30'), isNull);
      expect(billOfTag('ask:swiggy'), isNull);
      expect(shortIssuer('HDFC Bank'), 'HDFC');
      expect(shortIssuer('SBI Card'), 'SBI');
      expect(shortIssuer(null), isNull);
    });
  });

  group('reminders', () {
    CardBillView bill({int paidMinor = 0, BillState state = BillState.due, DateTime? marked, bool latest = true}) =>
        CardBillView(
          card: '2391',
          issuer: 'Acme',
          totalMinor: 1234000,
          minimumMinor: 62000,
          dueOn: due,
          from: came,
          status: BillStatus(paidMinor: paidMinor, paymentIds: const [], state: state),
          markedPaidAt: marked,
          latest: latest,
        );

    test('three days before, with a Paid button, opening the bill; nothing four days before', () {
      final ns = billNudges([bill()], morning: DateTime(2026, 12, 12, 9), now: DateTime(2026, 12, 12, 9));
      final n = ns.single;
      expect(n.kind, NudgeKind.billDue);
      expect(n.title, 'Card bill ₹12,340 due in 3 days');
      expect(n.body, 'Acme card ••2391 · due 15 Dec · minimum ₹620');
      expect(n.dedupeKey, 'bill:2391:2026-12-15');
      expect(n.tag, 'bill:2391:2026-12-15');
      expect(n.actions, [NudgeAction('paid', 'Paid')]);
      expect(n.route, BillRoute('2391', due));
      expect(n.route!.toUri().toString(), 'money://bill/2391?due=2026-12-15');
      expect(billNudges([bill()], morning: DateTime(2026, 12, 11, 9), now: DateTime(2026, 12, 11, 9)), isEmpty);
    });

    test('a second one on the due day if unpaid; none once paid, partly paid or marked', () {
      final day = billNudges([bill()], morning: DateTime(2026, 12, 15, 9), now: DateTime(2026, 12, 15, 9)).single;
      expect(day.title, 'Card bill ₹12,340 due today');
      expect(day.dedupeKey, 'bill:2391:2026-12-15:day');
      expect(day.tag, 'bill:2391:2026-12-15', reason: 'replaces the first on screen');
      expect(day.priority, NudgePriority.high);
      final partial = billNudges([bill(paidMinor: 50000)], morning: DateTime(2026, 12, 14, 9), now: DateTime(2026, 12, 14, 9));
      expect(partial.single.title, 'Card bill ₹11,840 due tomorrow');
      expect(partial.single.body, 'Acme card ••2391 · due 15 Dec · ₹500 paid');
      final morning = DateTime(2026, 12, 13, 9);
      for (final b in [
        bill(paidMinor: 1234000, state: BillState.paid),
        bill(paidMinor: 62000, state: BillState.partlyPaid),
        bill(marked: DateTime(2026, 12, 10)),
        bill(latest: false),
      ]) {
        expect(billNudges([b], morning: morning, now: morning), isEmpty);
      }
      expect(billNudges([bill()], morning: DateTime(2026, 12, 16, 9), now: DateTime(2026, 12, 16, 9)), isEmpty);
    });

    test('settled bills near their due date have their reminders taken back', () {
      final now = DateTime(2026, 12, 13, 12);
      expect(settledBillTags([bill(paidMinor: 1234000, state: BillState.paid)], now), ['bill:2391:2026-12-15']);
      expect(settledBillTags([bill(marked: now)], now), ['bill:2391:2026-12-15']);
      expect(settledBillTags([bill()], now), isEmpty);
      expect(settledBillTags([bill(paidMinor: 1234000, state: BillState.paid)], DateTime(2027, 1, 30)), isEmpty);
    });

    group('the reminders job', () {
      late MemoryKeyValueStore kv;
      late Prefs prefs;
      late MemoryNudgeNotifier notifier;
      late DateTime clock;
      setUp(() {
        kv = MemoryKeyValueStore();
        prefs = Prefs(kv);
        notifier = MemoryNudgeNotifier();
      });
      NudgeCenter center() => NudgeCenter(prefs: prefs, store: kv, notifier: notifier, now: () => clock);
      Future<JobRun?> run(DateTime now, List<CardBillView> bills) async {
        clock = now;
        return JobRunner(log: JobLog(kv), nudges: center()).run(
          const RemindersEntry(),
          JobContext(now: now, prefs: await prefs.readAll(), cardBills: bills),
        );
      }

      test('posts once per bill, redacted on the lock screen; again on the due day; Paid marks it', () async {
        await run(DateTime(2026, 12, 12, 9), [bill()]);
        expect(notifier.shown.single.title, 'Card bill ₹12,340 due in 3 days');
        expect(notifier.shown.single.lockScreen, 'Card bill due');
        expect(notifier.shown.single.showDetails, isFalse);
        expect(notifier.shown.single.route, 'money://bill/2391?due=2026-12-15');
        // Retried the same morning; the next two mornings: told already.
        await run(DateTime(2026, 12, 12, 11), [bill()]);
        await run(DateTime(2026, 12, 13, 9), [bill()]);
        await run(DateTime(2026, 12, 14, 9), [bill()]);
        expect(notifier.shown, hasLength(1));
        await run(DateTime(2026, 12, 15, 9), [bill()]);
        expect(notifier.shown.map((n) => n.title), ['Card bill ₹12,340 due in 3 days', 'Card bill ₹12,340 due today']);
        expect(notifier.shown[0].id, notifier.shown[1].id, reason: 'one tag: the second replaces the first');

        // "Paid" on the notification: the job marks it and takes the nudge back.
        final marks = _Marks();
        final inbox = NudgeActionInbox(kv);
        await inbox.add(NudgeKind.billDue, 'bill:2391:2026-12-15', 'paid', clock);
        final applied = await applyNudgeActions(
          inbox,
          center: center(),
          handlers: {NudgeKind.billDue: BillPaidAnswers(marks)},
          now: clock,
        );
        expect(applied, 1);
        expect(marks.calls, [('2391', due, true)]);
        expect(notifier.cancelled, [notifier.shown.last.id]);
        expect((await inbox.pending()).taps, isEmpty);
      });

      test('the toggle (on by default) stops them', () async {
        expect((await prefs.readAll()).get(Prefs.nudgeOn(NudgeKind.billDue)), isTrue);
        expect(NudgeKind.billDue.live, isTrue);
        await prefs.write(Prefs.nudgeOn(NudgeKind.billDue), false);
        final r = await run(DateTime(2026, 12, 12, 9), [bill()]);
        expect(r!.outcomes.values, [NudgeOutcome.off]);
        expect(notifier.shown, isEmpty);
      });
    });
  });

  group('a bill payment is not spend', () {
    test('a transfer is neither spend nor income in insights', () {
      final t = Txn(
        id: 't',
        at: DateTime(2026, 12, 10),
        title: 'Card bill',
        amountMinor: 1234000,
        category: Category.bills,
        paysCard: '2391',
        transfer: true,
      );
      expect(paymentOf(t).flow, MoneyFlow.transfer);
      expect(paymentOf(t).paysCard, '2391');
      expect(monthToDate(paymentsOf([t]), now: DateTime(2026, 12, 20)).spentMinor, 0);
      expect(paymentOf(t.copyWith(category: Category.other)).flow, MoneyFlow.transfer, reason: 'copyWith keeps it');
    });

    test('the preview: the sample bill payment (₹8,450 out and back in) changes spend and income by ₹8,450 each', () {
      final s = sampleSnapshot();
      final nov = s.txns.where((t) => t.at.month == 11).toList();
      final now = DateTime(2026, 11, 24, 21);
      final withRule = monthToDate(paymentsOf(nov), now: now);
      final before = monthToDate(paymentsOf([for (final t in nov) t.transfer ? _counted(t) : t]), now: now);
      expect(before.spentMinor - withRule.spentMinor, sampleBillPaidMinor);
      expect(before.incomeMinor - withRule.incomeMinor, sampleBillPaidMinor);
      expect(sampleBillPaidMinor, 845000);
      // Its bills: ••2391 due, ••4492 paid by the payment (once).
      expect([for (final b in s.cardBills) (b.card, b.settled)], [('2391', false), ('4492', true)]);
      expect(s.cardBills.last.status.paidMinor, 845000);
    });
  });

  group('routes', () {
    test('money://bill/<card>?due= round-trips; bad ones are ignored; it opens over the Overview', () {
      final r = BillRoute('2391', DateTime(2026, 12, 15, 18));
      expect(r.toUri().toString(), 'money://bill/2391?due=2026-12-15');
      expect(AppRoute.parseString('money://bill/2391?due=2026-12-15'), r);
      for (final bad in ['money://bill/2391', 'money://bill/44?due=2026-12-15', 'money://bill/2391?due=2026-02-30', 'money://bill']) {
        expect(AppRoute.parseString(bad), isNull, reason: bad);
      }
      expect(tabOf(r), 0);
    });
  });

  group('screens', () {
    Future<void> pumpOverview(WidgetTester t, MoneySnapshot data, {void Function(CardBillView)? onBill}) async {
      t.view.physicalSize = const Size(412 * 2, 1600 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: OverviewPage(data: data, onBill: onBill)),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('Upcoming: the card bill with its due date; a tap opens it', (t) async {
      CardBillView? opened;
      await pumpOverview(t, sampleSnapshot(), onBill: (b) => opened = b);
      expect(find.text('Acme card ••2391'), findsOneWidget);
      expect(find.text('Due 27 Nov'), findsOneWidget);
      expect(find.text('In 3 days · Card bill'), findsOneWidget);
      expect(find.text('₹42,180'), findsOneWidget);
      expect(find.text('Acme card ••4492'), findsNothing, reason: 'paid: cleared');
      await t.tap(find.text('Acme card ••2391'));
      expect(opened?.card, '2391');
    });

    testWidgets('an overdue bill: "Was due"', (t) async {
      final s = sampleSnapshot();
      final late = MoneySnapshot(
        month: s.month,
        spentMinor: s.spentMinor,
        spentLastMonthMinor: s.spentLastMonthMinor,
        incomeMinor: s.incomeMinor,
        dailySpendMinor: s.dailySpendMinor,
        upcoming: const [],
        coverage: null,
        people: const [],
        txns: s.txns,
        review: const [],
        cardBills: s.cardBills,
        asOf: DateTime(2026, 11, 29, 9),
      );
      await pumpOverview(t, late);
      expect(find.text('Was due 27 Nov'), findsOneWidget);
      expect(find.text('2 days ago · Card bill'), findsOneWidget);
    });

    testWidgets('money://bill opens its sheet: Mark as paid, then Not paid yet (Undo)', (t) async {
      t.view.physicalSize = const Size(412 * 2, 1600 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final prefs = Prefs(MemoryKeyValueStore());
      final source = SampleMoneySource(SampleState.data, prefs);
      final money = MoneyModel(source);
      final links = StaticLinks();
      addTearDown(() {
        links.dispose();
        money.dispose();
        source.dispose();
        prefs.dispose();
      });
      final opener = RouteOpener(
        money: money,
        details: source,
        decisions: source,
        splits: source,
        entries: source,
        payees: source,
        bills: source,
        openSettings: (_, {section}) {},
        now: () => DateTime(2026, 11, 24, 21),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppShell(
            pages: (go) => [for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n))],
            links: links,
            onRoute: opener.call,
            initialTab: 1,
          ),
        ),
      );
      await t.pumpAndSettle();
      links.open(BillRoute('2391', DateTime(2026, 11, 27)));
      await t.pumpAndSettle();
      expect(find.byType(BillSheet), findsOneWidget);
      expect(find.text('Due 27 Nov · in 3 days'), findsOneWidget);
      expect(find.text('₹42,180'), findsNWidgets(2), reason: 'the hero figure and the total');
      expect(find.text('₹2,110'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('bill-mark')));
      await t.pumpAndSettle();
      expect(find.text('You marked it paid'), findsOneWidget);
      await money.refresh();
      expect(money.snapshot!.cardBills.first.markedPaid, isTrue);
      expect(
        upcomingOf(money.snapshot!).where((u) => u.bill != null).single.via,
        'Marked paid',
        reason: 'kept until due, so the mark can be undone',
      );
      await t.tap(find.byKey(const ValueKey('bill-unmark')));
      await t.pumpAndSettle();
      await money.refresh();
      expect(money.snapshot!.cardBills.first.markedPaid, isFalse);
      expect(find.byKey(const ValueKey('bill-mark')), findsOneWidget);
    });

    testWidgets('Activity: a bill payment is under neither Spent nor Received, shown neutral with ⇄ (T11 review M6)', (t) async {
      t.view.physicalSize = const Size(412 * 2, 2400 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final txns = [
        for (final x in sampleSnapshot().txns)
          if (x.at.day >= 18 && x.at.day <= 19 && x.at.month == 11) x,
      ];
      final focus = RouteFocus<ActivityRoute>();
      addTearDown(focus.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: TransactionsPage(txns: txns, now: DateTime(2026, 11, 24, 21), focus: focus)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Payment received'), findsOneWidget);
      expect(find.text('⇄ '), findsNWidgets(2));
      expect(find.text('+₹8,450.00'), findsNothing, reason: 'not shown as income');
      for (final f in [ActivityFilter.spent, ActivityFilter.received]) {
        focus.open(ActivityRoute(filter: f.name));
        await t.pumpAndSettle();
        expect(find.text('Payment received'), findsNothing, reason: f.name);
        expect(find.text('Acme Card ••4492'), findsNothing, reason: f.name);
      }
    });

    testWidgets('a bill paid by a payment: Paid, no button', (t) async {
      final paidBill = sampleSnapshot().cardBills.last;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: BillSheet(bill: paidBill, actions: _Marks(), now: DateTime(2026, 11, 24))),
        ),
      );
      expect(find.text('Paid'), findsWidgets);
      expect(find.byKey(const ValueKey('bill-mark')), findsNothing);
      expect(find.byKey(const ValueKey('bill-unmark')), findsNothing);
    });
  });
}

/// [t] counted as before T11: a debit spend, a credit income.
Txn _counted(Txn t) => Txn(
  id: t.id,
  at: t.at,
  title: t.title,
  amountMinor: t.amountMinor,
  credit: t.credit,
  category: t.category,
);
