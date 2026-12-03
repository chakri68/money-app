/// Card bills (T11): how much of a credit card's bill the payments paid.
library;

import 'payment.dart';

/// Two payments of a bill this close in time, with the same amount, on
/// different accounts, are one payment seen twice: the bank's debit and the
/// card's "payment received" (a card credit can post a day or two later).
const billPaymentPairWindow = Duration(days: 4);

/// A credit card bill as insights sees it (the caller builds it from what
/// the messages said): the card ([card], the key payments name in
/// [Payment.paysCard]), what is due, and the bill cycle: payments from
/// [from] (when the bill came) until [until] (when the card's next bill
/// came, if one did) pay it.
final class CardBillDue {
  CardBillDue({
    required this.card,
    required this.totalMinor,
    this.minimumMinor,
    required this.dueOn,
    required DateTime from,
    DateTime? until,
  }) : from = from.toLocal(),
       until = until?.toLocal() {
    if (totalMinor <= 0) throw ArgumentError.value(totalMinor, 'totalMinor', 'must be > 0');
    final min = minimumMinor;
    if (min != null && (min < 0 || min > totalMinor)) throw ArgumentError.value(min, 'minimumMinor');
  }

  final String card;
  final int totalMinor;
  final int? minimumMinor;

  /// The due date (a local calendar day).
  final DateTime dueOn;
  final DateTime from;
  final DateTime? until;
}

enum BillState {
  /// Less than the minimum paid (or less than the total when there is no
  /// minimum).
  due,

  /// At least the minimum, less than the total.
  partlyPaid,

  /// The total or more.
  paid,
}

/// How much of a bill was paid, and by which payments.
final class BillStatus {
  const BillStatus({required this.paidMinor, required this.paymentIds, required this.state});

  /// Paid in the bill cycle, each payment once.
  final int paidMinor;

  /// The payments counted, oldest first (the other half of a pair is left
  /// out: it is the same money).
  final List<String> paymentIds;
  final BillState state;

  /// Paid enough that no reminder is needed (the minimum, or the total).
  bool get settled => state != BillState.due;
}

/// How much of [bill] [payments] paid: those that pay its card
/// ([Payment.paysCard]) at or after [CardBillDue.from] and before
/// [CardBillDue.until], each once: a payment with the same amount as an
/// earlier one, on another account (or one without an account), within
/// [billPaymentPairWindow] of it, is that one seen from the other side (the
/// bank's debit and the card's credit) and is not counted again. Paid: at
/// least the total; partly paid: at least the minimum. Deterministic,
/// independent of input order.
BillStatus billStatus(CardBillDue bill, List<Payment> payments) {
  final mine = [
    for (final p in payments)
      if (p.paysCard == bill.card && !p.at.isBefore(bill.from) && (bill.until == null || p.at.isBefore(bill.until!)))
        p,
  ]..sort(byTime);
  final counted = <Payment>[];
  final paired = <String>{};
  for (final p in mine) {
    final twin = counted.where((c) =>
        !paired.contains(c.id) &&
        c.amountMinor == p.amountMinor &&
        (c.account == null || p.account == null || c.account != p.account) &&
        p.at.difference(c.at) <= billPaymentPairWindow);
    if (twin.isNotEmpty) {
      paired.add(twin.first.id);
      continue;
    }
    counted.add(p);
  }
  final paid = counted.fold(0, (a, p) => a + p.amountMinor);
  final min = bill.minimumMinor;
  final state = paid >= bill.totalMinor
      ? BillState.paid
      : (min != null && paid >= min && paid > 0)
      ? BillState.partlyPaid
      : BillState.due;
  return BillStatus(paidMinor: paid, paymentIds: [for (final p in counted) p.id], state: state);
}
