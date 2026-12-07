import 'payment.dart';

/// An account's balance as a statement printed it at the end of [day]
/// (F4g): what is held, or what is owed for a card ([owed]). Never today's
/// balance: messages that never came would make that wrong.
final class AccountBalance {
  AccountBalance({required this.account, required DateTime day, required this.balanceMinor, this.owed = false})
    : day = DateTime(day.year, day.month, day.day);

  /// The payments' account key ([Payment.account]).
  final String account;

  /// The statement's day (a local calendar day).
  final DateTime day;
  final int balanceMinor;
  final bool owed;
}

/// [balance] with what was recorded on its account after its day: "₹X on
/// 30 Nov, from your statement; ₹Y in and ₹Z out recorded since".
final class BalanceSince {
  const BalanceSince({required this.balance, required this.inMinor, required this.outMinor, required this.payments});
  final AccountBalance balance;

  /// Income on the account after the statement's day.
  final int inMinor;

  /// Spend on the account after the statement's day.
  final int outMinor;

  /// How many payments those are.
  final int payments;
}

/// [balance] and the payments of [payments] on its account after its day
/// (from the next midnight on): income counts as in, spend as out.
/// Transfers carry no direction here and are left out.
BalanceSince balanceSince(AccountBalance balance, Iterable<Payment> payments) {
  final after = DateTime(balance.day.year, balance.day.month, balance.day.day + 1);
  var into = 0;
  var out = 0;
  var n = 0;
  for (final p in payments) {
    if (p.account != balance.account || p.at.isBefore(after)) continue;
    switch (p.flow) {
      case MoneyFlow.income:
        into += p.amountMinor;
        n++;
      case MoneyFlow.spend:
        out += p.amountMinor;
        n++;
      case MoneyFlow.transfer:
        break;
    }
  }
  return BalanceSince(balance: balance, inMinor: into, outMinor: out, payments: n);
}

/// One statement of one account (F4g): its period (local calendar days,
/// both included), its rows, and how many of them matched a payment the
/// messages had recorded.
final class StatementPeriod {
  StatementPeriod({
    required this.account,
    required DateTime from,
    required DateTime to,
    required this.rows,
    required this.matched,
  }) : from = DateTime(from.year, from.month, from.day),
       to = DateTime(to.year, to.month, to.day),
       assert(matched >= 0 && matched <= rows);
  final String account;
  final DateTime from;
  final DateTime to;
  final int rows;
  final int matched;

  /// The share of its rows the messages had (0..1); null with no rows.
  double? get share => rows == 0 ? null : matched / rows;
}

/// A statement's coverage: its [period] and the payments recorded on its
/// account in the period that the statement does not have ([notOnStatement],
/// oldest first): a message the bank never sent a row for, or a payment
/// recorded twice.
final class StatementCoverage {
  const StatementCoverage({required this.period, required this.notOnStatement});
  final StatementPeriod period;
  final List<Payment> notOnStatement;
}

/// [period]'s coverage over [payments]: those on its account within its
/// days whose id is not in [onStatement] (the payments statement rows back).
StatementCoverage statementCoverage(StatementPeriod period, Iterable<Payment> payments, Set<String> onStatement) {
  final end = DateTime(period.to.year, period.to.month, period.to.day + 1);
  final missing = [
    for (final p in payments)
      if (p.account == period.account &&
          !p.at.isBefore(period.from) &&
          p.at.isBefore(end) &&
          !onStatement.contains(p.id))
        p,
  ]..sort(byTime);
  return StatementCoverage(period: period, notOnStatement: List.unmodifiable(missing));
}

/// The Overview's coverage: of the rows of [periods] (each account's
/// latest statement), the share the messages had; null without rows.
double? coverageShare(Iterable<StatementPeriod> periods) {
  var rows = 0;
  var matched = 0;
  for (final p in periods) {
    rows += p.rows;
    matched += p.matched;
  }
  return rows == 0 ? null : matched / rows;
}
