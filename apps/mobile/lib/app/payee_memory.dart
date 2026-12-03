/// Payee memory (foundation F2, ADR-005): the one place the app reads and
/// writes what the user chose per payee: the category for every payment to
/// (or from) them, a usual amount they confirmed, a name they gave, when they
/// were asked about the category, and unusual-charge reasons they said are
/// fine. Features (category change, the add sheet's defaults, ask once,
/// unusual-charge alerts, subscriptions) use [PayeeMemory] to read and
/// [PayeeActions] to write; none keys or stores a payee choice any other way.
///
/// Stored in the ledger (`payee_profiles`, `LedgerMoneySource`) on the phone
/// and in memory in the web preview (`SampleMoneySource`). Facts that follow
/// from the payments (how many, first and last seen, the usual amount) are
/// not stored: insights derives them ([payeeFacts]) from the same payments
/// the screens show. Pure Dart over the app's types: no storage import.
library;

import 'categories.dart';
import 'insights.dart';
import 'payee.dart';
import 'snapshot.dart';

/// A payee in one direction: [key] is their display name trimmed, spaces
/// collapsed, lower case ([credit]: payments from them, else to them: a
/// refund from a shop never moves the shop's spend). [raw] is the raw
/// counterparty's key of the payment it came from, if any: when the display
/// name changes (a cleanup rule, the model naming it differently), a choice
/// made under the old name is still found by it. Equal by [credit] and [key]
/// ([raw] is a hint for finding a stored profile).
final class PayeeRef {
  const PayeeRef._(this.credit, this.key, this.raw);

  /// The payee named [name] (`displayPayee`, as `Txn.title` shows it); null
  /// when blank. [raw] is the counterparty as the message wrote it.
  static PayeeRef? named(String? name, {required bool credit, String? raw}) {
    final k = _key(name);
    return k == null ? null : PayeeRef._(credit, k, _key(raw));
  }

  /// The payee of a payment entered by hand with [payee] typed, as its
  /// `Txn.payeeRef` will be once posted; null without a payee.
  static PayeeRef? entered(String? payee, {required bool credit}) => named(
    displayPayee(payee, merchant: payee),
    credit: credit,
    raw: payee,
  );

  final bool credit;
  final String key;
  final String? raw;

  static String? _key(String? s) {
    final k = s?.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    return k == null || k.isEmpty ? null : k;
  }

  @override
  bool operator ==(Object other) => other is PayeeRef && other.credit == credit && other.key == key;
  @override
  int get hashCode => Object.hash(credit, key);
  @override
  String toString() => 'PayeeRef(${credit ? 'from' : 'to'} $key)';
}

/// What the user chose or confirmed about a payee (stored).
final class PayeeChoices {
  const PayeeChoices({this.category, this.usualMinor, this.displayName, this.askedCategoryAt, this.fine = const {}});

  static const none = PayeeChoices();

  /// For every payment with them in this direction.
  final Category? category;

  /// An amount the user chose or confirmed as usual (paise).
  final int? usualMinor;

  /// A name the user gave them.
  final String? displayName;

  /// When the user was last asked to pick their category (ask once).
  final DateTime? askedCategoryAt;

  /// Unusual-charge reasons the user said are fine for them.
  final Set<AnomalyReason> fine;
}

/// A payee as features see them: the user's [choices] and what their
/// payments say ([facts], null when none is listed).
final class PayeeProfile {
  const PayeeProfile(this.payee, this.choices, this.facts);
  final PayeeRef payee;
  final PayeeChoices choices;
  final PayeeFacts? facts;

  /// The user's category for them, if they chose one.
  Category? get category => choices.category;

  /// What the user confirmed as usual, else the median of their payments.
  int? get usualMinor => choices.usualMinor ?? facts?.usualMinor;

  /// How many of their payments are listed (0: a new payee).
  int get count => facts?.count ?? 0;
  DateTime? get firstSeen => facts?.firstAt;
  DateTime? get lastSeen => facts?.lastAt;

  /// The user said [reason] is fine for them.
  bool isFine(AnomalyReason reason) => choices.fine.contains(reason);
}

/// The read side: every payee's profile, from what the source stored
/// ([choices], found for the payees of the listed payments) and the
/// payments the screens list.
final class PayeeMemory {
  PayeeMemory(Map<PayeeRef, PayeeChoices> choices, List<Payment> payments) : _choices = choices, _payments = payments;

  /// Nothing chosen, no payments.
  static final empty = PayeeMemory(const {}, const []);

  final Map<PayeeRef, PayeeChoices> _choices;
  final List<Payment> _payments;
  late final Map<(MoneyFlow, String), PayeeFacts> _facts = payeeFacts(_payments);

  /// [payee]'s profile (empty choices when the user chose nothing).
  PayeeProfile of(PayeeRef payee) => PayeeProfile(
    payee,
    _choices[payee] ?? PayeeChoices.none,
    _facts[(payee.credit ? MoneyFlow.income : MoneyFlow.spend, payee.key)],
  );

  /// [of] for each of [payees].
  Map<PayeeRef, PayeeProfile> profiles(Iterable<PayeeRef> payees) => {for (final p in payees) p: of(p)};
}

/// Puts back what a write changed (a snackbar's Undo).
typedef Undo = Future<void> Function();

/// The write side: one small saved-state write per call, on a user's tap
/// (ADR-002); the source tells the screens to reload after.
abstract interface class PayeeActions {
  /// Every payment with [payee] (in its direction) shows [category]; null
  /// forgets the choice (the model's or the keyword table's pick shows).
  /// Chosen [on] a payment, that payment's own earlier choice is cleared in
  /// the same write, so the newer choice shows. Completes with the Undo of
  /// both.
  Future<Undo> chooseCategory(PayeeRef payee, Category? category, {Txn? on});

  /// The user confirmed [amountMinor] (above zero) as [payee]'s usual
  /// amount; null forgets it.
  Future<void> setUsualAmount(PayeeRef payee, int? amountMinor);

  /// The user named [payee] [name]; null or blank forgets it.
  Future<void> rename(PayeeRef payee, String? name);

  /// The user was just asked to pick [payee]'s category.
  Future<void> markAsked(PayeeRef payee);

  /// The user said [reason] is fine for [payee] ([fine] false takes it back).
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine});
}

/// The category a payment shows, and whether it is the user's choice: the
/// user's choice for this payment ([forPayment]), else for its payee
/// ([payee]); else the model's ([suggested]); else the keyword table's over
/// [text] (`categoryOf`).
(Category, bool) shownCategory({
  Category? forPayment,
  PayeeChoices? payee,
  String? suggested,
  required String? text,
  required bool credit,
}) {
  final chosen = forPayment ?? payee?.category;
  return chosen != null ? (chosen, true) : (categoryOf(text, credit: credit, suggested: suggested), false);
}
