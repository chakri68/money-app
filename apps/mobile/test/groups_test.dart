// Groups and trips (T14). All names, payees and amounts here are synthetic.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/budgets.dart';
import 'package:money_app/app/groups.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/reminders.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/features/splits/group_page.dart';
import 'package:money_app/features/splits/group_sheets.dart';
import 'package:money_app/features/splits/splits_page.dart';
import 'package:money_app/preview/sample_source.dart';
import 'package:money_insights/money_insights.dart' show MonthlyBudget;
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

class _Api extends CaptureApi {
  final kv = <String, String>{
    Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!,
    Prefs.budgets.key: Prefs.budgets.encode([const MonthlyBudget(limitMinor: 1000000)])!,
  };

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];

  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);

  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };

  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

const asha = GroupMember(1, 'Asha');
const ravi = GroupMember(2, 'Ravi');

GroupEntry paid(String id, int total, {required int yours, required Map<GroupMember, int> theirs, int day = 1}) =>
    GroupEntry(
      id: id,
      kind: GroupEntryKind.payment,
      title: id,
      at: DateTime(2026, 12, day, 12),
      split: TxnSplit(
        totalMinor: total,
        method: SplitMethod.amounts,
        yourMinor: yours,
        shares: [for (final e in theirs.entries) SplitShare(e.key.name, e.value, personId: e.key.personId)],
      ),
    );

GroupEntry expense(String id, int total, GroupMember by, {required int yours, required Map<GroupMember, int> theirs}) =>
    GroupEntry(
      id: id,
      kind: GroupEntryKind.expense,
      title: id,
      at: DateTime(2026, 12, 2, 12),
      paidBy: by,
      split: TxnSplit(
        totalMinor: total,
        method: SplitMethod.amounts,
        yourMinor: yours,
        shares: [for (final e in theirs.entries) SplitShare(e.key.name, e.value, personId: e.key.personId)],
      ),
    );

