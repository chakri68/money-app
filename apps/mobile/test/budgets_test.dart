// All payments and budgets in this file are synthetic (the preview's sample data).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/budgets.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget, Period, budgetState;
import 'package:money_app/app/keypad.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/budgets/budgets_page.dart';
import 'package:money_app/preview/sample_snapshot.dart';

/// Budget writes, recorded.
class _Actions implements BudgetActions {
  final calls = <(Category?, int?)>[];
  @override
  Future<void> setBudget(Category? category, int? limitMinor) async => calls.add((category, limitMinor));
}

MoneySnapshot _with(List<MonthlyBudget> budgets) {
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
    budgets: budgets,
  );
}

void main() {
  Future<void> show(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), home: page));
    await t.pumpAndSettle();
  }

  test('colour follows the figures shown: less than a rupee over is near (₹0 left), a rupee over is over', () {
    final dec = Period.month(DateTime(2026, 12));
    BudgetTone tone(int spent) =>
        toneOf(budgetState(period: dec, limitMinor: 1000000, spentMinor: spent, now: DateTime(2026, 12, 24)));
    expect(tone(1000050), BudgetTone.near);
    expect(tone(1000100), BudgetTone.over);
    expect(tone(1000000), BudgetTone.near, reason: 'exactly used up');
  });

  group('TypedAmount (the shared keypad)', () {
    test('digits, a point, two decimals at most, backspace', () {
      var a = const TypedAmount();
      for (final k in ['1', '2', '.', '5', '0', '9']) {
        a = a.key(k);
      }
      expect((a.text, a.minor, a.shown), ('12.50', 1250, '₹12.50'));
      a = a.key('back').key('back');
      expect((a.text, a.minor), ('12.', 1200));
      expect(TypedAmount.of(1250).text, '12.5');
      expect(TypedAmount.of(3150000).shown, '₹31,500');
      expect(TypedAmount.of(0).isEmpty, isTrue);
    });
  });

  group('budget helpers', () {
    test('categories with recent spend come first, most first; income and transfers never', () {
      final order = [for (final (c, _) in budgetCategoriesBySpend(sampleSnapshot())) c];
      expect(order.first, Category.other, reason: 'rent and cash: the most in three months');
      expect(order, isNot(contains(Category.income)));
      expect(order, isNot(contains(Category.transfers)));
      expect(order.toSet(), budgetCategories.toSet());
    });

    test("the hint is last full month's spend rounded up to ₹500", () {
      final s = sampleSnapshot();
      expect(budgetSuggestion(s, null), 3150000, reason: 'October: ₹31,180');
      expect(budgetSuggestion(s, Category.food), 250000, reason: '₹2,350');
      expect(budgetSuggestion(s, Category.bills), isNull);
    });
  });

  group('Budgets page', () {
    testWidgets('none set: a button for the total; every category can be set', (t) async {
      final actions = _Actions();
      await show(t, BudgetsView(data: _with(const []), actions: actions));
      expect(find.text('No monthly budget'), findsOneWidget);
      expect(find.byKey(const ValueKey('budget-cat-food'), skipOffstage: false), findsOneWidget);
      expect(find.text('Set', skipOffstage: false), findsNWidgets(budgetCategories.length));
    });

    testWidgets('the total: the hint fills the amount only when tapped; Save sets it', (t) async {
      final actions = _Actions();
      await show(t, BudgetsView(data: _with(const []), actions: actions));
      await t.tap(find.byKey(const ValueKey('budget-total-set')));
      await t.pumpAndSettle();
      expect(find.byType(BudgetSheet), findsOneWidget);
      expect(find.text('₹0'), findsOneWidget, reason: 'never filled in by itself');
      expect(find.textContaining('based on October'), findsOneWidget);
      expect(find.byKey(const ValueKey('key-.')), findsNothing, reason: 'whole rupees');
      await t.tap(find.byKey(const ValueKey('budget-hint')));
      await t.pump();
      expect(find.text('₹31,500'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('budget-save')));
      await t.pumpAndSettle();
      expect(actions.calls, [(null, 3150000)]);
      expect(find.byType(BudgetSheet), findsNothing);
    });

    testWidgets('a set budget shows where it stands; it can be changed or removed', (t) async {
      final actions = _Actions();
      await show(
        t,
        BudgetsView(
          data: _with(const [
            MonthlyBudget(limitMinor: 3200000),
            MonthlyBudget(category: 'groceries', limitMinor: 400000),
          ]),
          actions: actions,
        ),
      );
      expect(find.text('No monthly budget'), findsNothing);
      expect(find.text('₹8,936'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('budget-cat-groceries')));
      await t.pumpAndSettle();
      expect(find.text('Groceries budget'), findsOneWidget);
      expect(find.text('₹4,000'), findsWidgets);
      final save = t.widget<FilledButton>(find.byKey(const ValueKey('budget-save')));
      expect(save.onPressed, isNull, reason: 'unchanged');
      await t.tap(find.byKey(const ValueKey('budget-remove')));
      await t.pumpAndSettle();
      expect(actions.calls, [(Category.groceries, null)]);
    });
  });
}
