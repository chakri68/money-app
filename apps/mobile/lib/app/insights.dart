import 'package:money_insights/money_insights.dart';

import 'snapshot.dart';

export 'package:money_insights/money_insights.dart';

/// The screens' transactions as insights payments (ADR-005: figures come from
/// `packages/insights`, never from ad hoc sums in a screen or loader).
/// Pure Dart, so the web preview uses it too.
Payment paymentOf(Txn t, {int index = 0}) {
  final key = t.categoryKey;
  return Payment(
    // Sample transactions have no id: their position keeps ids unique.
    id: t.id ?? 'sample:$index',
    at: t.at,
    amountMinor: t.amountMinor,
    flow: t.credit ? MoneyFlow.income : MoneyFlow.spend,
    category: t.category.name,
    // `payee:<direction>:<name>`; `txn:<id>` (no payee) is not a payee.
    payeeKey: key != null && key.startsWith('payee:') ? key.substring(key.indexOf(':', 'payee:'.length) + 1) : null,
    payee: t.title,
    account: t.account,
    shares: [
      for (final x in t.split?.shares ?? const <SplitShare>[])
        Share(personId: x.name.trim().toLowerCase(), amountMinor: x.amountMinor, settled: x.settled),
    ],
  );
}

/// [txns] as payments (see [paymentOf]).
List<Payment> paymentsOf(Iterable<Txn> txns) => [for (final (i, t) in txns.indexed) paymentOf(t, index: i)];

/// The [Category] of a payment's category key (`Category.name`).
Category categoryOfKey(String key) => Category.values.firstWhere((c) => c.name == key, orElse: () => Category.other);
