import 'snapshot.dart';

/// Settling review items: the user's decisions, written to the ledger on the
/// phone (`LedgerMoneySource`, device-only) and kept in memory in the web
/// preview (`SampleMoneySource`). Shared code knows only this interface, so
/// it never imports storage. Each call is one small saved-state write (no
/// long work, ADR-002); afterwards the source tells the screens to reload.
abstract interface class ReviewActions {
  /// Settles the message [messageId] (a review item's id) as [settlement].
  /// A later reading of the message never overrides it.
  Future<void> settle(String messageId, Settlement settlement);

  /// Removes the user's decision about [messageId]; the message is decided
  /// again from its reading.
  Future<void> undo(String messageId);
}
