/// Subscriptions and renewals (T10): what renews when, a thin layer over
/// the foundations (ADR-005). Which recurrences are subscriptions, their
/// dates and prices come from insights (`isSubscription`, `findRecurrences`)
/// as the insights job saved them (`SavedInsights.recurrences`, read once per
/// snapshot: `MoneySnapshot.recurrences`); the monthly figure is insights'
/// `monthlyEquivalentMinor`; "Not a subscription" is payee memory's flag;
/// the heads-ups are [Nudge]s the reminders job posts through `NudgeCenter`
/// and they open [SubscriptionsRoute]. This file only picks and words them.
/// Pure Dart over the app's types: the preview uses it too.
library;

import 'package:money_domain/money_domain.dart' show formatInr;

import 'card_bills.dart' show upcomingBills;
import 'insights.dart';
import 'jobs/job_plan.dart' show dayKey;
import 'jobs/saved_insights.dart';
import 'nudges/nudge.dart';
import 'payee_memory.dart';
import 'routes.dart';
import 'snapshot.dart';

/// One subscription as the screens show it: a saved recurrence insights
/// called a subscription, with the user's name for its payee.
final class Subscription {
  const Subscription(this.recurrence, {required this.title});
  final SavedRecurrence recurrence;

  /// The name the user gave the payee, else the payments' display name.
  /// Display only: the payee is always [payee] (its derived key).
  final String title;

  /// Payee memory's key for it (payments out, keyed by the derived name).
  PayeeRef get payee => PayeeRef.named(recurrence.payeeKey, credit: false)!;
  Cadence get cadence => recurrence.cadence;

  /// What the next one should cost (insights' current price).
  int get amountMinor => recurrence.currentMinor;
  DateTime get nextAt => recurrence.nextAt;

  /// No payment came by the expected date plus half a cadence.
  bool get stopped => recurrence.lapsed;
  /// The price went up with the newest payment (the moment to say so).
  bool get priceWentUp => recurrence.priceWentUp;

  /// The price went up recently as of [now] (the screen's pill:
  /// `SavedRecurrence.priceRoseAsOf`).
  bool priceRoseAsOf(DateTime now) => recurrence.priceRoseAsOf(now);
  int? get previousMinor => recurrence.previousMinor;

  /// Through a mandate or AutoPay.
  bool get mandate => recurrence.mandate;

  /// The newest payment's id (its sheet).
  String? get lastId => recurrence.lastId;
}

/// The Subscriptions screen's content: the [live] ones (soonest first), the
/// [stopped] ones (most recently paid first), what the live ones cost a
/// month together ([monthlyMinor], one rounding: insights'), and the
/// [hidden] ones: insights calls them subscriptions, the user said they are
/// not (by name; they can be shown again).
final class Subscriptions {
  const Subscriptions({this.live = const [], this.stopped = const [], this.hidden = const [], this.monthlyMinor = 0});
  static const none = Subscriptions();

  final List<Subscription> live;
  final List<Subscription> stopped;
  final List<Subscription> hidden;
  final int monthlyMinor;

  /// None listed (hidden ones aside).
  bool get isEmpty => live.isEmpty && stopped.isEmpty;
}

/// The subscriptions among [recurrences] (as the insights job saved them),
/// the payees the user said are not one ([choices], payee memory) apart.
Subscriptions subscriptionsOf(List<SavedRecurrence> recurrences, Map<PayeeRef, PayeeChoices> choices) {
  final live = <Subscription>[];
  final stopped = <Subscription>[];
  final hidden = <Subscription>[];
  for (final r in recurrences) {
    if (!r.subscription || r.flow != MoneyFlow.spend) continue;
    final ref = PayeeRef.named(r.payeeKey, credit: false);
    if (ref == null) continue;
    final chosen = choices[ref];
    final name = chosen?.displayName?.trim();
    final s = Subscription(r, title: name != null && name.isNotEmpty ? name : r.payee ?? r.payeeKey);
    (chosen?.notSubscription ?? false ? hidden : (r.lapsed ? stopped : live)).add(s);
  }
  int byKey(Subscription a, Subscription b) => a.recurrence.payeeKey.compareTo(b.recurrence.payeeKey);
  live.sort((a, b) {
    final c = a.nextAt.compareTo(b.nextAt);
    return c != 0 ? c : byKey(a, b);
  });
  stopped.sort((a, b) {
    final c = b.recurrence.lastAt.compareTo(a.recurrence.lastAt);
    return c != 0 ? c : byKey(a, b);
  });
  hidden.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return Subscriptions(
    live: List.unmodifiable(live),
    stopped: List.unmodifiable(stopped),
    hidden: List.unmodifiable(hidden),
    monthlyMinor: monthlyEquivalentMinor([for (final s in live) (s.cadence, s.amountMinor)]),
  );
}

