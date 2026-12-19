/// Payee memory as the ledger stores it (foundation F2, ADR-005): one profile
/// per payee and direction holding what the user chose or confirmed about
/// them. Facts that follow from the payments (first and last seen, how many,
/// the usual amount) are not stored: insights derives them from history.
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction;

/// A payee in one direction, as the app keys it: [name] is the payee's
/// display-name key (the app normalises it), [raw] the raw counterparty's key
/// of the payment it was seen on, if any. A profile is found by [name], else
/// (the display name changed, e.g. a cleanup rule or the model renamed it) by
/// one of the raw keys it was seen with. Equal by all three.
final class PayeeKey {
  const PayeeKey(this.direction, this.name, {this.raw});
  final Direction direction;
  final String name;
  final String? raw;

  @override
  bool operator ==(Object o) => o is PayeeKey && o.direction == direction && o.name == name && o.raw == raw;
  @override
  int get hashCode => Object.hash(direction, name, raw);
  @override
  String toString() => 'PayeeKey(${direction.name}, $name${raw == null ? '' : ', raw $raw'})';
}

/// What the user chose or confirmed about one payee in one direction. Every
/// field is optional: a cleared choice is null (the row stays).
final class PayeeRecord {
  const PayeeRecord({
    required this.direction,
    required this.key,
    this.rawKeys = const {},
    this.category,
    this.categoryAt,
    this.usualMinor,
    this.displayName,
    this.askedCategoryAt,
    this.fine = const {},
    this.fineAmounts = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  final Direction direction;

  /// The display-name key it is stored under.
  final String key;

  /// The raw counterparty keys it was seen with (every message form).
  final Set<String> rawKeys;

  /// The category the user chose for every payment with this payee in this
  /// direction (`Category.name`), and when.
  final String? category;
  final DateTime? categoryAt;

  /// An amount the user chose or confirmed as usual (paise, above zero). The
  /// usual amount from history is insights' (the median); this is only what
  /// the user said.
  final int? usualMinor;

  /// A name the user gave the payee, shown instead of the derived one.
  final String? displayName;

  /// When the user was last asked to pick its category (ask once).
  final DateTime? askedCategoryAt;

  /// Unusual-charge reasons (insights' `AnomalyReason.name`) the user said
  /// are fine for this payee, and when; also the app's other per-payee
  /// flags by name (`notSubscription`, T10), so a flag needs no new column.
  final Map<String, DateTime> fine;

  /// The amount (paise) accepted with a flag in [fine], when one was
  /// (T17: "this is fine" for a charge far above usual covers up to it).
  final Map<String, int> fineAmounts;
  final DateTime createdAt;
  final DateTime updatedAt;
}

/// What [LedgerStore.setPayeeCategory] changed, to undo it
/// ([LedgerStore.undoPayeeCategory]).
final class PayeeCategoryChange {
  const PayeeCategoryChange(this.payee, this.before, this.payments);
  final PayeeKey payee;

  /// The payee's category before (as found, raw match included).
  final String? before;

  /// The single-payment choices it cleared, by key, with their category.
  final Map<String, String> payments;
}

/// What forgetting a category took away ([LedgerStore.forgetCategory]), for
/// its Undo: the single-payment choices (key → category) and the payees'
/// (direction, key, when chosen).
final class CategoryForgotten {
  const CategoryForgotten(this.category, this.payments, this.payees);
  final String category;
  final Map<String, String> payments;
  final List<({String direction, String key, int? at})> payees;

  bool get isEmpty => payments.isEmpty && payees.isEmpty;

  @override
  // No payee names in logs.
  String toString() => 'CategoryForgotten(${payments.length} payments, ${payees.length} payees)';
}
