/// The spending summary (T9): a daily or weekly digest posted by the
/// `digest` job (F6) through NudgeCenter (F3), opening Activity at that day
/// or week (F4). This file is the feature's thin layer: which window a
/// digest sums up, its dedupe key, and its words. Every figure comes from
/// insights (`digestOf`, `monthlyBudgets`, F1) and is shown in whole rupees
/// derived from each other (`Digest.totalShownMinor`/`changeShownMinor`,
/// `BudgetState.shown`). Pure: no storage, no capture, no clock.
library;

import 'budgets.dart' show rupees;
import 'insights.dart';
import 'jobs/job_plan.dart' show dayKey;
import 'nudges/nudge.dart';
import 'prefs.dart';
import 'routes.dart';

/// What a digest at [at] sums up: daily, that local day; weekly, the seven
/// days ending on [at]'s day (Monday to Sunday for the default Sunday).
Period digestPeriodOf(DigestSchedule schedule, DateTime at) => switch (schedule.cadence) {
  DigestCadence.daily => Period.day(at),
  DigestCadence.weekly => Period.week(at, firstDay: at.toLocal().weekday % 7 + 1),
};

/// The last local day of [p] (its end is exclusive).
DateTime lastDayOf(Period p) => DateTime(p.end.year, p.end.month, p.end.day - 1);

/// The digest's dedupe key: `digest:2026-12-03` for a day, `digest:2026-W49`
/// (the ISO week of its last day) for a week. One digest per day or per
/// week, whatever the job's runs (NudgeCenter dedupes; JobRunner posts once
/// per period). Changing the weekday within a week does not send a second
/// one for overlapping days.
String digestKeyOf(DigestCadence cadence, Period period) => switch (cadence) {
  DigestCadence.daily => 'digest:${dayKey(period.start)}',
  DigestCadence.weekly => 'digest:${isoWeekOf(lastDayOf(period))}',
};

/// `2026-W49`: the ISO 8601 week of [day] (weeks start on Monday; week 1
/// holds the year's first Thursday).
String isoWeekOf(DateTime day) {
  final d = day.toLocal();
  // The Thursday of its week decides the year.
  final thursday = DateTime.utc(d.year, d.month, d.day + DateTime.thursday - d.weekday);
  final week = thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7 + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

/// The digest for the time [at] (`dueDigestAt`), made at [now], over the
/// screens' [payments] (from the Track-from date, [trackedFrom]); null when
/// nothing was spent in its window and nothing waits in Review ([toReview]):
/// a quiet day sends nothing.
///
/// Daily: "Today: ₹1,240 spent · 3 payments", then the top category (or,
/// for a single payment, its payee), the monthly budget's pace when one is
/// set, and what waits in Review. Weekly: "This week: …", then the change
/// from last week up to the same day and time (only when last week was
/// tracked from its start), the top two categories, the pace and Review.
/// "Today" and "This week" only when it shows now; a digest made late, or
/// one quiet hours will hold until the morning, names its day or week.
///
/// The lock screen shows the kind's line only (no amounts or payees); a
/// tap opens Activity at that day or week, money spent only.
Nudge? digestNudge({
  required DigestSchedule schedule,
  required DateTime at,
  required DateTime now,
  required List<Payment> payments,
  DateTime? trackedFrom,
  List<MonthlyBudget> budgets = const [],
  int toReview = 0,
  QuietHours quiet = const QuietHours(),
}) {
  final weekly = schedule.cadence == DigestCadence.weekly;
  final period = digestPeriodOf(schedule, at);
  final d = digestOf(payments, period, now: now, trackedFrom: trackedFrom, lookback: 1, top: weekly ? 2 : 1);
  if (d.isEmpty && toReview <= 0) return null;

  final current = period.contains(now.toLocal()) && !quiet.contains(now);
  final when = weekly
      ? (current ? 'This week' : _days(period.start, lastDayOf(period)))
      : (current ? 'Today' : '${_weekday(period.start)} ${_dayMonth(period.start)}');
  final title = d.isEmpty
      ? (current ? 'Nothing spent ${weekly ? 'this week' : 'today'}' : 'Nothing spent: $when')
      : '$when: ${rupees(d.totalShownMinor)} spent · ${d.count} ${d.count == 1 ? 'payment' : 'payments'}';

  final lines = <String>[
    if (weekly) ?_change(d),
    if (!d.isEmpty) ?_where(d, weekly: weekly),
    ?_pace(payments, budgets, now: now, trackedFrom: trackedFrom),
    if (toReview > 0) '$toReview to review',
  ];
  return Nudge(
    kind: NudgeKind.digest,
    title: title,
    body: lines.join('\n'),
    dedupeKey: digestKeyOf(schedule.cadence, period),
    // One summary on screen: a new one replaces the last.
    tag: 'digest',
    route: weekly
        ? ActivityRoute.range(period.start, lastDayOf(period), filter: ActivityFilter.spent.name)
        : ActivityRoute(day: period.start, filter: ActivityFilter.spent.name),
    createdAt: now,
  );
}

/// "₹910 more than last week (₹7,540)": whole rupees that add up.
String? _change(Digest d) {
  final change = d.changeShownMinor;
  final usual = d.usualShownMinor;
  if (change == null || usual == null) return null;
  if (change == 0) return 'Same as last week';
  return '${rupees(change.abs())} ${change > 0 ? 'more' : 'less'} than last week (${rupees(usual)})';
}

/// Daily: "Most on Food: ₹820", or for one payment "Swiggy · Food".
/// Weekly: "Most on Food ₹3,200 · Shopping ₹1,900".
String? _where(Digest d, {required bool weekly}) {
  String label(String key) => categoryOfKey(key).label;
  if (!weekly && d.count == 1) {
    final p = d.biggest;
    if (p == null) return null;
    final payee = p.payee?.trim();
    final category = label(p.category);
    return payee == null || payee.isEmpty || payee == category ? category : '$payee · $category';
  }
  final top = d.topCategories;
  if (top.isEmpty) return null;
  if (!weekly || top.length == 1) return 'Most on ${label(top.first.key)}: ${rupees(top.first.totalMinor ~/ 100 * 100)}';
  return 'Most on ${[for (final g in top) '${label(g.key)} ${rupees(g.totalMinor ~/ 100 * 100)}'].join(' · ')}';
}

/// The monthly budget's pace (the total budget only), as the Overview
/// shows it: "₹8,896 left this month · ₹329/day", or "₹1,200 over this
/// month's budget".
String? _pace(List<Payment> payments, List<MonthlyBudget> budgets, {required DateTime now, DateTime? trackedFrom}) {
  if (!budgets.any((b) => b.category == null)) return null;
  final lines = monthlyBudgets(monthToDate(payments, now: now, trackedFrom: trackedFrom), budgets, now: now);
  final total = lines.where((l) => l.budget.category == null).firstOrNull;
  if (total == null) return null;
  final s = total.state.shown;
  if (s.over) return "${rupees(-s.leftMinor)} over this month's budget";
  if (s.daysLeft <= 0 || s.perDayMinor <= 0) return '${rupees(s.leftMinor)} left this month';
  return '${rupees(s.leftMinor)} left this month · ${rupees(s.perDayMinor)}/day';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _weekday(DateTime d) => _weekdays[d.weekday - 1];

/// "16–22 Nov", or "30 Nov – 6 Dec" (as Activity's chip).
String _days(DateTime from, DateTime to) => from.year == to.year && from.month == to.month
    ? '${from.day}–${_dayMonth(to)}'
    : '${_dayMonth(from)} – ${_dayMonth(to)}';
