/// The input of every computation: a posted payment as plain values.
library;

/// Which way money moved.
enum MoneyFlow {
  /// A debit: money you paid.
  spend,

  /// A credit: money you received.
  income,

  /// Money moved between your own accounts, or a card bill paid from your
  /// bank: neither spend nor income, so it is never in their totals.
  transfer,
}

/// One other person's part of a split payment, and how much of it was paid
/// back (part payments, spec §5).
final class Share {
  /// [settled]: paid back in full ([paidMinor] is then [amountMinor]).
  Share({required this.personId, required this.amountMinor, int paidMinor = 0, bool settled = false})
    : paidMinor = settled ? amountMinor : paidMinor {
    if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
    if (this.paidMinor < 0 || this.paidMinor > amountMinor) {
      throw ArgumentError.value(paidMinor, 'paidMinor', 'must be between 0 and amountMinor');
    }
  }

  /// A stable id for the person (the app uses the name's lower-case key).
  final String personId;
  final int amountMinor;

  /// How much of it was paid back (0 to [amountMinor]).
  final int paidMinor;

  /// What is still owed on it: [amountMinor] less [paidMinor].
  int get openMinor => amountMinor - paidMinor;

  /// Paid back in full.
  bool get settled => paidMinor >= amountMinor;
}

/// A posted payment, counted once (the ledger has already merged the
/// messages about it). The app's loader builds these from its own types.
final class Payment {
  /// [at] is kept in local time (a UTC value is converted), since periods
  /// are local calendar days.
  Payment({
    required this.id,
    required DateTime at,
    required this.amountMinor,
    required this.flow,
    required this.category,
    this.payeeKey,
    this.payee,
    this.account,
    this.shares = const [],
    this.paidBy,
    this.ownSettled = false,
    this.mandate = false,
    this.timeKnown = true,
    this.paysCard,
    this.note,
  }) : at = at.toLocal() {
    if (amountMinor < 0) throw ArgumentError.value(amountMinor, 'amountMinor', 'must be >= 0');
  }

  /// Unique among the payments given to one computation; breaks ties so
  /// results never depend on input order.
  final String id;

  /// When it happened, in local time.
  final DateTime at;

  /// The full amount, never negative; [flow] says which way.
  final int amountMinor;
  final MoneyFlow flow;

  /// A category key (the app uses its category's name).
  final String category;

  /// Who was paid or paid you, normalised so the same payee always has the
  /// same key; null when unknown (then it is never "a new payee" and not in
  /// payee groups or recurrences).
  final String? payeeKey;

  /// The payee's display name, if any (shown with results; never a key).
  final String? payee;

  /// An account key or label, if known.
  final String? account;

  /// The other people's parts when the payment is split (never yours).
  final List<Share> shares;

  /// Who paid (for [MoneyFlow.spend]) or received the money (for
  /// [MoneyFlow.income]) when it was not you: a [Share.personId]. Null: you.
  /// Then your part ([ownShareMinor]) is owed to them, and the others'
  /// parts are between them and that person.
  final String? paidBy;

  /// Your part was settled with [paidBy] (only when [paidBy] is set).
  final bool ownSettled;

  /// The payment came through a mandate, AutoPay or standing instruction
  /// (a hint the loader takes from the message; recurrences report it).
  final bool mandate;

  /// The credit card whose bill this pays, by the caller's key for the card
  /// (the app uses its last four digits): the bank's debit for the bill and
  /// the card's "payment received" both carry it. Usually a
  /// [MoneyFlow.transfer] (the caller decides: only the user's own card).
  /// See `billStatus`.
  final String? paysCard;

  /// The time of day is real. False for sources that give only a date
  /// (statements): then the time is not judged (no "odd hour").
  final bool timeKnown;

  /// The owner's own note on the payment ("Goa trip"), if any: Ask
  /// matches questions against it ([noteHas]). Never logged.
  final String? note;

  /// Spend (a debit).
  bool get isSpend => flow == MoneyFlow.spend;

  /// Your part: the amount less the others' parts (never below 0).
  int get ownShareMinor {
    final others = shares.fold(0, (a, s) => a + s.amountMinor);
    return others >= amountMinor ? 0 : amountMinor - others;
  }
}

/// The words of [text], lower case (letters and digits).
List<String> noteWords(String text) => [for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text.toLowerCase())) m[0]!];

/// [note] has every word of [words] ("goa trip" in "Trip to Goa with
/// friends"), each as a whole word or the start of one ("trip" in
/// "trips"); words of one or two letters must match whole.
bool noteHas(String? note, String words) {
  if (note == null) return false;
  final asked = noteWords(words);
  if (asked.isEmpty) return false;
  final have = noteWords(note);
  return asked.every((w) => have.any((h) => h == w || (w.length >= 3 && h.startsWith(w))));
}

/// Orders payments oldest first, ties by id: the one order every
/// computation uses, so results never depend on input order.
int byTime(Payment a, Payment b) {
  final c = a.at.compareTo(b.at);
  return c != 0 ? c : a.id.compareTo(b.id);
}