void main() {
  group('figures', () {
    // You paid dinner ₹900 (₹300 each); Asha paid the hotel ₹6,000 (₹2,000 each).
    final trip = GroupView(
      id: 1,
      name: 'Goa trip',
      startsOn: DateTime(2026, 12, 1),
      endsOn: DateTime(2026, 12, 4),
      members: const [asha, ravi],
      entries: [
        paid('dinner', 90000, yours: 30000, theirs: {asha: 30000, ravi: 30000}),
        expense('hotel', 600000, asha, yours: 200000, theirs: {asha: 200000, ravi: 200000}),
      ],
    );

    test('nets honour who paid; the plan has the owner pay Asha and Ravi pay Asha', () {
      final f = trip.figures;
      expect(f.totalMinor, 690000);
      expect(f.yourNetMinor, 90000 - 230000);
      final lines = {for (final l in f.lines) '${l.from?.name ?? 'you'}>${l.to?.name ?? 'you'}': l.amountMinor};
      expect(lines, {'you>Asha': 140000, 'Ravi>Asha': 230000});
      expect(f.lines.firstWhere((l) => l.youPay).to, asha);
    });

    test('the share text: name, dates, people, total; each person; the plan', () {
      expect(
        groupShareText(trip, you: 'Kiran'),
        'Goa trip · 1–4 Dec · 3 people · ₹6,900 total\n'
        '\n'
        'Kiran: paid ₹900 · share ₹2,300\n'
        'Asha: paid ₹6,000 · share ₹2,300\n'
        'Ravi: paid ₹0 · share ₹2,300\n'
        '\n'
        'To settle up:\n'
        'Ravi pays Asha ₹2,300\n'
        'Kiran pays Asha ₹1,400',
      );
    });

    test('the share text dates a trip of another year with its year', () {
      final old = GroupView(
        id: 2,
        name: 'Goa trip',
        startsOn: DateTime(2025, 12, 1),
        endsOn: DateTime(2025, 12, 4),
        members: trip.members,
        entries: trip.entries,
      );
      expect(groupShareText(old, you: 'Kiran', now: DateTime(2026, 12, 4)), startsWith('Goa trip · 1–4 Dec 2025 · '));
    });

    test('Remind for a line never asks for more than they owe overall; each line is a choice', () {
      final line = trip.figures.lines.firstWhere((l) => l.from == ravi);
      expect(Groups.reminderFor(trip, line)!.amountMinor, 230000);
      final net = Groups.reminderFor(trip, line, overallMinor: 50000)!;
      expect((net.amountMinor, net.about, net.whole), (50000, netAbout, true));
      expect(Groups.reminderFor(trip, line, overallMinor: -100), isNull);
      final choices = reminderChoices(
        const PersonBalance(
          'Ravi',
          300000,
          groups: [
            PersonGroupLine(groupId: 1, name: 'Goa trip', amountMinor: 230000),
            PersonGroupLine(groupId: 2, name: 'Flat', amountMinor: 70000),
          ],
        ),
      );
      expect(
        [for (final c in choices) (c.amountMinor, c.about, c.whole)],
        [(300000, 'Goa trip and Flat', true), (230000, 'Goa trip', false), (70000, 'Flat', false)],
      );
    });

    test('balances: a payment in a group counts through its plan, loose ones person by person', () {
      final dinner = trip.entries.first;
      final loose = SplitPayment(
        txnId: 'cab',
        title: 'Cab',
        at: DateTime(2026, 12, 5),
        amountMinor: 20000,
        split: const TxnSplit(
          totalMinor: 20000,
          method: SplitMethod.equal,
          yourMinor: 10000,
          shares: [SplitShare('Asha', 10000, personId: 1)],
        ),
      );
      final inGroup = SplitPayment(
        txnId: dinner.id,
        title: dinner.title,
        at: dinner.at,
        amountMinor: dinner.totalMinor,
        split: dinner.split.inGroup(1),
      );
      final people = balancesOf([loose, inGroup], ids: const {'asha': 1, 'ravi': 2}, groups: [trip]);
      final a = people.firstWhere((p) => p.name == 'Asha');
      expect(a.amountMinor, 10000 - 140000, reason: 'the cab, less what you pay her in the trip');
      expect(a.loosePayments.map((x) => x.payment.txnId), ['cab']);
      expect(a.groups.single.amountMinor, -140000);
      expect(people.where((p) => p.name == 'Ravi'), isEmpty, reason: 'nothing between Ravi and you');
    });

    test('payments to add: the owner\'s debits in the days, inclusive; transfers and credits never', () {
      Txn t(String id, DateTime at, {bool credit = false, TxnSplit? split}) =>
          Txn(id: id, title: id, amountMinor: 1000, at: at, credit: credit, category: Category.food, split: split);
      final txns = [
        t('after', DateTime(2026, 12, 5, 0, 1)),
        t('last-day', DateTime(2026, 12, 4, 23, 59)),
        t('refund', DateTime(2026, 12, 3), credit: true),
        t(
          'other',
          DateTime(2026, 12, 2),
          split: const TxnSplit(totalMinor: 1000, method: SplitMethod.equal, yourMinor: 500, shares: [], groupId: 9),
        ),
        t(
          'in',
          DateTime(2026, 12, 2),
          split: const TxnSplit(totalMinor: 1000, method: SplitMethod.equal, yourMinor: 500, shares: [], groupId: 1),
        ),
        t('first-day', DateTime(2026, 12, 1)),
        t('before', DateTime(2026, 11, 30, 23, 59)),
      ];
      final list = paymentsToAdd(txns, trip, from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 4));
      expect(list.map((x) => x.txn.id), ['last-day', 'other', 'in', 'first-day']);
      expect(
        [for (final x in list) (x.inThis, x.inOther)],
        [(false, false), (false, true), (true, false), (false, false)],
      );
    });
  });

  group('on the ledger', () {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    late LedgerStore store;
    late LedgerMoneySource source;

    Future<String> txnOf(String id) async => (await store.observation(id))!.txnId!;

    setUp(() async {
      store = LedgerStore.open(NativeDatabase.memory());
      Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
      await rec('sms:1', reading(amount: 90001, at: DateTime(2026, 12, 12, 20), payee: 'Dinner Place'));
      await rec('sms:2', reading(amount: 50000, at: DateTime(2026, 12, 13, 9), payee: 'Cab Co'));
      await rec(
        'sms:3',
        reading(amount: 120000, at: DateTime(2026, 12, 13, 18), payee: 'Shared Rent', direction: Direction.credit),
      );
      await rec('sms:4', reading(amount: 30000, at: DateTime(2026, 12, 2, 13), payee: 'Early Cafe'));
      source = LedgerMoneySource(_Api(), now: () => now, ledger: store);
    });
    tearDown(() => store.close());

    Future<(int, GroupView)> trip() async {
      final a = await source.people.actions.personNamed('Asha');
      final r = await source.people.actions.personNamed('Ravi');
      final id = await source.groups.actions.createGroup(
        GroupInput(
          name: 'Goa trip',
          startsOn: DateTime(2026, 12, 12),
          endsOn: DateTime(2026, 12, 14),
          memberIds: [a.id, r.id],
        ),
      );
      return (id, (await source.load()).group(id)!);
    }

    test('what members paid is never the owner\'s spend, income, budgets or Activity', () async {
      final before = await source.load();
      final (id, g) = await trip();
      await source.groups.actions.saveExpense(
        id,
        ExpenseDraft(
          title: 'Villa',
          at: DateTime(2026, 12, 13, 12),
          totalMinor: 300000,
          paidBy: g.members.first.personId,
          yourMinor: 100000,
          shares: [for (final m in g.members) SplitShare(m.name, 100000, personId: m.personId)],
        ),
      );
      await source.groups.actions.recordSettlement(
        id,
        from: g.members.last.personId,
        to: g.members.first.personId,
        amountMinor: 50000,
        at: now,
      );
      final after = await source.load();
      expect(after.spentMinor, before.spentMinor);
      expect(after.incomeMinor, before.incomeMinor);
      expect(after.dailySpendMinor, before.dailySpendMinor);
      expect(after.txns.map((t) => t.id), before.txns.map((t) => t.id));
      expect(
        budgetLinesOf(after).map((b) => (b.state.spentMinor, b.state.limitMinor)),
        budgetLinesOf(before).map((b) => (b.state.spentMinor, b.state.limitMinor)),
      );
      final group = after.group(id)!;
      expect(group.entries.map((e) => e.kind), [GroupEntryKind.settlement, GroupEntryKind.expense]);
      expect(group.figures.yourNetMinor, -100000, reason: 'your part of what Asha paid');
      expect(after.people.firstWhere((p) => p.name == 'Asha').amountMinor, -100000);
    });

    test('add payments by date: equal parts with the members, the rest paise yours; a split keeps its split', () async {
      final (id, g) = await trip();
      final s = await source.load();
      final list = paymentsToAdd(s.txns, g, from: g.startsOn!, to: g.endsOn!);
      final dinner = await txnOf('sms:1');
      final cab = await txnOf('sms:2');
      expect(list.map((x) => x.txn.id), [cab, dinner], reason: 'not the credit, not the earlier cafe');
      await source.saveSplit(
        cab,
        const TxnSplit(
          totalMinor: 50000,
          method: SplitMethod.amounts,
          yourMinor: 30000,
          shares: [SplitShare('Asha', 20000)],
        ),
      );
      expect(await source.groups.actions.addPayments(id, [dinner, cab]), 2);
      final after = (await source.load()).group(id)!;
      final d = after.entries.firstWhere((e) => e.id == dinner).split;
      expect(d.yourMinor, 30001);
      expect(d.shares.map((x) => x.amountMinor), [30000, 30000]);
      final c = after.entries.firstWhere((e) => e.id == cab).split;
      expect((c.yourMinor, c.shares.single.name), (30000, 'Asha'));
      // In another group: refused, nothing moves.
      final other = await source.groups.actions.createGroup(const GroupInput(name: 'Flat'));
      await expectLater(
        source.groups.actions.addPayments(other, [dinner]),
        throwsA(isA<GroupProblem>().having((e) => e.kind, 'kind', GroupProblemKind.inAnotherGroup)),
      );
    });

    test('a member pays the owner: their open parts are paid oldest first, the rest is a settle-up; Undo', () async {
      final (id, g) = await trip();
      final dinner = await txnOf('sms:1');
      final cab = await txnOf('sms:2');
      await source.groups.actions.addPayments(id, [cab, dinner]);
      // Asha owes 30000 (dinner, 12 Dec) + 16666 (cab, 13 Dec).
      var group = (await source.load()).group(id)!;
      final line = group.figures.lines.firstWhere((l) => l.youGet && l.from == asha.withId(g));
      expect(line.amountMinor, 46666);
      final done = await source.groups.settle(group, SettleLine(from: line.from, amountMinor: 46666 + 1000));
      expect(done.parts.map((p) => (p.appliedMinor, p.paidAfter)), [(30000, 30000), (16666, 16666)]);
      expect(done.entryId, isNotNull, reason: 'the ₹10 over is a settle-up');
      group = (await source.load()).group(id)!;
      expect(group.figures.lines.where((l) => l.from?.name == 'Asha' && l.youGet), isEmpty);
      expect(group.figures.people.firstWhere((p) => p.member?.name == 'Asha').netMinor, 1000);
      expect(await source.groups.undo(done), 46666 + 1000, reason: 'says exactly what it took back');
      group = (await source.load()).group(id)!;
      expect(group.entries.where((e) => e.kind == GroupEntryKind.settlement), isEmpty);
      expect(group.figures.lines.firstWhere((l) => l.from?.name == 'Asha').amountMinor, 46666);
    });

    test(
      'group shares stay the person\'s payments; the group\'s line is what is owed (matching: paybacks_test)',
      () async {
        final (id, _) = await trip();
        final dinner = await txnOf('sms:1');
        await source.groups.actions.addPayments(id, [dinner]);
        final s = await source.load();
        final a = s.people.firstWhere((p) => p.name == 'Asha');
        expect(a.payments.map((x) => x.payment.txnId), [dinner]);
        expect(a.loosePayments, isEmpty);
        expect(a.groups.single.amountMinor, 30000);
      },
    );
  });

  group('screens (preview data)', () {
    Future<(SampleMoneySource, MoneyModel)> host(WidgetTester t, {Brightness brightness = Brightness.dark}) async {
      t.view.physicalSize = const Size(412 * 3, 1400 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final source = SampleMoneySource();
      final money = MoneyModel(source);
      await money.refresh();
      final trip = money.snapshot!.groups.first;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: GroupPage(money: money, groups: source.groups, groupId: trip.id),
        ),
      );
      await t.pumpAndSettle();
      return (source, money);
    }

    testWidgets('the trip: total, people, the plan with your lines, and its payments', (t) async {
      await host(t);
      // The name on its cover (the top bar's title shows once it scrolls away).
      expect(
        find.descendant(of: find.byKey(const ValueKey('group-header')), matching: find.text('Goa trip')),
        findsOneWidget,
      );
      expect(find.text('20–24 Nov · 4 people'), findsOneWidget);
      expect(find.text('Zoya pays you'), findsOneWidget);
      expect(find.text('Arjun pays you'), findsOneWidget);
      expect(find.text('Arjun pays Neha'), findsOneWidget);
      expect(find.text('Mark received'), findsNWidgets(2));
      expect(find.text('Mark settled'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Villa, two nights'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Villa, two nights'), findsOneWidget);
      // The payments as a timeline: the day over its entries.
      final entries = find.byKey(const ValueKey('group-entries'));
      expect(find.descendant(of: entries, matching: find.text('Neha paid')), findsOneWidget);
      expect(find.descendant(of: entries, matching: find.text('21 Nov')), findsOneWidget);
    });

    testWidgets('Mark received records it, Undo takes it back', (t) async {
      final (_, money) = await host(t);
      final zoya = find.ancestor(of: find.text('Zoya pays you'), matching: find.byType(Column)).first;
      await t.tap(find.descendant(of: zoya, matching: find.text('Mark received')));
      await t.pumpAndSettle();
      expect(find.text('Got ₹376.62 from Zoya.'), findsOneWidget);
      expect(find.text('Zoya pays you'), findsNothing);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(find.text('Undone.'), findsOneWidget);
      await money.refresh();
      await t.pumpAndSettle();
      expect(find.text('Zoya pays you'), findsOneWidget);
    });

    testWidgets('Share sends the summary as text', (t) async {
      final (source, _) = await host(t, brightness: Brightness.light);
      await t.tap(find.byKey(const ValueKey('group-share')));
      await t.pumpAndSettle();
      final text = source.sharer.shared.single.$3;
      expect(text, startsWith('Goa trip · 20–24 Nov · 4 people · ₹3,906.50 total'));
      expect(text, contains('Arjun pays Neha ₹823.38'));
    });

    testWidgets('someone else paid: equal parts, saved as theirs', (t) async {
      final (source, money) = await host(t);
      final g = money.snapshot!.groups.first;
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('group-add-expense')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('group-add-expense')));
      await t.pumpAndSettle();
      expect(find.byType(ExpenseSheet), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('expense-title')), 'Ferry');
      await t.enterText(find.byKey(const ValueKey('expense-amount')), '1000');
      await t.tap(find.byKey(ValueKey('paid-by-${g.members.last.personId}')));
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      final ferry = (await source.load()).group(g.id)!.entries.firstWhere((e) => e.title == 'Ferry');
      expect(ferry.paidBy?.name, g.members.last.name);
      expect(ferry.split.yourMinor, 25000);
      expect(ferry.split.shares.map((x) => x.amountMinor), [25000, 25000, 25000]);
    });

    testWidgets('the Splits tab lists the group with your net; tapping opens it', (t) async {
      t.view.physicalSize = const Size(412 * 3, 1400 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final source = SampleMoneySource();
      final data = await source.load();
      int? opened;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: SplitsPage(
              people: data.people,
              txns: data.txns,
              actions: source,
              groups: data.groups,
              openGroup: (_, id) async => opened = id,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Groups'), findsOneWidget);
      expect(find.text('New group'), findsOneWidget);
      await t.tap(find.text('Goa trip').first);
      expect(opened, data.groups.first.id);
      // Zoya owes only in the trip: listed under it, not again under People.
      final groupOnly = [for (final p in data.people) if (p.groups.isNotEmpty && p.loosePayments.isEmpty) p.name];
      expect(groupOnly, isNotEmpty);
      for (final name in groupOnly) {
        expect(find.byKey(ValueKey('person-row-$name')), findsNothing);
      }

    });

    testWidgets('add payments: the days\' payments with checkboxes', (t) async {
      final (_, money) = await host(t);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('group-add-payments')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('group-add-payments')));
      await t.pumpAndSettle();
      expect(find.byType(AddPaymentsSheet), findsOneWidget);
      expect(find.text('20–24 Nov'), findsOneWidget);
      expect(money.snapshot!.groups.first.entries.where((e) => e.kind == GroupEntryKind.payment), hasLength(2));
      expect(find.text('Add payments'), findsOneWidget);
    });
  });
}

extension on GroupMember {
  /// This member as the group has them (ids come from the ledger).
  GroupMember withId(GroupView g) => g.members.firstWhere((m) => m.name == name);
}
