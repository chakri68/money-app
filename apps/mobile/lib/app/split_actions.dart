import 'paybacks.dart';
import 'people.dart';
import 'snapshot.dart';

/// Splitting payments with people: written to the ledger on the phone
/// (`LedgerMoneySource`, device-only) and kept in memory in the web preview
/// (`SampleMoneySource`). Shared code knows only this interface, so it never
/// imports storage. Each call is one small saved-state write on a tap (no
/// long work, ADR-002); afterwards the source tells the screens to reload.
abstract interface class SplitActions {
  /// Splits transaction [txnId] as [split] (replacing an earlier split of
  /// it). New names are remembered. Throws when the parts do not add up to
  /// the payment exactly, or the payment is no longer recorded.
  Future<void> saveSplit(String txnId, TxnSplit split);

  /// Removes the split of [txnId]; its people stay remembered.
  Future<void> deleteSplit(String txnId);

  /// Marks [person]'s share of the split of [txnId] paid back, or open again
  /// ([settled] false: undo). [personId], when given, finds the share by the
  /// remembered person instead (a person renamed since is still them).
  /// Throws [StateError] when there is no such share.
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId});

  /// The people foundation (F7) the split editor chooses people through
  /// (from contacts too); null: by name only.
  People? get people;

  /// Friends' payments that settle their shares (T13): undo, and the
  /// suggestions' answers; null: none.
  Paybacks? get paybacks;
}
