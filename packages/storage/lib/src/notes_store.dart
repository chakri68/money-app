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
  /// [paymentNoteMaxLength] that is longer than the note it replaces (a
  /// note from before F5, or one joined from two, may be longer: it can be
  /// kept or shortened), and [PaymentGone] when the payment is missing or
  /// void. With [restoring] (Undo of a removal: the owner's own stored
  /// text coming back), any length is taken.
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false}) => _db.transaction(() async {
    await _writeLock();
    final payment = await txn(txnId);
    if (payment == null || payment.state == TxnState.void_) throw PaymentGone(txnId);
    await _setNote(txnId, restoring ? note : cleanPaymentNote(note, current: await paymentNote(txnId)));
  });

  /// Writes [text] (already cleaned; null deletes) as the note of [txnId].
  /// No length check: stored text is moved as it is.
  Future<void> _setNote(String txnId, String? text) async {
    final t = text?.trim();
    if (t == null || t.isEmpty) {
      await (_db.delete(_db.paymentNotes)..where((r) => r.txnId.equals(txnId))).go();
      return;
    }
    await _db
        .into(_db.paymentNotes)
        .insertOnConflictUpdate(
          PaymentNotesCompanion.insert(txnId: txnId, note: t, updatedAt: _clock().millisecondsSinceEpoch),
        );
  }

  /// The note of payment [from] goes to [to] (the same money under a new
  /// id). When [to] has its own, the two are joined into [to]'s note
  /// ([joinNotes]): no note is left behind on a void payment, none is lost.
  Future<void> _moveNote(String from, String to) async {
    final moved = await paymentNote(from);
    if (moved == null) return;
    final theirs = await paymentNote(to);
    if (theirs == null) {
      await _db.customStatement('UPDATE OR IGNORE payment_notes SET txn_id = ? WHERE txn_id = ?', [to, from]);
    } else {
      await _setNote(to, joinNotes(theirs, moved));
    }
    await (_db.delete(_db.paymentNotes)..where((r) => r.txnId.equals(from))).go();
  }

  /// A hand entry's note waiting on the entry (`manual_entries.note`: given
  /// while it had no payment, or a deleted entry's from before schema 12)
  /// becomes part of the note of its payment [txnId], joined to the note
  /// the payment has ([joinNotes]). The entry then holds none.
  Future<void> _settleEntryNote(int entryId, String txnId) async {
    final row = await (_db.select(_db.manualEntries)..where((m) => m.id.equals(entryId))).getSingleOrNull();
    if (row == null || row.note == null) return;
    final waiting = row.note!.trim();
    if (waiting.isNotEmpty) await _setNote(txnId, joinNotes(await paymentNote(txnId), waiting));
    await (_db.update(
      _db.manualEntries,
    )..where((m) => m.id.equals(entryId))).write(const ManualEntriesCompanion(note: Value(null)));
  }
}

/// Two notes on what is now one payment, as one: [first], a blank line,
/// then [second]. Either alone when the other is blank, and [first] alone
/// when it already holds [second] as one of its paragraphs (joined
/// before). The result may be over [paymentNoteMaxLength]: nothing the
/// owner wrote is cut.
String? joinNotes(String? first, String? second) {
  final a = first?.trim();
  final b = second?.trim();
  if (b == null || b.isEmpty) return (a == null || a.isEmpty) ? null : a;
  if (a == null || a.isEmpty) return b;
  if ('\n\n$a\n\n'.contains('\n\n$b\n\n')) return a;
  return '$a\n\n$b';
}

/// [note] trimmed, null when blank. Throws [ArgumentError] when it is over
/// [paymentNoteMaxLength] characters (code points) and longer than
/// [current], the note it replaces: the limit is on what is typed, so a
/// longer note already stored can be kept as it is or shortened.
String? cleanPaymentNote(String? note, {String? current}) {
  final text = note?.trim();
  if (text == null || text.isEmpty) return null;
  final n = text.characters;
  if (n > paymentNoteMaxLength && n > (current?.trim().characters ?? 0)) {
    throw ArgumentError.value('($n characters)', 'note', 'is over $paymentNoteMaxLength characters');
  }
  return text;
}

extension on String {
  /// Its length in user-perceived characters, near enough without
  /// `package:characters`: code points (an emoji counts once).
  int get characters => runes.length;
}
