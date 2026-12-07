/// Moves between the owner's own accounts (F4h), as the screens see them:
/// a payment's other leg, and what the owner can say. The pairing is
/// insights' (`pairOwnMoves`); the owner's word is stored in the ledger.
library;

import 'package:flutter/foundation.dart' show immutable;

/// A payment's part in a move: the other leg, and whether the owner said
/// so ([confirmed]) or the rules found it clear.
@immutable
class TxnMove {
  const TxnMove({required this.otherTxnId, required this.out, this.confirmed = false, this.otherAccount});
  final String otherTxnId;

  /// This payment is the money out (the debit leg).
  final bool out;
  final bool confirmed;

  /// The other leg's account ("Acme Bank ••3333"), when known.
  final String? otherAccount;

  /// The pair as the ledger keys it: (debit, credit).
  (String, String) pairWith(String thisTxnId) => out ? (thisTxnId, otherTxnId) : (otherTxnId, thisTxnId);
}

/// What the owner can say about moves.
abstract interface class MoveActions {
  /// Debit [debitTxnId] and credit [creditTxnId] are one move.
  Future<void> pairMove(String debitTxnId, String creditTxnId);

  /// Debit [debitTxnId] went to none of [creditTxnIds] ("No", "Not a
  /// move"): neither is asked about together again.
  Future<void> notMove(String debitTxnId, List<String> creditTxnIds);

  /// Forgets the owner's word on the two (Undo): the rules decide again.
  Future<void> forgetMove(String debitTxnId, String creditTxnId);
}

/// The app's move actions while it runs, for the payment sheet ("Not a
/// move"), opened from many places: set by the device shell and the
/// preview, null in tests that do not set it.
MoveActions? activeMoves;