extension SnapshotSubscriptions on MoneySnapshot {
  /// [subscriptionsOf] this snapshot's saved recurrences and payee choices
  /// (computed once per snapshot).
  Subscriptions get subscriptions => memo(#subscriptions, () => subscriptionsOf(recurrences, payeeChoices));
}

/// How far ahead the Overview's Upcoming looks for renewals.
const upcomingAhead = 14;

/// The Overview's Upcoming: unpaid card bills (T11, `upcomingBills`: an
/// overdue one first) and live subscriptions due from today to
/// [upcomingAhead] days on, by date, soonest first (a bill before a renewal
/// the same day); then the reminders the ledger noticed
/// (`MoneySnapshot.upcoming`, a bill's own messages already left out) that
/// are not one of those (same payee key; same name when a reminder has none).
List<UpcomingCharge> upcomingOf(MoneySnapshot s) {
  final now = s.asOf;
  final bills = [for (final b in upcomingBills(s.cardBills, now)) UpcomingCharge.bill(b)];
  final renewals = [
    for (final x in s.subscriptions.live)
      if (daysBetween(now, x.nextAt) case final d when d >= 0 && d <= upcomingAhead)
        UpcomingCharge(
          title: x.title,
          amountMinor: x.amountMinor,
          due: x.nextAt,
          via: x.mandate ? 'AutoPay' : cadenceLabel(x.cadence),
          payeeKey: x.recurrence.payeeKey,
        ),
  ];
  // Bills go before the first renewal due the same day or later; the
  // renewals keep their order.
  final due = [...renewals];
  for (final b in bills) {
    final i = due.indexWhere((u) => u.bill == null && daysBetween(b.due!, u.due!) >= 0);
    due.insert(i < 0 ? due.length : i, b);
  }
  final keys = {for (final u in renewals) u.payeeKey};
  final names = {for (final u in renewals) u.title.toLowerCase()};
  return [
    ...due,
    for (final u in s.upcoming)
      if (u.payeeKey == null ? !names.contains(u.title.toLowerCase()) : !keys.contains(u.payeeKey)) u,
  ];
}

/// "Monthly", "Every 3 months", …
String cadenceLabel(Cadence c) => switch (c) {
  Cadence.weekly => 'Weekly',
  Cadence.fortnightly => 'Every 2 weeks',
  Cadence.monthly => 'Monthly',
  Cadence.quarterly => 'Every 3 months',
  Cadence.yearly => 'Yearly',
};

/// "a month", "a year", … (after an amount: "₹649 a month").
String cadencePer(Cadence c) => switch (c) {
  Cadence.weekly => 'a week',
  Cadence.fortnightly => 'every 2 weeks',
  Cadence.monthly => 'a month',
  Cadence.quarterly => 'every 3 months',
  Cadence.yearly => 'a year',
};

/// [day] from [now] in calendar days: "today", "tomorrow", "in 3 days",
/// "yesterday", "3 days ago".
String relativeDay(DateTime day, DateTime now) => switch (daysBetween(now, day)) {
  0 => 'today',
  1 => 'tomorrow',
  -1 => 'yesterday',
  final d when d > 1 => 'in $d days',
  final d => '${-d} days ago',
};

/// "₹649", or "₹124.92" when there are paise (a monthly equivalent).
String inr(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.00$'), '');

/// "6 Dec".
String dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// --- heads-ups (the reminders job) -------------------------------------------

/// A heads-up comes this many days before a renewal (and, if a morning was
/// missed, the day before).
const renewalNoticeDays = 2;

/// A price rise is told when its payment is at most this old (once: the
/// dedupe key holds longer than this).
const priceNewsDays = 7;

/// The reminders job's renewal nudges for the morning of [morning] (its
/// period, `dueRemindersAt`), at [now]: from the subscriptions in
/// [recurrences] (fresh insights) that the user did not mark ([choices]).
///
/// - One per renewal due in 1 to [renewalNoticeDays] days ("Netflix renews
///   in 2 days · ₹649"), keyed `renewal:<payee>:<date>`.
/// - Several due on the same day: one ("3 renewals in 2 days · ₹1,267"),
///   keyed `renewal:day:<date>`, which also covers each one's own key, so a
///   renewal told in a group is not told again alone the next morning.
/// - A price that went up with the newest payment ([Subscription.priceWentUp]:
///   the first at it, or the second that confirmed a step beyond twice),
///   paid in the last [priceNewsDays] days: one ("Netflix went up to ₹649"),
///   keyed `price:<payee>:<new price>`.
///
/// Stateless (from the absolute state): NudgeCenter's dedupe makes each
/// once. Taps open the Subscriptions screen.
List<Nudge> renewalNudges(
  List<SavedRecurrence> recurrences,
  Map<PayeeRef, PayeeChoices> choices, {
  required DateTime morning,
  required DateTime now,
  bool Function(Subscription s)? quietPrice,
}) {
  final subs = subscriptionsOf(recurrences, choices).live;
  final byDay = <String, List<Subscription>>{};
  for (final s in subs) {
    final d = daysBetween(morning, s.nextAt);
    if (d >= 1 && d <= renewalNoticeDays) (byDay[dayKey(s.nextAt)] ??= []).add(s);
  }
  final out = <Nudge>[];
  for (final MapEntry(key: day, value: due) in (byDay.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
    final when = relativeDay(due.first.nextAt, morning);
    final group = 'renewal:day:$day';
    if (due.length == 1) {
      final s = due.single;
      out.add(
        Nudge(
          kind: NudgeKind.renewal,
          title: '${s.title} renews $when · ${inr(s.amountMinor)}',
          body: '${cadenceLabel(s.cadence)}${s.mandate ? ' · AutoPay' : ''} · due ${dayMonth(s.nextAt)}',
          dedupeKey: 'renewal:${s.recurrence.payeeKey}:$day',
          coveredBy: [group],
          route: const SubscriptionsRoute(),
          createdAt: now,
        ),
      );
    } else {
      final total = due.fold(0, (a, s) => a + s.amountMinor);
      out.add(
        Nudge(
          kind: NudgeKind.renewal,
          title: '${due.length} renewals $when · ${inr(total)}',
          body: [for (final s in due) '${s.title} ${inr(s.amountMinor)}'].join(' · '),
          dedupeKey: group,
          route: const SubscriptionsRoute(),
          createdAt: now,
        ),
      );
    }
  }
  for (final s in subs) {
    final at = s.recurrence.priceChangedAt;
    if (!s.priceWentUp || at == null) continue;
    // Its newest payment came from a statement only: quiet (F4f review M6).
    if (quietPrice?.call(s) ?? false) continue;
    final age = daysBetween(s.recurrence.lastAt, now);
    if (age < 0 || age > priceNewsDays) continue;
    out.add(
      Nudge(
        kind: NudgeKind.renewal,
        title: '${s.title} went up to ${inr(s.amountMinor)}',
        body: 'From ${inr(s.previousMinor!)} ${cadencePer(s.cadence)}, since ${dayMonth(at)}.',
        dedupeKey: 'price:${s.recurrence.payeeKey}:${s.amountMinor}',
        route: const SubscriptionsRoute(),
        createdAt: now,
      ),
    );
  }
  return out;
}
