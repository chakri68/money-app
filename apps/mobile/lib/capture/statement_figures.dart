/// The ledger's statement imports as insights' statement figures (F4g):
/// the periods coverage is computed over. Figures come from
/// `packages/insights` (ADR-005); this only maps records.
library;

import 'package:money_insights/money_insights.dart' show StatementPeriod;
import 'package:money_storage/money_storage.dart';

/// [i] as a statement period, when it is done and dated (an import being
/// added, undone or failed counts for nothing).
StatementPeriod? statementPeriodOf(StatementImportRecord i) {
  final from = DateTime.tryParse(i.periodFrom ?? '');
  final to = DateTime.tryParse(i.periodTo ?? '');
  final counts = i.counts;
  if (i.state != StatementImportState.done || from == null || to == null || counts == null) return null;
  return StatementPeriod(
    account: i.accountId,
    from: from,
    to: to,
    rows: counts.rows,
    matched: counts.matched.clamp(0, counts.rows),
  );
}

/// Each account's latest finished statement (by period end, then newest
/// import): what the Overview's coverage is over.
List<StatementPeriod> latestStatementPeriods(Iterable<StatementImportRecord> imports) {
  final byAccount = <String, (StatementImportRecord, StatementPeriod)>{};
  for (final i in imports) {
    final p = statementPeriodOf(i);
    if (p == null) continue;
    final had = byAccount[i.accountId];
    if (had == null || p.to.isAfter(had.$2.to) || (p.to == had.$2.to && i.id > had.$1.id)) byAccount[i.accountId] = (i, p);
  }
  return [for (final (_, p) in byAccount.values) p];
}
