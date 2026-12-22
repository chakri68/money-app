import 'package:material_ui/material_ui.dart';

import 'snapshot.dart';

/// What a transaction's detail sheet loads on demand (not part of the
/// [MoneySnapshot]): the messages linked to it. From saved state only
/// (ADR-002): the ledger's evidence and the stored messages on the phone
/// (`LedgerMoneySource`), sample data in the web preview.
abstract interface class TxnDetailSource {
  /// The detail of the ledger transaction [txnId] (`Txn.id`). Throws when it
  /// cannot be read now.
  Future<TxnDetail> detail(String txnId);
}

/// One stored message by its ledger message id (`sms:<id>`), read on demand
/// for the Review tab's "Show message" (saved state only; never logged).
abstract interface class MessageReader {
  /// The message, or null when it was never recorded. Its text is null when
  /// it is no longer stored. Throws when it cannot be read now.
  Future<LinkedMessage?> message(String messageId);
}

class TxnDetail {
  const TxnDetail({this.messages = const [], this.decisions = const []});

  /// The messages linked to the transaction now, oldest first.
  final List<LinkedMessage> messages;

  /// Decisions the user made that link a message to this transaction (each
  /// can be undone).
  final List<TxnDecision> decisions;
}

/// A user decision behind a transaction: [messageId] was settled as [kind]
/// (`payment` or `sameAs`).
class TxnDecision {
  const TxnDecision({required this.messageId, required this.kind});
  final String messageId;
  final SettleKind kind;

  /// What the user said, for the detail sheet.
  String get label => switch (kind) {
    SettleKind.payment => "You said it's a payment",
    SettleKind.sameAs => 'You matched a message to this payment',
    SettleKind.notPayment => "You said it's not a payment",
  };
}

/// Where a linked message came from.
enum MessageKind {
  sms('SMS', Icons.sms_outlined),
  email('Email', Icons.mail_outline),
  statement('Statement', Icons.description_outlined),
  notification('Notification', Icons.notifications_none),

  /// A payment the user entered by hand (its "text" is their note).
  manual('Entered by you', Icons.edit_note);

  const MessageKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// One message linked to a transaction.
class LinkedMessage {
  const LinkedMessage({
    required this.sender,
    required this.kind,
    required this.reader,
    this.at,
    this.body,
    this.institution,
    this.messageId,
  });

  /// The ledger's message id (`sms:12`, `stmt:<key>`), when known: the
  /// payment sheet's row actions on a statement row use it (F4f).
  final String? messageId;

  /// A statement row (its text is the row's narration).
  bool get statementRow => messageId?.startsWith('stmt:') ?? kind == MessageKind.statement;

  /// When it was sent.
  final DateTime? at;

  /// The sender's code ("XX-HDFCBK"), or a name when the message is gone.
  final String sender;

  /// The bank, card or wallet it came from ("HDFC Bank"), when known: the
  /// tile's heading.
  final String? institution;
  final MessageKind kind;

  /// Who read this message for the ledger.
  final TxnSource reader;

  /// The message text, shown to the owner on screen only (never logged).
  /// Null when it is no longer stored.
  final String? body;
}

/// How a reader is named on screen.
String readerLabel(TxnSource s) => switch (s) {
  TxnSource.ai => 'AI',
  TxnSource.rule => 'Your format',
  TxnSource.parser => 'Basic reader',
  TxnSource.manual => 'Entered by you',
  TxnSource.statement => 'Statement',
};

final _creditCard = RegExp(r'\bcredit\s*card\b', caseSensitive: false);
final _debitCard = RegExp(r'\bdebit\s*card\b', caseSensitive: false);
final _card = RegExp(r'\bcard\b', caseSensitive: false);
final _bankAccount = RegExp(r'\b(a/c|acct|account)\b', caseSensitive: false);

/// The account a transaction's messages name when they give no last 4
/// digits: "HDFC Bank credit card", "Test Bank account" (display only, from
/// the message text on screen). Null when none names a card or an account.
String? accountFromMessages(List<LinkedMessage> messages) {
  for (final m in messages) {
    final body = m.body;
    if (body == null) continue;
    final kind = _creditCard.hasMatch(body)
        ? 'credit card'
        : _debitCard.hasMatch(body)
        ? 'debit card'
        // "A/c" before a bare "card": an account message may say "block
        // your card" in its footer.
        : _bankAccount.hasMatch(body)
        ? 'account'
        : _card.hasMatch(body)
        ? 'card'
        : null;
    if (kind == null) continue;
    final name = m.institution;
    if (name != null) return '$name $kind';
    return kind == 'account' ? 'Bank account' : kind[0].toUpperCase() + kind.substring(1);
  }
  return null;
}
