/// The statement figures (F4g): balances "as of" each account's latest
/// statement with what was recorded since, the payments not on each
/// statement, and coverage. Figures come from `packages/insights`
/// (ADR-005); this maps the ledger's records to its inputs and its
/// results to the screens' views.
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_insights/money_insights.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType, isStatementReader;
import 'package:money_storage/money_storage.dart';

import '../app/payee.dart' show displayPayee;
import '../app/statements.dart'
    show StatementBalanceView, StatementMissingView;

/// [i] as a statement period, when it is done and dated, with [counts]
/// (its rows and how many a message backs now: storage's
/// `statementCoverageCounts`). An import being added, undone or failed
/// counts for nothing.
StatementPeriod? statementPeriodOf(StatementImportRecord i, ({int rows, int covered})? counts) {
  final from = DateTime.tryParse(i.periodFrom ?? '');
  final to = DateTime.tryParse(i.periodTo ?? '');
  if (i.state != StatementImportState.done || from == null || to == null || counts == null) return null;
  return StatementPeriod(
    account: i.accountId,
    from: from,
    to: to,
    rows: counts.rows,
    matched: counts.covered.clamp(0, counts.rows),
  );
}

/// Each account's latest finished statement (by period end, then newest
/// import): what the Overview's coverage is over.
List<StatementPeriod> latestStatementPeriods(
  Iterable<StatementImportRecord> imports,
  Map<int, ({int rows, int covered})> counts,
) {
  final byAccount = <String, (StatementImportRecord, StatementPeriod)>{};
  for (final i in imports) {
    final p = statementPeriodOf(i, counts[i.id]);
    if (p == null) continue;
    final had = byAccount[i.accountId];
    if (had == null || p.to.isAfter(had.$2.to) || (p.to == had.$2.to && i.id > had.$1.id)) byAccount[i.accountId] = (i, p);
  }
  return [for (final (_, p) in byAccount.values) p];
}

/// The figures the Statements screens show, computed fresh from a ledger.
class StatementFigures {
  const StatementFigures({this.balances = const [], this.missing = const {}, this.coverage = const {}});
  final List<StatementBalanceView> balances;

  /// By import id: the payments not on it.
  final Map<int, List<StatementMissingView>> missing;

  /// By import id: the share of its rows a message backs (0..1).
  final Map<int, double> coverage;
}

/// The statement figures of [s] (balances, payments not on each statement,
/// coverage), with accounts named by [labels] (account id → "Acme Bank
/// ••2222"). Flows as the screens count them: a card bill payment is a
/// transfer, neither money in nor out (F4g review M3).
Future<StatementFigures> statementFiguresOf(LedgerStore s, Map<String, String> labels) async {
  final records = await s.statementImports();
  final counts = await s.statementCoverageCounts();
  final posted = await s.postedBetween();
  final payments = <Payment>[];
  final onStatement = <String>{};
  final shown = <String, (String, bool)>{};
  for (final p in posted) {
    final t = p.txn;
    final credit = t.direction == Direction.credit;
    payments.add(
      Payment(
        id: t.id,
        at: t.occurredAt,
        amountMinor: t.amountMinor,
        flow: p.cardPayment != null
            ? MoneyFlow.transfer
            : credit
            ? MoneyFlow.income
            : MoneyFlow.spend,
        category: 'other',
        account: p.account?.id ?? t.accountId,
      ),
    );
    if (p.readers.any(isStatementReader)) onStatement.add(t.id);
    shown[t.id] = (displayPayee(t.counterparty, merchant: p.merchant) ?? (credit ? 'Money received' : 'Payment'), credit);
  }
  final missing = <int, List<StatementMissingView>>{};
  final coverage = <int, double>{};
  for (final r in records) {
    final period = statementPeriodOf(r, counts[r.id]);
    if (period == null) continue;
    if (period.share case final share?) coverage[r.id] = share;
    missing[r.id] = [
      for (final p in statementCoverage(period, payments, onStatement).notOnStatement)
        StatementMissingView(title: shown[p.id]!.$1, at: p.at, amountMinor: p.amountMinor, credit: shown[p.id]!.$2),
    ];
  }
  final types = {for (final a in await s.accounts()) a.id: a.type};
  final balances = <StatementBalanceView>[];
  for (final b in await s.latestStatementBalances()) {
    final day = DateTime.tryParse(b.day);
    if (day == null) continue;
    final since = balanceSince(
      AccountBalance(account: b.accountId, day: day, balanceMinor: b.balanceMinor, owed: types[b.accountId] == AccountType.card),
      payments,
    );
    balances.add(
      StatementBalanceView(
        account: labels[b.accountId] ?? '••${b.accountId.split(':').last}',
        day: since.balance.day,
        balanceMinor: b.balanceMinor,
        owed: since.balance.owed,
        checked: b.checked,
        inSinceMinor: since.inMinor,
        outSinceMinor: since.outMinor,
      ),
    );
  }
  return StatementFigures(balances: balances, missing: missing, coverage: coverage);
}
