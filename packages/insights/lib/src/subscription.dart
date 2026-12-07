/// Subscriptions: which recurrences are a plan that renews, and what they
/// cost a month.
library;

import 'payment.dart';
import 'recurrence.dart';

/// The confidence ([Recurrence.confidence]) a series needs to count as a
/// subscription: three payments at one price, a month apart, give 50.
const subscriptionMinConfidence = 50;

/// The confidence enough when a mandate or AutoPay backs the series, or it
/// is yearly (two payments at one price, a year apart, give 25: all a
/// yearly plan can show in two years).
const subscriptionMinConfidenceBacked = 25;

/// The most a series' current price may vary (max − min, in percent of the
/// price: [Recurrence.spreadPercent]) and still be a subscription, unless a
/// mandate backs it (a metered plan on AutoPay varies). Shopping at the same
/// store varies more.
const subscriptionMaxSpreadPercent = 5;

/// Whether [r] looks like a subscription: money paid out
/// ([MoneyFlow.spend]) at a fixed price, monthly, quarterly or yearly
/// (weekly or fortnightly only through a mandate or AutoPay: a weekly
/// shop is not a plan), confident enough ([subscriptionMinConfidence], or
/// [subscriptionMinConfidenceBacked] for a mandate or a yearly plan), and
/// not in one of [excludeCategories] (the caller's: investments, transfers)
/// nor in [neverSubscriptionCategories] (loan EMIs and insurance premiums
/// are not plans that can be cancelled; cash withdrawals are not plans).
const neverSubscriptionCategories = {'loans', 'cash'};

/// Whether it still runs is [Recurrence.lapsed]: a stopped subscription is
/// still one (the caller lists it apart).
bool isSubscription(Recurrence r, {Set<String> excludeCategories = const {}}) {
  if (r.flow != MoneyFlow.spend ||
      excludeCategories.contains(r.category) ||
      neverSubscriptionCategories.contains(r.category)) {
    return false;
  }
  final short = r.cadence == Cadence.weekly || r.cadence == Cadence.fortnightly;
  if (short && !r.mandate) return false;
  if (!r.mandate && r.spreadPercent > subscriptionMaxSpreadPercent) return false;
  final backed = r.mandate || r.cadence == Cadence.yearly;
  return r.confidence >= (backed ? subscriptionMinConfidenceBacked : subscriptionMinConfidence);
}

/// What [items] (each a cadence and the amount it charges) cost a month,
/// in paise: the exact yearly sum (`amount * Cadence.perYear`) divided by
/// 12 once, rounded half up, so the total never drifts from rounding each
/// one. One item: its own monthly equivalent (a ₹1,499 yearly plan is
/// ₹124.92 a month).
int monthlyEquivalentMinor(Iterable<(Cadence, int)> items) {
  var yearly = 0;
  for (final (cadence, amountMinor) in items) {
    if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
    yearly += amountMinor * cadence.perYear;
  }
  return (yearly + 6) ~/ 12;
}
