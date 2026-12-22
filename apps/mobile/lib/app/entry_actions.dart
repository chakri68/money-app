import 'payee_memory.dart' show Undo;
import 'prefs.dart' show QuickLabel;
import 'snapshot.dart';

/// Payments entered by hand, and what the user picks for one payment (its
/// category, a quick label's name): written to the
/// ledger on the phone (`LedgerMoneySource`, device-only) and kept in memory
/// in the web preview (`SampleMoneySource`). Shared code knows only this
/// interface, so it never imports storage. Each call is one small
/// saved-state write on a tap (no long work, ADR-002); afterwards the source
/// tells the screens to reload.
abstract interface class EntryActions {
  /// Records a payment the user entered. With [EntryInput.category] the
  /// category is remembered for its payee in payee memory (`PayeeRef.entered`),
  /// in the same write, or for the payment without one.
  Future<EntrySaved> addEntry(EntryInput input);

  /// Changes the entry [entryId] (`TxnEntry.id`) to [input].
  Future<EntrySaved> editEntry(String entryId, EntryInput input);

  /// "Not the same payment": the entry [entryId], merged with a payment read
  /// from a message, becomes its own payment again (a decision the ledger
  /// keeps: re-reads do not merge them). Returns what [samePayment] needs to
  /// undo it (the messages whose "Same as" became "It's a payment").
  Future<List<String>> notSamePayment(String entryId);

  /// "Same as": the entry [entryId] is the payment [txnId]; [restore] (from
  /// [notSamePayment]) are "Same as" it again.
  Future<void> samePayment(String entryId, String txnId, {List<String> restore = const []});

  /// Deletes the entry [entryId]; [restoreEntry] undoes it.
  Future<void> deleteEntry(String entryId);

  Future<void> restoreEntry(String entryId);

  /// Remembers [category] for the payment [txnId] alone (one with no payee:
  /// a payee's category is payee memory's, `PayeeActions.chooseCategory`);
  /// null forgets it, so the model's or the keyword table's category shows
  /// again.
  Future<void> choosePaymentCategory(String txnId, Category? category);

  /// Labels payment [txn] [label] (T20, `quick_labels.dart`): this payment
  /// only is titled and keyed by the label's name, with the label's category
  /// (its own category choice); with `QuickLabel.remember`, every later
  /// payment to its UPI id too (payee memory). Its notification goes.
  /// Completes with the Undo ([unlabelPayment]).
  Future<Undo> labelPayment(Txn txn, QuickLabel label);

  /// Takes [txn]'s label back: as it was before the label (category, and
  /// the UPI id's remembered name), or, for a label remembered for its UPI
  /// id, forgets it for that payee.
  Future<void> unlabelPayment(Txn txn);

  /// Names each payment its name, that payment alone (null: takes back a
  /// name given so; a quick label stays): titled by it, its payee and
  /// category untouched. In one write; completes with the Undo of all.
  Future<Undo> namePayments(List<(Txn, String?)> names);

  /// Chooses each payment's own category ([choosePaymentCategory], null
  /// forgets it), in one write: "From now on" keeps earlier payments as
  /// they are, "All" lets their payee's choice show. Completes with the
  /// Undo, which puts each one's earlier own choice back.
  Future<Undo> choosePaymentCategories(Map<String, Category?> choices);

  /// Sets the owner's note on payment [txnId] (F5, any payment: read from
  /// a message or a statement, entered by hand, a move); null or blank
  /// clears it. At most [maxNoteLength] characters. The note follows the
  /// payment when the ledger re-posts it under a new id. Never logged.
  /// With [restoring] (Undo of "Remove note": text that was stored), any
  /// length is taken.
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false});
}

/// What the user entered for a payment.
class EntryInput {
  const EntryInput({
    required this.amountMinor,
    required this.credit,
    required this.at,
    this.payee,
    this.accountId,
    this.note,
    this.category,
  });

  /// Above zero.
  final int amountMinor;

  /// Received (true) or spent.
  final bool credit;
  final DateTime at;
  final String? payee;

  /// An [AccountChoice.id], or null when not said.
  final String? accountId;

  /// The payment's note (F5, [Txn.note]): an edit replaces it, blank
  /// clears it.
  final String? note;

  /// The category the user picked, when they changed it from the one shown
  /// first; null keeps what the app would pick.
  final Category? category;
}

/// What adding a payment by hand did.
class EntrySaved {
  const EntrySaved(this.entryId, {this.inReview = false, this.looksRecorded = false});

  /// The entry's id (`TxnEntry.id`), for Undo.
  final String entryId;

  /// A payment recorded from a message may already be it: it waits on
  /// Review ("Same as" or "It's a payment") instead of being counted.
  final bool inReview;

  /// After an edit: a recorded payment now looks like it (it may be counted
  /// twice; an edit keeps its own payment).
  final bool looksRecorded;
}
