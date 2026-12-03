/// Payments entered by hand as the ledger stores them (spec §3, manual quick
/// entry).
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_reconciliation/money_reconciliation.dart' show Decision, manualMessageId;

/// What the user typed for a payment entered by hand.
final class ManualInput {
  const ManualInput({
    required this.amountMinor,
    required this.direction,
    required this.occurredAt,
    this.payee,
    this.accountId,
    this.note,
  });

  /// Above zero.
  final int amountMinor;
  final Direction direction;
  final DateTime occurredAt;

  /// Blank is none.
  final String? payee;

  /// A known account's id, `cashAccountId`, or null (not said).
  final String? accountId;

  /// Blank is none.
  final String? note;
}

/// A stored payment entered by hand.
final class ManualEntry {
  const ManualEntry({
    required this.id,
    required this.amountMinor,
    required this.direction,
    required this.occurredAt,
    this.payee,
    this.accountId,
    this.note,
    this.txnId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });
  final int id;
  final int amountMinor;
  final Direction direction;
  final DateTime occurredAt;
  final String? payee;
  final String? accountId;
  final String? note;

  /// The transaction it was last linked to (kept after a delete).
  final String? txnId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// When the user deleted it (null: it stands).
  final DateTime? deletedAt;
  bool get deleted => deletedAt != null;

  /// Its message id in the ledger (`manual:<id>`).
  String get messageId => manualMessageId(id);
}

/// What saving an entry did.
final class ManualSaved {
  const ManualSaved({required this.entry, required this.decision, this.txnId});
  final ManualEntry entry;
  final Decision decision;

  /// The transaction it is linked to now; null when it waits in review (a
  /// recorded payment may already be it) or was deleted.
  final String? txnId;
}
