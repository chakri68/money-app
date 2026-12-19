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

/// Over only as shown (`BudgetState.shown`: a full rupee past the limit),
/// so a red bar always sits beside "₹X over", never "₹0 left"; less than a
/// rupee over is near (100% reached).
BudgetTone toneOf(BudgetState s) => s.shown.over
    ? BudgetTone.over
    : (s.crossed.isNotEmpty || s.aheadOfPace ? BudgetTone.near : BudgetTone.onTrack);

/// Categories a budget can be set for: spending ones (not income or
/// transfers between your own accounts), not hidden, and the owner's own.
List<Category> get budgetCategories => [
  for (final c in _budgetBuiltIns)
    if (!c.hidden) c,
  ...Category.ownCategories,
];

const _budgetBuiltIns = [
  Category.food,
  Category.groceries,
  Category.transport,
  Category.shopping,
  Category.bills,
  Category.subscriptions,
  Category.loans,
  Category.cash,
  Category.gifts,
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
/// Their `crossed` uses the default thresholds (80, 100): on screen they
/// only colour a budget amber ("near"); the alerts use `Prefs.alertThresholds`.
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

/// The alert for [line] at [now]: the highest of [thresholds] reached
/// this month (one nudge when 80% and 100% are reached at once), or null
/// below the first. Keyed `budget:<yyyy-mm>:<budget id>:<limit>:<threshold>`:
/// once a month per budget, limit and threshold (NudgeCenter's dedupe; the
/// kind's window is longer than a month), and a changed limit re-arms its
/// alerts. Never backwards: it is covered by ([Nudge.coveredBy]) every higher
/// threshold's key for the same month, budget and limit, so after 100% an
/// 80% never follows (spend moved out of a category, a payment deleted).
/// The title names no amount and the lock screen shows only "Budget
/// update"; the body has whole-rupee figures ([BudgetState.shown]) and no
/// days left (a nudge held overnight would be a day off). A tap opens the
/// Budgets page.
///
/// [loud] is the same budget's line over the payments that may set off a
/// nudge (without the statement-only ones, F4f review M6): the threshold
/// told is the one it reached; the figures stay [line]'s, all payments.
Nudge? budgetNudge(
  BudgetLine line, {
  required DateTime now,
  List<int> thresholds = const [80, 100],
  BudgetLine? loud,
}) {
  final s = line.state;
  final t = (loud ?? line).state.highestCrossed;
  if (t == null) return null;
  final b = line.budget;
  final shown = s.shown;
  final name = budgetName(b);
  final month = '${s.period.start.year}-${s.period.start.month.toString().padLeft(2, '0')}';
  String key(int threshold) => 'budget:$month:${b.id}:${b.limitMinor}:$threshold';
  return Nudge(
    kind: NudgeKind.budget,
    title: t >= 100 ? '${_capital(name)} used up' : '$t% of your $name used',
    body: shown.over
        ? '${rupees(-shown.leftMinor)} over ${rupees(shown.limitMinor)} this month.'
        : '${rupees(shown.leftMinor)} left of ${rupees(shown.limitMinor)} this month.',
    dedupeKey: key(t),
    coveredBy: [
      for (final h in thresholds)
        if (h > t) key(h),
    ],
    // One notification per budget: 100% replaces 80% on screen.
    tag: 'budget:$month:${b.id}',
    route: const BudgetRoute(),
    createdAt: now,
  );
}

/// "₹1,250" from paise (paise dropped, as the Overview's compact amounts).
String rupees(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.\d\d$'), '');

String _capital(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
