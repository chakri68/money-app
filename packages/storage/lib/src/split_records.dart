/// Splits as the ledger stores them (spec §5, manual splits): a payment split
/// between you and people remembered by name.
library;

import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction;

/// How a name is compared: trimmed, inner spaces collapsed, lower case.
/// "Asha", " asha " and "ASHA" are one person.
String personKey(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Someone the user splits payments with.
final class Person {
  const Person({required this.id, required this.name});
  final int id;

  /// As first entered (trimmed).
  final String name;

  @override
  bool operator ==(Object o) => o is Person && o.id == id && o.name == name;
  @override
  int get hashCode => Object.hash(id, name);
  @override
  String toString() => 'Person($id, $name)';
}

/// One other person's part of a split, to store.
final class ShareInput {
  const ShareInput(this.name, this.amountMinor, {this.weight});

  /// The person, by name: a remembered one, or someone new (remembered from
  /// now on).
  final String name;
  final int amountMinor;

  /// [SplitMethod.shares] only.
  final int? weight;
}

/// One other person's part of a stored split.
final class StoredShare {
  const StoredShare({required this.person, required this.amountMinor, this.weight, this.settledAt});
  final Person person;
  final int amountMinor;
  final int? weight;

  /// When the user marked it paid back; null while it is open.
  final DateTime? settledAt;
  bool get settled => settledAt != null;
}

/// A stored split of transaction [txnId].
final class StoredSplit {
  const StoredSplit({
    required this.txnId,
    required this.totalMinor,
    required this.direction,
    required this.method,
    required this.yourMinor,
    this.yourWeight,
    required this.shares,
    required this.createdAt,
    required this.updatedAt,
  });
  final String txnId;

  /// The payment's amount and direction when it was split (the payment may
  /// change or be voided later; the split keeps these).
  final int totalMinor;
  final Direction direction;
  final SplitMethod method;
  final int yourMinor;
  final int? yourWeight;

  /// In the order they were entered.
  final List<StoredShare> shares;
  final DateTime createdAt;
  final DateTime updatedAt;

  SplitParts get parts => SplitParts(yourMinor, [for (final s in shares) s.amountMinor]);
}
