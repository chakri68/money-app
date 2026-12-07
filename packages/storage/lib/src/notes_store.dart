part of 'ledger_store.dart';

/// The longest note a payment keeps (F5), in characters after trimming.
const paymentNoteMaxLength = 500;

/// The owner's note on any payment (F5, schema 12): one plain text per
/// transaction id in `payment_notes`. It follows the payment when the same
/// money is re-posted under a new id, as receipts do (`_carryOver`,
/// `_followMessage`). Owner content: never logged.
extension PaymentNotesStore on LedgerStore {
  /// Every note, by transaction id (one read, for the screens' loader).
  Future<Map<String, String>> paymentNotes() async => {
    for (final r in await _db.select(_db.paymentNotes).get()) r.txnId: r.note,
  };

  /// The note on payment [txnId], if any.
  Future<String?> paymentNote(String txnId) async =>
      (await (_db.select(_db.paymentNotes)..where((r) => r.txnId.equals(txnId))).getSingleOrNull())?.note;

  /// Sets the note on payment [txnId] to [note] (trimmed); null or blank
  /// clears it. Throws [ArgumentError] for a note over
  /// [paymentNoteMaxLength] and [PaymentGone] when the payment is missing
  /// or void.
  Future<void> setPaymentNote(String txnId, String? note) => _db.transaction(() async {
    await _writeLock();
    final payment = await txn(txnId);
    if (payment == null || payment.state == TxnState.void_) throw PaymentGone(txnId);
    await _setNote(txnId, note);
  });

  Future<void> _setNote(String txnId, String? note) async {
    final text = cleanPaymentNote(note);
    if (text == null) {
      await (_db.delete(_db.paymentNotes)..where((r) => r.txnId.equals(txnId))).go();
      return;
    }
    await _db
        .into(_db.paymentNotes)
        .insertOnConflictUpdate(
          PaymentNotesCompanion.insert(txnId: txnId, note: text, updatedAt: _clock().millisecondsSinceEpoch),
        );
  }

  /// The note of payment [from] goes to [to] (the same money under a new
  /// id), unless [to] has its own: then both stay where they are (nothing
  /// the owner wrote is lost; [from] is void and not shown).
  Future<void> _moveNote(String from, String to) async {
    await _db.customStatement(
      'INSERT OR IGNORE INTO payment_notes (txn_id, note, updated_at) '
      'SELECT ?, note, updated_at FROM payment_notes WHERE txn_id = ?',
      [to, from],
    );
    await _db.customStatement(
      'DELETE FROM payment_notes WHERE txn_id = ? AND note = (SELECT note FROM payment_notes WHERE txn_id = ?)',
      [from, to],
    );
  }

  /// A hand entry's note waiting on the entry (`manual_entries.note`: given
  /// while it had no payment, or before schema 12) becomes the note of its
  /// payment [txnId], unless that payment has its own (then it waits on).
  Future<void> _settleEntryNote(int entryId, String txnId) async {
    final row = await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingleOrNull();
    final waiting = cleanPaymentNote(row?.note);
    if (row == null || row.note == null) return;
    if (waiting != null && await paymentNote(txnId) != null) return;
    if (waiting != null) await _setNote(txnId, waiting);
    await (_db.update(
      _db.manualEntries,
    )..where((m) => m.id.equals(entryId))).write(const ManualEntriesCompanion(note: Value(null)));
  }
}

/// [note] trimmed, null when blank. Throws [ArgumentError] when it is over
/// [paymentNoteMaxLength] characters.
String? cleanPaymentNote(String? note) {
  final text = note?.trim();
  if (text == null || text.isEmpty) return null;
  if (text.characters > paymentNoteMaxLength) {
    throw ArgumentError.value('(${text.length} characters)', 'note', 'is over $paymentNoteMaxLength characters');
  }
  return text;
}

extension on String {
  /// Its length in user-perceived characters, near enough without
  /// `package:characters`: code points (an emoji counts once).
  int get characters => runes.length;
}
