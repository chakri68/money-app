/// One typed query over payments, one evaluator.
library;

import 'payment.dart';
import 'period.dart';

/// Which payments to total: those in [period] going [flow], narrowed by the
/// optional filters (null: no filter; a set: any of its keys).
final class SpendQuery {
  const SpendQuery({
    required this.period,
    this.flow = MoneyFlow.spend,
    this.categories,
    this.payees,
    this.accounts,
    this.person,
    this.top = 5,
  });

  final Period period;
  final MoneyFlow flow;

  /// [Payment.category] keys.
  final Set<String>? categories;

  /// [Payment.payeeKey]s.
  final Set<String>? payees;

  /// [Payment.account]s.
  final Set<String>? accounts;

  /// Only payments split with this person ([Share.personId]). Totals are
  /// still the payments' full amounts.
  final String? person;

  /// How many payees [SpendResult.topPayees] lists.
  final int top;

  /// Whether [p] is counted.
  bool matches(Payment p) =>
      p.flow == flow &&
      period.contains(p.at) &&
      (categories == null || categories!.contains(p.category)) &&
      (payees == null || (p.payeeKey != null && payees!.contains(p.payeeKey))) &&
      (accounts == null || (p.account != null && accounts!.contains(p.account))) &&
      (person == null || p.shares.any((s) => s.personId == person));
}

/// A total under one key (a category or a payee).
final class Total {
  const Total(this.key, this.totalMinor, this.count, {this.name});
  final String key;
  final int totalMinor;
  final int count;

  /// The display name of the newest payment under [key], when it has one.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is Total &&
      other.key == key &&
      other.totalMinor == totalMinor &&
      other.count == count &&
      other.name == name;

  @override
  int get hashCode => Object.hash(key, totalMinor, count, name);

  @override
  String toString() => 'Total($key, $totalMinor, $count${name == null ? '' : ', $name'})';
}

final class SpendResult {
  const SpendResult({
    required this.query,
    required this.totalMinor,
    required this.count,
    required this.daily,
    required this.byCategory,
    required this.topPayees,
    required this.payments,
  });

  final SpendQuery query;
  final int totalMinor;
  final int count;

  /// Total per local day of the period, index 0 = its first day.
  final List<int> daily;

  /// Every category with a total, largest first (ties by key).
  final List<Total> byCategory;

  /// Up to [SpendQuery.top] payees, largest first (ties by key); payments
  /// without a payee key are not listed.
  final List<Total> topPayees;

  /// The matching payments, newest first (ties by id, descending).
  final List<Payment> payments;
}

/// Evaluates [query] over [payments]. Exact in paise, deterministic and
/// independent of input order. Payment ids must be unique.
SpendResult evaluate(SpendQuery query, Iterable<Payment> payments) {
  final matched = payments.where(query.matches).toList()..sort(byTime);
  final daily = List<int>.filled(query.period.dayCount, 0);
  final byCategory = <String, (int, int)>{};
  final byPayee = <String, (int, int, String?)>{};
  var total = 0;
  for (final p in matched) {
    total += p.amountMinor;
    daily[query.period.dayIndex(p.at)] += p.amountMinor;
    final (c, n) = byCategory[p.category] ?? (0, 0);
    byCategory[p.category] = (c + p.amountMinor, n + 1);
    if (p.payeeKey case final key?) {
      final (t, m, name) = byPayee[key] ?? (0, 0, null);
      // Oldest first: the newest payment's name wins.
      byPayee[key] = (t + p.amountMinor, m + 1, p.payee ?? name);
    }
  }
  final payees = [for (final MapEntry(:key, value: (t, n, name)) in byPayee.entries) Total(key, t, n, name: name)]
    ..sort(largestFirst);
  final categories = [for (final MapEntry(:key, value: (t, n)) in byCategory.entries) Total(key, t, n)]
    ..sort(largestFirst);
  return SpendResult(
    query: query,
    totalMinor: total,
    count: matched.length,
    daily: List.unmodifiable(daily),
    byCategory: List.unmodifiable(categories),
    topPayees: List.unmodifiable(payees.take(query.top)),
    payments: List.unmodifiable(matched.reversed),
  );
}

/// Largest total first, ties by key.
int largestFirst(Total a, Total b) {
  final c = b.totalMinor.compareTo(a.totalMinor);
  return c != 0 ? c : a.key.compareTo(b.key);
}
