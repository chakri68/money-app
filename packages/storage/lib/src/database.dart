/// Drift schema of the ledger. No message bodies anywhere: an observation
/// row holds the reading (fields the parser extracted), never the text.
library;

import 'package:drift/drift.dart';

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

@DriftDatabase(tables: [Observations, Accounts, Txns, EvidenceRows, UpcomingItems])
class LedgerDatabase extends _$LedgerDatabase {
  LedgerDatabase(super.e);

  @override
  int get schemaVersion => 1;

  /// Creating the schema is idempotent (`IF NOT EXISTS` for tables and
  /// indexes): another engine may be creating it in the same file right now.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      for (final e in allSchemaEntities) {
        if (e is Index) {
          final sql = e.createStatementsByDialect[SqlDialect.sqlite]!;
          await m.createIndex(Index(e.entityName, sql.replaceFirst('CREATE INDEX ', 'CREATE INDEX IF NOT EXISTS ')));
        } else {
          await m.create(e);
        }
      }
    },
  );
}
