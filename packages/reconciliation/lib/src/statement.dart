/// Statement rows in the ledger (F4c, plan D3, D5, D6): readers, the
/// withdrawn reading of an undone import, review reasons and account links.
/// A row is a message of source [MessageSource.statement] (`stmt:<key>`),
/// read by code (`statement:<formatId>` for a checked import,
/// `statement-unchecked:<formatId>` for a match-only one) and decided by
/// `decide` like any message.
library;

import 'package:money_ingestion/money_ingestion.dart';

import 'ledger.dart';

/// Prefix of a statement row's message id.
const statementMessagePrefix = 'stmt:';

/// The reader prefix of a checked import's rows (balance continuity or the
/// printed totals passed: trusted evidence, D3).
const checkedStatementReaderPrefix = 'statement:';

/// The reader prefix of a match-only import's rows (nothing checked their
/// amounts and directions against the file: they attach to payments that
/// messages already give, and never become payments by themselves, D3).
const uncheckedStatementReaderPrefix = 'statement-unchecked:';

/// A statement row's reader, checked or match-only.
bool isStatementReader(String reader) =>
    reader.startsWith(checkedStatementReaderPrefix) || reader.startsWith(uncheckedStatementReaderPrefix);

/// A match-only import's reader (D3, owner answer 3).
bool isUncheckedStatementReader(String reader) => reader.startsWith(uncheckedStatementReaderPrefix);

/// A checked import's reader (D3).
bool isCheckedStatementReader(String reader) => reader.startsWith(checkedStatementReaderPrefix);

/// The window, in calendar days, within which a statement row and another
/// piece of evidence may be one payment (rows are dated by day: 0, 1, 2 or
/// 3 days apart, whatever the message's hour; review M1).
const statementWindowDays = 3;

/// At most this many statement rows waiting in review are decided again
/// when a payment posts or gains evidence near them (oldest first): keeps
/// the re-decide bounded when many rows share an amount and a week; the
/// reconcile pass (`redecideStatementReviews`) catches up with the rest.
const nearbyRowReviewsCap = 50;

/// A reference ties a statement row to a payment only when the two are at
/// most this far apart (D6a): a NACH mandate's id (UMRN) repeats every
/// month, and must never merge one month's debit into another's.
const statementReferenceWindow = Duration(days: 6);

/// A match-only import's row that no payment from a message matches: it
/// waits in Review ("Add all as payments" is **It's a payment**), never
/// posted unseen (owner answer 3).
const reviewNotOnAnyMessage = 'not on any message; add it?';

/// A row that would be a new payment, but a message recorded a payment of
/// the same amount and direction within the window on another account that
/// may be at the same bank (D6e: a debit card's SMS names the card, the
/// statement names the account). **Same as** settles it, and the two
/// accounts can be remembered as one ([proposedAccountLink]).
const reviewOtherAccount = 'recorded on another account?';

/// The reading of a statement row whose import was undone (D6f, D11): it
/// moves no money, so `decide` unlinks it before anything else (its payment
/// is voided unless other evidence backs it), whatever the owner decided
/// about it. A re-import records the row's own reading again.
Observation withdrawnStatementReading(Observation row) => Observation(
  status: ObservationStatus.ignored,
  parser: row.parser,
  kind: ObservationKind.other,
  amountMinor: row.amountMinor,
  currency: row.currency,
  direction: row.direction,
  accountLast4: row.accountLast4,
  reference: row.reference,
  counterparty: row.counterparty,
  reason: 'statement import undone',
  occurredAt: row.occurredAt,
  institutionId: row.institutionId,
  source: MessageSource.statement,
);

/// Two account ids the owner said are one account (a card on a bank
/// account: "Card ••1111 is a card on account ••2222"), stored as a pair
/// ([alias] the account a message named, [account] the statement's).
/// Matching treats them as the same account ([LedgerView.accountsLinked]).
typedef AccountLink = ({String alias, String account});

/// The link to offer after the owner settled statement row [o] (of
/// [messageId]) as **Same as** [txnId]: the payment's account as the
/// alias of the row's account, when both are known and differ. Null for
/// anything else (not a statement row, no account on either side, or the
/// same account).
///
/// A link is read only when a statement row is paired with a payment
/// (D6e's question), never between messages: it never makes a credit card
/// and a bank account one account for SMS or hand entries. None is offered
/// when the two accounts' types are known and differ (a credit card is not
/// a card on a bank account).
AccountLink? proposedAccountLink(String messageId, Observation o, LedgerView view, String txnId) {
  if (o.source != MessageSource.statement && !messageId.startsWith(statementMessagePrefix)) return null;
  final row = accountOf(o);
  final theirs = view.txn(txnId)?.accountId;
  if (row == null || theirs == null || theirs == row.id) return null;
  if (typesDiffer(view.account(row.id)?.type, view.account(theirs)?.type)) return null;
  return (alias: theirs, account: row.id);
}

/// Both types are known (not [AccountType.unknown]) and differ.
bool typesDiffer(AccountType? a, AccountType? b) =>
    a != null && b != null && a != AccountType.unknown && b != AccountType.unknown && a != b;

/// The reading (and its reader) to record and keep for statement row
/// message when [o], read by [reader], arrives and [stored] (read by
/// [storedReader]) is the row's current kept reading: a match-only reading
/// never replaces a checked reading of money that moved (review I3, R6),
/// so every later decision about the row (a re-decide after a detach, the
/// owner's undo, the reconcile pass) still reads it as checked. A withdrawn
/// reading (undo of the import) or a checked one always replaces it.
/// `MemoryLedger` applies it to every statement row it records; a store
/// must apply it before writing the row's observation (F4d).
({Observation reading, String reader}) statementReadingToKeep({
  Observation? stored,
  String? storedReader,
  required Observation o,
  required String reader,
}) {
  if (stored != null &&
      storedReader != null &&
      isCheckedStatementReader(storedReader) &&
      stored.movesMoney &&
      isUncheckedStatementReader(reader) &&
      o.movesMoney) {
    return (reading: stored, reader: storedReader);
  }
  return (reading: o, reader: reader);
}
