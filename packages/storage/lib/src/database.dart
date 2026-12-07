/// Drift schema of the ledger. No message bodies anywhere: an observation
/// row holds the reading (fields the parser extracted), never the text.
library;

import 'package:drift/drift.dart';
import 'package:meta/meta.dart' show visibleForTesting;

import 'database.steps.dart';

part 'database.g.dart';

/// The current reading of each message (one row per message id) and what the
/// ledger did with it. Since schema 11: indexed by transaction (the
/// re-decides of rows a message left) and, partially, by review (the
/// re-decides of waiting rows and hand entries).
@DataClassName('ObservationRow')
@TableIndex(name: 'observations_txn', columns: {#txnId})
@TableIndex.sql(
  "CREATE INDEX observations_review ON observations (amount_minor, occurred_at) WHERE decision = 'review'",
)
class Observations extends Table {
  TextColumn get messageId => text()();
  TextColumn get reader => text()();

  /// `Observation.toJson()`.
  TextColumn get json => text()();
  TextColumn get kind => text()();
  TextColumn get status => text()();
  IntColumn get occurredAt => integer().nullable()();
  IntColumn get amountMinor => integer().nullable()();
  TextColumn get reference => text().nullable()();

  /// Decision name (`newTxn`, `attach`, `review`, ...; `detach` is stored as
  /// its follow-up decision).
  TextColumn get decision => text()();

  /// The transaction the message is linked to after the decision, if any.
  TextColumn get txnId => text().nullable()();

  /// Review only.
  TextColumn get reason => text().nullable()();

  /// Review only: JSON list of transaction ids, sorted.
  TextColumn get candidates => text().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {messageId};
}

@DataClassName('AccountRow')
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get institutionId => text().nullable()();
  TextColumn get mask => text().nullable()();
  TextColumn get type => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TxnRow')
class Txns extends Table {
  /// Creation order; [id] is `txn:<n>`.
  IntColumn get n => integer()();
  TextColumn get id => text().unique()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text()();
  TextColumn get direction => text()();
  IntColumn get occurredAt => integer()();
  TextColumn get accountId => text().nullable()();
  TextColumn get counterparty => text().nullable()();
  TextColumn get reference => text().nullable()();
  TextColumn get state => text()();
  BoolColumn get verified => boolean()();

  @override
  Set<Column> get primaryKey => {n};
}

@DataClassName('EvidenceRow')
@TableIndex(name: 'evidence_message', columns: {#messageId})
@TableIndex(name: 'evidence_txn', columns: {#txnId})
@TableIndex(name: 'evidence_reference', columns: {#referenceKey})
@TableIndex(name: 'evidence_time', columns: {#occurredAt})
class EvidenceRows extends Table {
  @override
  String get tableName => 'evidence';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get messageId => text()();
  TextColumn get source => text()();
  TextColumn get txnId => text()();
  TextColumn get reader => text()();
  TextColumn get createdBy => text()();
  IntColumn get removedAt => integer().nullable()();

  /// Snapshot of the reading this evidence was decided from
  /// (`Observation.toJson()`), not a join to [Observations].
  TextColumn get observation => text()();

  /// Query copies of the snapshot's fields.
  IntColumn get occurredAt => integer().nullable()();

  /// `normalizeReference` of the snapshot's reference.
  TextColumn get referenceKey => text().nullable()();
}

@DataClassName('UpcomingRow')
class UpcomingItems extends Table {
  @override
  String get tableName => 'upcoming';

  TextColumn get messageId => text()();
  IntColumn get amountMinor => integer()();
  IntColumn get occurredAt => integer().nullable()();
  TextColumn get counterparty => text().nullable()();
  TextColumn get institutionId => text().nullable()();

  @override
  Set<Column> get primaryKey => {messageId};
}

/// What the user decided a message is (ADR-004, user decisions): one row per
/// settled message, kept apart from [Observations] so no re-read or
/// reconcile pass (which rewrite the observation row) can touch it. Deleted
/// on undo.
@DataClassName('UserDecisionRow')
class UserDecisions extends Table {
  TextColumn get messageId => text()();

  /// `UserDecision.name`: `payment`, `sameAs` or `notPayment`.
  TextColumn get decision => text()();

  /// `sameAs` only: the chosen transaction.
  TextColumn get txnId => text().nullable()();
  IntColumn get decidedAt => integer()();

  @override
  Set<Column> get primaryKey => {messageId};
}

/// People the user splits payments with (foundation F7), remembered by name
/// (one row per name, compared by [nameKey]) and, since schema 6, by phone.
/// Kept when their splits are deleted.
@DataClassName('PersonRow')
@TableIndex(name: 'people_phone', columns: {#phone}, unique: true)
class People extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// `personKey(name)`: trimmed, spaces collapsed, lower case.
  TextColumn get nameKey => text().unique()();
  IntColumn get createdAt => integer()();

  /// E.164 (`normalisePhone`), at most one person per number. Since schema 6
  /// (added to the table, so it is the last column).
  TextColumn get phone => text().nullable()();
}

/// A person's UPI ids (`normaliseVpa`; foundation F7): each belongs to one
/// person. Since schema 6.
@DataClassName('PersonVpaRow')
@TableIndex(name: 'person_vpas_person', columns: {#personId})
class PersonVpas extends Table {
  TextColumn get vpa => text()();
  IntColumn get personId => integer()();
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {vpa};
}

/// A payment split with people (spec §5, manual splits): one per
/// transaction, hanging off its id. Kept apart from the ledger's own tables,
/// so no re-read or reconcile pass touches it; when the transaction is voided
/// the split stays (shown as orphaned). Since schema 9 a row may also be a
/// group's entry outside the ledger ([kind] set; [txnId] is then
/// `entry:<id>`, never a transaction): an expense a member paid, or a
/// settle-up transfer between members.
@DataClassName('SplitRow')
@TableIndex(name: 'splits_group', columns: {#groupId})
class Splits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get txnId => text().unique()();

  /// The payment's amount and direction when it was split.
  IntColumn get totalMinor => integer()();
  TextColumn get direction => text()();

  /// `SplitMethod.name`.
  TextColumn get method => text()();
  IntColumn get yourMinor => integer()();

  /// `shares` only.
  IntColumn get yourWeight => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// The group it belongs to ([SplitGroups]), if any. Since schema 9.
  IntColumn get groupId => integer().nullable()();

  /// Who paid, when not the owner (a person id): an entry a member paid,
  /// or the payer of a settle-up transfer. Since schema 9.
  IntColumn get paidBy => integer().nullable()();

  /// A group entry outside the ledger (schema 9): `expense` (a member paid
  /// it) or `settlement` (one member paid another back); null for the
  /// split of a ledger payment.
  TextColumn get kind => text().nullable()();

  /// A group entry's own title and time (no transaction holds them).
  /// Since schema 9.
  TextColumn get title => text().nullable()();
  IntColumn get occurredAt => integer().nullable()();
}

/// One other person's part of a split.
@DataClassName('SplitShareRow')
@TableIndex(name: 'split_shares_person', columns: {#personId})
class SplitShares extends Table {
  IntColumn get splitId => integer()();
  IntColumn get personId => integer()();

  /// Order in the split, from 0.
  IntColumn get position => integer()();
  IntColumn get amountMinor => integer()();

  /// `shares` only.
  IntColumn get weight => integer().nullable()();

  /// When it was paid back in full (null: open): set when [paidMinor]
  /// reaches [amountMinor], cleared when it falls below.
  IntColumn get settledAt => integer().nullable()();

  /// How much of it was paid back (schema 8): friends' payments applied to
  /// it and the user's marks; between 0 and [amountMinor].
  IntColumn get paidMinor => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {splitId, personId};
}

/// Payments the user entered by hand (spec §3, manual quick entry): what they
/// typed. Each is recorded in the ledger as the message `manual:<id>`, a
/// reading of source kind `manual`, and decided like any message. A deleted
/// one keeps its row ([deletedAt] set; its reading moves no money), so delete
/// can be undone.
@DataClassName('ManualEntryRow')
class ManualEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amountMinor => integer()();

  /// `Direction.name`.
  TextColumn get direction => text()();
  TextColumn get payee => text().nullable()();
  IntColumn get occurredAt => integer()();

  /// An account id from [Accounts], `acct:cash` for cash, null when not said.
  TextColumn get accountId => text().nullable()();
  TextColumn get note => text().nullable()();

  /// The transaction it was last linked to (to carry a split or a category
  /// over when undoing a delete posts it again under a new id).
  TextColumn get txnId => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
}

/// The category the user chose for one payment: `txn:<id>`, or a hand
/// entry's message id (`manual:<id>`). The app's keys; kept apart from the
/// ledger's own tables, so no re-read or reconcile pass touches them. Up to
/// schema 4 it also held payee choices (`payee:debit:<name key>`,
/// `payee:credit:<name key>`, before that `payee:<name key>` for both); the
/// 4 → 5 step copied them to [PayeeProfiles], and those rows are kept but no
/// longer read.
@DataClassName('CategoryChoiceRow')
class CategoryChoices extends Table {
  TextColumn get key => text()();
  TextColumn get category => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Payee memory (foundation F2): what the user chose or confirmed about a
/// payee in one direction (`debit`: payments to them, `credit`: from them).
/// [payeeKey] is the app's display-name key. Kept apart from the ledger's own
/// tables, so no re-read or reconcile pass touches it. Since schema 5; the
/// payee keys of [CategoryChoices] were moved here.
@DataClassName('PayeeProfileRow')
class PayeeProfiles extends Table {
  /// `Direction.name`.
  TextColumn get direction => text()();
  TextColumn get payeeKey => text()();

  /// `Category.name`, and when it was chosen.
  TextColumn get category => text().nullable()();
  IntColumn get categoryAt => integer().nullable()();

  /// An amount the user chose or confirmed as usual (paise).
  IntColumn get usualMinor => integer().nullable()();
  TextColumn get displayName => text().nullable()();
  IntColumn get askedCategoryAt => integer().nullable()();

  /// JSON object: anomaly reason name → when the user said it is fine (ms).
  TextColumn get fine => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {direction, payeeKey};
}

/// The raw counterparty keys a payee profile was seen with (every message
/// form: a card descriptor, a UPI id...), so the profile is found again when
/// the payee's display name changes. Since schema 5.
@DataClassName('PayeeRawKeyRow')
class PayeeRawKeys extends Table {
  TextColumn get direction => text()();
  TextColumn get payeeKey => text()();
  TextColumn get rawKey => text()();
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {direction, payeeKey, rawKey};
}

/// UPI ids the user said are not a person's (foundation F7): removed from
/// them by hand, so VPA memory never adds them back by phone. Adding the UPI
/// id to them again takes it back. Since schema 7.
@DataClassName('PersonVpaRefusalRow')
class PersonVpaRefusals extends Table {
  TextColumn get vpa => text()();
  IntColumn get personId => integer()();
  IntColumn get refusedAt => integer()();

  @override
  Set<Column> get primaryKey => {vpa, personId};
}

/// A group of people splitting payments: a trip, a flat, an event (T14).
/// The owner is a member of every group without a row. Since schema 9.
@DataClassName('GroupRow')
class SplitGroups extends Table {
  @override
  String get tableName => 'split_groups';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// Its first and last day (local midnight, epoch millis), when it has
  /// dates (a trip).
  IntColumn get startsOn => integer().nullable()();
  IntColumn get endsOn => integer().nullable()();

  /// When it was archived (settled and put away); null while active.
  IntColumn get archivedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// The people in a group besides the owner. Since schema 9.
@DataClassName('GroupMemberRow')
@TableIndex(name: 'group_members_person', columns: {#personId})
class GroupMembers extends Table {
  IntColumn get groupId => integer()();
  IntColumn get personId => integer()();
  IntColumn get addedAt => integer()();

  @override
  Set<Column> get primaryKey => {groupId, personId};
}

/// Encrypted files (foundation F8, schema 10): one row per distinct content
/// (receipt photos and PDFs today). The file is `<hash>-<tag>.blob` in the
/// blob directory (`blobFileName`), encrypted with [key], its own random
/// 32-byte key: the key lives only here, in the encrypted ledger, so the
/// ledger's key wraps it. A row no live [Attachments] row names is garbage,
/// deleted with its file by the clean-up job after a grace period.
@DataClassName('BlobFileRow')
class BlobFiles extends Table {
  @override
  String get tableName => 'blob_files';

  /// SHA-256 (hex) of the plaintext: the same content is stored once.
  TextColumn get hash => text()();

  /// The file's key, 64 lowercase hex characters.
  TextColumn get key => text()();

  /// Plaintext bytes.
  IntColumn get size => integer()();
  TextColumn get mime => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {hash};
}

/// What is attached to a payment (receipt photos, PDFs): a blob by its
/// hash, hanging off the transaction id like a split, so no re-read or
/// reconcile pass touches it. [removedAt] set: taken off (Undo puts it
/// back; the blob is garbage once no live row names it, after a grace
/// period). Since schema 10.
@DataClassName('AttachmentRow')
@TableIndex(name: 'attachments_blob', columns: {#blobHash})
class Attachments extends Table {
  TextColumn get txnId => text()();
  TextColumn get blobHash => text()();

  /// Order on the payment, from 0.
  IntColumn get position => integer()();
  IntColumn get addedAt => integer()();
  IntColumn get removedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {txnId, blobHash};
}

/// A saved statement format (F4, schema 11): one bank file shape for one
/// account. The institution and the account's last 4 are fixed per format
/// (F4c re-review R1): every import of a format gives its rows the same
/// account, so the same movement always gets the same row key, and the
/// reader `statement:<id>` stands for one account. [signature] is the
/// file shape's (`formatSignature` in `packages/statements`); [mapping] is
/// `StatementMapping.toJson()` (JSON `{"v":2,…}`, with the owner's
/// direction confirmation), stored as given.
@DataClassName('StatementFormatRow')
@TableIndex(name: 'statement_formats_shape', columns: {#signature, #institutionId, #accountMask}, unique: true)
class StatementFormats extends Table {
  @override
  String get tableName => 'statement_formats';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get signature => text()();
  TextColumn get name => text()();

  /// The registry's institution id: required (R1).
  TextColumn get institutionId => text()();

  /// The account's last 4 (a bank account or a card).
  TextColumn get accountMask => text()();

  /// `AccountType.name` of the account: `bank`, `card` or `wallet`.
  TextColumn get accountType => text()();
  TextColumn get mapping => text()();

  /// Which of the file's dates its rows are dated by: `transaction` (the
  /// default) or `value` (F4c re-review R4: two formats of one account
  /// dated by different columns put one movement on two days; the overlap
  /// check flags that).
  TextColumn get dateColumn => text().withDefault(const Constant('transaction'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
}

/// One statement import (F4, schema 11): which format and account, the
/// period, the mode, the checks' result and where the decide job is. No
/// file name or file bytes are kept (plan D9). Undo is a revision: the
/// import stays, [state] `undone` ([undoneAt]), its rows' readings are
/// withdrawn (plan D11).
@DataClassName('StatementImportRow')
class StatementImports extends Table {
  @override
  String get tableName => 'statement_imports';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get formatId => integer()();
  TextColumn get accountId => text()();

  /// `csv`, `xlsx`, `xls`, `html` (the kind sniffed).
  TextColumn get fileKind => text()();

  /// The statement's first and last day, `YYYY-MM-DD`.
  TextColumn get periodFrom => text().nullable()();
  TextColumn get periodTo => text().nullable()();
  IntColumn get rows => integer()();

  /// `checked` or `matchOnly` (plan D3).
  TextColumn get mode => text()();

  /// The checks' result (JSON object, counts only: never a cell).
  TextColumn get checks => text()();
  IntColumn get openingMinor => integer().nullable()();
  IntColumn get closingMinor => integer().nullable()();

  /// `staged`, `deciding`, `done`, `undoing`, `undone`, or `failed` (its
  /// decide kept failing on an unexpected error: it holds no lane, Undo
  /// still works; F4e review I2).
  TextColumn get state => text()();

  /// How many decide runs in a row failed on an unexpected error.
  IntColumn get failures => integer().withDefault(const Constant(0))();

  /// The next position the job decides (import or undo).
  IntColumn get cursor => integer().withDefault(const Constant(0))();

  /// The result's counts (JSON object), when done.
  TextColumn get counts => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get finishedAt => integer().nullable()();
  IntColumn get undoneAt => integer().nullable()();
}

/// One statement row (F4, schema 11), the message `stmt:<key>` (plan D1,
/// D4): its fields and its narration, the row's "message text" for the
/// sheet and Review (plan D9: no capture queue holds it). Kept while any
/// import names it; shared by every import that has it.
@DataClassName('StatementRowRow')
@TableIndex(name: 'statement_rows_account_day', columns: {#accountId, #day})
class StatementRows extends Table {
  @override
  String get tableName => 'statement_rows';

  TextColumn get messageId => text()();
  TextColumn get accountId => text()();

  /// The transaction date, `YYYY-MM-DD`.
  TextColumn get day => text()();
  IntColumn get amountMinor => integer()();

  /// `Direction.name`.
  TextColumn get direction => text()();
  IntColumn get balanceMinor => integer().nullable()();
  TextColumn get valueDay => text().nullable()();
  TextColumn get narration => text()();
  TextColumn get reference => text().nullable()();

  @override
  Set<Column> get primaryKey => {messageId};
}

/// Which imports have a row (F4, schema 11): a row is live while one of
/// its imports is not undone. [reading] is the row's reading as that
/// import built it (`Observation.toJson()`: its reader is the import's
/// mode and format), recorded by the decide job; [position] orders the
/// import's rows oldest first.
@DataClassName('StatementRowImportRow')
@TableIndex(name: 'statement_row_imports_import', columns: {#importId, #position})
class StatementRowImports extends Table {
  @override
  String get tableName => 'statement_row_imports';

  TextColumn get messageId => text()();
  IntColumn get importId => integer()();
  IntColumn get position => integer()();
  TextColumn get reading => text()();

  @override
  Set<Column> get primaryKey => {messageId, importId};
}

/// Two accounts the owner said are one (F4c D6e: "Card ••1111 is a card on
/// account ••2222"), remembered from a settled statement review; matching
/// reads them only when a statement row is paired with a payment. Removed
/// links keep their row ([removedAt]).
@DataClassName('AccountLinkRow')
class AccountLinks extends Table {
  @override
  String get tableName => 'account_links';

  TextColumn get aliasAccountId => text()();
  TextColumn get accountId => text()();
  IntColumn get createdAt => integer()();
  IntColumn get removedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {aliasAccountId, accountId};
}

/// The owner's word on a debit and a credit between their own accounts
/// (F4h): one move ([paired]), or not (an automatic pair undone, or a
/// question answered "No"). By the two payments' ids.
@DataClassName('OwnMoveRow')
class OwnMoves extends Table {
  @override
  String get tableName => 'own_moves';

  TextColumn get debitTxnId => text()();
  TextColumn get creditTxnId => text()();
  BoolColumn get paired => boolean()();
  IntColumn get decidedAt => integer()();

  @override
  Set<Column> get primaryKey => {debitTxnId, creditTxnId};
}

/// The owner's note on a payment (F5, schema 12): one plain text per
/// transaction id, hanging off the id like a split or a receipt, and
/// following the payment when it is re-posted under a new id (a hand
/// entry's new transaction, "Not a payment" then Undo, a re-read, a
/// statement re-post: `_carryOver`, `_followMessage`). A hand entry's note
/// lives here too once the entry is a payment (`manual_entries.note` only
/// holds one waiting for its payment, e.g. an entry on Review).
@DataClassName('PaymentNoteRow')
class PaymentNotes extends Table {
  @override
  String get tableName => 'payment_notes';

  TextColumn get txnId => text()();
  TextColumn get note => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {txnId};
}

/// The ledger's schema version ([LedgerDatabase.schemaVersion]); a backup of
/// a later one is refused (T16).
const ledgerSchemaVersion = 12;

@DriftDatabase(
  tables: [
    Observations,
    Accounts,
    Txns,
    EvidenceRows,
    UpcomingItems,
    UserDecisions,
    People,
    Splits,
    SplitShares,
    ManualEntries,
    CategoryChoices,
    PayeeProfiles,
    PayeeRawKeys,
    PersonVpas,
    PersonVpaRefusals,
    SplitGroups,
    GroupMembers,
    BlobFiles,
    Attachments,
    StatementFormats,
    StatementImports,
    StatementRows,
    StatementRowImports,
    AccountLinks,
    OwnMoves,
    PaymentNotes,
  ],
)
class LedgerDatabase extends _$LedgerDatabase {
  LedgerDatabase(super.e);

  /// 1: the first ledger. 2: `user_decisions`. 3: `people`, `splits`,
  /// `split_shares`. 4: `manual_entries`, `category_choices`. 5:
  /// `payee_profiles` (the payee keys of `category_choices` moved in) and
  /// `payee_raw_keys`. 6: `people.phone` (unique index `people_phone`) and
  /// `person_vpas`. 7: `person_vpa_refusals`. 8: `split_shares.paid_minor`
  /// (part payments; a settled share counts as paid in full). 9:
  /// `split_groups`, `group_members`, and `splits.group_id`, `paid_by`,
  /// `kind`, `title`, `occurred_at` (index `splits_group`): groups and
  /// trips. 10: `blob_files` and `attachments` (index `attachments_blob`):
  /// encrypted files (F8) and receipts on payments. 11: `statement_formats`
  /// (unique index `statement_formats_shape`), `statement_imports`,
  /// `statement_rows` (index `statement_rows_account_day`),
  /// `statement_row_imports` (index `statement_row_imports_import`) and
  /// `account_links`: statement import (F4); indexes `observations_txn` and
  /// `observations_review` (partial: reviews by amount and time); and
  /// `own_moves`: the owner's word on moves between their accounts (F4h).
  /// 12: `payment_notes`: the owner's note on any payment (F5); hand
  /// entries' notes moved in ([moveEntryNotes]).
  @override
  int get schemaVersion => ledgerSchemaVersion;

  /// Creating the schema is idempotent (`IF NOT EXISTS` for tables and
  /// indexes): another engine may be creating it in the same file right now.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      for (final e in allSchemaEntities) {
        if (e is Index) {
          await m.createIndex(_ifNotExists(e));
        } else {
          await m.create(e);
        }
      }
    },
    // Two engines may open an old file at the same moment (the phone does
    // at start): the upgrade runs once, under the write lock, from the
    // version read under it ([upgradeOnce]). Each step stays idempotent
    // (`IF NOT EXISTS`), like onCreate, for an upgrade cut short.
    onUpgrade: (m, from, to) => upgradeOnce(m, from, to, _steps),
  );

  static final OnUpgrade _steps = stepByStep(
      from1To2: (m, schema) async {
        await m.create(schema.userDecisions);
      },
      from2To3: (m, schema) async {
        await m.create(schema.people);
        await m.create(schema.splits);
        await m.create(schema.splitShares);
        await m.createIndex(_ifNotExists(schema.splitSharesPerson));
      },
      from3To4: (m, schema) async {
        await m.create(schema.manualEntries);
        await m.create(schema.categoryChoices);
      },
      from4To5: (m, schema) async {
        await m.create(schema.payeeProfiles);
        await m.create(schema.payeeRawKeys);
        await movePayeeChoices(m.database);
      },
      from5To6: (m, schema) async {
        await addColumnOnce(m, schema.people, schema.people.phone);
        await m.createIndex(_ifNotExists(schema.peoplePhone));
        await m.create(schema.personVpas);
        await m.createIndex(_ifNotExists(schema.personVpasPerson));
      },
      from6To7: (m, schema) async {
        await m.create(schema.personVpaRefusals);
      },
      from7To8: (m, schema) async {
        await addColumnOnce(m, schema.splitShares, schema.splitShares.paidMinor);
        await markSettledPaid(m.database);
      },
      from8To9: (m, schema) async {
        await m.create(schema.splitGroups);
        await m.create(schema.groupMembers);
        await m.createIndex(_ifNotExists(schema.groupMembersPerson));
        for (final c in [
          schema.splits.groupId,
          schema.splits.paidBy,
          schema.splits.kind,
          schema.splits.title,
          schema.splits.occurredAt,
        ]) {
          await addColumnOnce(m, schema.splits, c);
        }
        await m.createIndex(_ifNotExists(schema.splitsGroup));
      },
      from9To10: (m, schema) async {
        await m.create(schema.blobFiles);
        await m.create(schema.attachments);
        await m.createIndex(_ifNotExists(schema.attachmentsBlob));
      },
      from10To11: (m, schema) async {
        await m.create(schema.statementFormats);
        await m.createIndex(_ifNotExists(schema.statementFormatsShape));
        await m.create(schema.statementImports);
        await m.create(schema.statementRows);
        await m.createIndex(_ifNotExists(schema.statementRowsAccountDay));
        await m.create(schema.statementRowImports);
        await m.createIndex(_ifNotExists(schema.statementRowImportsImport));
        await m.create(schema.accountLinks);
        await m.createIndex(_ifNotExists(schema.observationsTxn));
        await m.createIndex(_ifNotExists(schema.observationsReview));
        await m.create(schema.ownMoves);
      },
      from11To12: (m, schema) async {
        await m.create(schema.paymentNotes);
        await moveEntryNotes(m.database);
      },
  );
}

/// Called with the versions each time an engine runs the upgrade steps
/// itself (tests: two engines upgrade once between them).
@visibleForTesting
void Function(int from, int to)? onUpgradeStepsForTesting;

/// Called with the version drift read each time an engine enters
/// [upgradeOnce] (tests: both engines contended).
@visibleForTesting
void Function(int from)? onUpgradeEnteredForTesting;

/// A ledger written by a newer app than this one: refused, never opened or
/// relabelled (T16: a later schema is never read as this one).
final class LedgerTooNew extends StateError {
  LedgerTooNew(int found, int supported)
    : super('the ledger is at schema $found; this app reads up to $supported');
}

/// Runs [steps] from the file's version to [to] in one write transaction
/// that takes the write lock first (`BEGIN IMMEDIATE`, waiting on the busy
/// timeout) and reads `user_version` under it: a second engine that read
/// the old version before the first finished waits, finds the file at [to]
/// and does nothing. So steps never run twice at once, a data step never
/// reads rows another engine is changing, and the version never goes back
/// (a slower engine can no longer write an older step's version after a
/// faster one reached [to]). Steps write `user_version` as they go, inside
/// the transaction; a failure rolls back the whole upgrade.
///
/// A file newer than [to] (drift calls `onUpgrade` for a downgrade too) is
/// refused with [LedgerTooNew] and left as it is: drift writes the version
/// only after `onUpgrade` returns, so the file keeps its own.
///
/// Steps run inside this lock, so a future step must not open its own
/// transaction (`transaction()`, a raw `BEGIN`: "cannot start a transaction
/// within a transaction"), must not use drift's `alterTable` (it begins a
/// transaction and sets `foreign_keys`), and must not change
/// `PRAGMA foreign_keys` (ignored inside a transaction). Rebuild a table
/// with plain statements instead.
Future<void> upgradeOnce(Migrator m, int from, int to, OnUpgrade steps) async {
  onUpgradeEnteredForTesting?.call(from);
  if (from > to) throw LedgerTooNew(from, to);
  final db = m.database;
  await db.customStatement('BEGIN IMMEDIATE');
  try {
    final now = (await db.customSelect('PRAGMA user_version').getSingle()).read<int>('user_version');
    if (now > to) throw LedgerTooNew(now, to);
    if (now < to) {
      final start = now < from ? from : now;
      onUpgradeStepsForTesting?.call(start, to);
      await steps(m, start, to);
    }
    await db.customStatement('COMMIT');
  } on Object {
    try {
      await db.customStatement('ROLLBACK');
    } on Object {
      // Already rolled back by SQLite.
    }
    rethrow;
  }
}

/// Copies the payee choices of `category_choices` (schema 4) into
/// `payee_profiles`: `payee:debit:<k>` and `payee:credit:<k>` to their
/// direction, then a direction-less `payee:<k>` (the first build's) to both
/// directions where that direction has none. `INSERT OR IGNORE`, so running
/// it again (an upgrade cut short, or a second engine upgrading the same file
/// at the same moment) changes nothing and never overwrites a profile. The
/// old rows are kept (user data is never deleted by a migration).
Future<void> movePayeeChoices(DatabaseConnectionUser db) async {
  Future<void> copy(String direction, String prefix, {String where = ''}) => db.customStatement(
    'INSERT OR IGNORE INTO payee_profiles '
    '(direction, payee_key, category, category_at, created_at, updated_at) '
    "SELECT '$direction', substr(key, ${prefix.length + 1}), category, updated_at, updated_at, updated_at "
    "FROM category_choices WHERE substr(key, 1, ${prefix.length}) = '$prefix' "
    'AND length(key) > ${prefix.length}$where',
  );
  await copy('debit', 'payee:debit:');
  await copy('credit', 'payee:credit:');
  const legacy = " AND substr(key, 1, 12) <> 'payee:debit:' AND substr(key, 1, 13) <> 'payee:credit:'";
  await copy('debit', 'payee:', where: legacy);
  await copy('credit', 'payee:', where: legacy);
}

/// Schema 12: a hand entry's note becomes its payment's note
/// (`payment_notes`, one note concept on a payment, F5). Entries linked to a
/// transaction move, oldest first; a deleted entry's only when its payment
/// is void (for Undo: a deleted entry merged into a live payment was not
/// shown there, so its note stays on the entry and comes back with Undo).
/// Two notes on one payment are joined (a blank line between), never one
/// dropped; a note already there as a paragraph is not added again, so
/// running it again (an upgrade cut short, a second engine at the same
/// moment) changes nothing. Each statement is atomic. Text is moved as it
/// is, whatever its length. An entry not linked to a payment keeps its
/// note until it is one (`_followEntry`).
Future<void> moveEntryNotes(DatabaseConnectionUser db) async {
  final rows = await db.customSelect(
    'SELECT e.id AS id, e.txn_id AS txn_id, e.note AS note FROM manual_entries e '
    'WHERE e.txn_id IS NOT NULL AND e.note IS NOT NULL AND (e.deleted_at IS NULL '
    "OR EXISTS (SELECT 1 FROM txns t WHERE t.id = e.txn_id AND t.state = 'void_')) "
    'ORDER BY e.updated_at, e.id',
  ).get();
  for (final r in rows) {
    final id = r.read<int>('id');
    final txn = r.read<String>('txn_id');
    final note = r.read<String>('note').trim();
    if (note.isNotEmpty) {
      await db.customStatement(
        'INSERT OR IGNORE INTO payment_notes (txn_id, note, updated_at) '
        'SELECT ?, ?, updated_at FROM manual_entries WHERE id = ?',
        [txn, note, id],
      );
      await db.customStatement(
        'UPDATE payment_notes SET note = note || char(10, 10) || ? WHERE txn_id = ? '
        'AND instr(char(10, 10) || note || char(10, 10), char(10, 10) || ? || char(10, 10)) = 0',
        [note, txn, note],
      );
    }
    await db.customStatement('UPDATE manual_entries SET note = NULL WHERE id = ?', [id]);
  }
}

/// Schema 8: a share settled before part payments existed was paid in
/// full. Only rows still at 0 are written, so running it again (an upgrade
/// cut short, or a second engine at the same moment) changes nothing.
Future<void> markSettledPaid(DatabaseConnectionUser db) => db.customStatement(
  'UPDATE split_shares SET paid_minor = amount_minor WHERE settled_at IS NOT NULL AND paid_minor = 0',
);

/// Adds [column] to [table] unless it is there: SQLite has no `ADD COLUMN
/// IF NOT EXISTS`, so an upgrade cut short after the column was added, or a
/// second engine upgrading the same file at the same moment, would fail on
/// it. The check and the add are not atomic: an add that loses that race
/// fails with "duplicate column name", which is the outcome wanted.
Future<void> addColumnOnce(Migrator m, TableInfo<Table, dynamic> table, GeneratedColumn<Object> column) async {
  Future<bool> has() async =>
      (await m.database
              .customSelect(
                'SELECT 1 FROM pragma_table_info(?) WHERE name = ?',
                variables: [Variable.withString(table.actualTableName), Variable.withString(column.name)],
              )
              .get())
          .isNotEmpty;
  if (await has()) return;
  try {
    await m.addColumn(table, column);
  } on Object {
    if (!await has()) rethrow;
  }
}

/// [e] created with `IF NOT EXISTS` (tables are already: drift's `create`).
Index _ifNotExists(Index e) {
  final sql = e.createStatementsByDialect[SqlDialect.sqlite]!;
  return Index(
    e.entityName,
    sql.replaceFirstMapped(RegExp(r'^CREATE (UNIQUE )?INDEX '), (m) => 'CREATE ${m[1] ?? ''}INDEX IF NOT EXISTS '),
  );
}
