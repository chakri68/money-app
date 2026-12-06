// All payments in this file are synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/route_focus.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason;
import 'package:money_app/app/unusual_charges.dart' show UnusualMark, UnusualRecord, UnusualState;
import 'package:money_app/features/activity/activity_filters.dart';
import 'package:money_app/features/activity/filter_sheet.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';

Txn txn(
  String id, {
  DateTime? at,
  int amount = 10000,
  bool credit = false,
  bool transfer = false,
  Category category = Category.food,
  String? account,
  TxnSource source = TxnSource.rule,
  bool split = false,
  bool labelled = false,
  bool verified = true,
  bool unusual = false,
}) => Txn(
  id: id,
  at: at ?? DateTime(2026, 12, 5, 12),
  title: 'Shop $id',
  amountMinor: amount,
  credit: credit,
  transfer: transfer,
  category: category,
  account: account,
  source: source,
  verified: verified,
  split: split
      ? TxnSplit(
          totalMinor: amount,
          method: SplitMethod.equal,
          yourMinor: amount ~/ 2,
          shares: [SplitShare('Asha', amount - amount ~/ 2)],
        )
      : null,
  label: labelled ? const TxnLabel('Auto') : null,
  unusual: unusual
      ? UnusualMark(
          UnusualRecord(
            txnId: id,
            state: UnusualState.scored,
            at: DateTime(2026, 12, 5),
            paidAt: DateTime(2026, 12, 5),
            amountMinor: amount,
          ),
          const [AnomalyReason.newPayee],
        )
      : null,
);

