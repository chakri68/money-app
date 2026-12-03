import 'groups.dart';
import 'paybacks.dart';
import 'people.dart';
import 'snapshot.dart';

/// What [SplitActions.payShare] did to a share: [appliedMinor] added
/// (negative: taken off), what is paid of it now, and its amount.
/// [changed] false: what was paid was not the amount expected; nothing was
/// written.
class ShareChange {
  const ShareChange({
    required this.appliedMinor,
    required this.paidMinor,
    required this.amountMinor,
    this.changed = true,
    this.settledAt,
  });
  final int appliedMinor;
  final int paidMinor;
  final int amountMinor;
  final bool changed;

  /// When it was settled (paid in full), if it is.
  final DateTime? settledAt;

  /// What is still owed on it.
  int get openMinor => amountMinor - paidMinor;
}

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

  /// Marks [person]'s share of the split of [txnId] paid back in full, or
  /// open again ([settled] false: nothing paid). [personId], when given,
  /// finds the share by the remembered person instead (a person renamed
  /// since is still them). Throws [StateError] when there is no such share.
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId});

  /// Adds [deltaMinor] (negative: takes off) to what was paid of [person]'s
  /// share of the split of [txnId] (part payments), kept between 0 and its
  /// amount; settled when it covers it. With [expectedPaid], only when what
  /// was paid is still that (else nothing is written: [ShareChange.changed]
  /// false). A delta of 0 writes nothing and tells where the share stands.
  /// When this write settles it, its settle time is [at] (default now), so
  /// the caller can tell later that its own write settled it. [personId] as
  /// for [settleShare]. Throws [StateError] when there is no such share.
  Future<ShareChange> payShare(
    String txnId,
    String person,
    int deltaMinor, {
    int? personId,
    int? expectedPaid,
    DateTime? at,
  });

  /// The people foundation (F7) the split editor chooses people through
  /// (from contacts too); null: by name only.
  People? get people;

  /// Friends' payments that settle their shares (T13): undo, and the
  /// suggestions' answers; null: none.
  Paybacks? get paybacks;

  /// Groups and trips (T14): the split editor's "Add to group", the
  /// groups' pages; null: none.
  Groups? get groups;
}
