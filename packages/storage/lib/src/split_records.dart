/// Splits as the ledger stores them (spec §5, manual splits): a payment split
/// between you and people remembered by name.
library;

import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction;

import 'people_records.dart';

/// One other person's part of a split, to store.
final class ShareInput {
  const ShareInput(this.name, this.amountMinor, {this.weight, this.personId});

  /// The person, by name: a remembered one, or someone new (remembered from
  /// now on). Used only when [personId] is not a remembered person.
  final String name;

  /// The person, by id (wins over [name]: a person renamed since the split
  /// was opened is still them, never a new person under the old name).
  final int? personId;
  final int amountMinor;

  /// [SplitMethod.shares] only.
  final int? weight;
}

/// One other person's part of a stored split.
final class StoredShare {
  const StoredShare({
    required this.person,
    required this.amountMinor,
    this.weight,
    this.settledAt,
    this.paidMinor = 0,
  });
  final Person person;
  final int amountMinor;
  final int? weight;

  /// When it was paid back in full; null while some of it is open.
  final DateTime? settledAt;
  bool get settled => settledAt != null;

  /// How much of it was paid back (0 to [amountMinor]; part payments).
  final int paidMinor;

  /// What is still owed on it.
  int get openMinor => paidMinor >= amountMinor ? 0 : amountMinor - paidMinor;
}

/// What a group entry outside the ledger is (schema 9).
enum EntryKind {
  /// A payment a member made for the group ("Asha paid ₹6,000 for the
  /// hotel"): never the owner's spend, income or budget.
  expense,

  /// A settle-up transfer: [StoredSplit.paidBy] (null: the owner) paid the
  /// one share's person (no share: the owner) back.
  settlement,
}

/// The prefix of a group entry's id ([StoredSplit.txnId] of an entry).
const groupEntryPrefix = 'entry:';

/// A stored split of transaction [txnId], or a group's entry outside the
/// ledger ([kind] set; [txnId] is then its `entry:<n>` id).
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
    this.groupId,
    this.paidBy,
    this.kind,
    this.title,
    this.occurredAt,
  });
  final String txnId;

  /// The group it belongs to, if any.
  final int? groupId;

  /// Who paid, when not the owner.
  final Person? paidBy;

  /// Null: the split of a ledger payment. Else a group entry outside the
  /// ledger, with its own [title] and [occurredAt].
  final EntryKind? kind;
  final String? title;
  final DateTime? occurredAt;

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

/// What a change to a share's paid amount did: [appliedMinor] added (negative:
/// taken off), and what is paid now. [changed] false: the share's paid amount
/// was not the one expected, nothing was written.
final class SharePaid {
  const SharePaid({required this.appliedMinor, required this.paidMinor, this.changed = true, this.settledAt});
  final int appliedMinor;
  final int paidMinor;
  final bool changed;

  /// When it was settled (paid in full), if it is.
  final DateTime? settledAt;
}
