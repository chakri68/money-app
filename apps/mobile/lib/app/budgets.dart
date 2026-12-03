/// Budgets (T8): monthly limits for all spend and per category, set in
/// Prefs (F5), figured by insights (F1, `monthlyBudgets`), shown on the
/// Overview and the Budgets page, and alerted at 80% and 100% by the
/// insights job through NudgeCenter (F3). This file is the feature's thin
/// layer: what a budget is called, how its state reads, which categories
/// can have one, and the alert's words. Pure: no storage, no capture.
library;

import 'package:money_domain/money_domain.dart' show formatInr;

import 'insights.dart';
import 'nudges/nudge.dart';
import 'routes.dart';
import 'snapshot.dart';

/// Setting and removing budgets (one small write on a tap; the screens
/// reload). The phone writes `Prefs.budgets`; the preview, its in-memory
/// Prefs.
abstract interface class BudgetActions {
  /// Sets the monthly budget for [category] (null: the total) to
  /// [limitMinor] paise, or removes it when [limitMinor] is null.
  Future<void> setBudget(Category? category, int? limitMinor);
}

/// How a budget is doing, for its colour: on track (the accent), near
/// (amber: a threshold reached, or spending ahead of an even pace) or over
/// (the muted red).
enum BudgetTone { onTrack, near, over }

BudgetTone toneOf(BudgetState s) => s.over
    ? BudgetTone.over
    : (s.crossed.isNotEmpty || s.aheadOfPace ? BudgetTone.near : BudgetTone.onTrack);

/// Categories a budget can be set for: spending ones (not income or
/// transfers between your own accounts).
const budgetCategories = [
  Category.food,
  Category.groceries,
  Category.transport,
  Category.shopping,
  Category.bills,
  Category.subscriptions,
  Category.investments,
  Category.other,
];

/// The [Category] of [budget], or null for the total.
Category? categoryOfBudget(MonthlyBudget budget) => switch (budget.category) {
  final key? => categoryOfKey(key),
  null => null,
};

/// The snapshot's budgets with where each stands this month (insights over
/// the Overview's own figures, so they agree to the paise): the total
/// first, then categories.
List<BudgetLine> budgetLinesOf(MoneySnapshot data) =>
    data.budgets.isEmpty ? const [] : monthlyBudgets(data.figures, data.budgets, now: data.asOf);

/// The total budget's line, if one is set.
BudgetLine? totalBudgetOf(List<BudgetLine> lines) => lines.where((l) => l.budget.category == null).firstOrNull;

/// The category budgets' lines.
List<BudgetLine> categoryBudgetsOf(List<BudgetLine> lines) => [
  for (final l in lines)
    if (l.budget.category != null) l,
];

/// Spending categories, those with spend in the last three months (this
/// one included) first, most first; then the rest in their usual order.
List<(Category, int)> budgetCategoriesBySpend(MoneySnapshot data) {
  final now = data.asOf;
  final from = DateTime(now.year, now.month - 2);
  final recent = evaluate(
    SpendQuery(period: Period.custom(from, DateTime(now.year, now.month + 1)), groupBy: GroupBy.category),
    paymentsOf(data.txns),
  );
  final spent = <Category, int>{};
  for (final g in recent.groups) {
    final c = categoryOfKey(g.key);
    spent[c] = (spent[c] ?? 0) + g.totalMinor;
  }
  final used = [
    for (final c in budgetCategories)
      if ((spent[c] ?? 0) > 0) c,
  ]..sort((a, b) => spent[b]!.compareTo(spent[a]!));
  return [
    for (final c in used) (c, spent[c]!),
    for (final c in budgetCategories)
      if (!used.contains(c)) (c, 0),
  ];
}

/// A starting figure for [category]'s budget (null: the total): last full
/// month's spend rounded up to ₹500 (insights), or null when unknown. A
/// hint the user taps, never set by itself.
int? budgetSuggestion(MoneySnapshot data, Category? category) => suggestedBudget(
  paymentsOf(data.txns),
  now: data.asOf,
  category: category?.name,
  trackedFrom: data.trackedFrom,
);

/// What a budget is called in a sentence: "monthly budget", "Food budget".
String budgetName(MonthlyBudget budget) => switch (categoryOfBudget(budget)) {
  final c? => '${c.label} budget',
  null => 'monthly budget',
};

/// The alert for [line] at [now]: the highest threshold reached this month
/// (one nudge when 80% and 100% are reached at once), or null below the
/// first. Keyed `budget:<yyyy-mm>:<budget id>:<threshold>`, so it shows
/// once a month per budget and threshold (NudgeCenter's dedupe; the
/// kind's window is longer than a month). The title names no amount and
/// the lock screen shows only "Budget update"; the body has the figures.
/// A tap opens the Budgets page.
Nudge? budgetNudge(BudgetLine line, {required DateTime now}) {
  final s = line.state;
  final t = s.highestCrossed;
  if (t == null) return null;
  final b = line.budget;
  final name = budgetName(b);
  final month = '${s.period.start.year}-${s.period.start.month.toString().padLeft(2, '0')}';
  final days = s.daysLeft == 1 ? '1 day' : '${s.daysLeft} days';
  return Nudge(
    kind: NudgeKind.budget,
    title: t >= 100 ? '${_capital(name)} used up' : '$t% of your $name used',
    body: s.over
        ? '${rupees(-s.leftMinor)} over ${rupees(b.limitMinor)} this month.'
        : '${rupees(s.leftMinor)} left of ${rupees(b.limitMinor)}'
              '${s.daysLeft > 0 ? ' for $days' : ''}.',
    dedupeKey: 'budget:$month:${b.id}:$t',
    // One notification per budget: 100% replaces 80% on screen.
    tag: 'budget:$month:${b.id}',
    route: const BudgetRoute(),
    createdAt: now,
  );
}

/// "₹1,250" from paise (paise dropped, as the Overview's compact amounts).
String rupees(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.\d\d$'), '');

String _capital(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
