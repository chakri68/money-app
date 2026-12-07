part of 'ledger_store.dart';

/// The owner's word on moves between their own accounts (F4h): which
/// debit and credit are one move, and which are not. Stored by the two
/// payments' ids; the pairing itself is insights' (`pairOwnMoves`).
extension OwnMovesStore on LedgerStore {
  /// Every decision, oldest first.
  Future<List<OwnMoveRecord>> ownMoveDecisions() async => [
    for (final r in await (_db.select(_db.ownMoves)..orderBy([(m) => OrderingTerm(expression: m.decidedAt)])).get())
      OwnMoveRecord(debitTxnId: r.debitTxnId, creditTxnId: r.creditTxnId, paired: r.paired),
  ];

  /// The owner said debit [debitTxnId] and credit [creditTxnId] are one
  /// move ([paired]) or not. Replaces an earlier word on the same two.
  Future<void> decideOwnMove(String debitTxnId, String creditTxnId, {required bool paired}) => _db.transaction(() async {
    await _writeLock();
    await _db
        .into(_db.ownMoves)
        .insertOnConflictUpdate(
          OwnMovesCompanion.insert(
            debitTxnId: debitTxnId,
            creditTxnId: creditTxnId,
            paired: paired,
            decidedAt: _clock().millisecondsSinceEpoch,
          ),
        );
  });

  /// The owner's word on moves of payment [old] now applies to [live] (the
  /// same money re-posted under a new id: a re-read, "Not a payment" then
  /// Undo), as receipts follow it (F4h review M2). A word [live] already
  /// has on the same pair is kept.
  Future<void> _moveOwnMoves(String old, String live) async {
    await _db.customStatement(
      'UPDATE OR IGNORE own_moves SET debit_txn_id = ? WHERE debit_txn_id = ?',
      [live, old],
    );
    await _db.customStatement(
      'UPDATE OR IGNORE own_moves SET credit_txn_id = ? WHERE credit_txn_id = ?',
      [live, old],
    );
  }

  /// Forgets the owner's word on the two (Undo): the rules decide again.
  Future<void> forgetOwnMove(String debitTxnId, String creditTxnId) => _db.transaction(() async {
    await _writeLock();
    await (_db.delete(_db.ownMoves)
          ..where((m) => m.debitTxnId.equals(debitTxnId) & m.creditTxnId.equals(creditTxnId)))
        .go();
  });
}

/// The owner's word on a debit and a credit (F4h).
final class OwnMoveRecord {
  const OwnMoveRecord({required this.debitTxnId, required this.creditTxnId, required this.paired});
  final String debitTxnId;
  final String creditTxnId;
  final bool paired;
}
