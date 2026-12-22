import 'package:money_insights/money_insights.dart' hide balancesOf;

import 'snapshot.dart';

// The app's `balancesOf` (snapshot.dart) lists people with their payments
// over insights' balances of the same name.
export 'package:money_insights/money_insights.dart' hide balancesOf;

/// The screens' transactions as insights payments (ADR-005: figures come from
/// `packages/insights`, never from ad hoc sums in a screen or loader).
/// Pure Dart, so the web preview uses it too.
Payment paymentOf(Txn t, {int index = 0}) {
  return Payment(
    // Sample transactions have no id: their position keeps ids unique.
    id: t.id ?? 'sample:$index',
    at: t.at,
    amountMinor: t.amountMinor,
    flow: t.transfer
        ? MoneyFlow.transfer
        : t.credit
        ? MoneyFlow.income
        : MoneyFlow.spend,
    category: t.category.name,
    // Payee memory's key (the flow tells the direction).
    payeeKey: t.payeeRef?.key,
    payee: t.title,
    account: t.account,
    mandate: t.mandate,
    paysCard: t.paysCard,
    // The owner's note (F5): Ask finds payments by it.
    note: t.note,
    shares: [
      for (final x in t.split?.shares ?? const <SplitShare>[])
        Share(personId: personKey(x.name), amountMinor: x.amountMinor, paidMinor: x.paidMinor),
    ],
  );
}

/// [txns] as payments (see [paymentOf]).
List<Payment> paymentsOf(Iterable<Txn> txns) => [for (final (i, t) in txns.indexed) paymentOf(t, index: i)];

/// The [Category] of a payment's category key (`Category.name`).
Category categoryOfKey(String key) => Category.byName(key) ?? Category.other;

/// A person's id in insights: the name trimmed, lower case.
String personKey(String name) => name.trim().toLowerCase();

/// A split as the payment insights counts balances from: the people's open
/// parts (owed to you for a payment you made, owed by you for money you
/// received).
Payment splitPaymentOf(SplitPayment p) => Payment(
  id: p.txnId,
  at: p.at ?? DateTime(0),
  amountMinor: p.split.totalMinor,
  flow: p.credit ? MoneyFlow.income : MoneyFlow.spend,
  category: Category.other.name,
  shares: [
    for (final x in p.split.shares) Share(personId: personKey(x.name), amountMinor: x.amountMinor, paidMinor: x.paidMinor),
  ],
);
