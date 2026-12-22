/// Payee memory (foundation F2, ADR-005): the one place the app reads and
/// writes what the user chose per payee: the category for every payment to
/// (or from) them, a usual amount they confirmed, a name they gave, when they
/// were asked about the category, and unusual-charge reasons they said are
/// fine. Features (category change, the add sheet's defaults, ask once,
/// unusual-charge alerts, "Not a subscription") use [PayeeMemory] to read and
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
  const PayeeChoices({
    this.category,
    this.categoryAt,
    this.usualMinor,
    this.displayName,
    this.askedCategoryAt,
    this.fine = const {},
    this.fineUpTo = const {},
    this.notSubscriptionAt,
    this.hiddenFrom,
    this.hiddenAll = false,
  });

  static const none = PayeeChoices();

  /// For every payment with them in this direction.
  final Category? category;

  /// When [category] was chosen (a late answer from a notification must
  /// not override a later choice).
  final DateTime? categoryAt;

  /// An amount the user chose or confirmed as usual (paise).
  final int? usualMinor;

  /// A name the user gave them.
  final String? displayName;

  /// When the user was last asked to pick their category (ask once).
  final DateTime? askedCategoryAt;

  /// Unusual-charge reasons the user said are fine for them.
  final Set<AnomalyReason> fine;

  /// For reasons in [fine] that cover an amount (far above usual, a price
  /// rise): the amount accepted; only a larger one is unusual again (T17).
  final Map<AnomalyReason, int> fineUpTo;

  /// When the user said their payments are not a subscription (T10): they
  /// leave the Subscriptions screen, Upcoming and renewal heads-ups.
  final DateTime? notSubscriptionAt;

  bool get notSubscription => notSubscriptionAt != null;

  /// "Not a payment" for them (tester feedback wave 2): every payment
  /// ([hiddenAll]), or those made from [hiddenFrom] on, leave the lists.
  final DateTime? hiddenFrom;
  final bool hiddenAll;

  /// Their payment made at [at] is hidden ("Not a payment" for them).
  bool hides(DateTime at) => hiddenAll || (hiddenFrom != null && !at.isBefore(hiddenFrom!));

  bool get hidden => hiddenAll || hiddenFrom != null;
}

/// The flag payee memory stores "Not a payment" for a payee under (beside
/// the unusual-charge reasons, no new column): its time is when it was
/// said; its amount [hiddenAllAmount] means every payment, else only those
/// from then on.
const hiddenFlag = 'notPayment';
const hiddenAllAmount = 1;

/// The flag name payee memory stores "Not a subscription" under, in the
/// profile's flags beside the unusual-charge reasons (`payee_profiles.fine`,
/// no new column).
const notSubscriptionFlag = 'notSubscription';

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

  /// The amount to suggest when adding a payment to them: what the user
  /// confirmed as usual, else insights' steady amount of their newest
  /// payments (`PayeeFacts.steadyMinor`); null when neither (no hint).
  int? get suggestedMinor => choices.usualMinor ?? facts?.steadyMinor;

  /// The category their newest payment shows (the user's choice, else the
  /// model's or the keyword table's), if any is listed. Not Gifts: a gift
  /// is chosen for one payment, never what their next one is.
  Category? get lastCategory => switch (facts?.lastCategory) {
    final key? when categoryOfKey(key) != Category.gifts => categoryOfKey(key),
    _ => null,
  };

  /// The one of [accounts] their newest payment that names an account was
  /// on (matched by label, as payments carry it), if any.
  String? lastAccountIn(List<AccountChoice> accounts) => switch (facts?.lastAccount) {
    final last? => accounts.where((a) => a.label == last || a.id == last).firstOrNull?.id,
    null => null,
  };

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

  /// Computes the payee facts now (the worker isolate, before sending the
  /// snapshot: PERF-1) rather than at the first sheet that asks.
  void warm() => _facts;

  /// [payee]'s profile (empty choices when the user chose nothing).
  PayeeProfile of(PayeeRef payee) => PayeeProfile(
    payee,
    _choices[payee] ?? PayeeChoices.none,
    _facts[(payee.credit ? MoneyFlow.income : MoneyFlow.spend, payee.key)],
  );

  /// [of] for each of [payees].
  Map<PayeeRef, PayeeProfile> profiles(Iterable<PayeeRef> payees) => {for (final p in payees) p: of(p)};

  List<PayeeSuggestion>? _spent;
  List<PayeeSuggestion>? _received;

  /// Every payee the user paid ([credit]: received money from), as the add
  /// sheet suggests them: insights' [rankPayees] over the listed payments
  /// (posted payments and entries by hand; frequency over the last 90 days,
  /// recent ones counting more, ties by the most recently paid, then name).
  /// Each says whether it is offered before anything is typed
  /// ([PayeeSuggestion.offered]). Computed once per memory (one per
  /// snapshot) and direction, at the first call's [now]; the sheet only
  /// filters it ([matchingPayees]).
  List<PayeeSuggestion> suggestions({required bool credit, required DateTime now}) {
    List<PayeeSuggestion> rank() => [
      for (final r in rankPayees(
        _payments,
        flow: credit ? MoneyFlow.income : MoneyFlow.spend,
        now: now,
        // The hook for payees the user hid: none can be hidden yet.
        exclude: const {},
      ))
        () {
          final payee = PayeeRef._(credit, r.key, null);
          final profile = of(payee);
          final category = profile.category ?? profile.lastCategory;
          return PayeeSuggestion(
            payee,
            r.name,
            offered:
                r.score > 0 &&
                !isMaskedPayee(r.name) &&
                category != Category.transfers &&
                category != Category.investments,
          );
        }(),
    ];
    return credit ? _received ??= rank() : _spent ??= rank();
  }
}

