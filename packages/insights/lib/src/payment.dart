/// The input of every computation: a posted payment as plain values.
library;

/// Which way money moved: [spend] (a debit) or [income] (a credit).
enum MoneyFlow { spend, income }

/// One person's part of a split payment.
final class Share {
  Share({required this.personId, required this.amountMinor, this.settled = false}) {
    if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
  }

  /// A stable id for the person (the app uses the name's lower-case key).
  final String personId;
  final int amountMinor;

  /// Paid back.
  final bool settled;
}

/// A posted payment, counted once (the ledger has already merged the
/// messages about it). The app's loader builds these from its own types.
final class Payment {
  Payment({
    required this.id,
    required this.at,
    required this.amountMinor,
    required this.flow,
    required this.category,
    this.payeeKey,
    this.payee,
    this.account,
    this.shares = const [],
  }) {
    if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
  }

  /// Unique among the payments given to one computation; breaks ties so
  /// results never depend on input order.
  final String id;

  /// When it happened, in local time (periods are local calendar days).
  final DateTime at;

  /// The full amount, never negative; [flow] says which way.
  final int amountMinor;
  final MoneyFlow flow;

  /// A category key (the app uses its category's name).
  final String category;

  /// Who was paid or paid you, normalised so the same payee always has the
  /// same key; null when unknown (then it is never "a new payee" and not in
  /// top payees or recurrences).
  final String? payeeKey;

  /// The payee's display name, if any (shown with results; never a key).
  final String? payee;

  /// An account key or label, if known.
  final String? account;

  /// The other people's parts when the payment is split.
  final List<Share> shares;

  /// Spend (a debit).
  bool get isSpend => flow == MoneyFlow.spend;
}

/// Orders payments oldest first, ties by id: the one order every
/// computation uses, so results never depend on input order.
int byTime(Payment a, Payment b) {
  final c = a.at.compareTo(b.at);
  return c != 0 ? c : a.id.compareTo(b.id);
}
