import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget;
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/budgets/budget_widgets.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/preview/sample_snapshot.dart';

/// Overview and Activity layout (UI-2 fix wave): the daily chart early in
/// the month, large text, the comparison's words, motion that does not
/// replay, privacy on the pear card.
void main() {
  void phone(WidgetTester t, {double width = 412}) {
    t.view.physicalSize = Size(width * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Widget app(Widget page, {bool reduceMotion = false, double scale = 1, ValueNotifier<bool>? privacy}) {
    Widget body = Scaffold(body: page);
    if (privacy != null) body = PrivacyMode(notifier: privacy, child: body);
    return MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion, textScaler: TextScaler.linear(scale)),
          child: body,
        ),
      ),
    );
  }

  MoneySnapshot withBudget(int limitMinor) {
    final s = sampleSnapshot();
    return MoneySnapshot(
      month: s.month,
      spentMinor: s.spentMinor,
      spentLastMonthMinor: s.spentLastMonthMinor,
      incomeMinor: s.incomeMinor,
      dailySpendMinor: s.dailySpendMinor,
      upcoming: s.upcoming,
      coverage: s.coverage,
      people: s.people,
      txns: s.txns,
      review: s.review,
      asOf: s.asOf,
      budgets: [MonthlyBudget(limitMinor: limitMinor)],
    );
  }

  group('daily chart', () {
    test('the month\'s day slots: day 1 is one narrow bar, as wide as on day 24', () {
      final l = dailyBarLayout(31, 360);
      expect(l.bar, lessThan(360 / 20));
      expect(l.bar * 31 + l.gap * 30, closeTo(360, 0.001));
      // At least 14 slots, even in a short month.
      expect(dailyBarLayout(28, 360).bar, lessThan(360 / 14));
    });

    for (final values in [
      [42000],
      [42000, 18000],
    ]) {
      testWidgets('day ${values.length}: draws and says the range and today', (t) async {
        phone(t);
        await t.pumpWidget(app(DailyChart(values: values, month: DateTime(2026, 12))));
        expect(t.takeException(), isNull);
        final label = t.getSemantics(find.byType(DailyChart)).label;
        expect(label, contains(values.length == 1 ? '1 December' : '1 to 2 December'));
        expect(label, contains('Highest on 1 December, ₹420'));
        expect(label, contains('Today ₹${values.length == 1 ? 420 : 180}'));
      });
    }

    testWidgets('privacy mode: the chart says no amounts', (t) async {
      phone(t);
      await t.pumpWidget(
        app(
          DailyChart(values: const [42000, 18000], month: DateTime(2026, 12)),
          privacy: ValueNotifier(true),
        ),
      );
      final label = t.getSemantics(find.byType(DailyChart)).label;
      expect(label, contains('Highest on 1 December'));
      expect(label, isNot(contains('₹')));
    });

    testWidgets('new data animates, and lands at once with reduced motion', (t) async {
      phone(t);
      List<double> drawn() =>
          (t
                      .widget<CustomPaint>(
                        find.descendant(of: find.byType(DailyChart), matching: find.byType(CustomPaint)),
                      )
                      .painter!
                  as DailyBarsPainter)
              .heights;
      for (final reduce in [false, true]) {
        await t.pumpWidget(
          app(
            DailyChart(values: const [100, 200], month: DateTime(2026, 12)),
            reduceMotion: reduce,
          ),
        );
        await t.pumpAndSettle();
        await t.pumpWidget(
          app(
            DailyChart(values: const [100, 200, 400], month: DateTime(2026, 12)),
            reduceMotion: reduce,
          ),
        );
        await t.pump(const Duration(milliseconds: 16));
        // The new day grows from 0 to the top; at once with reduced motion.
        if (reduce) {
          expect(drawn().last, 1, reason: 'reduced motion: instant');
        } else {
          expect(drawn().last, lessThan(1), reason: 'animates');
        }
        await t.pumpAndSettle();
        expect(drawn(), [0.25, 0.5, 1.0]);
      }
    });
  });

  group('comparison line', () {
    testWidgets('rounded to 0% it is "about" the same; arrows are not read', (t) async {
      phone(t);
      await t.pumpWidget(app(const ComparisonLine(pct: 0, against: 'October')));
      expect(find.text('About the same as this time in October'), findsOneWidget);
      await t.pumpWidget(app(const ComparisonLine(pct: -26, against: 'October')));
      expect(find.text('↘ 26% less than this time in October'), findsOneWidget);
      expect(t.getSemantics(find.byType(ComparisonLine)).label, '26% less than this time in October');
    });
  });

  group('large text (2×)', () {
    testWidgets('Overview with a budget: nothing overflows, the per-day figure is kept', (t) async {
      phone(t, width: 360);
      await t.pumpWidget(app(OverviewPage(data: withBudget(3200000), onBudget: () {}), scale: 2));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // The list builds lazily: at 2× the card is below the first screen.
      await t.scrollUntilVisible(
        find.textContaining('/day for', findRichText: true),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('/day for', findRichText: true), findsOneWidget);
      // Amounts inline in the card's line are scaled once (by the line), not
      // twice: no taller than the "Left to spend" label above them.
      final card = find.byType(BudgetHeroCard);
      final spent = find.descendant(of: card, matching: find.text('₹23,064'));
      expect(t.getSize(spent).height, lessThan(t.getSize(find.text('Left to spend')).height));
      // Section headings grow: "Recent" is not clipped to a fixed height.
      await t.scrollUntilVisible(find.text('Recent'), 200, scrollable: find.byType(Scrollable).first);
      expect(t.getSize(find.text('Recent')).height, greaterThan(40));
      expect(t.takeException(), isNull);
    });

    testWidgets('over budget at 2×: the alert chip and "₹Z over" fit', (t) async {
      phone(t, width: 360);
      await t.pumpWidget(app(OverviewPage(data: withBudget(2200000)), scale: 2));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('overview-budget-over')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('overview-budget-over')), findsOneWidget);
    });
  });

  testWidgets('privacy mode blurs every amount on the pear card and in Recent', (t) async {
    phone(t);
    await t.pumpWidget(app(OverviewPage(data: withBudget(3200000)), privacy: ValueNotifier(true)));
    await t.pumpAndSettle();
    final card = find.byType(BudgetHeroCard);
    final amounts = find.descendant(of: card, matching: find.byType(Amount)).evaluate().length;
    expect(amounts, greaterThanOrEqualTo(4), reason: 'left, the limit, spent, per day');
    expect(find.descendant(of: card, matching: find.byType(ImageFiltered)), findsNWidgets(amounts));
    final row = find.byType(TxnRow).first;
    expect(find.descendant(of: row, matching: find.byType(ImageFiltered)), findsOneWidget);
  });

  testWidgets('"Other" payments show the payee\'s initial; others their category icon', (t) async {
    phone(t);
    final person = Txn(
      at: DateTime(2026, 11, 24, 9),
      title: 'ramesh Kumar',
      amountMinor: 14000,
      category: Category.other,
    );
    final food = Txn(at: DateTime(2026, 11, 24, 8), title: 'Swiggy', amountMinor: 64800, category: Category.food);
    await t.pumpWidget(app(Column(children: [TxnRow(person), TxnRow(food)])));
    expect(find.descendant(of: find.byType(CategoryBadge).first, matching: find.text('R')), findsOneWidget);
    expect(
      find.descendant(of: find.byType(CategoryBadge).last, matching: find.byIcon(Icons.restaurant)),
      findsOneWidget,
    );
  });

  testWidgets('Activity: rows on screen at first never animate; a new payment fades in once', (t) async {
    phone(t);
    Txn pay(String id, int h) =>
        Txn(id: id, at: DateTime(2026, 11, 24, h), title: 'Payee $id', amountMinor: 10000, category: Category.food);
    final first = [pay('a', 9), pay('b', 8)];
    double opacityOf(String title) =>
        t.widget<Opacity>(find.ancestor(of: find.text(title), matching: find.byType(Opacity)).first).opacity;
    await t.pumpWidget(app(TransactionsPage(txns: first, now: DateTime(2026, 11, 24, 21))));
    await t.pump();
    expect(opacityOf('Payee a'), 1);
    expect(opacityOf('Payee b'), 1);

    final more = [pay('c', 10), ...first];
    await t.pumpWidget(app(TransactionsPage(txns: more, now: DateTime(2026, 11, 24, 21))));
    await t.pump(const Duration(milliseconds: 20));
    expect(opacityOf('Payee c'), lessThan(1), reason: 'arrived: fades in');
    expect(opacityOf('Payee a'), 1, reason: 'was there: does not animate');
    await t.pumpAndSettle();
    expect(opacityOf('Payee c'), 1);

    // A rebuild with the same payments replays nothing.
    await t.pumpWidget(app(TransactionsPage(txns: [...more], now: DateTime(2026, 11, 24, 21))));
    await t.pump(const Duration(milliseconds: 20));
    expect(opacityOf('Payee c'), 1);
    expect(opacityOf('Payee a'), 1);
  });
}
