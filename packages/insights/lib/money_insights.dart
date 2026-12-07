/// Money computations over posted payments (foundation F1, ADR-005): the one
/// place features compute totals, series, budgets, recurrences, anomalies,
/// digests, subscriptions, split balances, groups, settlements, paybacks and
/// the answers to questions (Ask). Pure Dart: no Flutter, no storage, no IO,
/// no clock (callers pass `now`). Amounts are `int` paise.
library;

export 'src/anomaly.dart';
export 'src/ask_query.dart';
export 'src/ask_resolve.dart';
export 'src/ask_rules.dart';
export 'src/balances.dart';
export 'src/budget.dart';
export 'src/card_bill.dart';
export 'src/digest.dart';
export 'src/groups.dart';
export 'src/month_to_date.dart';
export 'src/own_moves.dart';
export 'src/payee_facts.dart';
export 'src/payback.dart';
export 'src/payee_ranking.dart';
export 'src/payment.dart';
export 'src/period.dart';
export 'src/recurrence.dart';
export 'src/settlement.dart';
export 'src/spend_query.dart';
export 'src/statements.dart';
export 'src/stats.dart' show daysBetween, floorToRupee, medianOf, percentChange;
export 'src/subscription.dart';
