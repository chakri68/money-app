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

/// A digest time before this (minutes after midnight, 12:00) sums up the
/// previous day, or the seven days up to it: a morning summary of today so
/// far would almost always be empty.
const digestMorningUntil = 12 * 60;

/// Whether [schedule]'s time sums up the day before (a morning time).
bool digestSumsUpPreviousDay(DigestSchedule schedule) => schedule.minute < digestMorningUntil;

/// What a digest at [at] sums up: daily, that local day; weekly, the seven
/// days ending on [at]'s day (Monday to Sunday for the default Sunday). A
/// morning time ([digestSumsUpPreviousDay]) sums up the day before [at], or
/// the seven days ending the day before.
Period digestPeriodOf(DigestSchedule schedule, DateTime at) {
  final l = at.toLocal();
  final day = digestSumsUpPreviousDay(schedule) ? DateTime(l.year, l.month, l.day - 1) : DateTime(l.year, l.month, l.day);
  return switch (schedule.cadence) {
    DigestCadence.daily => Period.day(day),
    DigestCadence.weekly => Period.week(day, firstDay: day.weekday % 7 + 1),
  };
}

/// The last local day of [p] (its end is exclusive).
DateTime lastDayOf(Period p) => DateTime(p.end.year, p.end.month, p.end.day - 1);

/// The digest's dedupe key: the scheduled occurrence it is for,
/// `digest:day:2026-12-03` or `digest:week:2026-12-06` ([at]'s local date,
/// as `JobRunner`'s period). One summary per occurrence, whatever the job's
/// runs. Moving the weekly day within a week is a new occurrence: its
/// summary comes too, even though its window overlaps the last one's (an
/// overlap beats days never summed up).
String digestKeyOf(DigestCadence cadence, DateTime at) => switch (cadence) {
  DigestCadence.daily => 'digest:day:${dayKey(at)}',
  DigestCadence.weekly => 'digest:week:${dayKey(at)}',
};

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
/// The day is named for when it will show (now, or when quiet hours end):
/// "Today", "Yesterday" (a morning summary, or one held overnight), else
/// its date; a week is "This week" only on its last day, else its dates.
///
/// The lock screen shows the kind's line only (no amounts or payees); a
/// tap opens Activity at that day or week, money spent only, or Review when
/// nothing was spent and only Review has something.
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
  final last = lastDayOf(period);
  final d = digestOf(payments, period, now: now, trackedFrom: trackedFrom, lookback: 1, top: weekly ? 2 : 1);
  if (d.isEmpty && toReview <= 0) return null;

  // When it will show: now, or when the quiet hours holding it end.
  final shows = quiet.endAfter(now).toLocal();
  final showDay = DateTime(shows.year, shows.month, shows.day);
  final String when;
  if (weekly) {
    when = last == showDay ? 'This week' : _days(period.start, last);
  } else if (period.start == showDay) {
    when = 'Today';
  } else if (period.start == DateTime(showDay.year, showDay.month, showDay.day - 1)) {
    when = 'Yesterday';
  } else {
    when = '${_weekday(period.start)} ${_dayMonth(period.start)}';
  }
  final title = d.isEmpty
      ? switch (when) {
          'Today' || 'Yesterday' || 'This week' => 'Nothing spent ${when.toLowerCase()}',
          _ => 'Nothing spent: $when',
        }
      : '$when: ${rupees(d.totalShownMinor)} spent · ${d.count} ${d.count == 1 ? 'payment' : 'payments'}';

  final lines = <String>[
    if (weekly) ?_change(d),
    if (!d.isEmpty) ?_where(d, weekly: weekly),
    ?_pace(payments, budgets, now: now, last: last, trackedFrom: trackedFrom),
    if (toReview > 0) '$toReview to review',
  ];
  return Nudge(
    kind: NudgeKind.digest,
    title: title,
    body: lines.join('\n'),
    dedupeKey: digestKeyOf(schedule.cadence, at),
    // One summary on screen: a new one replaces the last.
    tag: 'digest',
    route: d.isEmpty
        // Only Review has something: an empty day would open on nothing.
        ? const ReviewRoute()
        : weekly
        ? ActivityRoute.range(period.start, last, filter: ActivityFilter.spent.name)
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
  String amount(Group g) => rupees(floorToRupee(g.totalMinor));
  if (!weekly || top.length == 1) return 'Most on ${label(top.first.key)}: ${amount(top.first)}';
  return 'Most on ${[for (final g in top) '${label(g.key)} ${amount(g)}'].join(' · ')}';
}

/// The monthly budget's pace (the total budget only), as the Overview
/// shows it: "₹8,896 left this month · ₹329/day", or "₹1,200 over this
/// month's budget". For a window that ended in an earlier month than [now]
/// (a morning summary of the 30th, a late one), that month's budget at its
/// end: "₹420 left in November's budget", never the new month's.
String? _pace(
  List<Payment> payments,
  List<MonthlyBudget> budgets, {
  required DateTime now,
  required DateTime last,
  DateTime? trackedFrom,
}) {
  if (!budgets.any((b) => b.category == null)) return null;
  now = now.toLocal();
  final sameMonth = now.year == last.year && now.month == last.month;
  final at = sameMonth ? now : DateTime(last.year, last.month, last.day, 23, 59, 59);
  final lines = monthlyBudgets(monthToDate(payments, now: at, trackedFrom: trackedFrom), budgets, now: at);
  final total = lines.where((l) => l.budget.category == null).firstOrNull;
  if (total == null) return null;
  final s = total.state.shown;
  if (!sameMonth) {
    final month = _monthNames[last.month - 1];
    return s.over
        ? "${rupees(-s.leftMinor)} over $month's budget"
        : "${rupees(s.leftMinor)} left in $month's budget";
  }
  if (s.over) return "${rupees(-s.leftMinor)} over this month's budget";
  if (s.daysLeft <= 0 || s.perDayMinor <= 0) return '${rupees(s.leftMinor)} left this month';
  return '${rupees(s.leftMinor)} left this month · ${rupees(s.perDayMinor)}/day';
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _weekday(DateTime d) => _weekdays[d.weekday - 1];

/// "16–22 Nov", or "30 Nov – 6 Dec" (as Activity's chip).
String _days(DateTime from, DateTime to) => from.year == to.year && from.month == to.month
    ? '${from.day}–${_dayMonth(to)}'
    : '${_dayMonth(from)} – ${_dayMonth(to)}';
