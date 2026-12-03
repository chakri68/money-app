/// Drift schema of the ledger. No message bodies anywhere: an observation
/// row holds the reading (fields the parser extracted), never the text.
library;

import 'package:drift/drift.dart';

import 'database.steps.dart';

part 'database.g.dart';

/// The current reading of each message (one row per message id) and what the
/// ledger did with it.
@DataClassName('ObservationRow')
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

/// People the user splits payments with, remembered by name (one row per
/// name, compared by [nameKey]). Kept when their splits are deleted.
@DataClassName('PersonRow')
class People extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();

  /// `personKey(name)`: trimmed, spaces collapsed, lower case.
  TextColumn get nameKey => text().unique()();
  IntColumn get createdAt => integer()();
}

/// A payment split with people (spec §5, manual splits): one per
/// transaction, hanging off its id. Kept apart from the ledger's own tables,
/// so no re-read or reconcile pass touches it; when the transaction is voided
/// the split stays (shown as orphaned).
@DataClassName('SplitRow')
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

  /// When the user marked it paid back (null: open).
  IntColumn get settledAt => integer().nullable()();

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

/// The category the user chose (correction memory): by payee
/// (`payee:<name key>`) or for one transaction (`txn:<id>`). The app's keys;
/// kept apart from the ledger's own tables, so no re-read or reconcile pass
/// touches them.
@DataClassName('CategoryChoiceRow')
class CategoryChoices extends Table {
  TextColumn get key => text()();
  TextColumn get category => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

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
  ],
)
class LedgerDatabase extends _$LedgerDatabase {
  LedgerDatabase(super.e);

  /// 1: the first ledger. 2: `user_decisions`. 3: `people`, `splits`,
  /// `split_shares`. 4: `manual_entries`, `category_choices`.
  @override
  int get schemaVersion => 4;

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
    // Each step is idempotent (`IF NOT EXISTS`), like onCreate: two engines
    // may open an old file at the same moment and both upgrade it.
    onUpgrade: stepByStep(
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
    ),
  );
}

/// [e] created with `IF NOT EXISTS` (tables are already: drift's `create`).
Index _ifNotExists(Index e) {
  final sql = e.createStatementsByDialect[SqlDialect.sqlite]!;
  return Index(e.entityName, sql.replaceFirst('CREATE INDEX ', 'CREATE INDEX IF NOT EXISTS '));
}