void main() {
  group('ActivityFilters (the predicate)', () {
    final spent = txn('spent');
    final received = txn('received', credit: true, category: Category.income);
    final billOut = txn('bill-out', transfer: true, category: Category.bills);
    final billIn = txn('bill-in', transfer: true, credit: true, category: Category.transfers);

    bool keeps(ActivityFilters f, Txn t) => f.matches(t);

    test('nothing on keeps everything', () {
      expect(ActivityFilters.none.isEmpty, isTrue);
      for (final t in [spent, received, billOut, billIn]) {
        expect(keeps(ActivityFilters.none, t), isTrue);
      }
    });

    test('direction: card bills (transfers) are neither spent nor received', () {
      const s = ActivityFilters(direction: Direction.spent);
      const r = ActivityFilters(direction: Direction.received);
      expect([spent, received, billOut, billIn].where(s.matches), [spent]);
      expect([spent, received, billOut, billIn].where(r.matches), [received]);
    });

    test('categories and accounts: OR within, empty means any; no account never matches a chosen one', () {
      final food = txn('a', account: 'Card ••1111');
      final shop = txn('b', category: Category.shopping, account: 'UPI ••2222');
      final cash = txn('c', category: Category.transport);
      const cats = ActivityFilters(categories: {Category.food, Category.shopping});
      expect([food, shop, cash].where(cats.matches), [food, shop]);
      const accts = ActivityFilters(accounts: {'UPI ••2222', 'Card ••1111'});
      expect([food, shop, cash].where(accts.matches), [food, shop]);
      const one = ActivityFilters(accounts: {'UPI ••2222'});
      expect([food, shop, cash].where(one.matches), [shop]);
    });

    test('amount ranges include both ends; presets are whole-rupee bounds', () {
      final r = AmountRange(minMinor: 20000, maxMinor: 100000);
      expect(r, AmountRange.from200to1000);
      expect(r.contains(20000) && r.contains(100000), isTrue);
      expect(r.contains(19999) || r.contains(100001), isFalse);
      expect(AmountRange.under200.contains(19999), isTrue);
      expect(AmountRange.under200.contains(20000), isFalse);
      expect(AmountRange.over1000.contains(100000), isFalse);
      expect(AmountRange.over1000.contains(100001), isTrue);
      // Typed the wrong way round: swapped.
      expect(AmountRange(minMinor: 500, maxMinor: 100), AmountRange(minMinor: 100, maxMinor: 500));
      expect(AmountRange(minMinor: 5000).contains(1 << 40), isTrue, reason: 'open above');
      final f = ActivityFilters(amount: AmountRange(maxMinor: 10000));
      expect(f.matches(txn('x', amount: 10000)), isTrue);
      expect(f.matches(txn('y', amount: 10001)), isFalse);
    });

    test('date ranges include both days; presets resolve to their days', () {
      final d = DateRangeFilter(DateTime(2026, 12, 3, 15), DateTime(2026, 12, 1));
      expect(d.from, DateTime(2026, 12, 1), reason: 'swapped, at midnight');
      expect(d.contains(DateTime(2026, 12, 1, 0, 1)), isTrue);
      expect(d.contains(DateTime(2026, 12, 3, 23, 59)), isTrue);
      expect(d.contains(DateTime(2026, 12, 4)), isFalse);
      final today = DateTime(2026, 12, 7, 21);
      final week = DateRangeFilter.preset(DatePreset.last7, today);
      expect((week.from, week.to), (DateTime(2026, 12, 1), DateTime(2026, 12, 7)));
      final month = DateRangeFilter.preset(DatePreset.thisMonth, today);
      expect((month.from, month.to), (DateTime(2026, 12, 1), DateTime(2026, 12, 31)));
      final last = DateRangeFilter.preset(DatePreset.lastMonth, DateTime(2026, 1, 10));
      expect((last.from, last.to), (DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
    });

    test('toggles: split, labelled, needs a look, read by AI', () {
      final s = txn('s', split: true);
      final l = txn('l', labelled: true);
      final u = txn('u', unusual: true);
      final v = txn('v', verified: false);
      final ai = txn('ai', source: TxnSource.ai);
      final all = [spent, s, l, u, v, ai];
      expect(all.where(const ActivityFilters(split: true).matches), [s]);
      expect(all.where(const ActivityFilters(labelled: true).matches), [l]);
      expect(all.where(const ActivityFilters(needsLook: true).matches), [u, v]);
      expect(all.where(const ActivityFilters(readByAi: true).matches), [ai]);
    });

    test('kinds stack with AND', () {
      final hit = txn('hit', amount: 50000, account: 'Card ••1111', split: true, at: DateTime(2026, 12, 2));
      final f = ActivityFilters(
        direction: Direction.spent,
        categories: const {Category.food, Category.groceries},
        accounts: const {'Card ••1111'},
        amount: AmountRange.from200to1000,
        dates: DateRangeFilter(DateTime(2026, 12, 1), DateTime(2026, 12, 3)),
        split: true,
      );
      expect(f.matches(hit), isTrue);
      expect(f.activeCount, 6);
      // Each one failing kind drops it.
      expect(f.matches(txn('a', amount: 50000, account: 'Card ••1111', at: DateTime(2026, 12, 2))), isFalse);
      expect(
        f.matches(txn('b', amount: 150000, account: 'Card ••1111', split: true, at: DateTime(2026, 12, 2))),
        isFalse,
      );
      expect(f.matches(txn('c', amount: 50000, account: 'Card ••1111', split: true)), isFalse, reason: '5 Dec');
      expect(
        f.matches(
          txn('d', amount: 50000, account: 'Card ••1111', split: true, at: DateTime(2026, 12, 2), credit: true),
        ),
        isFalse,
      );
    });

    test('value equality: sets as sets; usable as a memo key', () {
      const a = ActivityFilters(categories: {Category.food, Category.bills}, accounts: {'x'});
      final b = ActivityFilters(categories: {Category.bills, Category.food}, accounts: {'x'});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == a.copyWith(split: true), isFalse);
      expect(a.copyWith(amount: () => AmountRange.under200).copyWith(amount: () => null), a);
    });

    test('a link sets days and its one filter', () {
      final f = ActivityFilters.fromRoute(
        ActivityRoute.range(DateTime(2026, 11, 30), DateTime(2026, 12, 6), filter: ActivityFilter.spent.name),
      );
      expect(f.direction, Direction.spent);
      expect(f.dates, DateRangeFilter(DateTime(2026, 11, 30), DateTime(2026, 12, 6)));
      expect(ActivityFilters.fromRoute(ActivityRoute(filter: 'split')).split, isTrue);
      expect(ActivityFilters.fromRoute(ActivityRoute(filter: 'ai')).readByAi, isTrue);
      expect(ActivityFilters.fromRoute(ActivityRoute(filter: 'later-kind')), ActivityFilters.none);
    });

    test('apply and count: the search and the filters in one pass', () {
      final txns = [spent, received, billOut];
      const f = ActivityFilters(direction: Direction.spent);
      expect(f.apply(txns), [spent]);
      expect(f.count(txns, query: 'shop'), 1);
      expect(f.count(txns, query: 'nothing'), 0);
      expect(ActivityFilters.none.count(txns, query: ' SHOP '), 3);
    });

    test('grouping is memoised on the inputs: once per change', () {
      final g = ActivityGrouping();
      final txns = [spent, received, txn('older', at: DateTime(2026, 12, 1))];
      final before = ActivityGrouping.debugComputed;
      final first = g.of(txns, '', ActivityFilters.none);
      expect(first.length, 2);
      g.of(txns, '', const ActivityFilters());
      g.of(txns, '', ActivityFilters.none);
      expect(ActivityGrouping.debugComputed - before, 1, reason: 'equal filters: no regroup');
      g.of(txns, '', const ActivityFilters(direction: Direction.spent));
      expect(ActivityGrouping.debugComputed - before, 2);
      g.of([...txns], '', const ActivityFilters(direction: Direction.spent));
      expect(ActivityGrouping.debugComputed - before, 3, reason: 'a new snapshot list');
    });
  });

  group('Activity with filters', () {
    final now = DateTime(2026, 12, 7, 21);
    final txns = [
      txn('coffee', at: DateTime(2026, 12, 7, 9), amount: 15000, account: 'Card ••1111'),
      txn('grocer', at: DateTime(2026, 12, 6, 10), amount: 80000, category: Category.groceries, account: 'UPI ••2222'),
      txn('refund', at: DateTime(2026, 12, 6, 12), amount: 30000, credit: true, category: Category.income),
      txn('dinner', at: DateTime(2026, 12, 3, 20), amount: 240000, account: 'Card ••1111', split: true),
      txn('bill', at: DateTime(2026, 12, 2, 9), amount: 500000, transfer: true, category: Category.bills),
    ];

    Future<RouteFocus<ActivityRoute>> show(
      WidgetTester t, {
      ActivityFilters filters = ActivityFilters.none,
      double text = 1,
      bool privacy = false,
    }) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final focus = RouteFocus<ActivityRoute>();
      final hidden = ValueNotifier(privacy);
      addTearDown(focus.dispose);
      addTearDown(hidden.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          // Large text reaches the sheets too (above the navigator).
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: PrivacyMode(
            notifier: hidden,
            child: Scaffold(
              body: TransactionsPage(txns: txns, now: now, focus: focus, initialFilters: filters),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      return focus;
    }

    bool shows(String title) => find.text('Shop $title').evaluate().isNotEmpty;

    /// Scrolls [f] into view (a chip row or the sheet) and taps it.
    Future<void> tap(WidgetTester t, Finder f) async {
      final sheet = find.descendant(of: find.byType(FilterSheet), matching: find.byType(Scrollable));
      if (f.evaluate().isEmpty && sheet.evaluate().isNotEmpty) {
        await t.scrollUntilVisible(f, 200, scrollable: sheet.first);
      }
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> openSheet(WidgetTester t) async {
      await tap(t, find.byKey(const ValueKey('activity-filters')));
    }

    String applyLabel(WidgetTester t) {
      final b = t.widget<FilledButton>(find.byKey(const ValueKey('filter-apply')));
      return ((b.child as Text).data)!;
    }

    testWidgets('the sheet counts live, applies, and Clear all empties the draft', (t) async {
      await show(t);
      await openSheet(t);
      expect(find.text('Filters'), findsWidgets);
      expect(applyLabel(t), 'Show 5 payments');
      await tap(t, find.text('Spent').last);
      expect(applyLabel(t), 'Show 3 payments', reason: 'not the refund, not the card bill');
      await tap(t, find.byKey(const ValueKey('filter-account-Card ••1111')));
      expect(applyLabel(t), 'Show 2 payments');
      await tap(t, find.byKey(const ValueKey('filter-toggle-split')));
      expect(applyLabel(t), 'Show 1 payment');

      await tap(t, find.byKey(const ValueKey('filter-clear-all')));
      expect(applyLabel(t), 'Show 5 payments');
      await tap(t, find.byKey(const ValueKey('filter-account-UPI ••2222')));
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.byType(FilterSheet), findsNothing);
      expect(shows('grocer'), isTrue);
      expect(shows('coffee') || shows('refund') || shows('dinner'), isFalse);
      expect(find.widgetWithText(InputChip, 'UPI ••2222'), findsOneWidget);
      expect(find.text('Filters · 1'), findsOneWidget);
    });

    testWidgets('closing the sheet without "Show" changes nothing', (t) async {
      await show(t);
      await openSheet(t);
      await tap(t, find.byKey(const ValueKey('filter-category-groceries')));
      await tap(t, find.byKey(const ValueKey('sheet-close')));
      expect(shows('coffee'), isTrue);
      expect(find.byKey(const ValueKey('activity-clear')), findsNothing);
    });

    testWidgets('active filters are chips with their own ×; Clear clears all', (t) async {
      await show(
        t,
        filters: const ActivityFilters(direction: Direction.spent, categories: {Category.food}),
      );
      expect(shows('coffee') && shows('dinner'), isTrue);
      expect(shows('grocer') || shows('refund') || shows('bill'), isFalse);
      expect(find.widgetWithText(InputChip, 'Spent'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Food'), findsOneWidget);

      await tap(t, find.byTooltip('Remove Food'));
      expect(shows('grocer'), isTrue, reason: 'any category again');
      expect(shows('refund'), isFalse, reason: 'still Spent');

      await tap(t, find.byKey(const ValueKey('activity-clear')));
      expect(shows('refund') && shows('bill'), isTrue);
      expect(find.byType(InputChip), findsNothing);
      expect(find.byKey(const ValueKey('activity-clear')), findsNothing);
    });

    testWidgets('a quick chip adds to what is on', (t) async {
      await show(t, filters: const ActivityFilters(categories: {Category.food}));
      await tap(t, find.widgetWithText(ActionChip, 'Split'));
      expect(shows('dinner'), isTrue);
      expect(shows('coffee'), isFalse);
      expect(find.widgetWithText(InputChip, 'Food'), findsOneWidget, reason: 'stacked');
      expect(find.widgetWithText(InputChip, 'Split'), findsOneWidget);
    });

    testWidgets('nothing matching says so, with a way to clear', (t) async {
      await show(
        t,
        filters: const ActivityFilters(direction: Direction.received, categories: {Category.food}),
      );
      expect(find.text('No payments match these filters.'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('activity-none-clear')));
      expect(shows('coffee'), isTrue);
      expect(find.text('No payments match these filters.'), findsNothing);
    });

    testWidgets('a link replaces filters picked by hand; its days are the date filter and clear from the sheet', (
      t,
    ) async {
      final focus = await show(t, filters: const ActivityFilters(categories: {Category.groceries}));
      focus.open(ActivityRoute(day: DateTime(2026, 12, 3), filter: ActivityFilter.spent.name));
      await t.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Groceries'), findsNothing, reason: 'the link sets the view');
      expect(find.widgetWithText(InputChip, '3 Dec'), findsOneWidget);
      expect(shows('dinner'), isTrue);
      expect(shows('coffee'), isFalse);

      // The sheet shows the link's days as the date filter (one source).
      await openSheet(t);
      final custom = t.widget<ChoiceChip>(find.byKey(const ValueKey('filter-date-custom')));
      expect(custom.selected, isTrue);
      expect(
        find.descendant(of: find.byKey(const ValueKey('filter-date-custom')), matching: find.text('3 Dec')),
        findsOneWidget,
      );
      await tap(t, find.byKey(const ValueKey('filter-date-any')));
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.byKey(const ValueKey('activity-days')), findsNothing);
      expect(shows('coffee') && shows('dinner'), isTrue);
      expect(find.widgetWithText(InputChip, 'Spent'), findsOneWidget);
    });

    testWidgets('a date preset reads as its name', (t) async {
      await show(t);
      await openSheet(t);
      await tap(t, find.byKey(const ValueKey('filter-date-last7')));
      expect(applyLabel(t), 'Show 5 payments');
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.widgetWithText(InputChip, 'Last 7 days'), findsOneWidget);
    });

    testWidgets('a custom amount: typed rupees, masked on the chip in privacy mode', (t) async {
      await show(t, privacy: true);
      await openSheet(t);
      await tap(t, find.byKey(const ValueKey('filter-amount-custom')));
      await t.enterText(find.byKey(const ValueKey('filter-amount-min')), '300');
      await t.enterText(find.byKey(const ValueKey('filter-amount-max')), '1000');
      await t.pumpAndSettle();
      expect(applyLabel(t), 'Show 2 payments', reason: 'the grocer ₹800 and the refund ₹300');
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(shows('grocer') && shows('refund'), isTrue);
      expect(shows('coffee') || shows('dinner'), isFalse);
      expect(find.widgetWithText(InputChip, '₹•••–₹•••'), findsOneWidget);
    });

    testWidgets('day totals are for the rows shown; received shows money in', (t) async {
      await show(t, filters: const ActivityFilters(accounts: {'UPI ••2222'}));
      // 6 Dec: only the grocer's ₹800 (not the refund, not counted anyway).
      expect(find.text('₹800'), findsWidgets);
      await tap(t, find.byKey(const ValueKey('activity-clear')));
      await tap(t, find.widgetWithText(ActionChip, 'Received'));
      expect(find.text('+₹300'), findsOneWidget, reason: "6 Dec's header: what came in");
    });

    testWidgets('one regroup per filter change, none on rebuilds', (t) async {
      await show(t);
      final before = ActivityGrouping.debugComputed;
      await tap(t, find.widgetWithText(ActionChip, 'Spent'));
      expect(ActivityGrouping.debugComputed - before, 1);
      // A rebuild with the same inputs (the sheet opening and closing).
      await openSheet(t);
      await tap(t, find.byKey(const ValueKey('sheet-close')));
      expect(ActivityGrouping.debugComputed - before, 1);
    });

    testWidgets('large text: the row and the sheet fit, targets stay 48 px', (t) async {
      await show(t, text: 2, filters: const ActivityFilters(direction: Direction.spent, split: true));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byKey(const ValueKey('activity-filters'))).height, greaterThanOrEqualTo(48));
      await openSheet(t);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byKey(const ValueKey('filter-apply'))).height, greaterThanOrEqualTo(48));
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('filter-toggle-ai')),
        200,
        scrollable: find.descendant(of: find.byType(FilterSheet), matching: find.byType(Scrollable)).first,
      );
      expect(t.getSize(find.byKey(const ValueKey('filter-toggle-ai'))).height, greaterThanOrEqualTo(48));
      expect(t.takeException(), isNull);
    });

    testWidgets('rows still show as TxnRow', (t) async {
      await show(t);
      expect(find.byType(TxnRow), findsNWidgets(5));
    });
  });
}