/// A payee the add sheet offers as a chip: [name] fills the payee field.
final class PayeeSuggestion {
  const PayeeSuggestion(this.payee, this.name, {this.offered = true});
  final PayeeRef payee;

  /// As their newest payment is titled. Entered as the payee, it keys the
  /// same payee ([PayeeRef.entered] of it equals [payee]; tested).
  final String name;

  /// Shown before anything is typed: paid in the last 90 days, named (not
  /// a masked "UPI ••0101"), and not a transfer or an investment (a SIP is
  /// never entered by hand). The others still match what the user types.
  final bool offered;

  @override
  bool operator ==(Object other) =>
      other is PayeeSuggestion && other.payee == payee && other.name == name && other.offered == offered;
  @override
  int get hashCode => Object.hash(payee, name, offered);
  @override
  String toString() => 'PayeeSuggestion($name)';
}

/// The add sheet's payee chips: the first [limit] of [all] (in their order)
/// whose name starts with [typed] or has a word that does, case and outer
/// spaces ignored; for nothing typed, the [PayeeSuggestion.offered] ones.
/// The one named exactly as typed is left out (it is picked already).
/// Cheap: one pass over a list.
List<PayeeSuggestion> matchingPayees(List<PayeeSuggestion> all, String typed, {int limit = 6}) {
  final q = typed.trim().replaceAll(_spaces, ' ').toLowerCase();
  bool matches(PayeeSuggestion s) {
    if (q.isEmpty) return s.offered;
    final n = s.name.toLowerCase();
    if (n == q) return false;
    return n.startsWith(q) || n.split(_wordBreak).any((w) => w.startsWith(q));
  }

  return all.where(matches).take(limit).toList();
}

final _spaces = RegExp(r'\s+');
final _wordBreak = RegExp(r'[\s\-&.,/]+');

/// The category a payment entered by hand to [typed] starts on: Income for
/// money received; else, for a payee ([PayeeRef.entered], as it will be
/// saved), the user's choice for them, else the category their newest
/// payment shows (the model's); else the keyword table's.
Category entryCategory(PayeeMemory? memory, String typed, {required bool credit}) {
  if (credit) return Category.income;
  if (PayeeRef.entered(typed, credit: credit) case final payee? when memory != null) {
    final profile = memory.of(payee);
    if (profile.category ?? profile.lastCategory case final c?) return c;
  }
  return categoryOf(typed, credit: credit);
}

/// The account a new payment entered by hand starts on: the one [payee] was
/// last paid on, else [lastUsed] (the last entry's, `Prefs.lastEntryAccount`),
/// each only when it is one of [accounts]; else the first (cash).
String? entryAccount(List<AccountChoice> accounts, {PayeeProfile? payee, String? lastUsed}) =>
    payee?.lastAccountIn(accounts) ??
    (accounts.any((a) => a.id == lastUsed) ? lastUsed : null) ??
    accounts.firstOrNull?.id;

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

  /// The user said [reason] is fine for [payee] ([fine] false takes it
  /// back), up to [amountMinor] when given (a larger amount is unusual
  /// again: `AnomalyReason.coversAmount`).
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine, int? amountMinor});

  /// "This is fine" for [txn]'s unusual mark (T17, `unusual_charges.dart`):
  /// its reasons become fine for its payee (`acceptUnusual`) and its alert
  /// goes. Completes with the Undo, which puts the payee's flags back.
  Future<Undo> markUnusualFine(Txn txn);

  /// The user said [payee]'s payments are not a subscription (T10); [not]
  /// false takes it back (Undo).
  Future<void> setNotSubscription(PayeeRef payee, {required bool not});

  /// "Not a payment" for every payment with [payee] ([all]), or those made
  /// from now on; [hide] false shows them again. Completes with the Undo.
  Future<Undo> hidePayee(PayeeRef payee, {bool all = true, bool hide = true});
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
