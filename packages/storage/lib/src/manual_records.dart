/// Payments entered by hand as the ledger stores them (spec §3, manual quick
/// entry).
library;

import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_reconciliation/money_reconciliation.dart' show Decision, manualMessageId;

import 'payee_records.dart';

/// What the user typed for a payment entered by hand.
final class ManualInput {
  const ManualInput({
    required this.amountMinor,
    required this.direction,
    required this.occurredAt,
    this.payee,
    this.accountId,
    this.note,
    this.category,
    this.categoryPayee,
  });

  /// Above zero.
  final int amountMinor;
  final Direction direction;
  final DateTime occurredAt;

  /// Blank is none.
  final String? payee;

  /// A known account's id, `cashAccountId`, or null (not said).
  final String? accountId;

  /// The payment's note (F5): blank is none. Kept as the note of the
  /// entry's payment (`payment_notes`); an edit replaces that note (blank
  /// clears it). While the entry has no payment (on Review) it waits on the
  /// entry ([ManualEntry.note]). At most `paymentNoteMaxLength` characters.
  final String? note;

  /// A category the user picked (`Category.name`), remembered in the same
  /// database transaction: in payee memory for [categoryPayee], or without
  /// one for the entry itself (its message id, a key that survives delete
  /// and Undo).
  final String? category;
  final PayeeKey? categoryPayee;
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

  /// A note waiting for the entry's payment (given while it had none):
  /// once the entry is a payment its note is the payment's
  /// (`LedgerStore.paymentNote`), and this is null.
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
  const ManualSaved({required this.entry, required this.decision, this.txnId, this.lookalikes = const []});
  final ManualEntry entry;
  final Decision decision;

  /// The transaction it is linked to now; null when it waits in review (a
  /// recorded payment may already be it) or was deleted.
  final String? txnId;

  /// After an edit: other posted payments with its amount and direction
  /// near its time (an edit keeps its own transaction, so it may now be
  /// counted twice).
  final List<String> lookalikes;
}
