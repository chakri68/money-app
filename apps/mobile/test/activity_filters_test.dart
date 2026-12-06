// All payments in this file are synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/amount_input.dart';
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
  bool byHand = false,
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
  entry: byHand ? TxnEntry(id: 'manual:$id') : null,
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
  group('RupeesInputFormatter and paiseOf (typed or pasted amounts)', () {
    TextEditingValue edit(String from, String to) => const RupeesInputFormatter().formatEditUpdate(
      TextEditingValue(text: from, selection: TextSelection.collapsed(offset: from.length)),
      TextEditingValue(text: to, selection: TextSelection.collapsed(offset: to.length)),
    );

    test('pasting "₹1,000" gives 1000; grouping commas, spaces, Rs and INR go', () {
      expect(edit('', '₹1,000').text, '1000');
      expect(edit('', '₹ 1,00,000.50').text, '100000.50');
      expect(edit('', 'Rs. 2,499').text, '2499');
      expect(edit('', 'INR 75').text, '75');
      expect(edit('', '1,000').text, '1000');
      expect(edit('', '₹1,180/-').text, '1180', reason: 'fix wave M1');
      expect(edit('', 'INR500').text, '500');
      expect(edit('', 'Rs.75').text, '75');
      expect(edit('', '₹1,000').selection.baseOffset, 4, reason: 'caret at the end of what was kept');
    });

    test('"." stays the decimal; typing key by key works', () {
      var v = '';
      for (final ch in '1,234.5'.split('')) {
        v = edit(v, v + ch).text;
      }
      expect(v, '1234.5');
    });

    test('an edit that is not an amount is refused whole, not truncated', () {
      expect(edit('1000', '.1000').text, '1000', reason: 'a "." before four digits is refused, not cut to ".10"');
      expect(edit('10.5', '10.5.').text, '10.5', reason: 'a second "."');
      expect(edit('10.55', '10.555').text, '10.55', reason: 'three paise digits');
      expect(edit('12', '12a').text, '12');
      expect(edit('', '1234567890').text, '', reason: 'ten rupee digits');
    });

    test('paiseOf reads the same forms', () {
      expect(paiseOf('199'), 19900);
      expect(paiseOf('199.5'), 19950);
      expect(paiseOf('.5'), 50);
      expect(paiseOf('₹1,000.25'), 100025);
      expect(paiseOf(''), isNull);
      expect(paiseOf('.'), isNull);
      expect(paiseOf('₹'), isNull);
      expect(paiseOf('1.2.3'), isNull);
      expect(rupeesText(19999), '199.99');
      expect(rupeesText(20000), '200');
    });
  });

  group('ActivityFilters (the predicate)', () {
    final spent = txn('spent');
    final received = txn('received', credit: true, category: Category.income);
    final billOut = txn('bill-out', transfer: true, category: Category.bills);
    final billIn = txn('bill-in', transfer: true, credit: true, category: Category.transfers);

    final today = DateTime(2026, 12, 7, 21);
    bool keeps(ActivityFilters f, Txn t) => f.matches(t, today);
    bool Function(Txn) on(ActivityFilters f) =>
        (t) => f.matches(t, today);

    test('nothing on keeps everything', () {
      expect(ActivityFilters.none.isEmpty, isTrue);
      for (final t in [spent, received, billOut, billIn]) {
        expect(keeps(ActivityFilters.none, t), isTrue);
      }
    });

    test('direction: card bills (transfers) are neither spent nor received', () {
      const s = ActivityFilters(direction: Direction.spent);
      const r = ActivityFilters(direction: Direction.received);
      expect([spent, received, billOut, billIn].where(on(s)), [spent]);
      expect([spent, received, billOut, billIn].where(on(r)), [received]);
    });

    test('categories and accounts: OR within, empty means any; no account never matches a chosen one', () {
      final food = txn('a', account: 'Card ••1111');
      final shop = txn('b', category: Category.shopping, account: 'UPI ••2222');
      final cash = txn('c', category: Category.transport);
      const cats = ActivityFilters(categories: {Category.food, Category.shopping});
      expect([food, shop, cash].where(on(cats)), [food, shop]);
      const accts = ActivityFilters(accounts: {'UPI ••2222', 'Card ••1111'});
      expect([food, shop, cash].where(on(accts)), [food, shop]);
      const one = ActivityFilters(accounts: {'UPI ••2222'});
      expect([food, shop, cash].where(on(one)), [shop]);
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
      expect(keeps(f, txn('x', amount: 10000)), isTrue);
      expect(keeps(f, txn('y', amount: 10001)), isFalse);
    });

    test('date ranges include both days; presets are kept as their kind and resolve against today', () {
      final d = DateRangeFilter(DateTime(2026, 12, 3, 15), DateTime(2026, 12, 1));
      expect(d.daysOn(today), (DateTime(2026, 12, 1), DateTime(2026, 12, 3)), reason: 'swapped, at midnight');
      final f = ActivityFilters(dates: d);
      expect(keeps(f, txn('a', at: DateTime(2026, 12, 1, 0, 1))), isTrue);
      expect(keeps(f, txn('b', at: DateTime(2026, 12, 3, 23, 59))), isTrue);
      expect(keeps(f, txn('c', at: DateTime(2026, 12, 4))), isFalse);
      const week = DateRangeFilter.preset(DatePreset.last7);
      expect(week.daysOn(today), (DateTime(2026, 12, 1), DateTime(2026, 12, 7)));
      expect(week.daysOn(DateTime(2026, 12, 9, 0, 5)), (DateTime(2026, 12, 3), DateTime(2026, 12, 9)), reason: 'moves');
      const month = DateRangeFilter.preset(DatePreset.thisMonth);
      expect(month.daysOn(today), (DateTime(2026, 12, 1), DateTime(2026, 12, 31)));
      expect(month.daysOn(DateTime(2027, 1, 1)), (DateTime(2027, 1, 1), DateTime(2027, 1, 31)));
      const last = DateRangeFilter.preset(DatePreset.lastMonth);
      expect(last.daysOn(DateTime(2026, 1, 10)), (DateTime(2025, 12, 1), DateTime(2025, 12, 31)));
      // A preset picked on one day equals the same preset on another: the
      // value is its kind, not frozen days.
      expect(
        const ActivityFilters(dates: week),
        ActivityFilters(dates: const DateRangeFilter.preset(DatePreset.last7)),
      );
      final late = txn('late', at: DateTime(2026, 12, 9, 8));
      expect(const ActivityFilters(dates: week).matches(late, today), isFalse);
      expect(const ActivityFilters(dates: week).matches(late, DateTime(2026, 12, 9, 9)), isTrue);
    });

    test('toggles: split, labelled, unusual, not verified yet, read by AI', () {
      final s = txn('s', split: true);
      final l = txn('l', labelled: true);
      final u = txn('u', unusual: true);
      final v = txn('v', verified: false, source: TxnSource.parser);
      final ai = txn('ai', source: TxnSource.ai);
      // Entered by hand: never verified (no message), never "not verified yet".
      final hand = txn('hand', verified: false, source: TxnSource.manual, byHand: true);
      final all = [spent, s, l, u, v, ai, hand];
      expect(all.where(on(const ActivityFilters(split: true))), [s]);
      expect(all.where(on(const ActivityFilters(labelled: true))), [l]);
      expect(all.where(on(const ActivityFilters(unusual: true))), [u]);
      expect(all.where(on(const ActivityFilters(unverified: true))), [v]);
      expect(all.where(on(const ActivityFilters(readByAi: true))), [ai]);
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
      expect(keeps(f, hit), isTrue);
      expect(f.activeCount, 6);
      // Each one failing kind drops it.
      expect(keeps(f, txn('a', amount: 50000, account: 'Card ••1111', at: DateTime(2026, 12, 2))), isFalse);
      expect(
        keeps(f, txn('b', amount: 150000, account: 'Card ••1111', split: true, at: DateTime(2026, 12, 2))),
        isFalse,
      );
      expect(keeps(f, txn('c', amount: 50000, account: 'Card ••1111', split: true)), isFalse, reason: '5 Dec');
      expect(
        keeps(f, txn('d', amount: 50000, account: 'Card ••1111', split: true, at: DateTime(2026, 12, 2), credit: true)),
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
      // Sets given to copyWith are kept unmodifiable: a later change in
      // place cannot slip past the memo.
      final picked = a.copyWith(categories: {Category.food});
      expect(() => picked.categories.add(Category.bills), throwsUnsupportedError);
      expect(() => a.copyWith(accounts: {'y'}).accounts.add('z'), throwsUnsupportedError);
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
      expect(f.apply(txns, today: today), [spent]);
      expect(f.count(txns, query: 'shop', today: today), 1);
      expect(f.count(txns, query: 'nothing', today: today), 0);
      expect(ActivityFilters.none.count(txns, query: ' SHOP ', today: today), 3);
    });

    test('grouping is memoised on the inputs: once per change; a preset moves once a day', () {
      final g = ActivityGrouping();
      final txns = [spent, received, txn('older', at: DateTime(2026, 12, 1))];
      final before = ActivityGrouping.debugComputed;
      final first = g.of(txns, '', ActivityFilters.none, today);
      expect(first.length, 2);
      g.of(txns, '', const ActivityFilters(), today);
      g.of(txns, '', ActivityFilters.none, today.add(const Duration(days: 3)));
      expect(ActivityGrouping.debugComputed - before, 1, reason: 'equal filters, no preset: no regroup');
      g.of(txns, '', const ActivityFilters(direction: Direction.spent), today);
      expect(ActivityGrouping.debugComputed - before, 2);
      g.of([...txns], '', const ActivityFilters(direction: Direction.spent), today);
      expect(ActivityGrouping.debugComputed - before, 3, reason: 'a new snapshot list');
      const week = ActivityFilters(dates: DateRangeFilter.preset(DatePreset.last7));
      g.of(txns, '', week, today);
      g.of(txns, '', week, today.add(const Duration(hours: 2)));
      expect(ActivityGrouping.debugComputed - before, 4, reason: 'same day');
      g.of(txns, '', week, today.add(const Duration(days: 1)));
      expect(ActivityGrouping.debugComputed - before, 5, reason: 'the next day');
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

    late RouteFocus<ActivityRoute> focus;
    late ValueNotifier<bool> hidden;

    Widget app({
      List<Txn>? list,
      DateTime? at,
      ActivityFilters filters = ActivityFilters.none,
      double text = 1,
      Brightness theme = Brightness.light,
    }) => MaterialApp(
      theme: buildTheme(theme),
      // Large text reaches the sheets too (above the navigator).
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: PrivacyMode(
        notifier: hidden,
        child: Scaffold(
          body: TransactionsPage(txns: list ?? txns, now: at ?? now, focus: focus, initialFilters: filters),
        ),
      ),
    );

    Future<RouteFocus<ActivityRoute>> show(
      WidgetTester t, {
      List<Txn>? list,
      DateTime? at,
      ActivityFilters filters = ActivityFilters.none,
      double text = 1,
      bool privacy = false,
      Brightness theme = Brightness.light,
    }) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      focus = RouteFocus<ActivityRoute>();
      hidden = ValueNotifier(privacy);
      addTearDown(focus.dispose);
      addTearDown(hidden.dispose);
      await t.pumpWidget(app(list: list, at: at, filters: filters, text: text, theme: theme));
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
      expect(find.widgetWithText(ActiveFilterChip, 'UPI ••2222'), findsOneWidget);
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
      expect(find.widgetWithText(ActiveFilterChip, 'Spent'), findsOneWidget);
      expect(find.widgetWithText(ActiveFilterChip, 'Food'), findsOneWidget);

      await tap(t, find.byTooltip('Remove Food'));
      expect(shows('grocer'), isTrue, reason: 'any category again');
      expect(shows('refund'), isFalse, reason: 'still Spent');

      await tap(t, find.byKey(const ValueKey('activity-clear')));
      expect(shows('refund') && shows('bill'), isTrue);
      expect(find.byType(ActiveFilterChip), findsNothing);
      expect(find.byKey(const ValueKey('activity-clear')), findsNothing);
    });

    testWidgets('a quick chip adds to what is on', (t) async {
      await show(t, filters: const ActivityFilters(categories: {Category.food}));
      await tap(t, find.widgetWithText(ActionChip, 'Split'));
      expect(shows('dinner'), isTrue);
      expect(shows('coffee'), isFalse);
      expect(find.widgetWithText(ActiveFilterChip, 'Food'), findsOneWidget, reason: 'stacked');
      expect(find.widgetWithText(ActiveFilterChip, 'Split'), findsOneWidget);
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
      expect(find.widgetWithText(ActiveFilterChip, 'Groceries'), findsNothing, reason: 'the link sets the view');
      expect(find.widgetWithText(ActiveFilterChip, '3 Dec'), findsOneWidget);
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
      expect(find.widgetWithText(ActiveFilterChip, 'Spent'), findsOneWidget);
    });

    testWidgets('a date preset reads as its name', (t) async {
      await show(t);
      await openSheet(t);
      await tap(t, find.byKey(const ValueKey('filter-date-last7')));
      expect(applyLabel(t), 'Show 5 payments');
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.widgetWithText(ActiveFilterChip, 'Last 7 days'), findsOneWidget);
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
      expect(find.widgetWithText(ActiveFilterChip, '₹•••–₹•••'), findsOneWidget);
    });

    testWidgets('day totals are for the rows shown, not the whole day', (t) async {
      // 6 Dec: groceries ₹800 and food ₹100 (₹900 spent that day).
      final list = [...txns, txn('snack', at: DateTime(2026, 12, 6, 16), amount: 10000)];
      await show(t, list: list);
      expect(find.text('₹900'), findsOneWidget, reason: 'unfiltered: the whole day');
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      await tap(t, find.byKey(const ValueKey('filter-category-groceries')));
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.text('₹800'), findsOneWidget, reason: "the header (the row reads ₹800.00)");
      expect(find.text('₹900'), findsNothing);
    });

    testWidgets('received only: headers total what came in, under Received or All', (t) async {
      await show(t);
      await tap(t, find.widgetWithText(ActionChip, 'Received'));
      expect(find.text('+₹300'), findsOneWidget, reason: "6 Dec's header: what came in");
      // Under All, a category that finds only income: not "₹0".
      await tap(t, find.byKey(const ValueKey('activity-clear')));
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      await tap(t, find.byKey(const ValueKey('filter-category-income')));
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.text('+₹300'), findsOneWidget);
      expect(find.text('₹0'), findsNothing);
    });

    testWidgets('one regroup per filter change or keystroke, none on a rebuild with the same inputs', (t) async {
      await show(t);
      final before = ActivityGrouping.debugComputed;
      await tap(t, find.widgetWithText(ActionChip, 'Spent'));
      expect(ActivityGrouping.debugComputed - before, 1);
      // A real rebuild of the page (the theme changes), same payments list,
      // same search, same filters: no regroup.
      await t.pumpWidget(app(theme: Brightness.dark));
      await t.pumpAndSettle();
      final page = t.element(find.byType(TransactionsPage));
      expect(Theme.of(page).brightness, Brightness.dark, reason: 'the page did rebuild');
      expect(ActivityGrouping.debugComputed - before, 1);
      // One search keystroke: one regroup.
      await t.enterText(find.byType(TextField), 's');
      await t.pump();
      expect(ActivityGrouping.debugComputed - before, 2);
    });

    testWidgets('a "Last 7 days" filter moves with the clock: a payment two days later shows', (t) async {
      final day = DateTime(2026, 12, 7, 21);
      final later = txn('later', at: DateTime(2026, 12, 9, 8), amount: 4200);
      final list = [later, ...txns];
      await show(
        t,
        list: list,
        at: day,
        filters: const ActivityFilters(dates: DateRangeFilter.preset(DatePreset.last7)),
      );
      expect(shows('later'), isFalse, reason: 'not yet');
      expect(shows('dinner'), isTrue, reason: '3 Dec is in 1–7 Dec');
      await t.pumpWidget(app(list: list, at: DateTime(2026, 12, 9, 21)));
      await t.pumpAndSettle();
      expect(shows('later'), isTrue, reason: '3–9 Dec');
      expect(shows('bill'), isFalse, reason: '2 Dec dropped out');
      expect(find.widgetWithText(ActiveFilterChip, 'Last 7 days'), findsOneWidget);
    });

    testWidgets('a screen left open past midnight moves its preset on its own (one-shot timer)', (t) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var clock = DateTime(2026, 12, 8, 23, 59, 50);
      final later = txn('later', at: DateTime(2026, 12, 9, 0, 0, 30), amount: 4200);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: TransactionsPage(
              txns: [later, ...txns],
              clock: () => clock,
              initialFilters: const ActivityFilters(dates: DateRangeFilter.preset(DatePreset.last7)),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(shows('bill'), isTrue, reason: '2–8 Dec');
      expect(shows('later'), isFalse);
      // Midnight passes with nothing else happening: no new payment, no tap.
      clock = DateTime(2026, 12, 9, 0, 1);
      await t.pump(const Duration(seconds: 11));
      await t.pumpAndSettle();
      expect(shows('later'), isTrue, reason: '3–9 Dec');
      expect(shows('bill'), isFalse, reason: '2 Dec dropped out');
      // Disposing cancels the next day's timer (a pending timer fails the test).
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('fix wave M8: back from the background after midnight, the preset moves at once', (t) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var clock = DateTime(2026, 12, 8, 22);
      final later = txn('later', at: DateTime(2026, 12, 9, 0, 0, 30), amount: 4200);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: TransactionsPage(
              txns: [later, ...txns],
              clock: () => clock,
              initialFilters: const ActivityFilters(dates: DateRangeFilter.preset(DatePreset.last7)),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(shows('bill'), isTrue);
      // The phone slept through midnight: the timer (2 h of awake time) has
      // not fired; coming back shows the new day.
      clock = DateTime(2026, 12, 9, 7);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pump();
      expect(shows('later'), isTrue);
      expect(shows('bill'), isFalse);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('empty-state wording: presets, days, search and filters', (t) async {
      await show(
        t,
        at: DateTime(2027, 2, 20),
        filters: const ActivityFilters(dates: DateRangeFilter.preset(DatePreset.last7)),
      );
      expect(find.text('Nothing in the last 7 days.'), findsOneWidget);
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      await tap(t, find.byKey(const ValueKey('filter-date-thisMonth')));
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.text('Nothing this month.'), findsOneWidget);
      focus.open(ActivityRoute(day: DateTime(2027, 2, 20)));
      await t.pumpAndSettle();
      expect(find.text('Nothing today.'), findsOneWidget);
      focus.open(ActivityRoute(filter: ActivityFilter.received.name));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'coffee');
      await t.pumpAndSettle();
      expect(find.text('No payments match this search and these filters.'), findsOneWidget);
    });

    testWidgets('Custom after a preset keeps its exact bounds', (t) async {
      final list = [...txns, txn('almost', at: DateTime(2026, 12, 5, 9), amount: 19950)];
      await show(
        t,
        list: list,
        filters: const ActivityFilters(amount: AmountRange.under200),
      );
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      expect(applyLabel(t), 'Show 2 payments', reason: '₹150 and ₹199.50');
      await tap(t, find.byKey(const ValueKey('filter-amount-custom')));
      expect(t.widget<TextField>(find.byKey(const ValueKey('filter-amount-max'))).controller!.text, '199.99');
      expect(applyLabel(t), 'Show 2 payments', reason: 'nothing touched, nothing changed');
      await t.enterText(find.byKey(const ValueKey('filter-amount-max')), '199.5');
      await t.pumpAndSettle();
      expect(applyLabel(t), 'Show 2 payments', reason: '₹199.50 is included');
      await t.enterText(find.byKey(const ValueKey('filter-amount-max')), '199.49');
      await t.pumpAndSettle();
      expect(applyLabel(t), 'Show 1 payment');
    });

    testWidgets('a link that arrives while the sheet is open wins over "Show"', (t) async {
      await show(t);
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      await tap(t, find.byKey(const ValueKey('filter-category-groceries')));
      focus.open(ActivityRoute(day: DateTime(2026, 12, 3)));
      await t.pumpAndSettle();
      await tap(t, find.byKey(const ValueKey('filter-apply')));
      expect(find.widgetWithText(ActiveFilterChip, '3 Dec'), findsOneWidget, reason: "the link's view");
      expect(find.byKey(const ValueKey('activity-categories')), findsNothing);
      expect(shows('dinner'), isTrue);
    });

    testWidgets("each chip's × is a 48 px target with a plain tooltip", (t) async {
      await show(t, filters: const ActivityFilters(categories: {Category.food, Category.groceries}));
      final remove = find.descendant(
        of: find.byKey(const ValueKey('activity-categories')),
        matching: find.byKey(const ValueKey('remove')),
      );
      final size = t.getSize(remove);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(find.widgetWithText(ActiveFilterChip, 'Food +1'), findsOneWidget);
      expect(find.byTooltip('Remove Food and 1 more'), findsOneWidget);
      await tap(t, remove);
      expect(shows('refund'), isTrue);
    });

    testWidgets('a selected category chip draws its icon in onAccent on the accent fill (dark)', (t) async {
      await show(
        t,
        theme: Brightness.dark,
        filters: const ActivityFilters(categories: {Category.food}),
      );
      await tap(t, find.byKey(const ValueKey('activity-filters')));
      final c = AppColors.of(t.element(find.byType(FilterSheet)));
      final chip = find.byKey(const ValueKey('filter-category-food'));
      final icon = t.widget<Icon>(find.descendant(of: chip, matching: find.byIcon(Category.food.icon)));
      expect(icon.color, c.onAccent);
      expect(find.descendant(of: chip, matching: find.byType(CategoryBadge)), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('filter-category-groceries')),
          matching: find.byType(CategoryBadge),
        ),
        findsOneWidget,
        reason: 'unselected: the badge',
      );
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
