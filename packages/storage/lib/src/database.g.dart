// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $ObservationsTable extends Observations
    with TableInfo<$ObservationsTable, ObservationRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ObservationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _readerMeta = const VerificationMeta('reader');
  @override
  late final GeneratedColumn<String> reader = GeneratedColumn<String>(
    'reader',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jsonMeta = const VerificationMeta('json');
  @override
  late final GeneratedColumn<String> json = GeneratedColumn<String>(
    'json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _referenceMeta = const VerificationMeta(
    'reference',
  );
  @override
  late final GeneratedColumn<String> reference = GeneratedColumn<String>(
    'reference',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _decisionMeta = const VerificationMeta(
    'decision',
  );
  @override
  late final GeneratedColumn<String> decision = GeneratedColumn<String>(
    'decision',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _candidatesMeta = const VerificationMeta(
    'candidates',
  );
  @override
  late final GeneratedColumn<String> candidates = GeneratedColumn<String>(
    'candidates',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    messageId,
    reader,
    json,
    kind,
    status,
    occurredAt,
    amountMinor,
    reference,
    decision,
    txnId,
    reason,
    candidates,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'observations';
  @override
  VerificationContext validateIntegrity(
    Insertable<ObservationRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('reader')) {
      context.handle(
        _readerMeta,
        reader.isAcceptableOrUnknown(data['reader']!, _readerMeta),
      );
    } else if (isInserting) {
      context.missing(_readerMeta);
    }
    if (data.containsKey('json')) {
      context.handle(
        _jsonMeta,
        json.isAcceptableOrUnknown(data['json']!, _jsonMeta),
      );
    } else if (isInserting) {
      context.missing(_jsonMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    } else if (isInserting) {
      context.missing(_statusMeta);
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    }
    if (data.containsKey('reference')) {
      context.handle(
        _referenceMeta,
        reference.isAcceptableOrUnknown(data['reference']!, _referenceMeta),
      );
    }
    if (data.containsKey('decision')) {
      context.handle(
        _decisionMeta,
        decision.isAcceptableOrUnknown(data['decision']!, _decisionMeta),
      );
    } else if (isInserting) {
      context.missing(_decisionMeta);
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    }
    if (data.containsKey('candidates')) {
      context.handle(
        _candidatesMeta,
        candidates.isAcceptableOrUnknown(data['candidates']!, _candidatesMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId};
  @override
  ObservationRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ObservationRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      reader: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reader'],
      )!,
      json: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}json'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      ),
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      ),
      reference: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference'],
      ),
      decision: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}decision'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      ),
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      ),
      candidates: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}candidates'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ObservationsTable createAlias(String alias) {
    return $ObservationsTable(attachedDatabase, alias);
  }
}

class ObservationRow extends DataClass implements Insertable<ObservationRow> {
  final String messageId;
  final String reader;

  /// `Observation.toJson()`.
  final String json;
  final String kind;
  final String status;
  final int? occurredAt;
  final int? amountMinor;
  final String? reference;

  /// Decision name (`newTxn`, `attach`, `review`, ...; `detach` is stored as
  /// its follow-up decision).
  final String decision;

  /// The transaction the message is linked to after the decision, if any.
  final String? txnId;

  /// Review only.
  final String? reason;

  /// Review only: JSON list of transaction ids, sorted.
  final String? candidates;
  final int updatedAt;
  const ObservationRow({
    required this.messageId,
    required this.reader,
    required this.json,
    required this.kind,
    required this.status,
    this.occurredAt,
    this.amountMinor,
    this.reference,
    required this.decision,
    this.txnId,
    this.reason,
    this.candidates,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['reader'] = Variable<String>(reader);
    map['json'] = Variable<String>(json);
    map['kind'] = Variable<String>(kind);
    map['status'] = Variable<String>(status);
    if (!nullToAbsent || occurredAt != null) {
      map['occurred_at'] = Variable<int>(occurredAt);
    }
    if (!nullToAbsent || amountMinor != null) {
      map['amount_minor'] = Variable<int>(amountMinor);
    }
    if (!nullToAbsent || reference != null) {
      map['reference'] = Variable<String>(reference);
    }
    map['decision'] = Variable<String>(decision);
    if (!nullToAbsent || txnId != null) {
      map['txn_id'] = Variable<String>(txnId);
    }
    if (!nullToAbsent || reason != null) {
      map['reason'] = Variable<String>(reason);
    }
    if (!nullToAbsent || candidates != null) {
      map['candidates'] = Variable<String>(candidates);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ObservationsCompanion toCompanion(bool nullToAbsent) {
    return ObservationsCompanion(
      messageId: Value(messageId),
      reader: Value(reader),
      json: Value(json),
      kind: Value(kind),
      status: Value(status),
      occurredAt: occurredAt == null && nullToAbsent
          ? const Value.absent()
          : Value(occurredAt),
      amountMinor: amountMinor == null && nullToAbsent
          ? const Value.absent()
          : Value(amountMinor),
      reference: reference == null && nullToAbsent
          ? const Value.absent()
          : Value(reference),
      decision: Value(decision),
      txnId: txnId == null && nullToAbsent
          ? const Value.absent()
          : Value(txnId),
      reason: reason == null && nullToAbsent
          ? const Value.absent()
          : Value(reason),
      candidates: candidates == null && nullToAbsent
          ? const Value.absent()
          : Value(candidates),
      updatedAt: Value(updatedAt),
    );
  }

  factory ObservationRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ObservationRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      reader: serializer.fromJson<String>(json['reader']),
      json: serializer.fromJson<String>(json['json']),
      kind: serializer.fromJson<String>(json['kind']),
      status: serializer.fromJson<String>(json['status']),
      occurredAt: serializer.fromJson<int?>(json['occurredAt']),
      amountMinor: serializer.fromJson<int?>(json['amountMinor']),
      reference: serializer.fromJson<String?>(json['reference']),
      decision: serializer.fromJson<String>(json['decision']),
      txnId: serializer.fromJson<String?>(json['txnId']),
      reason: serializer.fromJson<String?>(json['reason']),
      candidates: serializer.fromJson<String?>(json['candidates']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'reader': serializer.toJson<String>(reader),
      'json': serializer.toJson<String>(json),
      'kind': serializer.toJson<String>(kind),
      'status': serializer.toJson<String>(status),
      'occurredAt': serializer.toJson<int?>(occurredAt),
      'amountMinor': serializer.toJson<int?>(amountMinor),
      'reference': serializer.toJson<String?>(reference),
      'decision': serializer.toJson<String>(decision),
      'txnId': serializer.toJson<String?>(txnId),
      'reason': serializer.toJson<String?>(reason),
      'candidates': serializer.toJson<String?>(candidates),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  ObservationRow copyWith({
    String? messageId,
    String? reader,
    String? json,
    String? kind,
    String? status,
    Value<int?> occurredAt = const Value.absent(),
    Value<int?> amountMinor = const Value.absent(),
    Value<String?> reference = const Value.absent(),
    String? decision,
    Value<String?> txnId = const Value.absent(),
    Value<String?> reason = const Value.absent(),
    Value<String?> candidates = const Value.absent(),
    int? updatedAt,
  }) => ObservationRow(
    messageId: messageId ?? this.messageId,
    reader: reader ?? this.reader,
    json: json ?? this.json,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    occurredAt: occurredAt.present ? occurredAt.value : this.occurredAt,
    amountMinor: amountMinor.present ? amountMinor.value : this.amountMinor,
    reference: reference.present ? reference.value : this.reference,
    decision: decision ?? this.decision,
    txnId: txnId.present ? txnId.value : this.txnId,
    reason: reason.present ? reason.value : this.reason,
    candidates: candidates.present ? candidates.value : this.candidates,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ObservationRow copyWithCompanion(ObservationsCompanion data) {
    return ObservationRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      reader: data.reader.present ? data.reader.value : this.reader,
      json: data.json.present ? data.json.value : this.json,
      kind: data.kind.present ? data.kind.value : this.kind,
      status: data.status.present ? data.status.value : this.status,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      reference: data.reference.present ? data.reference.value : this.reference,
      decision: data.decision.present ? data.decision.value : this.decision,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      reason: data.reason.present ? data.reason.value : this.reason,
      candidates: data.candidates.present
          ? data.candidates.value
          : this.candidates,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ObservationRow(')
          ..write('messageId: $messageId, ')
          ..write('reader: $reader, ')
          ..write('json: $json, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('reference: $reference, ')
          ..write('decision: $decision, ')
          ..write('txnId: $txnId, ')
          ..write('reason: $reason, ')
          ..write('candidates: $candidates, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    reader,
    json,
    kind,
    status,
    occurredAt,
    amountMinor,
    reference,
    decision,
    txnId,
    reason,
    candidates,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ObservationRow &&
          other.messageId == this.messageId &&
          other.reader == this.reader &&
          other.json == this.json &&
          other.kind == this.kind &&
          other.status == this.status &&
          other.occurredAt == this.occurredAt &&
          other.amountMinor == this.amountMinor &&
          other.reference == this.reference &&
          other.decision == this.decision &&
          other.txnId == this.txnId &&
          other.reason == this.reason &&
          other.candidates == this.candidates &&
          other.updatedAt == this.updatedAt);
}

class ObservationsCompanion extends UpdateCompanion<ObservationRow> {
  final Value<String> messageId;
  final Value<String> reader;
  final Value<String> json;
  final Value<String> kind;
  final Value<String> status;
  final Value<int?> occurredAt;
  final Value<int?> amountMinor;
  final Value<String?> reference;
  final Value<String> decision;
  final Value<String?> txnId;
  final Value<String?> reason;
  final Value<String?> candidates;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ObservationsCompanion({
    this.messageId = const Value.absent(),
    this.reader = const Value.absent(),
    this.json = const Value.absent(),
    this.kind = const Value.absent(),
    this.status = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.reference = const Value.absent(),
    this.decision = const Value.absent(),
    this.txnId = const Value.absent(),
    this.reason = const Value.absent(),
    this.candidates = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ObservationsCompanion.insert({
    required String messageId,
    required String reader,
    required String json,
    required String kind,
    required String status,
    this.occurredAt = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.reference = const Value.absent(),
    required String decision,
    this.txnId = const Value.absent(),
    this.reason = const Value.absent(),
    this.candidates = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       reader = Value(reader),
       json = Value(json),
       kind = Value(kind),
       status = Value(status),
       decision = Value(decision),
       updatedAt = Value(updatedAt);
  static Insertable<ObservationRow> custom({
    Expression<String>? messageId,
    Expression<String>? reader,
    Expression<String>? json,
    Expression<String>? kind,
    Expression<String>? status,
    Expression<int>? occurredAt,
    Expression<int>? amountMinor,
    Expression<String>? reference,
    Expression<String>? decision,
    Expression<String>? txnId,
    Expression<String>? reason,
    Expression<String>? candidates,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (reader != null) 'reader': reader,
      if (json != null) 'json': json,
      if (kind != null) 'kind': kind,
      if (status != null) 'status': status,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (reference != null) 'reference': reference,
      if (decision != null) 'decision': decision,
      if (txnId != null) 'txn_id': txnId,
      if (reason != null) 'reason': reason,
      if (candidates != null) 'candidates': candidates,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ObservationsCompanion copyWith({
    Value<String>? messageId,
    Value<String>? reader,
    Value<String>? json,
    Value<String>? kind,
    Value<String>? status,
    Value<int?>? occurredAt,
    Value<int?>? amountMinor,
    Value<String?>? reference,
    Value<String>? decision,
    Value<String?>? txnId,
    Value<String?>? reason,
    Value<String?>? candidates,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ObservationsCompanion(
      messageId: messageId ?? this.messageId,
      reader: reader ?? this.reader,
      json: json ?? this.json,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      occurredAt: occurredAt ?? this.occurredAt,
      amountMinor: amountMinor ?? this.amountMinor,
      reference: reference ?? this.reference,
      decision: decision ?? this.decision,
      txnId: txnId ?? this.txnId,
      reason: reason ?? this.reason,
      candidates: candidates ?? this.candidates,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (reader.present) {
      map['reader'] = Variable<String>(reader.value);
    }
    if (json.present) {
      map['json'] = Variable<String>(json.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (reference.present) {
      map['reference'] = Variable<String>(reference.value);
    }
    if (decision.present) {
      map['decision'] = Variable<String>(decision.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (candidates.present) {
      map['candidates'] = Variable<String>(candidates.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ObservationsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('reader: $reader, ')
          ..write('json: $json, ')
          ..write('kind: $kind, ')
          ..write('status: $status, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('reference: $reference, ')
          ..write('decision: $decision, ')
          ..write('txnId: $txnId, ')
          ..write('reason: $reason, ')
          ..write('candidates: $candidates, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AccountsTable extends Accounts
    with TableInfo<$AccountsTable, AccountRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AccountsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _institutionIdMeta = const VerificationMeta(
    'institutionId',
  );
  @override
  late final GeneratedColumn<String> institutionId = GeneratedColumn<String>(
    'institution_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _maskMeta = const VerificationMeta('mask');
  @override
  late final GeneratedColumn<String> mask = GeneratedColumn<String>(
    'mask',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, institutionId, mask, type];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'accounts';
  @override
  VerificationContext validateIntegrity(
    Insertable<AccountRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('institution_id')) {
      context.handle(
        _institutionIdMeta,
        institutionId.isAcceptableOrUnknown(
          data['institution_id']!,
          _institutionIdMeta,
        ),
      );
    }
    if (data.containsKey('mask')) {
      context.handle(
        _maskMeta,
        mask.isAcceptableOrUnknown(data['mask']!, _maskMeta),
      );
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AccountRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AccountRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      institutionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}institution_id'],
      ),
      mask: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mask'],
      ),
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
    );
  }

  @override
  $AccountsTable createAlias(String alias) {
    return $AccountsTable(attachedDatabase, alias);
  }
}

class AccountRow extends DataClass implements Insertable<AccountRow> {
  final String id;
  final String? institutionId;
  final String? mask;
  final String type;
  const AccountRow({
    required this.id,
    this.institutionId,
    this.mask,
    required this.type,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || institutionId != null) {
      map['institution_id'] = Variable<String>(institutionId);
    }
    if (!nullToAbsent || mask != null) {
      map['mask'] = Variable<String>(mask);
    }
    map['type'] = Variable<String>(type);
    return map;
  }

  AccountsCompanion toCompanion(bool nullToAbsent) {
    return AccountsCompanion(
      id: Value(id),
      institutionId: institutionId == null && nullToAbsent
          ? const Value.absent()
          : Value(institutionId),
      mask: mask == null && nullToAbsent ? const Value.absent() : Value(mask),
      type: Value(type),
    );
  }

  factory AccountRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AccountRow(
      id: serializer.fromJson<String>(json['id']),
      institutionId: serializer.fromJson<String?>(json['institutionId']),
      mask: serializer.fromJson<String?>(json['mask']),
      type: serializer.fromJson<String>(json['type']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'institutionId': serializer.toJson<String?>(institutionId),
      'mask': serializer.toJson<String?>(mask),
      'type': serializer.toJson<String>(type),
    };
  }

  AccountRow copyWith({
    String? id,
    Value<String?> institutionId = const Value.absent(),
    Value<String?> mask = const Value.absent(),
    String? type,
  }) => AccountRow(
    id: id ?? this.id,
    institutionId: institutionId.present
        ? institutionId.value
        : this.institutionId,
    mask: mask.present ? mask.value : this.mask,
    type: type ?? this.type,
  );
  AccountRow copyWithCompanion(AccountsCompanion data) {
    return AccountRow(
      id: data.id.present ? data.id.value : this.id,
      institutionId: data.institutionId.present
          ? data.institutionId.value
          : this.institutionId,
      mask: data.mask.present ? data.mask.value : this.mask,
      type: data.type.present ? data.type.value : this.type,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AccountRow(')
          ..write('id: $id, ')
          ..write('institutionId: $institutionId, ')
          ..write('mask: $mask, ')
          ..write('type: $type')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, institutionId, mask, type);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AccountRow &&
          other.id == this.id &&
          other.institutionId == this.institutionId &&
          other.mask == this.mask &&
          other.type == this.type);
}

class AccountsCompanion extends UpdateCompanion<AccountRow> {
  final Value<String> id;
  final Value<String?> institutionId;
  final Value<String?> mask;
  final Value<String> type;
  final Value<int> rowid;
  const AccountsCompanion({
    this.id = const Value.absent(),
    this.institutionId = const Value.absent(),
    this.mask = const Value.absent(),
    this.type = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AccountsCompanion.insert({
    required String id,
    this.institutionId = const Value.absent(),
    this.mask = const Value.absent(),
    required String type,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type);
  static Insertable<AccountRow> custom({
    Expression<String>? id,
    Expression<String>? institutionId,
    Expression<String>? mask,
    Expression<String>? type,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (institutionId != null) 'institution_id': institutionId,
      if (mask != null) 'mask': mask,
      if (type != null) 'type': type,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AccountsCompanion copyWith({
    Value<String>? id,
    Value<String?>? institutionId,
    Value<String?>? mask,
    Value<String>? type,
    Value<int>? rowid,
  }) {
    return AccountsCompanion(
      id: id ?? this.id,
      institutionId: institutionId ?? this.institutionId,
      mask: mask ?? this.mask,
      type: type ?? this.type,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (institutionId.present) {
      map['institution_id'] = Variable<String>(institutionId.value);
    }
    if (mask.present) {
      map['mask'] = Variable<String>(mask.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AccountsCompanion(')
          ..write('id: $id, ')
          ..write('institutionId: $institutionId, ')
          ..write('mask: $mask, ')
          ..write('type: $type, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TxnsTable extends Txns with TableInfo<$TxnsTable, TxnRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TxnsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _nMeta = const VerificationMeta('n');
  @override
  late final GeneratedColumn<int> n = GeneratedColumn<int>(
    'n',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _currencyMeta = const VerificationMeta(
    'currency',
  );
  @override
  late final GeneratedColumn<String> currency = GeneratedColumn<String>(
    'currency',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _counterpartyMeta = const VerificationMeta(
    'counterparty',
  );
  @override
  late final GeneratedColumn<String> counterparty = GeneratedColumn<String>(
    'counterparty',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _referenceMeta = const VerificationMeta(
    'reference',
  );
  @override
  late final GeneratedColumn<String> reference = GeneratedColumn<String>(
    'reference',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _verifiedMeta = const VerificationMeta(
    'verified',
  );
  @override
  late final GeneratedColumn<bool> verified = GeneratedColumn<bool>(
    'verified',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("verified" IN (0, 1))',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [
    n,
    id,
    amountMinor,
    currency,
    direction,
    occurredAt,
    accountId,
    counterparty,
    reference,
    state,
    verified,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'txns';
  @override
  VerificationContext validateIntegrity(
    Insertable<TxnRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('n')) {
      context.handle(_nMeta, n.isAcceptableOrUnknown(data['n']!, _nMeta));
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('currency')) {
      context.handle(
        _currencyMeta,
        currency.isAcceptableOrUnknown(data['currency']!, _currencyMeta),
      );
    } else if (isInserting) {
      context.missing(_currencyMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    }
    if (data.containsKey('counterparty')) {
      context.handle(
        _counterpartyMeta,
        counterparty.isAcceptableOrUnknown(
          data['counterparty']!,
          _counterpartyMeta,
        ),
      );
    }
    if (data.containsKey('reference')) {
      context.handle(
        _referenceMeta,
        reference.isAcceptableOrUnknown(data['reference']!, _referenceMeta),
      );
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('verified')) {
      context.handle(
        _verifiedMeta,
        verified.isAcceptableOrUnknown(data['verified']!, _verifiedMeta),
      );
    } else if (isInserting) {
      context.missing(_verifiedMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {n};
  @override
  TxnRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TxnRow(
      n: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}n'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      )!,
      currency: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}currency'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      ),
      counterparty: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}counterparty'],
      ),
      reference: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference'],
      ),
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      verified: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}verified'],
      )!,
    );
  }

  @override
  $TxnsTable createAlias(String alias) {
    return $TxnsTable(attachedDatabase, alias);
  }
}

class TxnRow extends DataClass implements Insertable<TxnRow> {
  /// Creation order; [id] is `txn:<n>`.
  final int n;
  final String id;
  final int amountMinor;
  final String currency;
  final String direction;
  final int occurredAt;
  final String? accountId;
  final String? counterparty;
  final String? reference;
  final String state;
  final bool verified;
  const TxnRow({
    required this.n,
    required this.id,
    required this.amountMinor,
    required this.currency,
    required this.direction,
    required this.occurredAt,
    this.accountId,
    this.counterparty,
    this.reference,
    required this.state,
    required this.verified,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['n'] = Variable<int>(n);
    map['id'] = Variable<String>(id);
    map['amount_minor'] = Variable<int>(amountMinor);
    map['currency'] = Variable<String>(currency);
    map['direction'] = Variable<String>(direction);
    map['occurred_at'] = Variable<int>(occurredAt);
    if (!nullToAbsent || accountId != null) {
      map['account_id'] = Variable<String>(accountId);
    }
    if (!nullToAbsent || counterparty != null) {
      map['counterparty'] = Variable<String>(counterparty);
    }
    if (!nullToAbsent || reference != null) {
      map['reference'] = Variable<String>(reference);
    }
    map['state'] = Variable<String>(state);
    map['verified'] = Variable<bool>(verified);
    return map;
  }

  TxnsCompanion toCompanion(bool nullToAbsent) {
    return TxnsCompanion(
      n: Value(n),
      id: Value(id),
      amountMinor: Value(amountMinor),
      currency: Value(currency),
      direction: Value(direction),
      occurredAt: Value(occurredAt),
      accountId: accountId == null && nullToAbsent
          ? const Value.absent()
          : Value(accountId),
      counterparty: counterparty == null && nullToAbsent
          ? const Value.absent()
          : Value(counterparty),
      reference: reference == null && nullToAbsent
          ? const Value.absent()
          : Value(reference),
      state: Value(state),
      verified: Value(verified),
    );
  }

  factory TxnRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TxnRow(
      n: serializer.fromJson<int>(json['n']),
      id: serializer.fromJson<String>(json['id']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      currency: serializer.fromJson<String>(json['currency']),
      direction: serializer.fromJson<String>(json['direction']),
      occurredAt: serializer.fromJson<int>(json['occurredAt']),
      accountId: serializer.fromJson<String?>(json['accountId']),
      counterparty: serializer.fromJson<String?>(json['counterparty']),
      reference: serializer.fromJson<String?>(json['reference']),
      state: serializer.fromJson<String>(json['state']),
      verified: serializer.fromJson<bool>(json['verified']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'n': serializer.toJson<int>(n),
      'id': serializer.toJson<String>(id),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'currency': serializer.toJson<String>(currency),
      'direction': serializer.toJson<String>(direction),
      'occurredAt': serializer.toJson<int>(occurredAt),
      'accountId': serializer.toJson<String?>(accountId),
      'counterparty': serializer.toJson<String?>(counterparty),
      'reference': serializer.toJson<String?>(reference),
      'state': serializer.toJson<String>(state),
      'verified': serializer.toJson<bool>(verified),
    };
  }

  TxnRow copyWith({
    int? n,
    String? id,
    int? amountMinor,
    String? currency,
    String? direction,
    int? occurredAt,
    Value<String?> accountId = const Value.absent(),
    Value<String?> counterparty = const Value.absent(),
    Value<String?> reference = const Value.absent(),
    String? state,
    bool? verified,
  }) => TxnRow(
    n: n ?? this.n,
    id: id ?? this.id,
    amountMinor: amountMinor ?? this.amountMinor,
    currency: currency ?? this.currency,
    direction: direction ?? this.direction,
    occurredAt: occurredAt ?? this.occurredAt,
    accountId: accountId.present ? accountId.value : this.accountId,
    counterparty: counterparty.present ? counterparty.value : this.counterparty,
    reference: reference.present ? reference.value : this.reference,
    state: state ?? this.state,
    verified: verified ?? this.verified,
  );
  TxnRow copyWithCompanion(TxnsCompanion data) {
    return TxnRow(
      n: data.n.present ? data.n.value : this.n,
      id: data.id.present ? data.id.value : this.id,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      currency: data.currency.present ? data.currency.value : this.currency,
      direction: data.direction.present ? data.direction.value : this.direction,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      counterparty: data.counterparty.present
          ? data.counterparty.value
          : this.counterparty,
      reference: data.reference.present ? data.reference.value : this.reference,
      state: data.state.present ? data.state.value : this.state,
      verified: data.verified.present ? data.verified.value : this.verified,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TxnRow(')
          ..write('n: $n, ')
          ..write('id: $id, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('currency: $currency, ')
          ..write('direction: $direction, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('accountId: $accountId, ')
          ..write('counterparty: $counterparty, ')
          ..write('reference: $reference, ')
          ..write('state: $state, ')
          ..write('verified: $verified')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    n,
    id,
    amountMinor,
    currency,
    direction,
    occurredAt,
    accountId,
    counterparty,
    reference,
    state,
    verified,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TxnRow &&
          other.n == this.n &&
          other.id == this.id &&
          other.amountMinor == this.amountMinor &&
          other.currency == this.currency &&
          other.direction == this.direction &&
          other.occurredAt == this.occurredAt &&
          other.accountId == this.accountId &&
          other.counterparty == this.counterparty &&
          other.reference == this.reference &&
          other.state == this.state &&
          other.verified == this.verified);
}

class TxnsCompanion extends UpdateCompanion<TxnRow> {
  final Value<int> n;
  final Value<String> id;
  final Value<int> amountMinor;
  final Value<String> currency;
  final Value<String> direction;
  final Value<int> occurredAt;
  final Value<String?> accountId;
  final Value<String?> counterparty;
  final Value<String?> reference;
  final Value<String> state;
  final Value<bool> verified;
  const TxnsCompanion({
    this.n = const Value.absent(),
    this.id = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.currency = const Value.absent(),
    this.direction = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.accountId = const Value.absent(),
    this.counterparty = const Value.absent(),
    this.reference = const Value.absent(),
    this.state = const Value.absent(),
    this.verified = const Value.absent(),
  });
  TxnsCompanion.insert({
    this.n = const Value.absent(),
    required String id,
    required int amountMinor,
    required String currency,
    required String direction,
    required int occurredAt,
    this.accountId = const Value.absent(),
    this.counterparty = const Value.absent(),
    this.reference = const Value.absent(),
    required String state,
    required bool verified,
  }) : id = Value(id),
       amountMinor = Value(amountMinor),
       currency = Value(currency),
       direction = Value(direction),
       occurredAt = Value(occurredAt),
       state = Value(state),
       verified = Value(verified);
  static Insertable<TxnRow> custom({
    Expression<int>? n,
    Expression<String>? id,
    Expression<int>? amountMinor,
    Expression<String>? currency,
    Expression<String>? direction,
    Expression<int>? occurredAt,
    Expression<String>? accountId,
    Expression<String>? counterparty,
    Expression<String>? reference,
    Expression<String>? state,
    Expression<bool>? verified,
  }) {
    return RawValuesInsertable({
      if (n != null) 'n': n,
      if (id != null) 'id': id,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (currency != null) 'currency': currency,
      if (direction != null) 'direction': direction,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (accountId != null) 'account_id': accountId,
      if (counterparty != null) 'counterparty': counterparty,
      if (reference != null) 'reference': reference,
      if (state != null) 'state': state,
      if (verified != null) 'verified': verified,
    });
  }

  TxnsCompanion copyWith({
    Value<int>? n,
    Value<String>? id,
    Value<int>? amountMinor,
    Value<String>? currency,
    Value<String>? direction,
    Value<int>? occurredAt,
    Value<String?>? accountId,
    Value<String?>? counterparty,
    Value<String?>? reference,
    Value<String>? state,
    Value<bool>? verified,
  }) {
    return TxnsCompanion(
      n: n ?? this.n,
      id: id ?? this.id,
      amountMinor: amountMinor ?? this.amountMinor,
      currency: currency ?? this.currency,
      direction: direction ?? this.direction,
      occurredAt: occurredAt ?? this.occurredAt,
      accountId: accountId ?? this.accountId,
      counterparty: counterparty ?? this.counterparty,
      reference: reference ?? this.reference,
      state: state ?? this.state,
      verified: verified ?? this.verified,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (n.present) {
      map['n'] = Variable<int>(n.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (currency.present) {
      map['currency'] = Variable<String>(currency.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (counterparty.present) {
      map['counterparty'] = Variable<String>(counterparty.value);
    }
    if (reference.present) {
      map['reference'] = Variable<String>(reference.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (verified.present) {
      map['verified'] = Variable<bool>(verified.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TxnsCompanion(')
          ..write('n: $n, ')
          ..write('id: $id, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('currency: $currency, ')
          ..write('direction: $direction, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('accountId: $accountId, ')
          ..write('counterparty: $counterparty, ')
          ..write('reference: $reference, ')
          ..write('state: $state, ')
          ..write('verified: $verified')
          ..write(')'))
        .toString();
  }
}

class $EvidenceRowsTable extends EvidenceRows
    with TableInfo<$EvidenceRowsTable, EvidenceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $EvidenceRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _readerMeta = const VerificationMeta('reader');
  @override
  late final GeneratedColumn<String> reader = GeneratedColumn<String>(
    'reader',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _removedAtMeta = const VerificationMeta(
    'removedAt',
  );
  @override
  late final GeneratedColumn<int> removedAt = GeneratedColumn<int>(
    'removed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _observationMeta = const VerificationMeta(
    'observation',
  );
  @override
  late final GeneratedColumn<String> observation = GeneratedColumn<String>(
    'observation',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _referenceKeyMeta = const VerificationMeta(
    'referenceKey',
  );
  @override
  late final GeneratedColumn<String> referenceKey = GeneratedColumn<String>(
    'reference_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    messageId,
    source,
    txnId,
    reader,
    createdBy,
    removedAt,
    observation,
    occurredAt,
    referenceKey,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'evidence';
  @override
  VerificationContext validateIntegrity(
    Insertable<EvidenceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('reader')) {
      context.handle(
        _readerMeta,
        reader.isAcceptableOrUnknown(data['reader']!, _readerMeta),
      );
    } else if (isInserting) {
      context.missing(_readerMeta);
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    } else if (isInserting) {
      context.missing(_createdByMeta);
    }
    if (data.containsKey('removed_at')) {
      context.handle(
        _removedAtMeta,
        removedAt.isAcceptableOrUnknown(data['removed_at']!, _removedAtMeta),
      );
    }
    if (data.containsKey('observation')) {
      context.handle(
        _observationMeta,
        observation.isAcceptableOrUnknown(
          data['observation']!,
          _observationMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_observationMeta);
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    }
    if (data.containsKey('reference_key')) {
      context.handle(
        _referenceKeyMeta,
        referenceKey.isAcceptableOrUnknown(
          data['reference_key']!,
          _referenceKeyMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  EvidenceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return EvidenceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      )!,
      reader: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reader'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      removedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}removed_at'],
      ),
      observation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}observation'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      ),
      referenceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference_key'],
      ),
    );
  }

  @override
  $EvidenceRowsTable createAlias(String alias) {
    return $EvidenceRowsTable(attachedDatabase, alias);
  }
}

class EvidenceRow extends DataClass implements Insertable<EvidenceRow> {
  final int id;
  final String messageId;
  final String source;
  final String txnId;
  final String reader;
  final String createdBy;
  final int? removedAt;

  /// Snapshot of the reading this evidence was decided from
  /// (`Observation.toJson()`), not a join to [Observations].
  final String observation;

  /// Query copies of the snapshot's fields.
  final int? occurredAt;

  /// `normalizeReference` of the snapshot's reference.
  final String? referenceKey;
  const EvidenceRow({
    required this.id,
    required this.messageId,
    required this.source,
    required this.txnId,
    required this.reader,
    required this.createdBy,
    this.removedAt,
    required this.observation,
    this.occurredAt,
    this.referenceKey,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['message_id'] = Variable<String>(messageId);
    map['source'] = Variable<String>(source);
    map['txn_id'] = Variable<String>(txnId);
    map['reader'] = Variable<String>(reader);
    map['created_by'] = Variable<String>(createdBy);
    if (!nullToAbsent || removedAt != null) {
      map['removed_at'] = Variable<int>(removedAt);
    }
    map['observation'] = Variable<String>(observation);
    if (!nullToAbsent || occurredAt != null) {
      map['occurred_at'] = Variable<int>(occurredAt);
    }
    if (!nullToAbsent || referenceKey != null) {
      map['reference_key'] = Variable<String>(referenceKey);
    }
    return map;
  }

  EvidenceRowsCompanion toCompanion(bool nullToAbsent) {
    return EvidenceRowsCompanion(
      id: Value(id),
      messageId: Value(messageId),
      source: Value(source),
      txnId: Value(txnId),
      reader: Value(reader),
      createdBy: Value(createdBy),
      removedAt: removedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(removedAt),
      observation: Value(observation),
      occurredAt: occurredAt == null && nullToAbsent
          ? const Value.absent()
          : Value(occurredAt),
      referenceKey: referenceKey == null && nullToAbsent
          ? const Value.absent()
          : Value(referenceKey),
    );
  }

  factory EvidenceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return EvidenceRow(
      id: serializer.fromJson<int>(json['id']),
      messageId: serializer.fromJson<String>(json['messageId']),
      source: serializer.fromJson<String>(json['source']),
      txnId: serializer.fromJson<String>(json['txnId']),
      reader: serializer.fromJson<String>(json['reader']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      removedAt: serializer.fromJson<int?>(json['removedAt']),
      observation: serializer.fromJson<String>(json['observation']),
      occurredAt: serializer.fromJson<int?>(json['occurredAt']),
      referenceKey: serializer.fromJson<String?>(json['referenceKey']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'messageId': serializer.toJson<String>(messageId),
      'source': serializer.toJson<String>(source),
      'txnId': serializer.toJson<String>(txnId),
      'reader': serializer.toJson<String>(reader),
      'createdBy': serializer.toJson<String>(createdBy),
      'removedAt': serializer.toJson<int?>(removedAt),
      'observation': serializer.toJson<String>(observation),
      'occurredAt': serializer.toJson<int?>(occurredAt),
      'referenceKey': serializer.toJson<String?>(referenceKey),
    };
  }

  EvidenceRow copyWith({
    int? id,
    String? messageId,
    String? source,
    String? txnId,
    String? reader,
    String? createdBy,
    Value<int?> removedAt = const Value.absent(),
    String? observation,
    Value<int?> occurredAt = const Value.absent(),
    Value<String?> referenceKey = const Value.absent(),
  }) => EvidenceRow(
    id: id ?? this.id,
    messageId: messageId ?? this.messageId,
    source: source ?? this.source,
    txnId: txnId ?? this.txnId,
    reader: reader ?? this.reader,
    createdBy: createdBy ?? this.createdBy,
    removedAt: removedAt.present ? removedAt.value : this.removedAt,
    observation: observation ?? this.observation,
    occurredAt: occurredAt.present ? occurredAt.value : this.occurredAt,
    referenceKey: referenceKey.present ? referenceKey.value : this.referenceKey,
  );
  EvidenceRow copyWithCompanion(EvidenceRowsCompanion data) {
    return EvidenceRow(
      id: data.id.present ? data.id.value : this.id,
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      source: data.source.present ? data.source.value : this.source,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      reader: data.reader.present ? data.reader.value : this.reader,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      removedAt: data.removedAt.present ? data.removedAt.value : this.removedAt,
      observation: data.observation.present
          ? data.observation.value
          : this.observation,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      referenceKey: data.referenceKey.present
          ? data.referenceKey.value
          : this.referenceKey,
    );
  }

  @override
  String toString() {
    return (StringBuffer('EvidenceRow(')
          ..write('id: $id, ')
          ..write('messageId: $messageId, ')
          ..write('source: $source, ')
          ..write('txnId: $txnId, ')
          ..write('reader: $reader, ')
          ..write('createdBy: $createdBy, ')
          ..write('removedAt: $removedAt, ')
          ..write('observation: $observation, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('referenceKey: $referenceKey')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    messageId,
    source,
    txnId,
    reader,
    createdBy,
    removedAt,
    observation,
    occurredAt,
    referenceKey,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is EvidenceRow &&
          other.id == this.id &&
          other.messageId == this.messageId &&
          other.source == this.source &&
          other.txnId == this.txnId &&
          other.reader == this.reader &&
          other.createdBy == this.createdBy &&
          other.removedAt == this.removedAt &&
          other.observation == this.observation &&
          other.occurredAt == this.occurredAt &&
          other.referenceKey == this.referenceKey);
}

class EvidenceRowsCompanion extends UpdateCompanion<EvidenceRow> {
  final Value<int> id;
  final Value<String> messageId;
  final Value<String> source;
  final Value<String> txnId;
  final Value<String> reader;
  final Value<String> createdBy;
  final Value<int?> removedAt;
  final Value<String> observation;
  final Value<int?> occurredAt;
  final Value<String?> referenceKey;
  const EvidenceRowsCompanion({
    this.id = const Value.absent(),
    this.messageId = const Value.absent(),
    this.source = const Value.absent(),
    this.txnId = const Value.absent(),
    this.reader = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.removedAt = const Value.absent(),
    this.observation = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.referenceKey = const Value.absent(),
  });
  EvidenceRowsCompanion.insert({
    this.id = const Value.absent(),
    required String messageId,
    required String source,
    required String txnId,
    required String reader,
    required String createdBy,
    this.removedAt = const Value.absent(),
    required String observation,
    this.occurredAt = const Value.absent(),
    this.referenceKey = const Value.absent(),
  }) : messageId = Value(messageId),
       source = Value(source),
       txnId = Value(txnId),
       reader = Value(reader),
       createdBy = Value(createdBy),
       observation = Value(observation);
  static Insertable<EvidenceRow> custom({
    Expression<int>? id,
    Expression<String>? messageId,
    Expression<String>? source,
    Expression<String>? txnId,
    Expression<String>? reader,
    Expression<String>? createdBy,
    Expression<int>? removedAt,
    Expression<String>? observation,
    Expression<int>? occurredAt,
    Expression<String>? referenceKey,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (messageId != null) 'message_id': messageId,
      if (source != null) 'source': source,
      if (txnId != null) 'txn_id': txnId,
      if (reader != null) 'reader': reader,
      if (createdBy != null) 'created_by': createdBy,
      if (removedAt != null) 'removed_at': removedAt,
      if (observation != null) 'observation': observation,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (referenceKey != null) 'reference_key': referenceKey,
    });
  }

  EvidenceRowsCompanion copyWith({
    Value<int>? id,
    Value<String>? messageId,
    Value<String>? source,
    Value<String>? txnId,
    Value<String>? reader,
    Value<String>? createdBy,
    Value<int?>? removedAt,
    Value<String>? observation,
    Value<int?>? occurredAt,
    Value<String?>? referenceKey,
  }) {
    return EvidenceRowsCompanion(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      source: source ?? this.source,
      txnId: txnId ?? this.txnId,
      reader: reader ?? this.reader,
      createdBy: createdBy ?? this.createdBy,
      removedAt: removedAt ?? this.removedAt,
      observation: observation ?? this.observation,
      occurredAt: occurredAt ?? this.occurredAt,
      referenceKey: referenceKey ?? this.referenceKey,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (reader.present) {
      map['reader'] = Variable<String>(reader.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (removedAt.present) {
      map['removed_at'] = Variable<int>(removedAt.value);
    }
    if (observation.present) {
      map['observation'] = Variable<String>(observation.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (referenceKey.present) {
      map['reference_key'] = Variable<String>(referenceKey.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('EvidenceRowsCompanion(')
          ..write('id: $id, ')
          ..write('messageId: $messageId, ')
          ..write('source: $source, ')
          ..write('txnId: $txnId, ')
          ..write('reader: $reader, ')
          ..write('createdBy: $createdBy, ')
          ..write('removedAt: $removedAt, ')
          ..write('observation: $observation, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('referenceKey: $referenceKey')
          ..write(')'))
        .toString();
  }
}

class $UpcomingItemsTable extends UpcomingItems
    with TableInfo<$UpcomingItemsTable, UpcomingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UpcomingItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _counterpartyMeta = const VerificationMeta(
    'counterparty',
  );
  @override
  late final GeneratedColumn<String> counterparty = GeneratedColumn<String>(
    'counterparty',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _institutionIdMeta = const VerificationMeta(
    'institutionId',
  );
  @override
  late final GeneratedColumn<String> institutionId = GeneratedColumn<String>(
    'institution_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    messageId,
    amountMinor,
    occurredAt,
    counterparty,
    institutionId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'upcoming';
  @override
  VerificationContext validateIntegrity(
    Insertable<UpcomingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    }
    if (data.containsKey('counterparty')) {
      context.handle(
        _counterpartyMeta,
        counterparty.isAcceptableOrUnknown(
          data['counterparty']!,
          _counterpartyMeta,
        ),
      );
    }
    if (data.containsKey('institution_id')) {
      context.handle(
        _institutionIdMeta,
        institutionId.isAcceptableOrUnknown(
          data['institution_id']!,
          _institutionIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId};
  @override
  UpcomingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UpcomingRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      )!,
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      ),
      counterparty: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}counterparty'],
      ),
      institutionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}institution_id'],
      ),
    );
  }

  @override
  $UpcomingItemsTable createAlias(String alias) {
    return $UpcomingItemsTable(attachedDatabase, alias);
  }
}

class UpcomingRow extends DataClass implements Insertable<UpcomingRow> {
  final String messageId;
  final int amountMinor;
  final int? occurredAt;
  final String? counterparty;
  final String? institutionId;
  const UpcomingRow({
    required this.messageId,
    required this.amountMinor,
    this.occurredAt,
    this.counterparty,
    this.institutionId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['amount_minor'] = Variable<int>(amountMinor);
    if (!nullToAbsent || occurredAt != null) {
      map['occurred_at'] = Variable<int>(occurredAt);
    }
    if (!nullToAbsent || counterparty != null) {
      map['counterparty'] = Variable<String>(counterparty);
    }
    if (!nullToAbsent || institutionId != null) {
      map['institution_id'] = Variable<String>(institutionId);
    }
    return map;
  }

  UpcomingItemsCompanion toCompanion(bool nullToAbsent) {
    return UpcomingItemsCompanion(
      messageId: Value(messageId),
      amountMinor: Value(amountMinor),
      occurredAt: occurredAt == null && nullToAbsent
          ? const Value.absent()
          : Value(occurredAt),
      counterparty: counterparty == null && nullToAbsent
          ? const Value.absent()
          : Value(counterparty),
      institutionId: institutionId == null && nullToAbsent
          ? const Value.absent()
          : Value(institutionId),
    );
  }

  factory UpcomingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UpcomingRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      occurredAt: serializer.fromJson<int?>(json['occurredAt']),
      counterparty: serializer.fromJson<String?>(json['counterparty']),
      institutionId: serializer.fromJson<String?>(json['institutionId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'occurredAt': serializer.toJson<int?>(occurredAt),
      'counterparty': serializer.toJson<String?>(counterparty),
      'institutionId': serializer.toJson<String?>(institutionId),
    };
  }

  UpcomingRow copyWith({
    String? messageId,
    int? amountMinor,
    Value<int?> occurredAt = const Value.absent(),
    Value<String?> counterparty = const Value.absent(),
    Value<String?> institutionId = const Value.absent(),
  }) => UpcomingRow(
    messageId: messageId ?? this.messageId,
    amountMinor: amountMinor ?? this.amountMinor,
    occurredAt: occurredAt.present ? occurredAt.value : this.occurredAt,
    counterparty: counterparty.present ? counterparty.value : this.counterparty,
    institutionId: institutionId.present
        ? institutionId.value
        : this.institutionId,
  );
  UpcomingRow copyWithCompanion(UpcomingItemsCompanion data) {
    return UpcomingRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      counterparty: data.counterparty.present
          ? data.counterparty.value
          : this.counterparty,
      institutionId: data.institutionId.present
          ? data.institutionId.value
          : this.institutionId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UpcomingRow(')
          ..write('messageId: $messageId, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('counterparty: $counterparty, ')
          ..write('institutionId: $institutionId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    amountMinor,
    occurredAt,
    counterparty,
    institutionId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UpcomingRow &&
          other.messageId == this.messageId &&
          other.amountMinor == this.amountMinor &&
          other.occurredAt == this.occurredAt &&
          other.counterparty == this.counterparty &&
          other.institutionId == this.institutionId);
}

class UpcomingItemsCompanion extends UpdateCompanion<UpcomingRow> {
  final Value<String> messageId;
  final Value<int> amountMinor;
  final Value<int?> occurredAt;
  final Value<String?> counterparty;
  final Value<String?> institutionId;
  final Value<int> rowid;
  const UpcomingItemsCompanion({
    this.messageId = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.counterparty = const Value.absent(),
    this.institutionId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UpcomingItemsCompanion.insert({
    required String messageId,
    required int amountMinor,
    this.occurredAt = const Value.absent(),
    this.counterparty = const Value.absent(),
    this.institutionId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       amountMinor = Value(amountMinor);
  static Insertable<UpcomingRow> custom({
    Expression<String>? messageId,
    Expression<int>? amountMinor,
    Expression<int>? occurredAt,
    Expression<String>? counterparty,
    Expression<String>? institutionId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (counterparty != null) 'counterparty': counterparty,
      if (institutionId != null) 'institution_id': institutionId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UpcomingItemsCompanion copyWith({
    Value<String>? messageId,
    Value<int>? amountMinor,
    Value<int?>? occurredAt,
    Value<String?>? counterparty,
    Value<String?>? institutionId,
    Value<int>? rowid,
  }) {
    return UpcomingItemsCompanion(
      messageId: messageId ?? this.messageId,
      amountMinor: amountMinor ?? this.amountMinor,
      occurredAt: occurredAt ?? this.occurredAt,
      counterparty: counterparty ?? this.counterparty,
      institutionId: institutionId ?? this.institutionId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (counterparty.present) {
      map['counterparty'] = Variable<String>(counterparty.value);
    }
    if (institutionId.present) {
      map['institution_id'] = Variable<String>(institutionId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UpcomingItemsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('counterparty: $counterparty, ')
          ..write('institutionId: $institutionId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $UserDecisionsTable extends UserDecisions
    with TableInfo<$UserDecisionsTable, UserDecisionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $UserDecisionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _decisionMeta = const VerificationMeta(
    'decision',
  );
  @override
  late final GeneratedColumn<String> decision = GeneratedColumn<String>(
    'decision',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _decidedAtMeta = const VerificationMeta(
    'decidedAt',
  );
  @override
  late final GeneratedColumn<int> decidedAt = GeneratedColumn<int>(
    'decided_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [messageId, decision, txnId, decidedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'user_decisions';
  @override
  VerificationContext validateIntegrity(
    Insertable<UserDecisionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('decision')) {
      context.handle(
        _decisionMeta,
        decision.isAcceptableOrUnknown(data['decision']!, _decisionMeta),
      );
    } else if (isInserting) {
      context.missing(_decisionMeta);
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    }
    if (data.containsKey('decided_at')) {
      context.handle(
        _decidedAtMeta,
        decidedAt.isAcceptableOrUnknown(data['decided_at']!, _decidedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_decidedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId};
  @override
  UserDecisionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return UserDecisionRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      decision: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}decision'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      ),
      decidedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}decided_at'],
      )!,
    );
  }

  @override
  $UserDecisionsTable createAlias(String alias) {
    return $UserDecisionsTable(attachedDatabase, alias);
  }
}

class UserDecisionRow extends DataClass implements Insertable<UserDecisionRow> {
  final String messageId;

  /// `UserDecision.name`: `payment`, `sameAs` or `notPayment`.
  final String decision;

  /// `sameAs` only: the chosen transaction.
  final String? txnId;
  final int decidedAt;
  const UserDecisionRow({
    required this.messageId,
    required this.decision,
    this.txnId,
    required this.decidedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['decision'] = Variable<String>(decision);
    if (!nullToAbsent || txnId != null) {
      map['txn_id'] = Variable<String>(txnId);
    }
    map['decided_at'] = Variable<int>(decidedAt);
    return map;
  }

  UserDecisionsCompanion toCompanion(bool nullToAbsent) {
    return UserDecisionsCompanion(
      messageId: Value(messageId),
      decision: Value(decision),
      txnId: txnId == null && nullToAbsent
          ? const Value.absent()
          : Value(txnId),
      decidedAt: Value(decidedAt),
    );
  }

  factory UserDecisionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return UserDecisionRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      decision: serializer.fromJson<String>(json['decision']),
      txnId: serializer.fromJson<String?>(json['txnId']),
      decidedAt: serializer.fromJson<int>(json['decidedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'decision': serializer.toJson<String>(decision),
      'txnId': serializer.toJson<String?>(txnId),
      'decidedAt': serializer.toJson<int>(decidedAt),
    };
  }

  UserDecisionRow copyWith({
    String? messageId,
    String? decision,
    Value<String?> txnId = const Value.absent(),
    int? decidedAt,
  }) => UserDecisionRow(
    messageId: messageId ?? this.messageId,
    decision: decision ?? this.decision,
    txnId: txnId.present ? txnId.value : this.txnId,
    decidedAt: decidedAt ?? this.decidedAt,
  );
  UserDecisionRow copyWithCompanion(UserDecisionsCompanion data) {
    return UserDecisionRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      decision: data.decision.present ? data.decision.value : this.decision,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      decidedAt: data.decidedAt.present ? data.decidedAt.value : this.decidedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('UserDecisionRow(')
          ..write('messageId: $messageId, ')
          ..write('decision: $decision, ')
          ..write('txnId: $txnId, ')
          ..write('decidedAt: $decidedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(messageId, decision, txnId, decidedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is UserDecisionRow &&
          other.messageId == this.messageId &&
          other.decision == this.decision &&
          other.txnId == this.txnId &&
          other.decidedAt == this.decidedAt);
}

class UserDecisionsCompanion extends UpdateCompanion<UserDecisionRow> {
  final Value<String> messageId;
  final Value<String> decision;
  final Value<String?> txnId;
  final Value<int> decidedAt;
  final Value<int> rowid;
  const UserDecisionsCompanion({
    this.messageId = const Value.absent(),
    this.decision = const Value.absent(),
    this.txnId = const Value.absent(),
    this.decidedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  UserDecisionsCompanion.insert({
    required String messageId,
    required String decision,
    this.txnId = const Value.absent(),
    required int decidedAt,
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       decision = Value(decision),
       decidedAt = Value(decidedAt);
  static Insertable<UserDecisionRow> custom({
    Expression<String>? messageId,
    Expression<String>? decision,
    Expression<String>? txnId,
    Expression<int>? decidedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (decision != null) 'decision': decision,
      if (txnId != null) 'txn_id': txnId,
      if (decidedAt != null) 'decided_at': decidedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  UserDecisionsCompanion copyWith({
    Value<String>? messageId,
    Value<String>? decision,
    Value<String?>? txnId,
    Value<int>? decidedAt,
    Value<int>? rowid,
  }) {
    return UserDecisionsCompanion(
      messageId: messageId ?? this.messageId,
      decision: decision ?? this.decision,
      txnId: txnId ?? this.txnId,
      decidedAt: decidedAt ?? this.decidedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (decision.present) {
      map['decision'] = Variable<String>(decision.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (decidedAt.present) {
      map['decided_at'] = Variable<int>(decidedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('UserDecisionsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('decision: $decision, ')
          ..write('txnId: $txnId, ')
          ..write('decidedAt: $decidedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PeopleTable extends People with TableInfo<$PeopleTable, PersonRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeopleTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameKeyMeta = const VerificationMeta(
    'nameKey',
  );
  @override
  late final GeneratedColumn<String> nameKey = GeneratedColumn<String>(
    'name_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _phoneMeta = const VerificationMeta('phone');
  @override
  late final GeneratedColumn<String> phone = GeneratedColumn<String>(
    'phone',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, nameKey, createdAt, phone];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'people';
  @override
  VerificationContext validateIntegrity(
    Insertable<PersonRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('name_key')) {
      context.handle(
        _nameKeyMeta,
        nameKey.isAcceptableOrUnknown(data['name_key']!, _nameKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_nameKeyMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('phone')) {
      context.handle(
        _phoneMeta,
        phone.isAcceptableOrUnknown(data['phone']!, _phoneMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PersonRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PersonRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      nameKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name_key'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      phone: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}phone'],
      ),
    );
  }

  @override
  $PeopleTable createAlias(String alias) {
    return $PeopleTable(attachedDatabase, alias);
  }
}

class PersonRow extends DataClass implements Insertable<PersonRow> {
  final int id;
  final String name;

  /// `personKey(name)`: trimmed, spaces collapsed, lower case.
  final String nameKey;
  final int createdAt;

  /// E.164 (`normalisePhone`), at most one person per number. Since schema 6
  /// (added to the table, so it is the last column).
  final String? phone;
  const PersonRow({
    required this.id,
    required this.name,
    required this.nameKey,
    required this.createdAt,
    this.phone,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['name_key'] = Variable<String>(nameKey);
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || phone != null) {
      map['phone'] = Variable<String>(phone);
    }
    return map;
  }

  PeopleCompanion toCompanion(bool nullToAbsent) {
    return PeopleCompanion(
      id: Value(id),
      name: Value(name),
      nameKey: Value(nameKey),
      createdAt: Value(createdAt),
      phone: phone == null && nullToAbsent
          ? const Value.absent()
          : Value(phone),
    );
  }

  factory PersonRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PersonRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      nameKey: serializer.fromJson<String>(json['nameKey']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      phone: serializer.fromJson<String?>(json['phone']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'nameKey': serializer.toJson<String>(nameKey),
      'createdAt': serializer.toJson<int>(createdAt),
      'phone': serializer.toJson<String?>(phone),
    };
  }

  PersonRow copyWith({
    int? id,
    String? name,
    String? nameKey,
    int? createdAt,
    Value<String?> phone = const Value.absent(),
  }) => PersonRow(
    id: id ?? this.id,
    name: name ?? this.name,
    nameKey: nameKey ?? this.nameKey,
    createdAt: createdAt ?? this.createdAt,
    phone: phone.present ? phone.value : this.phone,
  );
  PersonRow copyWithCompanion(PeopleCompanion data) {
    return PersonRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      nameKey: data.nameKey.present ? data.nameKey.value : this.nameKey,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      phone: data.phone.present ? data.phone.value : this.phone,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PersonRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('nameKey: $nameKey, ')
          ..write('createdAt: $createdAt, ')
          ..write('phone: $phone')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, nameKey, createdAt, phone);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PersonRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.nameKey == this.nameKey &&
          other.createdAt == this.createdAt &&
          other.phone == this.phone);
}

class PeopleCompanion extends UpdateCompanion<PersonRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<String> nameKey;
  final Value<int> createdAt;
  final Value<String?> phone;
  const PeopleCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.nameKey = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.phone = const Value.absent(),
  });
  PeopleCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    required String nameKey,
    required int createdAt,
    this.phone = const Value.absent(),
  }) : name = Value(name),
       nameKey = Value(nameKey),
       createdAt = Value(createdAt);
  static Insertable<PersonRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<String>? nameKey,
    Expression<int>? createdAt,
    Expression<String>? phone,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (nameKey != null) 'name_key': nameKey,
      if (createdAt != null) 'created_at': createdAt,
      if (phone != null) 'phone': phone,
    });
  }

  PeopleCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<String>? nameKey,
    Value<int>? createdAt,
    Value<String?>? phone,
  }) {
    return PeopleCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      nameKey: nameKey ?? this.nameKey,
      createdAt: createdAt ?? this.createdAt,
      phone: phone ?? this.phone,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (nameKey.present) {
      map['name_key'] = Variable<String>(nameKey.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (phone.present) {
      map['phone'] = Variable<String>(phone.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PeopleCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('nameKey: $nameKey, ')
          ..write('createdAt: $createdAt, ')
          ..write('phone: $phone')
          ..write(')'))
        .toString();
  }
}

class $SplitsTable extends Splits with TableInfo<$SplitsTable, SplitRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SplitsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _totalMinorMeta = const VerificationMeta(
    'totalMinor',
  );
  @override
  late final GeneratedColumn<int> totalMinor = GeneratedColumn<int>(
    'total_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _methodMeta = const VerificationMeta('method');
  @override
  late final GeneratedColumn<String> method = GeneratedColumn<String>(
    'method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _yourMinorMeta = const VerificationMeta(
    'yourMinor',
  );
  @override
  late final GeneratedColumn<int> yourMinor = GeneratedColumn<int>(
    'your_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _yourWeightMeta = const VerificationMeta(
    'yourWeight',
  );
  @override
  late final GeneratedColumn<int> yourWeight = GeneratedColumn<int>(
    'your_weight',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  @override
  late final GeneratedColumn<int> groupId = GeneratedColumn<int>(
    'group_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _paidByMeta = const VerificationMeta('paidBy');
  @override
  late final GeneratedColumn<int> paidBy = GeneratedColumn<int>(
    'paid_by',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    txnId,
    totalMinor,
    direction,
    method,
    yourMinor,
    yourWeight,
    createdAt,
    updatedAt,
    groupId,
    paidBy,
    kind,
    title,
    occurredAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'splits';
  @override
  VerificationContext validateIntegrity(
    Insertable<SplitRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('total_minor')) {
      context.handle(
        _totalMinorMeta,
        totalMinor.isAcceptableOrUnknown(data['total_minor']!, _totalMinorMeta),
      );
    } else if (isInserting) {
      context.missing(_totalMinorMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('method')) {
      context.handle(
        _methodMeta,
        method.isAcceptableOrUnknown(data['method']!, _methodMeta),
      );
    } else if (isInserting) {
      context.missing(_methodMeta);
    }
    if (data.containsKey('your_minor')) {
      context.handle(
        _yourMinorMeta,
        yourMinor.isAcceptableOrUnknown(data['your_minor']!, _yourMinorMeta),
      );
    } else if (isInserting) {
      context.missing(_yourMinorMeta);
    }
    if (data.containsKey('your_weight')) {
      context.handle(
        _yourWeightMeta,
        yourWeight.isAcceptableOrUnknown(data['your_weight']!, _yourWeightMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('group_id')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta),
      );
    }
    if (data.containsKey('paid_by')) {
      context.handle(
        _paidByMeta,
        paidBy.isAcceptableOrUnknown(data['paid_by']!, _paidByMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SplitRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SplitRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      )!,
      totalMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}total_minor'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      method: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}method'],
      )!,
      yourMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}your_minor'],
      )!,
      yourWeight: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}your_weight'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}group_id'],
      ),
      paidBy: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}paid_by'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      ),
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      ),
    );
  }

  @override
  $SplitsTable createAlias(String alias) {
    return $SplitsTable(attachedDatabase, alias);
  }
}

class SplitRow extends DataClass implements Insertable<SplitRow> {
  final int id;
  final String txnId;

  /// The payment's amount and direction when it was split.
  final int totalMinor;
  final String direction;

  /// `SplitMethod.name`.
  final String method;
  final int yourMinor;

  /// `shares` only.
  final int? yourWeight;
  final int createdAt;
  final int updatedAt;

  /// The group it belongs to ([SplitGroups]), if any. Since schema 9.
  final int? groupId;

  /// Who paid, when not the owner (a person id): an entry a member paid,
  /// or the payer of a settle-up transfer. Since schema 9.
  final int? paidBy;

  /// A group entry outside the ledger (schema 9): `expense` (a member paid
  /// it) or `settlement` (one member paid another back); null for the
  /// split of a ledger payment.
  final String? kind;

  /// A group entry's own title and time (no transaction holds them).
  /// Since schema 9.
  final String? title;
  final int? occurredAt;
  const SplitRow({
    required this.id,
    required this.txnId,
    required this.totalMinor,
    required this.direction,
    required this.method,
    required this.yourMinor,
    this.yourWeight,
    required this.createdAt,
    required this.updatedAt,
    this.groupId,
    this.paidBy,
    this.kind,
    this.title,
    this.occurredAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['txn_id'] = Variable<String>(txnId);
    map['total_minor'] = Variable<int>(totalMinor);
    map['direction'] = Variable<String>(direction);
    map['method'] = Variable<String>(method);
    map['your_minor'] = Variable<int>(yourMinor);
    if (!nullToAbsent || yourWeight != null) {
      map['your_weight'] = Variable<int>(yourWeight);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || groupId != null) {
      map['group_id'] = Variable<int>(groupId);
    }
    if (!nullToAbsent || paidBy != null) {
      map['paid_by'] = Variable<int>(paidBy);
    }
    if (!nullToAbsent || kind != null) {
      map['kind'] = Variable<String>(kind);
    }
    if (!nullToAbsent || title != null) {
      map['title'] = Variable<String>(title);
    }
    if (!nullToAbsent || occurredAt != null) {
      map['occurred_at'] = Variable<int>(occurredAt);
    }
    return map;
  }

  SplitsCompanion toCompanion(bool nullToAbsent) {
    return SplitsCompanion(
      id: Value(id),
      txnId: Value(txnId),
      totalMinor: Value(totalMinor),
      direction: Value(direction),
      method: Value(method),
      yourMinor: Value(yourMinor),
      yourWeight: yourWeight == null && nullToAbsent
          ? const Value.absent()
          : Value(yourWeight),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      groupId: groupId == null && nullToAbsent
          ? const Value.absent()
          : Value(groupId),
      paidBy: paidBy == null && nullToAbsent
          ? const Value.absent()
          : Value(paidBy),
      kind: kind == null && nullToAbsent ? const Value.absent() : Value(kind),
      title: title == null && nullToAbsent
          ? const Value.absent()
          : Value(title),
      occurredAt: occurredAt == null && nullToAbsent
          ? const Value.absent()
          : Value(occurredAt),
    );
  }

  factory SplitRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SplitRow(
      id: serializer.fromJson<int>(json['id']),
      txnId: serializer.fromJson<String>(json['txnId']),
      totalMinor: serializer.fromJson<int>(json['totalMinor']),
      direction: serializer.fromJson<String>(json['direction']),
      method: serializer.fromJson<String>(json['method']),
      yourMinor: serializer.fromJson<int>(json['yourMinor']),
      yourWeight: serializer.fromJson<int?>(json['yourWeight']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      groupId: serializer.fromJson<int?>(json['groupId']),
      paidBy: serializer.fromJson<int?>(json['paidBy']),
      kind: serializer.fromJson<String?>(json['kind']),
      title: serializer.fromJson<String?>(json['title']),
      occurredAt: serializer.fromJson<int?>(json['occurredAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'txnId': serializer.toJson<String>(txnId),
      'totalMinor': serializer.toJson<int>(totalMinor),
      'direction': serializer.toJson<String>(direction),
      'method': serializer.toJson<String>(method),
      'yourMinor': serializer.toJson<int>(yourMinor),
      'yourWeight': serializer.toJson<int?>(yourWeight),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'groupId': serializer.toJson<int?>(groupId),
      'paidBy': serializer.toJson<int?>(paidBy),
      'kind': serializer.toJson<String?>(kind),
      'title': serializer.toJson<String?>(title),
      'occurredAt': serializer.toJson<int?>(occurredAt),
    };
  }

  SplitRow copyWith({
    int? id,
    String? txnId,
    int? totalMinor,
    String? direction,
    String? method,
    int? yourMinor,
    Value<int?> yourWeight = const Value.absent(),
    int? createdAt,
    int? updatedAt,
    Value<int?> groupId = const Value.absent(),
    Value<int?> paidBy = const Value.absent(),
    Value<String?> kind = const Value.absent(),
    Value<String?> title = const Value.absent(),
    Value<int?> occurredAt = const Value.absent(),
  }) => SplitRow(
    id: id ?? this.id,
    txnId: txnId ?? this.txnId,
    totalMinor: totalMinor ?? this.totalMinor,
    direction: direction ?? this.direction,
    method: method ?? this.method,
    yourMinor: yourMinor ?? this.yourMinor,
    yourWeight: yourWeight.present ? yourWeight.value : this.yourWeight,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    groupId: groupId.present ? groupId.value : this.groupId,
    paidBy: paidBy.present ? paidBy.value : this.paidBy,
    kind: kind.present ? kind.value : this.kind,
    title: title.present ? title.value : this.title,
    occurredAt: occurredAt.present ? occurredAt.value : this.occurredAt,
  );
  SplitRow copyWithCompanion(SplitsCompanion data) {
    return SplitRow(
      id: data.id.present ? data.id.value : this.id,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      totalMinor: data.totalMinor.present
          ? data.totalMinor.value
          : this.totalMinor,
      direction: data.direction.present ? data.direction.value : this.direction,
      method: data.method.present ? data.method.value : this.method,
      yourMinor: data.yourMinor.present ? data.yourMinor.value : this.yourMinor,
      yourWeight: data.yourWeight.present
          ? data.yourWeight.value
          : this.yourWeight,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      paidBy: data.paidBy.present ? data.paidBy.value : this.paidBy,
      kind: data.kind.present ? data.kind.value : this.kind,
      title: data.title.present ? data.title.value : this.title,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SplitRow(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('totalMinor: $totalMinor, ')
          ..write('direction: $direction, ')
          ..write('method: $method, ')
          ..write('yourMinor: $yourMinor, ')
          ..write('yourWeight: $yourWeight, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('groupId: $groupId, ')
          ..write('paidBy: $paidBy, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('occurredAt: $occurredAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    txnId,
    totalMinor,
    direction,
    method,
    yourMinor,
    yourWeight,
    createdAt,
    updatedAt,
    groupId,
    paidBy,
    kind,
    title,
    occurredAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SplitRow &&
          other.id == this.id &&
          other.txnId == this.txnId &&
          other.totalMinor == this.totalMinor &&
          other.direction == this.direction &&
          other.method == this.method &&
          other.yourMinor == this.yourMinor &&
          other.yourWeight == this.yourWeight &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.groupId == this.groupId &&
          other.paidBy == this.paidBy &&
          other.kind == this.kind &&
          other.title == this.title &&
          other.occurredAt == this.occurredAt);
}

class SplitsCompanion extends UpdateCompanion<SplitRow> {
  final Value<int> id;
  final Value<String> txnId;
  final Value<int> totalMinor;
  final Value<String> direction;
  final Value<String> method;
  final Value<int> yourMinor;
  final Value<int?> yourWeight;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> groupId;
  final Value<int?> paidBy;
  final Value<String?> kind;
  final Value<String?> title;
  final Value<int?> occurredAt;
  const SplitsCompanion({
    this.id = const Value.absent(),
    this.txnId = const Value.absent(),
    this.totalMinor = const Value.absent(),
    this.direction = const Value.absent(),
    this.method = const Value.absent(),
    this.yourMinor = const Value.absent(),
    this.yourWeight = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.groupId = const Value.absent(),
    this.paidBy = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.occurredAt = const Value.absent(),
  });
  SplitsCompanion.insert({
    this.id = const Value.absent(),
    required String txnId,
    required int totalMinor,
    required String direction,
    required String method,
    required int yourMinor,
    this.yourWeight = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.groupId = const Value.absent(),
    this.paidBy = const Value.absent(),
    this.kind = const Value.absent(),
    this.title = const Value.absent(),
    this.occurredAt = const Value.absent(),
  }) : txnId = Value(txnId),
       totalMinor = Value(totalMinor),
       direction = Value(direction),
       method = Value(method),
       yourMinor = Value(yourMinor),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<SplitRow> custom({
    Expression<int>? id,
    Expression<String>? txnId,
    Expression<int>? totalMinor,
    Expression<String>? direction,
    Expression<String>? method,
    Expression<int>? yourMinor,
    Expression<int>? yourWeight,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? groupId,
    Expression<int>? paidBy,
    Expression<String>? kind,
    Expression<String>? title,
    Expression<int>? occurredAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (txnId != null) 'txn_id': txnId,
      if (totalMinor != null) 'total_minor': totalMinor,
      if (direction != null) 'direction': direction,
      if (method != null) 'method': method,
      if (yourMinor != null) 'your_minor': yourMinor,
      if (yourWeight != null) 'your_weight': yourWeight,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (groupId != null) 'group_id': groupId,
      if (paidBy != null) 'paid_by': paidBy,
      if (kind != null) 'kind': kind,
      if (title != null) 'title': title,
      if (occurredAt != null) 'occurred_at': occurredAt,
    });
  }

  SplitsCompanion copyWith({
    Value<int>? id,
    Value<String>? txnId,
    Value<int>? totalMinor,
    Value<String>? direction,
    Value<String>? method,
    Value<int>? yourMinor,
    Value<int?>? yourWeight,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? groupId,
    Value<int?>? paidBy,
    Value<String?>? kind,
    Value<String?>? title,
    Value<int?>? occurredAt,
  }) {
    return SplitsCompanion(
      id: id ?? this.id,
      txnId: txnId ?? this.txnId,
      totalMinor: totalMinor ?? this.totalMinor,
      direction: direction ?? this.direction,
      method: method ?? this.method,
      yourMinor: yourMinor ?? this.yourMinor,
      yourWeight: yourWeight ?? this.yourWeight,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      groupId: groupId ?? this.groupId,
      paidBy: paidBy ?? this.paidBy,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      occurredAt: occurredAt ?? this.occurredAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (totalMinor.present) {
      map['total_minor'] = Variable<int>(totalMinor.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (method.present) {
      map['method'] = Variable<String>(method.value);
    }
    if (yourMinor.present) {
      map['your_minor'] = Variable<int>(yourMinor.value);
    }
    if (yourWeight.present) {
      map['your_weight'] = Variable<int>(yourWeight.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<int>(groupId.value);
    }
    if (paidBy.present) {
      map['paid_by'] = Variable<int>(paidBy.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SplitsCompanion(')
          ..write('id: $id, ')
          ..write('txnId: $txnId, ')
          ..write('totalMinor: $totalMinor, ')
          ..write('direction: $direction, ')
          ..write('method: $method, ')
          ..write('yourMinor: $yourMinor, ')
          ..write('yourWeight: $yourWeight, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('groupId: $groupId, ')
          ..write('paidBy: $paidBy, ')
          ..write('kind: $kind, ')
          ..write('title: $title, ')
          ..write('occurredAt: $occurredAt')
          ..write(')'))
        .toString();
  }
}

class $SplitSharesTable extends SplitShares
    with TableInfo<$SplitSharesTable, SplitShareRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SplitSharesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _splitIdMeta = const VerificationMeta(
    'splitId',
  );
  @override
  late final GeneratedColumn<int> splitId = GeneratedColumn<int>(
    'split_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personIdMeta = const VerificationMeta(
    'personId',
  );
  @override
  late final GeneratedColumn<int> personId = GeneratedColumn<int>(
    'person_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _weightMeta = const VerificationMeta('weight');
  @override
  late final GeneratedColumn<int> weight = GeneratedColumn<int>(
    'weight',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _settledAtMeta = const VerificationMeta(
    'settledAt',
  );
  @override
  late final GeneratedColumn<int> settledAt = GeneratedColumn<int>(
    'settled_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _paidMinorMeta = const VerificationMeta(
    'paidMinor',
  );
  @override
  late final GeneratedColumn<int> paidMinor = GeneratedColumn<int>(
    'paid_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    splitId,
    personId,
    position,
    amountMinor,
    weight,
    settledAt,
    paidMinor,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'split_shares';
  @override
  VerificationContext validateIntegrity(
    Insertable<SplitShareRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('split_id')) {
      context.handle(
        _splitIdMeta,
        splitId.isAcceptableOrUnknown(data['split_id']!, _splitIdMeta),
      );
    } else if (isInserting) {
      context.missing(_splitIdMeta);
    }
    if (data.containsKey('person_id')) {
      context.handle(
        _personIdMeta,
        personId.isAcceptableOrUnknown(data['person_id']!, _personIdMeta),
      );
    } else if (isInserting) {
      context.missing(_personIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('weight')) {
      context.handle(
        _weightMeta,
        weight.isAcceptableOrUnknown(data['weight']!, _weightMeta),
      );
    }
    if (data.containsKey('settled_at')) {
      context.handle(
        _settledAtMeta,
        settledAt.isAcceptableOrUnknown(data['settled_at']!, _settledAtMeta),
      );
    }
    if (data.containsKey('paid_minor')) {
      context.handle(
        _paidMinorMeta,
        paidMinor.isAcceptableOrUnknown(data['paid_minor']!, _paidMinorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {splitId, personId};
  @override
  SplitShareRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SplitShareRow(
      splitId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}split_id'],
      )!,
      personId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}person_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      )!,
      weight: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}weight'],
      ),
      settledAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}settled_at'],
      ),
      paidMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}paid_minor'],
      )!,
    );
  }

  @override
  $SplitSharesTable createAlias(String alias) {
    return $SplitSharesTable(attachedDatabase, alias);
  }
}

class SplitShareRow extends DataClass implements Insertable<SplitShareRow> {
  final int splitId;
  final int personId;

  /// Order in the split, from 0.
  final int position;
  final int amountMinor;

  /// `shares` only.
  final int? weight;

  /// When it was paid back in full (null: open): set when [paidMinor]
  /// reaches [amountMinor], cleared when it falls below.
  final int? settledAt;

  /// How much of it was paid back (schema 8): friends' payments applied to
  /// it and the user's marks; between 0 and [amountMinor].
  final int paidMinor;
  const SplitShareRow({
    required this.splitId,
    required this.personId,
    required this.position,
    required this.amountMinor,
    this.weight,
    this.settledAt,
    required this.paidMinor,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['split_id'] = Variable<int>(splitId);
    map['person_id'] = Variable<int>(personId);
    map['position'] = Variable<int>(position);
    map['amount_minor'] = Variable<int>(amountMinor);
    if (!nullToAbsent || weight != null) {
      map['weight'] = Variable<int>(weight);
    }
    if (!nullToAbsent || settledAt != null) {
      map['settled_at'] = Variable<int>(settledAt);
    }
    map['paid_minor'] = Variable<int>(paidMinor);
    return map;
  }

  SplitSharesCompanion toCompanion(bool nullToAbsent) {
    return SplitSharesCompanion(
      splitId: Value(splitId),
      personId: Value(personId),
      position: Value(position),
      amountMinor: Value(amountMinor),
      weight: weight == null && nullToAbsent
          ? const Value.absent()
          : Value(weight),
      settledAt: settledAt == null && nullToAbsent
          ? const Value.absent()
          : Value(settledAt),
      paidMinor: Value(paidMinor),
    );
  }

  factory SplitShareRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SplitShareRow(
      splitId: serializer.fromJson<int>(json['splitId']),
      personId: serializer.fromJson<int>(json['personId']),
      position: serializer.fromJson<int>(json['position']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      weight: serializer.fromJson<int?>(json['weight']),
      settledAt: serializer.fromJson<int?>(json['settledAt']),
      paidMinor: serializer.fromJson<int>(json['paidMinor']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'splitId': serializer.toJson<int>(splitId),
      'personId': serializer.toJson<int>(personId),
      'position': serializer.toJson<int>(position),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'weight': serializer.toJson<int?>(weight),
      'settledAt': serializer.toJson<int?>(settledAt),
      'paidMinor': serializer.toJson<int>(paidMinor),
    };
  }

  SplitShareRow copyWith({
    int? splitId,
    int? personId,
    int? position,
    int? amountMinor,
    Value<int?> weight = const Value.absent(),
    Value<int?> settledAt = const Value.absent(),
    int? paidMinor,
  }) => SplitShareRow(
    splitId: splitId ?? this.splitId,
    personId: personId ?? this.personId,
    position: position ?? this.position,
    amountMinor: amountMinor ?? this.amountMinor,
    weight: weight.present ? weight.value : this.weight,
    settledAt: settledAt.present ? settledAt.value : this.settledAt,
    paidMinor: paidMinor ?? this.paidMinor,
  );
  SplitShareRow copyWithCompanion(SplitSharesCompanion data) {
    return SplitShareRow(
      splitId: data.splitId.present ? data.splitId.value : this.splitId,
      personId: data.personId.present ? data.personId.value : this.personId,
      position: data.position.present ? data.position.value : this.position,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      weight: data.weight.present ? data.weight.value : this.weight,
      settledAt: data.settledAt.present ? data.settledAt.value : this.settledAt,
      paidMinor: data.paidMinor.present ? data.paidMinor.value : this.paidMinor,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SplitShareRow(')
          ..write('splitId: $splitId, ')
          ..write('personId: $personId, ')
          ..write('position: $position, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('weight: $weight, ')
          ..write('settledAt: $settledAt, ')
          ..write('paidMinor: $paidMinor')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    splitId,
    personId,
    position,
    amountMinor,
    weight,
    settledAt,
    paidMinor,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SplitShareRow &&
          other.splitId == this.splitId &&
          other.personId == this.personId &&
          other.position == this.position &&
          other.amountMinor == this.amountMinor &&
          other.weight == this.weight &&
          other.settledAt == this.settledAt &&
          other.paidMinor == this.paidMinor);
}

class SplitSharesCompanion extends UpdateCompanion<SplitShareRow> {
  final Value<int> splitId;
  final Value<int> personId;
  final Value<int> position;
  final Value<int> amountMinor;
  final Value<int?> weight;
  final Value<int?> settledAt;
  final Value<int> paidMinor;
  final Value<int> rowid;
  const SplitSharesCompanion({
    this.splitId = const Value.absent(),
    this.personId = const Value.absent(),
    this.position = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.weight = const Value.absent(),
    this.settledAt = const Value.absent(),
    this.paidMinor = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SplitSharesCompanion.insert({
    required int splitId,
    required int personId,
    required int position,
    required int amountMinor,
    this.weight = const Value.absent(),
    this.settledAt = const Value.absent(),
    this.paidMinor = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : splitId = Value(splitId),
       personId = Value(personId),
       position = Value(position),
       amountMinor = Value(amountMinor);
  static Insertable<SplitShareRow> custom({
    Expression<int>? splitId,
    Expression<int>? personId,
    Expression<int>? position,
    Expression<int>? amountMinor,
    Expression<int>? weight,
    Expression<int>? settledAt,
    Expression<int>? paidMinor,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (splitId != null) 'split_id': splitId,
      if (personId != null) 'person_id': personId,
      if (position != null) 'position': position,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (weight != null) 'weight': weight,
      if (settledAt != null) 'settled_at': settledAt,
      if (paidMinor != null) 'paid_minor': paidMinor,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SplitSharesCompanion copyWith({
    Value<int>? splitId,
    Value<int>? personId,
    Value<int>? position,
    Value<int>? amountMinor,
    Value<int?>? weight,
    Value<int?>? settledAt,
    Value<int>? paidMinor,
    Value<int>? rowid,
  }) {
    return SplitSharesCompanion(
      splitId: splitId ?? this.splitId,
      personId: personId ?? this.personId,
      position: position ?? this.position,
      amountMinor: amountMinor ?? this.amountMinor,
      weight: weight ?? this.weight,
      settledAt: settledAt ?? this.settledAt,
      paidMinor: paidMinor ?? this.paidMinor,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (splitId.present) {
      map['split_id'] = Variable<int>(splitId.value);
    }
    if (personId.present) {
      map['person_id'] = Variable<int>(personId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (weight.present) {
      map['weight'] = Variable<int>(weight.value);
    }
    if (settledAt.present) {
      map['settled_at'] = Variable<int>(settledAt.value);
    }
    if (paidMinor.present) {
      map['paid_minor'] = Variable<int>(paidMinor.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SplitSharesCompanion(')
          ..write('splitId: $splitId, ')
          ..write('personId: $personId, ')
          ..write('position: $position, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('weight: $weight, ')
          ..write('settledAt: $settledAt, ')
          ..write('paidMinor: $paidMinor, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ManualEntriesTable extends ManualEntries
    with TableInfo<$ManualEntriesTable, ManualEntryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ManualEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payeeMeta = const VerificationMeta('payee');
  @override
  late final GeneratedColumn<String> payee = GeneratedColumn<String>(
    'payee',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _occurredAtMeta = const VerificationMeta(
    'occurredAt',
  );
  @override
  late final GeneratedColumn<int> occurredAt = GeneratedColumn<int>(
    'occurred_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<int> deletedAt = GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    amountMinor,
    direction,
    payee,
    occurredAt,
    accountId,
    note,
    txnId,
    createdAt,
    updatedAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'manual_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<ManualEntryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('payee')) {
      context.handle(
        _payeeMeta,
        payee.isAcceptableOrUnknown(data['payee']!, _payeeMeta),
      );
    }
    if (data.containsKey('occurred_at')) {
      context.handle(
        _occurredAtMeta,
        occurredAt.isAcceptableOrUnknown(data['occurred_at']!, _occurredAtMeta),
      );
    } else if (isInserting) {
      context.missing(_occurredAtMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ManualEntryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ManualEntryRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      payee: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payee'],
      ),
      occurredAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}occurred_at'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      ),
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $ManualEntriesTable createAlias(String alias) {
    return $ManualEntriesTable(attachedDatabase, alias);
  }
}

class ManualEntryRow extends DataClass implements Insertable<ManualEntryRow> {
  final int id;
  final int amountMinor;

  /// `Direction.name`.
  final String direction;
  final String? payee;
  final int occurredAt;

  /// An account id from [Accounts], `acct:cash` for cash, null when not said.
  final String? accountId;
  final String? note;

  /// The transaction it was last linked to (to carry a split or a category
  /// over when undoing a delete posts it again under a new id).
  final String? txnId;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  const ManualEntryRow({
    required this.id,
    required this.amountMinor,
    required this.direction,
    this.payee,
    required this.occurredAt,
    this.accountId,
    this.note,
    this.txnId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['amount_minor'] = Variable<int>(amountMinor);
    map['direction'] = Variable<String>(direction);
    if (!nullToAbsent || payee != null) {
      map['payee'] = Variable<String>(payee);
    }
    map['occurred_at'] = Variable<int>(occurredAt);
    if (!nullToAbsent || accountId != null) {
      map['account_id'] = Variable<String>(accountId);
    }
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    if (!nullToAbsent || txnId != null) {
      map['txn_id'] = Variable<String>(txnId);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<int>(deletedAt);
    }
    return map;
  }

  ManualEntriesCompanion toCompanion(bool nullToAbsent) {
    return ManualEntriesCompanion(
      id: Value(id),
      amountMinor: Value(amountMinor),
      direction: Value(direction),
      payee: payee == null && nullToAbsent
          ? const Value.absent()
          : Value(payee),
      occurredAt: Value(occurredAt),
      accountId: accountId == null && nullToAbsent
          ? const Value.absent()
          : Value(accountId),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      txnId: txnId == null && nullToAbsent
          ? const Value.absent()
          : Value(txnId),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory ManualEntryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ManualEntryRow(
      id: serializer.fromJson<int>(json['id']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      direction: serializer.fromJson<String>(json['direction']),
      payee: serializer.fromJson<String?>(json['payee']),
      occurredAt: serializer.fromJson<int>(json['occurredAt']),
      accountId: serializer.fromJson<String?>(json['accountId']),
      note: serializer.fromJson<String?>(json['note']),
      txnId: serializer.fromJson<String?>(json['txnId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'direction': serializer.toJson<String>(direction),
      'payee': serializer.toJson<String?>(payee),
      'occurredAt': serializer.toJson<int>(occurredAt),
      'accountId': serializer.toJson<String?>(accountId),
      'note': serializer.toJson<String?>(note),
      'txnId': serializer.toJson<String?>(txnId),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
    };
  }

  ManualEntryRow copyWith({
    int? id,
    int? amountMinor,
    String? direction,
    Value<String?> payee = const Value.absent(),
    int? occurredAt,
    Value<String?> accountId = const Value.absent(),
    Value<String?> note = const Value.absent(),
    Value<String?> txnId = const Value.absent(),
    int? createdAt,
    int? updatedAt,
    Value<int?> deletedAt = const Value.absent(),
  }) => ManualEntryRow(
    id: id ?? this.id,
    amountMinor: amountMinor ?? this.amountMinor,
    direction: direction ?? this.direction,
    payee: payee.present ? payee.value : this.payee,
    occurredAt: occurredAt ?? this.occurredAt,
    accountId: accountId.present ? accountId.value : this.accountId,
    note: note.present ? note.value : this.note,
    txnId: txnId.present ? txnId.value : this.txnId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  ManualEntryRow copyWithCompanion(ManualEntriesCompanion data) {
    return ManualEntryRow(
      id: data.id.present ? data.id.value : this.id,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      direction: data.direction.present ? data.direction.value : this.direction,
      payee: data.payee.present ? data.payee.value : this.payee,
      occurredAt: data.occurredAt.present
          ? data.occurredAt.value
          : this.occurredAt,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      note: data.note.present ? data.note.value : this.note,
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ManualEntryRow(')
          ..write('id: $id, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('direction: $direction, ')
          ..write('payee: $payee, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('accountId: $accountId, ')
          ..write('note: $note, ')
          ..write('txnId: $txnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    amountMinor,
    direction,
    payee,
    occurredAt,
    accountId,
    note,
    txnId,
    createdAt,
    updatedAt,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ManualEntryRow &&
          other.id == this.id &&
          other.amountMinor == this.amountMinor &&
          other.direction == this.direction &&
          other.payee == this.payee &&
          other.occurredAt == this.occurredAt &&
          other.accountId == this.accountId &&
          other.note == this.note &&
          other.txnId == this.txnId &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt);
}

class ManualEntriesCompanion extends UpdateCompanion<ManualEntryRow> {
  final Value<int> id;
  final Value<int> amountMinor;
  final Value<String> direction;
  final Value<String?> payee;
  final Value<int> occurredAt;
  final Value<String?> accountId;
  final Value<String?> note;
  final Value<String?> txnId;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int?> deletedAt;
  const ManualEntriesCompanion({
    this.id = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.direction = const Value.absent(),
    this.payee = const Value.absent(),
    this.occurredAt = const Value.absent(),
    this.accountId = const Value.absent(),
    this.note = const Value.absent(),
    this.txnId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
  });
  ManualEntriesCompanion.insert({
    this.id = const Value.absent(),
    required int amountMinor,
    required String direction,
    this.payee = const Value.absent(),
    required int occurredAt,
    this.accountId = const Value.absent(),
    this.note = const Value.absent(),
    this.txnId = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.deletedAt = const Value.absent(),
  }) : amountMinor = Value(amountMinor),
       direction = Value(direction),
       occurredAt = Value(occurredAt),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<ManualEntryRow> custom({
    Expression<int>? id,
    Expression<int>? amountMinor,
    Expression<String>? direction,
    Expression<String>? payee,
    Expression<int>? occurredAt,
    Expression<String>? accountId,
    Expression<String>? note,
    Expression<String>? txnId,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? deletedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (direction != null) 'direction': direction,
      if (payee != null) 'payee': payee,
      if (occurredAt != null) 'occurred_at': occurredAt,
      if (accountId != null) 'account_id': accountId,
      if (note != null) 'note': note,
      if (txnId != null) 'txn_id': txnId,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
    });
  }

  ManualEntriesCompanion copyWith({
    Value<int>? id,
    Value<int>? amountMinor,
    Value<String>? direction,
    Value<String?>? payee,
    Value<int>? occurredAt,
    Value<String?>? accountId,
    Value<String?>? note,
    Value<String?>? txnId,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int?>? deletedAt,
  }) {
    return ManualEntriesCompanion(
      id: id ?? this.id,
      amountMinor: amountMinor ?? this.amountMinor,
      direction: direction ?? this.direction,
      payee: payee ?? this.payee,
      occurredAt: occurredAt ?? this.occurredAt,
      accountId: accountId ?? this.accountId,
      note: note ?? this.note,
      txnId: txnId ?? this.txnId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (payee.present) {
      map['payee'] = Variable<String>(payee.value);
    }
    if (occurredAt.present) {
      map['occurred_at'] = Variable<int>(occurredAt.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<int>(deletedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ManualEntriesCompanion(')
          ..write('id: $id, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('direction: $direction, ')
          ..write('payee: $payee, ')
          ..write('occurredAt: $occurredAt, ')
          ..write('accountId: $accountId, ')
          ..write('note: $note, ')
          ..write('txnId: $txnId, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }
}

class $CategoryChoicesTable extends CategoryChoices
    with TableInfo<$CategoryChoicesTable, CategoryChoiceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CategoryChoicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, category, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'category_choices';
  @override
  VerificationContext validateIntegrity(
    Insertable<CategoryChoiceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    } else if (isInserting) {
      context.missing(_categoryMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  CategoryChoiceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CategoryChoiceRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $CategoryChoicesTable createAlias(String alias) {
    return $CategoryChoicesTable(attachedDatabase, alias);
  }
}

class CategoryChoiceRow extends DataClass
    implements Insertable<CategoryChoiceRow> {
  final String key;
  final String category;
  final int updatedAt;
  const CategoryChoiceRow({
    required this.key,
    required this.category,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['category'] = Variable<String>(category);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  CategoryChoicesCompanion toCompanion(bool nullToAbsent) {
    return CategoryChoicesCompanion(
      key: Value(key),
      category: Value(category),
      updatedAt: Value(updatedAt),
    );
  }

  factory CategoryChoiceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CategoryChoiceRow(
      key: serializer.fromJson<String>(json['key']),
      category: serializer.fromJson<String>(json['category']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'category': serializer.toJson<String>(category),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  CategoryChoiceRow copyWith({String? key, String? category, int? updatedAt}) =>
      CategoryChoiceRow(
        key: key ?? this.key,
        category: category ?? this.category,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  CategoryChoiceRow copyWithCompanion(CategoryChoicesCompanion data) {
    return CategoryChoiceRow(
      key: data.key.present ? data.key.value : this.key,
      category: data.category.present ? data.category.value : this.category,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CategoryChoiceRow(')
          ..write('key: $key, ')
          ..write('category: $category, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, category, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CategoryChoiceRow &&
          other.key == this.key &&
          other.category == this.category &&
          other.updatedAt == this.updatedAt);
}

class CategoryChoicesCompanion extends UpdateCompanion<CategoryChoiceRow> {
  final Value<String> key;
  final Value<String> category;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const CategoryChoicesCompanion({
    this.key = const Value.absent(),
    this.category = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CategoryChoicesCompanion.insert({
    required String key,
    required String category,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       category = Value(category),
       updatedAt = Value(updatedAt);
  static Insertable<CategoryChoiceRow> custom({
    Expression<String>? key,
    Expression<String>? category,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (category != null) 'category': category,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CategoryChoicesCompanion copyWith({
    Value<String>? key,
    Value<String>? category,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return CategoryChoicesCompanion(
      key: key ?? this.key,
      category: category ?? this.category,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CategoryChoicesCompanion(')
          ..write('key: $key, ')
          ..write('category: $category, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PayeeProfilesTable extends PayeeProfiles
    with TableInfo<$PayeeProfilesTable, PayeeProfileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PayeeProfilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payeeKeyMeta = const VerificationMeta(
    'payeeKey',
  );
  @override
  late final GeneratedColumn<String> payeeKey = GeneratedColumn<String>(
    'payee_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _categoryAtMeta = const VerificationMeta(
    'categoryAt',
  );
  @override
  late final GeneratedColumn<int> categoryAt = GeneratedColumn<int>(
    'category_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _usualMinorMeta = const VerificationMeta(
    'usualMinor',
  );
  @override
  late final GeneratedColumn<int> usualMinor = GeneratedColumn<int>(
    'usual_minor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _askedCategoryAtMeta = const VerificationMeta(
    'askedCategoryAt',
  );
  @override
  late final GeneratedColumn<int> askedCategoryAt = GeneratedColumn<int>(
    'asked_category_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fineMeta = const VerificationMeta('fine');
  @override
  late final GeneratedColumn<String> fine = GeneratedColumn<String>(
    'fine',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    direction,
    payeeKey,
    category,
    categoryAt,
    usualMinor,
    displayName,
    askedCategoryAt,
    fine,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'payee_profiles';
  @override
  VerificationContext validateIntegrity(
    Insertable<PayeeProfileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('payee_key')) {
      context.handle(
        _payeeKeyMeta,
        payeeKey.isAcceptableOrUnknown(data['payee_key']!, _payeeKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_payeeKeyMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('category_at')) {
      context.handle(
        _categoryAtMeta,
        categoryAt.isAcceptableOrUnknown(data['category_at']!, _categoryAtMeta),
      );
    }
    if (data.containsKey('usual_minor')) {
      context.handle(
        _usualMinorMeta,
        usualMinor.isAcceptableOrUnknown(data['usual_minor']!, _usualMinorMeta),
      );
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    }
    if (data.containsKey('asked_category_at')) {
      context.handle(
        _askedCategoryAtMeta,
        askedCategoryAt.isAcceptableOrUnknown(
          data['asked_category_at']!,
          _askedCategoryAtMeta,
        ),
      );
    }
    if (data.containsKey('fine')) {
      context.handle(
        _fineMeta,
        fine.isAcceptableOrUnknown(data['fine']!, _fineMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {direction, payeeKey};
  @override
  PayeeProfileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PayeeProfileRow(
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      payeeKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payee_key'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      ),
      categoryAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}category_at'],
      ),
      usualMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}usual_minor'],
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      ),
      askedCategoryAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}asked_category_at'],
      ),
      fine: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fine'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PayeeProfilesTable createAlias(String alias) {
    return $PayeeProfilesTable(attachedDatabase, alias);
  }
}

class PayeeProfileRow extends DataClass implements Insertable<PayeeProfileRow> {
  /// `Direction.name`.
  final String direction;
  final String payeeKey;

  /// `Category.name`, and when it was chosen.
  final String? category;
  final int? categoryAt;

  /// An amount the user chose or confirmed as usual (paise).
  final int? usualMinor;
  final String? displayName;
  final int? askedCategoryAt;

  /// JSON object: anomaly reason name → when the user said it is fine (ms).
  final String? fine;
  final int createdAt;
  final int updatedAt;
  const PayeeProfileRow({
    required this.direction,
    required this.payeeKey,
    this.category,
    this.categoryAt,
    this.usualMinor,
    this.displayName,
    this.askedCategoryAt,
    this.fine,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['direction'] = Variable<String>(direction);
    map['payee_key'] = Variable<String>(payeeKey);
    if (!nullToAbsent || category != null) {
      map['category'] = Variable<String>(category);
    }
    if (!nullToAbsent || categoryAt != null) {
      map['category_at'] = Variable<int>(categoryAt);
    }
    if (!nullToAbsent || usualMinor != null) {
      map['usual_minor'] = Variable<int>(usualMinor);
    }
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    if (!nullToAbsent || askedCategoryAt != null) {
      map['asked_category_at'] = Variable<int>(askedCategoryAt);
    }
    if (!nullToAbsent || fine != null) {
      map['fine'] = Variable<String>(fine);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  PayeeProfilesCompanion toCompanion(bool nullToAbsent) {
    return PayeeProfilesCompanion(
      direction: Value(direction),
      payeeKey: Value(payeeKey),
      category: category == null && nullToAbsent
          ? const Value.absent()
          : Value(category),
      categoryAt: categoryAt == null && nullToAbsent
          ? const Value.absent()
          : Value(categoryAt),
      usualMinor: usualMinor == null && nullToAbsent
          ? const Value.absent()
          : Value(usualMinor),
      displayName: displayName == null && nullToAbsent
          ? const Value.absent()
          : Value(displayName),
      askedCategoryAt: askedCategoryAt == null && nullToAbsent
          ? const Value.absent()
          : Value(askedCategoryAt),
      fine: fine == null && nullToAbsent ? const Value.absent() : Value(fine),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory PayeeProfileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PayeeProfileRow(
      direction: serializer.fromJson<String>(json['direction']),
      payeeKey: serializer.fromJson<String>(json['payeeKey']),
      category: serializer.fromJson<String?>(json['category']),
      categoryAt: serializer.fromJson<int?>(json['categoryAt']),
      usualMinor: serializer.fromJson<int?>(json['usualMinor']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      askedCategoryAt: serializer.fromJson<int?>(json['askedCategoryAt']),
      fine: serializer.fromJson<String?>(json['fine']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'direction': serializer.toJson<String>(direction),
      'payeeKey': serializer.toJson<String>(payeeKey),
      'category': serializer.toJson<String?>(category),
      'categoryAt': serializer.toJson<int?>(categoryAt),
      'usualMinor': serializer.toJson<int?>(usualMinor),
      'displayName': serializer.toJson<String?>(displayName),
      'askedCategoryAt': serializer.toJson<int?>(askedCategoryAt),
      'fine': serializer.toJson<String?>(fine),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  PayeeProfileRow copyWith({
    String? direction,
    String? payeeKey,
    Value<String?> category = const Value.absent(),
    Value<int?> categoryAt = const Value.absent(),
    Value<int?> usualMinor = const Value.absent(),
    Value<String?> displayName = const Value.absent(),
    Value<int?> askedCategoryAt = const Value.absent(),
    Value<String?> fine = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => PayeeProfileRow(
    direction: direction ?? this.direction,
    payeeKey: payeeKey ?? this.payeeKey,
    category: category.present ? category.value : this.category,
    categoryAt: categoryAt.present ? categoryAt.value : this.categoryAt,
    usualMinor: usualMinor.present ? usualMinor.value : this.usualMinor,
    displayName: displayName.present ? displayName.value : this.displayName,
    askedCategoryAt: askedCategoryAt.present
        ? askedCategoryAt.value
        : this.askedCategoryAt,
    fine: fine.present ? fine.value : this.fine,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  PayeeProfileRow copyWithCompanion(PayeeProfilesCompanion data) {
    return PayeeProfileRow(
      direction: data.direction.present ? data.direction.value : this.direction,
      payeeKey: data.payeeKey.present ? data.payeeKey.value : this.payeeKey,
      category: data.category.present ? data.category.value : this.category,
      categoryAt: data.categoryAt.present
          ? data.categoryAt.value
          : this.categoryAt,
      usualMinor: data.usualMinor.present
          ? data.usualMinor.value
          : this.usualMinor,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      askedCategoryAt: data.askedCategoryAt.present
          ? data.askedCategoryAt.value
          : this.askedCategoryAt,
      fine: data.fine.present ? data.fine.value : this.fine,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PayeeProfileRow(')
          ..write('direction: $direction, ')
          ..write('payeeKey: $payeeKey, ')
          ..write('category: $category, ')
          ..write('categoryAt: $categoryAt, ')
          ..write('usualMinor: $usualMinor, ')
          ..write('displayName: $displayName, ')
          ..write('askedCategoryAt: $askedCategoryAt, ')
          ..write('fine: $fine, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    direction,
    payeeKey,
    category,
    categoryAt,
    usualMinor,
    displayName,
    askedCategoryAt,
    fine,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PayeeProfileRow &&
          other.direction == this.direction &&
          other.payeeKey == this.payeeKey &&
          other.category == this.category &&
          other.categoryAt == this.categoryAt &&
          other.usualMinor == this.usualMinor &&
          other.displayName == this.displayName &&
          other.askedCategoryAt == this.askedCategoryAt &&
          other.fine == this.fine &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class PayeeProfilesCompanion extends UpdateCompanion<PayeeProfileRow> {
  final Value<String> direction;
  final Value<String> payeeKey;
  final Value<String?> category;
  final Value<int?> categoryAt;
  final Value<int?> usualMinor;
  final Value<String?> displayName;
  final Value<int?> askedCategoryAt;
  final Value<String?> fine;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const PayeeProfilesCompanion({
    this.direction = const Value.absent(),
    this.payeeKey = const Value.absent(),
    this.category = const Value.absent(),
    this.categoryAt = const Value.absent(),
    this.usualMinor = const Value.absent(),
    this.displayName = const Value.absent(),
    this.askedCategoryAt = const Value.absent(),
    this.fine = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PayeeProfilesCompanion.insert({
    required String direction,
    required String payeeKey,
    this.category = const Value.absent(),
    this.categoryAt = const Value.absent(),
    this.usualMinor = const Value.absent(),
    this.displayName = const Value.absent(),
    this.askedCategoryAt = const Value.absent(),
    this.fine = const Value.absent(),
    required int createdAt,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : direction = Value(direction),
       payeeKey = Value(payeeKey),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<PayeeProfileRow> custom({
    Expression<String>? direction,
    Expression<String>? payeeKey,
    Expression<String>? category,
    Expression<int>? categoryAt,
    Expression<int>? usualMinor,
    Expression<String>? displayName,
    Expression<int>? askedCategoryAt,
    Expression<String>? fine,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (direction != null) 'direction': direction,
      if (payeeKey != null) 'payee_key': payeeKey,
      if (category != null) 'category': category,
      if (categoryAt != null) 'category_at': categoryAt,
      if (usualMinor != null) 'usual_minor': usualMinor,
      if (displayName != null) 'display_name': displayName,
      if (askedCategoryAt != null) 'asked_category_at': askedCategoryAt,
      if (fine != null) 'fine': fine,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PayeeProfilesCompanion copyWith({
    Value<String>? direction,
    Value<String>? payeeKey,
    Value<String?>? category,
    Value<int?>? categoryAt,
    Value<int?>? usualMinor,
    Value<String?>? displayName,
    Value<int?>? askedCategoryAt,
    Value<String?>? fine,
    Value<int>? createdAt,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return PayeeProfilesCompanion(
      direction: direction ?? this.direction,
      payeeKey: payeeKey ?? this.payeeKey,
      category: category ?? this.category,
      categoryAt: categoryAt ?? this.categoryAt,
      usualMinor: usualMinor ?? this.usualMinor,
      displayName: displayName ?? this.displayName,
      askedCategoryAt: askedCategoryAt ?? this.askedCategoryAt,
      fine: fine ?? this.fine,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (payeeKey.present) {
      map['payee_key'] = Variable<String>(payeeKey.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (categoryAt.present) {
      map['category_at'] = Variable<int>(categoryAt.value);
    }
    if (usualMinor.present) {
      map['usual_minor'] = Variable<int>(usualMinor.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (askedCategoryAt.present) {
      map['asked_category_at'] = Variable<int>(askedCategoryAt.value);
    }
    if (fine.present) {
      map['fine'] = Variable<String>(fine.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PayeeProfilesCompanion(')
          ..write('direction: $direction, ')
          ..write('payeeKey: $payeeKey, ')
          ..write('category: $category, ')
          ..write('categoryAt: $categoryAt, ')
          ..write('usualMinor: $usualMinor, ')
          ..write('displayName: $displayName, ')
          ..write('askedCategoryAt: $askedCategoryAt, ')
          ..write('fine: $fine, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PayeeRawKeysTable extends PayeeRawKeys
    with TableInfo<$PayeeRawKeysTable, PayeeRawKeyRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PayeeRawKeysTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payeeKeyMeta = const VerificationMeta(
    'payeeKey',
  );
  @override
  late final GeneratedColumn<String> payeeKey = GeneratedColumn<String>(
    'payee_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _rawKeyMeta = const VerificationMeta('rawKey');
  @override
  late final GeneratedColumn<String> rawKey = GeneratedColumn<String>(
    'raw_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [direction, payeeKey, rawKey, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'payee_raw_keys';
  @override
  VerificationContext validateIntegrity(
    Insertable<PayeeRawKeyRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('payee_key')) {
      context.handle(
        _payeeKeyMeta,
        payeeKey.isAcceptableOrUnknown(data['payee_key']!, _payeeKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_payeeKeyMeta);
    }
    if (data.containsKey('raw_key')) {
      context.handle(
        _rawKeyMeta,
        rawKey.isAcceptableOrUnknown(data['raw_key']!, _rawKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_rawKeyMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {direction, payeeKey, rawKey};
  @override
  PayeeRawKeyRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PayeeRawKeyRow(
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      payeeKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payee_key'],
      )!,
      rawKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}raw_key'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $PayeeRawKeysTable createAlias(String alias) {
    return $PayeeRawKeysTable(attachedDatabase, alias);
  }
}

class PayeeRawKeyRow extends DataClass implements Insertable<PayeeRawKeyRow> {
  final String direction;
  final String payeeKey;
  final String rawKey;
  final int addedAt;
  const PayeeRawKeyRow({
    required this.direction,
    required this.payeeKey,
    required this.rawKey,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['direction'] = Variable<String>(direction);
    map['payee_key'] = Variable<String>(payeeKey);
    map['raw_key'] = Variable<String>(rawKey);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  PayeeRawKeysCompanion toCompanion(bool nullToAbsent) {
    return PayeeRawKeysCompanion(
      direction: Value(direction),
      payeeKey: Value(payeeKey),
      rawKey: Value(rawKey),
      addedAt: Value(addedAt),
    );
  }

  factory PayeeRawKeyRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PayeeRawKeyRow(
      direction: serializer.fromJson<String>(json['direction']),
      payeeKey: serializer.fromJson<String>(json['payeeKey']),
      rawKey: serializer.fromJson<String>(json['rawKey']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'direction': serializer.toJson<String>(direction),
      'payeeKey': serializer.toJson<String>(payeeKey),
      'rawKey': serializer.toJson<String>(rawKey),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  PayeeRawKeyRow copyWith({
    String? direction,
    String? payeeKey,
    String? rawKey,
    int? addedAt,
  }) => PayeeRawKeyRow(
    direction: direction ?? this.direction,
    payeeKey: payeeKey ?? this.payeeKey,
    rawKey: rawKey ?? this.rawKey,
    addedAt: addedAt ?? this.addedAt,
  );
  PayeeRawKeyRow copyWithCompanion(PayeeRawKeysCompanion data) {
    return PayeeRawKeyRow(
      direction: data.direction.present ? data.direction.value : this.direction,
      payeeKey: data.payeeKey.present ? data.payeeKey.value : this.payeeKey,
      rawKey: data.rawKey.present ? data.rawKey.value : this.rawKey,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PayeeRawKeyRow(')
          ..write('direction: $direction, ')
          ..write('payeeKey: $payeeKey, ')
          ..write('rawKey: $rawKey, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(direction, payeeKey, rawKey, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PayeeRawKeyRow &&
          other.direction == this.direction &&
          other.payeeKey == this.payeeKey &&
          other.rawKey == this.rawKey &&
          other.addedAt == this.addedAt);
}

class PayeeRawKeysCompanion extends UpdateCompanion<PayeeRawKeyRow> {
  final Value<String> direction;
  final Value<String> payeeKey;
  final Value<String> rawKey;
  final Value<int> addedAt;
  final Value<int> rowid;
  const PayeeRawKeysCompanion({
    this.direction = const Value.absent(),
    this.payeeKey = const Value.absent(),
    this.rawKey = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PayeeRawKeysCompanion.insert({
    required String direction,
    required String payeeKey,
    required String rawKey,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : direction = Value(direction),
       payeeKey = Value(payeeKey),
       rawKey = Value(rawKey),
       addedAt = Value(addedAt);
  static Insertable<PayeeRawKeyRow> custom({
    Expression<String>? direction,
    Expression<String>? payeeKey,
    Expression<String>? rawKey,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (direction != null) 'direction': direction,
      if (payeeKey != null) 'payee_key': payeeKey,
      if (rawKey != null) 'raw_key': rawKey,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PayeeRawKeysCompanion copyWith({
    Value<String>? direction,
    Value<String>? payeeKey,
    Value<String>? rawKey,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return PayeeRawKeysCompanion(
      direction: direction ?? this.direction,
      payeeKey: payeeKey ?? this.payeeKey,
      rawKey: rawKey ?? this.rawKey,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (payeeKey.present) {
      map['payee_key'] = Variable<String>(payeeKey.value);
    }
    if (rawKey.present) {
      map['raw_key'] = Variable<String>(rawKey.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PayeeRawKeysCompanion(')
          ..write('direction: $direction, ')
          ..write('payeeKey: $payeeKey, ')
          ..write('rawKey: $rawKey, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PersonVpasTable extends PersonVpas
    with TableInfo<$PersonVpasTable, PersonVpaRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PersonVpasTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _vpaMeta = const VerificationMeta('vpa');
  @override
  late final GeneratedColumn<String> vpa = GeneratedColumn<String>(
    'vpa',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personIdMeta = const VerificationMeta(
    'personId',
  );
  @override
  late final GeneratedColumn<int> personId = GeneratedColumn<int>(
    'person_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [vpa, personId, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'person_vpas';
  @override
  VerificationContext validateIntegrity(
    Insertable<PersonVpaRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('vpa')) {
      context.handle(
        _vpaMeta,
        vpa.isAcceptableOrUnknown(data['vpa']!, _vpaMeta),
      );
    } else if (isInserting) {
      context.missing(_vpaMeta);
    }
    if (data.containsKey('person_id')) {
      context.handle(
        _personIdMeta,
        personId.isAcceptableOrUnknown(data['person_id']!, _personIdMeta),
      );
    } else if (isInserting) {
      context.missing(_personIdMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {vpa};
  @override
  PersonVpaRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PersonVpaRow(
      vpa: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vpa'],
      )!,
      personId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}person_id'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $PersonVpasTable createAlias(String alias) {
    return $PersonVpasTable(attachedDatabase, alias);
  }
}

class PersonVpaRow extends DataClass implements Insertable<PersonVpaRow> {
  final String vpa;
  final int personId;
  final int addedAt;
  const PersonVpaRow({
    required this.vpa,
    required this.personId,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['vpa'] = Variable<String>(vpa);
    map['person_id'] = Variable<int>(personId);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  PersonVpasCompanion toCompanion(bool nullToAbsent) {
    return PersonVpasCompanion(
      vpa: Value(vpa),
      personId: Value(personId),
      addedAt: Value(addedAt),
    );
  }

  factory PersonVpaRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PersonVpaRow(
      vpa: serializer.fromJson<String>(json['vpa']),
      personId: serializer.fromJson<int>(json['personId']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'vpa': serializer.toJson<String>(vpa),
      'personId': serializer.toJson<int>(personId),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  PersonVpaRow copyWith({String? vpa, int? personId, int? addedAt}) =>
      PersonVpaRow(
        vpa: vpa ?? this.vpa,
        personId: personId ?? this.personId,
        addedAt: addedAt ?? this.addedAt,
      );
  PersonVpaRow copyWithCompanion(PersonVpasCompanion data) {
    return PersonVpaRow(
      vpa: data.vpa.present ? data.vpa.value : this.vpa,
      personId: data.personId.present ? data.personId.value : this.personId,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PersonVpaRow(')
          ..write('vpa: $vpa, ')
          ..write('personId: $personId, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(vpa, personId, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PersonVpaRow &&
          other.vpa == this.vpa &&
          other.personId == this.personId &&
          other.addedAt == this.addedAt);
}

class PersonVpasCompanion extends UpdateCompanion<PersonVpaRow> {
  final Value<String> vpa;
  final Value<int> personId;
  final Value<int> addedAt;
  final Value<int> rowid;
  const PersonVpasCompanion({
    this.vpa = const Value.absent(),
    this.personId = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PersonVpasCompanion.insert({
    required String vpa,
    required int personId,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : vpa = Value(vpa),
       personId = Value(personId),
       addedAt = Value(addedAt);
  static Insertable<PersonVpaRow> custom({
    Expression<String>? vpa,
    Expression<int>? personId,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (vpa != null) 'vpa': vpa,
      if (personId != null) 'person_id': personId,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PersonVpasCompanion copyWith({
    Value<String>? vpa,
    Value<int>? personId,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return PersonVpasCompanion(
      vpa: vpa ?? this.vpa,
      personId: personId ?? this.personId,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (vpa.present) {
      map['vpa'] = Variable<String>(vpa.value);
    }
    if (personId.present) {
      map['person_id'] = Variable<int>(personId.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PersonVpasCompanion(')
          ..write('vpa: $vpa, ')
          ..write('personId: $personId, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PersonVpaRefusalsTable extends PersonVpaRefusals
    with TableInfo<$PersonVpaRefusalsTable, PersonVpaRefusalRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PersonVpaRefusalsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _vpaMeta = const VerificationMeta('vpa');
  @override
  late final GeneratedColumn<String> vpa = GeneratedColumn<String>(
    'vpa',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personIdMeta = const VerificationMeta(
    'personId',
  );
  @override
  late final GeneratedColumn<int> personId = GeneratedColumn<int>(
    'person_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _refusedAtMeta = const VerificationMeta(
    'refusedAt',
  );
  @override
  late final GeneratedColumn<int> refusedAt = GeneratedColumn<int>(
    'refused_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [vpa, personId, refusedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'person_vpa_refusals';
  @override
  VerificationContext validateIntegrity(
    Insertable<PersonVpaRefusalRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('vpa')) {
      context.handle(
        _vpaMeta,
        vpa.isAcceptableOrUnknown(data['vpa']!, _vpaMeta),
      );
    } else if (isInserting) {
      context.missing(_vpaMeta);
    }
    if (data.containsKey('person_id')) {
      context.handle(
        _personIdMeta,
        personId.isAcceptableOrUnknown(data['person_id']!, _personIdMeta),
      );
    } else if (isInserting) {
      context.missing(_personIdMeta);
    }
    if (data.containsKey('refused_at')) {
      context.handle(
        _refusedAtMeta,
        refusedAt.isAcceptableOrUnknown(data['refused_at']!, _refusedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_refusedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {vpa, personId};
  @override
  PersonVpaRefusalRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PersonVpaRefusalRow(
      vpa: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vpa'],
      )!,
      personId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}person_id'],
      )!,
      refusedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}refused_at'],
      )!,
    );
  }

  @override
  $PersonVpaRefusalsTable createAlias(String alias) {
    return $PersonVpaRefusalsTable(attachedDatabase, alias);
  }
}

class PersonVpaRefusalRow extends DataClass
    implements Insertable<PersonVpaRefusalRow> {
  final String vpa;
  final int personId;
  final int refusedAt;
  const PersonVpaRefusalRow({
    required this.vpa,
    required this.personId,
    required this.refusedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['vpa'] = Variable<String>(vpa);
    map['person_id'] = Variable<int>(personId);
    map['refused_at'] = Variable<int>(refusedAt);
    return map;
  }

  PersonVpaRefusalsCompanion toCompanion(bool nullToAbsent) {
    return PersonVpaRefusalsCompanion(
      vpa: Value(vpa),
      personId: Value(personId),
      refusedAt: Value(refusedAt),
    );
  }

  factory PersonVpaRefusalRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PersonVpaRefusalRow(
      vpa: serializer.fromJson<String>(json['vpa']),
      personId: serializer.fromJson<int>(json['personId']),
      refusedAt: serializer.fromJson<int>(json['refusedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'vpa': serializer.toJson<String>(vpa),
      'personId': serializer.toJson<int>(personId),
      'refusedAt': serializer.toJson<int>(refusedAt),
    };
  }

  PersonVpaRefusalRow copyWith({String? vpa, int? personId, int? refusedAt}) =>
      PersonVpaRefusalRow(
        vpa: vpa ?? this.vpa,
        personId: personId ?? this.personId,
        refusedAt: refusedAt ?? this.refusedAt,
      );
  PersonVpaRefusalRow copyWithCompanion(PersonVpaRefusalsCompanion data) {
    return PersonVpaRefusalRow(
      vpa: data.vpa.present ? data.vpa.value : this.vpa,
      personId: data.personId.present ? data.personId.value : this.personId,
      refusedAt: data.refusedAt.present ? data.refusedAt.value : this.refusedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PersonVpaRefusalRow(')
          ..write('vpa: $vpa, ')
          ..write('personId: $personId, ')
          ..write('refusedAt: $refusedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(vpa, personId, refusedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PersonVpaRefusalRow &&
          other.vpa == this.vpa &&
          other.personId == this.personId &&
          other.refusedAt == this.refusedAt);
}

class PersonVpaRefusalsCompanion extends UpdateCompanion<PersonVpaRefusalRow> {
  final Value<String> vpa;
  final Value<int> personId;
  final Value<int> refusedAt;
  final Value<int> rowid;
  const PersonVpaRefusalsCompanion({
    this.vpa = const Value.absent(),
    this.personId = const Value.absent(),
    this.refusedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PersonVpaRefusalsCompanion.insert({
    required String vpa,
    required int personId,
    required int refusedAt,
    this.rowid = const Value.absent(),
  }) : vpa = Value(vpa),
       personId = Value(personId),
       refusedAt = Value(refusedAt);
  static Insertable<PersonVpaRefusalRow> custom({
    Expression<String>? vpa,
    Expression<int>? personId,
    Expression<int>? refusedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (vpa != null) 'vpa': vpa,
      if (personId != null) 'person_id': personId,
      if (refusedAt != null) 'refused_at': refusedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PersonVpaRefusalsCompanion copyWith({
    Value<String>? vpa,
    Value<int>? personId,
    Value<int>? refusedAt,
    Value<int>? rowid,
  }) {
    return PersonVpaRefusalsCompanion(
      vpa: vpa ?? this.vpa,
      personId: personId ?? this.personId,
      refusedAt: refusedAt ?? this.refusedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (vpa.present) {
      map['vpa'] = Variable<String>(vpa.value);
    }
    if (personId.present) {
      map['person_id'] = Variable<int>(personId.value);
    }
    if (refusedAt.present) {
      map['refused_at'] = Variable<int>(refusedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PersonVpaRefusalsCompanion(')
          ..write('vpa: $vpa, ')
          ..write('personId: $personId, ')
          ..write('refusedAt: $refusedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SplitGroupsTable extends SplitGroups
    with TableInfo<$SplitGroupsTable, GroupRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SplitGroupsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startsOnMeta = const VerificationMeta(
    'startsOn',
  );
  @override
  late final GeneratedColumn<int> startsOn = GeneratedColumn<int>(
    'starts_on',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _endsOnMeta = const VerificationMeta('endsOn');
  @override
  late final GeneratedColumn<int> endsOn = GeneratedColumn<int>(
    'ends_on',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _archivedAtMeta = const VerificationMeta(
    'archivedAt',
  );
  @override
  late final GeneratedColumn<int> archivedAt = GeneratedColumn<int>(
    'archived_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    startsOn,
    endsOn,
    archivedAt,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'split_groups';
  @override
  VerificationContext validateIntegrity(
    Insertable<GroupRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('starts_on')) {
      context.handle(
        _startsOnMeta,
        startsOn.isAcceptableOrUnknown(data['starts_on']!, _startsOnMeta),
      );
    }
    if (data.containsKey('ends_on')) {
      context.handle(
        _endsOnMeta,
        endsOn.isAcceptableOrUnknown(data['ends_on']!, _endsOnMeta),
      );
    }
    if (data.containsKey('archived_at')) {
      context.handle(
        _archivedAtMeta,
        archivedAt.isAcceptableOrUnknown(data['archived_at']!, _archivedAtMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  GroupRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GroupRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      startsOn: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}starts_on'],
      ),
      endsOn: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ends_on'],
      ),
      archivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}archived_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SplitGroupsTable createAlias(String alias) {
    return $SplitGroupsTable(attachedDatabase, alias);
  }
}

class GroupRow extends DataClass implements Insertable<GroupRow> {
  final int id;
  final String name;

  /// Its first and last day (local midnight, epoch millis), when it has
  /// dates (a trip).
  final int? startsOn;
  final int? endsOn;

  /// When it was archived (settled and put away); null while active.
  final int? archivedAt;
  final int createdAt;
  final int updatedAt;
  const GroupRow({
    required this.id,
    required this.name,
    this.startsOn,
    this.endsOn,
    this.archivedAt,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || startsOn != null) {
      map['starts_on'] = Variable<int>(startsOn);
    }
    if (!nullToAbsent || endsOn != null) {
      map['ends_on'] = Variable<int>(endsOn);
    }
    if (!nullToAbsent || archivedAt != null) {
      map['archived_at'] = Variable<int>(archivedAt);
    }
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SplitGroupsCompanion toCompanion(bool nullToAbsent) {
    return SplitGroupsCompanion(
      id: Value(id),
      name: Value(name),
      startsOn: startsOn == null && nullToAbsent
          ? const Value.absent()
          : Value(startsOn),
      endsOn: endsOn == null && nullToAbsent
          ? const Value.absent()
          : Value(endsOn),
      archivedAt: archivedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(archivedAt),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory GroupRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GroupRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      startsOn: serializer.fromJson<int?>(json['startsOn']),
      endsOn: serializer.fromJson<int?>(json['endsOn']),
      archivedAt: serializer.fromJson<int?>(json['archivedAt']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'startsOn': serializer.toJson<int?>(startsOn),
      'endsOn': serializer.toJson<int?>(endsOn),
      'archivedAt': serializer.toJson<int?>(archivedAt),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  GroupRow copyWith({
    int? id,
    String? name,
    Value<int?> startsOn = const Value.absent(),
    Value<int?> endsOn = const Value.absent(),
    Value<int?> archivedAt = const Value.absent(),
    int? createdAt,
    int? updatedAt,
  }) => GroupRow(
    id: id ?? this.id,
    name: name ?? this.name,
    startsOn: startsOn.present ? startsOn.value : this.startsOn,
    endsOn: endsOn.present ? endsOn.value : this.endsOn,
    archivedAt: archivedAt.present ? archivedAt.value : this.archivedAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  GroupRow copyWithCompanion(SplitGroupsCompanion data) {
    return GroupRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      startsOn: data.startsOn.present ? data.startsOn.value : this.startsOn,
      endsOn: data.endsOn.present ? data.endsOn.value : this.endsOn,
      archivedAt: data.archivedAt.present
          ? data.archivedAt.value
          : this.archivedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GroupRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('startsOn: $startsOn, ')
          ..write('endsOn: $endsOn, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, startsOn, endsOn, archivedAt, createdAt, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GroupRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.startsOn == this.startsOn &&
          other.endsOn == this.endsOn &&
          other.archivedAt == this.archivedAt &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class SplitGroupsCompanion extends UpdateCompanion<GroupRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<int?> startsOn;
  final Value<int?> endsOn;
  final Value<int?> archivedAt;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const SplitGroupsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.startsOn = const Value.absent(),
    this.endsOn = const Value.absent(),
    this.archivedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  SplitGroupsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.startsOn = const Value.absent(),
    this.endsOn = const Value.absent(),
    this.archivedAt = const Value.absent(),
    required int createdAt,
    required int updatedAt,
  }) : name = Value(name),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<GroupRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<int>? startsOn,
    Expression<int>? endsOn,
    Expression<int>? archivedAt,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (startsOn != null) 'starts_on': startsOn,
      if (endsOn != null) 'ends_on': endsOn,
      if (archivedAt != null) 'archived_at': archivedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  SplitGroupsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<int?>? startsOn,
    Value<int?>? endsOn,
    Value<int?>? archivedAt,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return SplitGroupsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      startsOn: startsOn ?? this.startsOn,
      endsOn: endsOn ?? this.endsOn,
      archivedAt: archivedAt ?? this.archivedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (startsOn.present) {
      map['starts_on'] = Variable<int>(startsOn.value);
    }
    if (endsOn.present) {
      map['ends_on'] = Variable<int>(endsOn.value);
    }
    if (archivedAt.present) {
      map['archived_at'] = Variable<int>(archivedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SplitGroupsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('startsOn: $startsOn, ')
          ..write('endsOn: $endsOn, ')
          ..write('archivedAt: $archivedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $GroupMembersTable extends GroupMembers
    with TableInfo<$GroupMembersTable, GroupMemberRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GroupMembersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  @override
  late final GeneratedColumn<int> groupId = GeneratedColumn<int>(
    'group_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _personIdMeta = const VerificationMeta(
    'personId',
  );
  @override
  late final GeneratedColumn<int> personId = GeneratedColumn<int>(
    'person_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [groupId, personId, addedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'group_members';
  @override
  VerificationContext validateIntegrity(
    Insertable<GroupMemberRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('group_id')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta),
      );
    } else if (isInserting) {
      context.missing(_groupIdMeta);
    }
    if (data.containsKey('person_id')) {
      context.handle(
        _personIdMeta,
        personId.isAcceptableOrUnknown(data['person_id']!, _personIdMeta),
      );
    } else if (isInserting) {
      context.missing(_personIdMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {groupId, personId};
  @override
  GroupMemberRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return GroupMemberRow(
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}group_id'],
      )!,
      personId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}person_id'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
    );
  }

  @override
  $GroupMembersTable createAlias(String alias) {
    return $GroupMembersTable(attachedDatabase, alias);
  }
}

class GroupMemberRow extends DataClass implements Insertable<GroupMemberRow> {
  final int groupId;
  final int personId;
  final int addedAt;
  const GroupMemberRow({
    required this.groupId,
    required this.personId,
    required this.addedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['group_id'] = Variable<int>(groupId);
    map['person_id'] = Variable<int>(personId);
    map['added_at'] = Variable<int>(addedAt);
    return map;
  }

  GroupMembersCompanion toCompanion(bool nullToAbsent) {
    return GroupMembersCompanion(
      groupId: Value(groupId),
      personId: Value(personId),
      addedAt: Value(addedAt),
    );
  }

  factory GroupMemberRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return GroupMemberRow(
      groupId: serializer.fromJson<int>(json['groupId']),
      personId: serializer.fromJson<int>(json['personId']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'groupId': serializer.toJson<int>(groupId),
      'personId': serializer.toJson<int>(personId),
      'addedAt': serializer.toJson<int>(addedAt),
    };
  }

  GroupMemberRow copyWith({int? groupId, int? personId, int? addedAt}) =>
      GroupMemberRow(
        groupId: groupId ?? this.groupId,
        personId: personId ?? this.personId,
        addedAt: addedAt ?? this.addedAt,
      );
  GroupMemberRow copyWithCompanion(GroupMembersCompanion data) {
    return GroupMemberRow(
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      personId: data.personId.present ? data.personId.value : this.personId,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('GroupMemberRow(')
          ..write('groupId: $groupId, ')
          ..write('personId: $personId, ')
          ..write('addedAt: $addedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(groupId, personId, addedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GroupMemberRow &&
          other.groupId == this.groupId &&
          other.personId == this.personId &&
          other.addedAt == this.addedAt);
}

class GroupMembersCompanion extends UpdateCompanion<GroupMemberRow> {
  final Value<int> groupId;
  final Value<int> personId;
  final Value<int> addedAt;
  final Value<int> rowid;
  const GroupMembersCompanion({
    this.groupId = const Value.absent(),
    this.personId = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  GroupMembersCompanion.insert({
    required int groupId,
    required int personId,
    required int addedAt,
    this.rowid = const Value.absent(),
  }) : groupId = Value(groupId),
       personId = Value(personId),
       addedAt = Value(addedAt);
  static Insertable<GroupMemberRow> custom({
    Expression<int>? groupId,
    Expression<int>? personId,
    Expression<int>? addedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (groupId != null) 'group_id': groupId,
      if (personId != null) 'person_id': personId,
      if (addedAt != null) 'added_at': addedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  GroupMembersCompanion copyWith({
    Value<int>? groupId,
    Value<int>? personId,
    Value<int>? addedAt,
    Value<int>? rowid,
  }) {
    return GroupMembersCompanion(
      groupId: groupId ?? this.groupId,
      personId: personId ?? this.personId,
      addedAt: addedAt ?? this.addedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (groupId.present) {
      map['group_id'] = Variable<int>(groupId.value);
    }
    if (personId.present) {
      map['person_id'] = Variable<int>(personId.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GroupMembersCompanion(')
          ..write('groupId: $groupId, ')
          ..write('personId: $personId, ')
          ..write('addedAt: $addedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BlobFilesTable extends BlobFiles
    with TableInfo<$BlobFilesTable, BlobFileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BlobFilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _hashMeta = const VerificationMeta('hash');
  @override
  late final GeneratedColumn<String> hash = GeneratedColumn<String>(
    'hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeMeta = const VerificationMeta('mime');
  @override
  late final GeneratedColumn<String> mime = GeneratedColumn<String>(
    'mime',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [hash, key, size, mime, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'blob_files';
  @override
  VerificationContext validateIntegrity(
    Insertable<BlobFileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('hash')) {
      context.handle(
        _hashMeta,
        hash.isAcceptableOrUnknown(data['hash']!, _hashMeta),
      );
    } else if (isInserting) {
      context.missing(_hashMeta);
    }
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('mime')) {
      context.handle(
        _mimeMeta,
        mime.isAcceptableOrUnknown(data['mime']!, _mimeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {hash};
  @override
  BlobFileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BlobFileRow(
      hash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}hash'],
      )!,
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      mime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $BlobFilesTable createAlias(String alias) {
    return $BlobFilesTable(attachedDatabase, alias);
  }
}

class BlobFileRow extends DataClass implements Insertable<BlobFileRow> {
  /// SHA-256 (hex) of the plaintext: the same content is stored once.
  final String hash;

  /// The file's key, 64 lowercase hex characters.
  final String key;

  /// Plaintext bytes.
  final int size;
  final String mime;
  final int createdAt;
  const BlobFileRow({
    required this.hash,
    required this.key,
    required this.size,
    required this.mime,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['hash'] = Variable<String>(hash);
    map['key'] = Variable<String>(key);
    map['size'] = Variable<int>(size);
    map['mime'] = Variable<String>(mime);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  BlobFilesCompanion toCompanion(bool nullToAbsent) {
    return BlobFilesCompanion(
      hash: Value(hash),
      key: Value(key),
      size: Value(size),
      mime: Value(mime),
      createdAt: Value(createdAt),
    );
  }

  factory BlobFileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BlobFileRow(
      hash: serializer.fromJson<String>(json['hash']),
      key: serializer.fromJson<String>(json['key']),
      size: serializer.fromJson<int>(json['size']),
      mime: serializer.fromJson<String>(json['mime']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'hash': serializer.toJson<String>(hash),
      'key': serializer.toJson<String>(key),
      'size': serializer.toJson<int>(size),
      'mime': serializer.toJson<String>(mime),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  BlobFileRow copyWith({
    String? hash,
    String? key,
    int? size,
    String? mime,
    int? createdAt,
  }) => BlobFileRow(
    hash: hash ?? this.hash,
    key: key ?? this.key,
    size: size ?? this.size,
    mime: mime ?? this.mime,
    createdAt: createdAt ?? this.createdAt,
  );
  BlobFileRow copyWithCompanion(BlobFilesCompanion data) {
    return BlobFileRow(
      hash: data.hash.present ? data.hash.value : this.hash,
      key: data.key.present ? data.key.value : this.key,
      size: data.size.present ? data.size.value : this.size,
      mime: data.mime.present ? data.mime.value : this.mime,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BlobFileRow(')
          ..write('hash: $hash, ')
          ..write('key: $key, ')
          ..write('size: $size, ')
          ..write('mime: $mime, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(hash, key, size, mime, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BlobFileRow &&
          other.hash == this.hash &&
          other.key == this.key &&
          other.size == this.size &&
          other.mime == this.mime &&
          other.createdAt == this.createdAt);
}

class BlobFilesCompanion extends UpdateCompanion<BlobFileRow> {
  final Value<String> hash;
  final Value<String> key;
  final Value<int> size;
  final Value<String> mime;
  final Value<int> createdAt;
  final Value<int> rowid;
  const BlobFilesCompanion({
    this.hash = const Value.absent(),
    this.key = const Value.absent(),
    this.size = const Value.absent(),
    this.mime = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BlobFilesCompanion.insert({
    required String hash,
    required String key,
    required int size,
    required String mime,
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : hash = Value(hash),
       key = Value(key),
       size = Value(size),
       mime = Value(mime),
       createdAt = Value(createdAt);
  static Insertable<BlobFileRow> custom({
    Expression<String>? hash,
    Expression<String>? key,
    Expression<int>? size,
    Expression<String>? mime,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (hash != null) 'hash': hash,
      if (key != null) 'key': key,
      if (size != null) 'size': size,
      if (mime != null) 'mime': mime,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BlobFilesCompanion copyWith({
    Value<String>? hash,
    Value<String>? key,
    Value<int>? size,
    Value<String>? mime,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return BlobFilesCompanion(
      hash: hash ?? this.hash,
      key: key ?? this.key,
      size: size ?? this.size,
      mime: mime ?? this.mime,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (hash.present) {
      map['hash'] = Variable<String>(hash.value);
    }
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (mime.present) {
      map['mime'] = Variable<String>(mime.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BlobFilesCompanion(')
          ..write('hash: $hash, ')
          ..write('key: $key, ')
          ..write('size: $size, ')
          ..write('mime: $mime, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AttachmentsTable extends Attachments
    with TableInfo<$AttachmentsTable, AttachmentRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AttachmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _blobHashMeta = const VerificationMeta(
    'blobHash',
  );
  @override
  late final GeneratedColumn<String> blobHash = GeneratedColumn<String>(
    'blob_hash',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<int> addedAt = GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _removedAtMeta = const VerificationMeta(
    'removedAt',
  );
  @override
  late final GeneratedColumn<int> removedAt = GeneratedColumn<int>(
    'removed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    txnId,
    blobHash,
    position,
    addedAt,
    removedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'attachments';
  @override
  VerificationContext validateIntegrity(
    Insertable<AttachmentRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('blob_hash')) {
      context.handle(
        _blobHashMeta,
        blobHash.isAcceptableOrUnknown(data['blob_hash']!, _blobHashMeta),
      );
    } else if (isInserting) {
      context.missing(_blobHashMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('removed_at')) {
      context.handle(
        _removedAtMeta,
        removedAt.isAcceptableOrUnknown(data['removed_at']!, _removedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {txnId, blobHash};
  @override
  AttachmentRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AttachmentRow(
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      )!,
      blobHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}blob_hash'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
      removedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}removed_at'],
      ),
    );
  }

  @override
  $AttachmentsTable createAlias(String alias) {
    return $AttachmentsTable(attachedDatabase, alias);
  }
}

class AttachmentRow extends DataClass implements Insertable<AttachmentRow> {
  final String txnId;
  final String blobHash;

  /// Order on the payment, from 0.
  final int position;
  final int addedAt;
  final int? removedAt;
  const AttachmentRow({
    required this.txnId,
    required this.blobHash,
    required this.position,
    required this.addedAt,
    this.removedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['txn_id'] = Variable<String>(txnId);
    map['blob_hash'] = Variable<String>(blobHash);
    map['position'] = Variable<int>(position);
    map['added_at'] = Variable<int>(addedAt);
    if (!nullToAbsent || removedAt != null) {
      map['removed_at'] = Variable<int>(removedAt);
    }
    return map;
  }

  AttachmentsCompanion toCompanion(bool nullToAbsent) {
    return AttachmentsCompanion(
      txnId: Value(txnId),
      blobHash: Value(blobHash),
      position: Value(position),
      addedAt: Value(addedAt),
      removedAt: removedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(removedAt),
    );
  }

  factory AttachmentRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AttachmentRow(
      txnId: serializer.fromJson<String>(json['txnId']),
      blobHash: serializer.fromJson<String>(json['blobHash']),
      position: serializer.fromJson<int>(json['position']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
      removedAt: serializer.fromJson<int?>(json['removedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'txnId': serializer.toJson<String>(txnId),
      'blobHash': serializer.toJson<String>(blobHash),
      'position': serializer.toJson<int>(position),
      'addedAt': serializer.toJson<int>(addedAt),
      'removedAt': serializer.toJson<int?>(removedAt),
    };
  }

  AttachmentRow copyWith({
    String? txnId,
    String? blobHash,
    int? position,
    int? addedAt,
    Value<int?> removedAt = const Value.absent(),
  }) => AttachmentRow(
    txnId: txnId ?? this.txnId,
    blobHash: blobHash ?? this.blobHash,
    position: position ?? this.position,
    addedAt: addedAt ?? this.addedAt,
    removedAt: removedAt.present ? removedAt.value : this.removedAt,
  );
  AttachmentRow copyWithCompanion(AttachmentsCompanion data) {
    return AttachmentRow(
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      blobHash: data.blobHash.present ? data.blobHash.value : this.blobHash,
      position: data.position.present ? data.position.value : this.position,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      removedAt: data.removedAt.present ? data.removedAt.value : this.removedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentRow(')
          ..write('txnId: $txnId, ')
          ..write('blobHash: $blobHash, ')
          ..write('position: $position, ')
          ..write('addedAt: $addedAt, ')
          ..write('removedAt: $removedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(txnId, blobHash, position, addedAt, removedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AttachmentRow &&
          other.txnId == this.txnId &&
          other.blobHash == this.blobHash &&
          other.position == this.position &&
          other.addedAt == this.addedAt &&
          other.removedAt == this.removedAt);
}

class AttachmentsCompanion extends UpdateCompanion<AttachmentRow> {
  final Value<String> txnId;
  final Value<String> blobHash;
  final Value<int> position;
  final Value<int> addedAt;
  final Value<int?> removedAt;
  final Value<int> rowid;
  const AttachmentsCompanion({
    this.txnId = const Value.absent(),
    this.blobHash = const Value.absent(),
    this.position = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.removedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AttachmentsCompanion.insert({
    required String txnId,
    required String blobHash,
    required int position,
    required int addedAt,
    this.removedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : txnId = Value(txnId),
       blobHash = Value(blobHash),
       position = Value(position),
       addedAt = Value(addedAt);
  static Insertable<AttachmentRow> custom({
    Expression<String>? txnId,
    Expression<String>? blobHash,
    Expression<int>? position,
    Expression<int>? addedAt,
    Expression<int>? removedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (txnId != null) 'txn_id': txnId,
      if (blobHash != null) 'blob_hash': blobHash,
      if (position != null) 'position': position,
      if (addedAt != null) 'added_at': addedAt,
      if (removedAt != null) 'removed_at': removedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AttachmentsCompanion copyWith({
    Value<String>? txnId,
    Value<String>? blobHash,
    Value<int>? position,
    Value<int>? addedAt,
    Value<int?>? removedAt,
    Value<int>? rowid,
  }) {
    return AttachmentsCompanion(
      txnId: txnId ?? this.txnId,
      blobHash: blobHash ?? this.blobHash,
      position: position ?? this.position,
      addedAt: addedAt ?? this.addedAt,
      removedAt: removedAt ?? this.removedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (blobHash.present) {
      map['blob_hash'] = Variable<String>(blobHash.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<int>(addedAt.value);
    }
    if (removedAt.present) {
      map['removed_at'] = Variable<int>(removedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AttachmentsCompanion(')
          ..write('txnId: $txnId, ')
          ..write('blobHash: $blobHash, ')
          ..write('position: $position, ')
          ..write('addedAt: $addedAt, ')
          ..write('removedAt: $removedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StatementFormatsTable extends StatementFormats
    with TableInfo<$StatementFormatsTable, StatementFormatRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StatementFormatsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _signatureMeta = const VerificationMeta(
    'signature',
  );
  @override
  late final GeneratedColumn<String> signature = GeneratedColumn<String>(
    'signature',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _institutionIdMeta = const VerificationMeta(
    'institutionId',
  );
  @override
  late final GeneratedColumn<String> institutionId = GeneratedColumn<String>(
    'institution_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountMaskMeta = const VerificationMeta(
    'accountMask',
  );
  @override
  late final GeneratedColumn<String> accountMask = GeneratedColumn<String>(
    'account_mask',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountTypeMeta = const VerificationMeta(
    'accountType',
  );
  @override
  late final GeneratedColumn<String> accountType = GeneratedColumn<String>(
    'account_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mappingMeta = const VerificationMeta(
    'mapping',
  );
  @override
  late final GeneratedColumn<String> mapping = GeneratedColumn<String>(
    'mapping',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dateColumnMeta = const VerificationMeta(
    'dateColumn',
  );
  @override
  late final GeneratedColumn<String> dateColumn = GeneratedColumn<String>(
    'date_column',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('transaction'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    signature,
    name,
    institutionId,
    accountMask,
    accountType,
    mapping,
    dateColumn,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'statement_formats';
  @override
  VerificationContext validateIntegrity(
    Insertable<StatementFormatRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('signature')) {
      context.handle(
        _signatureMeta,
        signature.isAcceptableOrUnknown(data['signature']!, _signatureMeta),
      );
    } else if (isInserting) {
      context.missing(_signatureMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('institution_id')) {
      context.handle(
        _institutionIdMeta,
        institutionId.isAcceptableOrUnknown(
          data['institution_id']!,
          _institutionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_institutionIdMeta);
    }
    if (data.containsKey('account_mask')) {
      context.handle(
        _accountMaskMeta,
        accountMask.isAcceptableOrUnknown(
          data['account_mask']!,
          _accountMaskMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_accountMaskMeta);
    }
    if (data.containsKey('account_type')) {
      context.handle(
        _accountTypeMeta,
        accountType.isAcceptableOrUnknown(
          data['account_type']!,
          _accountTypeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_accountTypeMeta);
    }
    if (data.containsKey('mapping')) {
      context.handle(
        _mappingMeta,
        mapping.isAcceptableOrUnknown(data['mapping']!, _mappingMeta),
      );
    } else if (isInserting) {
      context.missing(_mappingMeta);
    }
    if (data.containsKey('date_column')) {
      context.handle(
        _dateColumnMeta,
        dateColumn.isAcceptableOrUnknown(data['date_column']!, _dateColumnMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StatementFormatRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StatementFormatRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      signature: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}signature'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      institutionId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}institution_id'],
      )!,
      accountMask: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_mask'],
      )!,
      accountType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_type'],
      )!,
      mapping: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mapping'],
      )!,
      dateColumn: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}date_column'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $StatementFormatsTable createAlias(String alias) {
    return $StatementFormatsTable(attachedDatabase, alias);
  }
}

class StatementFormatRow extends DataClass
    implements Insertable<StatementFormatRow> {
  final int id;
  final String signature;
  final String name;

  /// The registry's institution id: required (R1).
  final String institutionId;

  /// The account's last 4 (a bank account or a card).
  final String accountMask;

  /// `AccountType.name` of the account: `bank`, `card` or `wallet`.
  final String accountType;
  final String mapping;

  /// Which of the file's dates its rows are dated by: `transaction` (the
  /// default) or `value` (F4c re-review R4: two formats of one account
  /// dated by different columns put one movement on two days; the overlap
  /// check flags that).
  final String dateColumn;
  final int createdAt;
  final int updatedAt;
  const StatementFormatRow({
    required this.id,
    required this.signature,
    required this.name,
    required this.institutionId,
    required this.accountMask,
    required this.accountType,
    required this.mapping,
    required this.dateColumn,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['signature'] = Variable<String>(signature);
    map['name'] = Variable<String>(name);
    map['institution_id'] = Variable<String>(institutionId);
    map['account_mask'] = Variable<String>(accountMask);
    map['account_type'] = Variable<String>(accountType);
    map['mapping'] = Variable<String>(mapping);
    map['date_column'] = Variable<String>(dateColumn);
    map['created_at'] = Variable<int>(createdAt);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  StatementFormatsCompanion toCompanion(bool nullToAbsent) {
    return StatementFormatsCompanion(
      id: Value(id),
      signature: Value(signature),
      name: Value(name),
      institutionId: Value(institutionId),
      accountMask: Value(accountMask),
      accountType: Value(accountType),
      mapping: Value(mapping),
      dateColumn: Value(dateColumn),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory StatementFormatRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StatementFormatRow(
      id: serializer.fromJson<int>(json['id']),
      signature: serializer.fromJson<String>(json['signature']),
      name: serializer.fromJson<String>(json['name']),
      institutionId: serializer.fromJson<String>(json['institutionId']),
      accountMask: serializer.fromJson<String>(json['accountMask']),
      accountType: serializer.fromJson<String>(json['accountType']),
      mapping: serializer.fromJson<String>(json['mapping']),
      dateColumn: serializer.fromJson<String>(json['dateColumn']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'signature': serializer.toJson<String>(signature),
      'name': serializer.toJson<String>(name),
      'institutionId': serializer.toJson<String>(institutionId),
      'accountMask': serializer.toJson<String>(accountMask),
      'accountType': serializer.toJson<String>(accountType),
      'mapping': serializer.toJson<String>(mapping),
      'dateColumn': serializer.toJson<String>(dateColumn),
      'createdAt': serializer.toJson<int>(createdAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  StatementFormatRow copyWith({
    int? id,
    String? signature,
    String? name,
    String? institutionId,
    String? accountMask,
    String? accountType,
    String? mapping,
    String? dateColumn,
    int? createdAt,
    int? updatedAt,
  }) => StatementFormatRow(
    id: id ?? this.id,
    signature: signature ?? this.signature,
    name: name ?? this.name,
    institutionId: institutionId ?? this.institutionId,
    accountMask: accountMask ?? this.accountMask,
    accountType: accountType ?? this.accountType,
    mapping: mapping ?? this.mapping,
    dateColumn: dateColumn ?? this.dateColumn,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  StatementFormatRow copyWithCompanion(StatementFormatsCompanion data) {
    return StatementFormatRow(
      id: data.id.present ? data.id.value : this.id,
      signature: data.signature.present ? data.signature.value : this.signature,
      name: data.name.present ? data.name.value : this.name,
      institutionId: data.institutionId.present
          ? data.institutionId.value
          : this.institutionId,
      accountMask: data.accountMask.present
          ? data.accountMask.value
          : this.accountMask,
      accountType: data.accountType.present
          ? data.accountType.value
          : this.accountType,
      mapping: data.mapping.present ? data.mapping.value : this.mapping,
      dateColumn: data.dateColumn.present
          ? data.dateColumn.value
          : this.dateColumn,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StatementFormatRow(')
          ..write('id: $id, ')
          ..write('signature: $signature, ')
          ..write('name: $name, ')
          ..write('institutionId: $institutionId, ')
          ..write('accountMask: $accountMask, ')
          ..write('accountType: $accountType, ')
          ..write('mapping: $mapping, ')
          ..write('dateColumn: $dateColumn, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    signature,
    name,
    institutionId,
    accountMask,
    accountType,
    mapping,
    dateColumn,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StatementFormatRow &&
          other.id == this.id &&
          other.signature == this.signature &&
          other.name == this.name &&
          other.institutionId == this.institutionId &&
          other.accountMask == this.accountMask &&
          other.accountType == this.accountType &&
          other.mapping == this.mapping &&
          other.dateColumn == this.dateColumn &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class StatementFormatsCompanion extends UpdateCompanion<StatementFormatRow> {
  final Value<int> id;
  final Value<String> signature;
  final Value<String> name;
  final Value<String> institutionId;
  final Value<String> accountMask;
  final Value<String> accountType;
  final Value<String> mapping;
  final Value<String> dateColumn;
  final Value<int> createdAt;
  final Value<int> updatedAt;
  const StatementFormatsCompanion({
    this.id = const Value.absent(),
    this.signature = const Value.absent(),
    this.name = const Value.absent(),
    this.institutionId = const Value.absent(),
    this.accountMask = const Value.absent(),
    this.accountType = const Value.absent(),
    this.mapping = const Value.absent(),
    this.dateColumn = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  StatementFormatsCompanion.insert({
    this.id = const Value.absent(),
    required String signature,
    required String name,
    required String institutionId,
    required String accountMask,
    required String accountType,
    required String mapping,
    this.dateColumn = const Value.absent(),
    required int createdAt,
    required int updatedAt,
  }) : signature = Value(signature),
       name = Value(name),
       institutionId = Value(institutionId),
       accountMask = Value(accountMask),
       accountType = Value(accountType),
       mapping = Value(mapping),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<StatementFormatRow> custom({
    Expression<int>? id,
    Expression<String>? signature,
    Expression<String>? name,
    Expression<String>? institutionId,
    Expression<String>? accountMask,
    Expression<String>? accountType,
    Expression<String>? mapping,
    Expression<String>? dateColumn,
    Expression<int>? createdAt,
    Expression<int>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (signature != null) 'signature': signature,
      if (name != null) 'name': name,
      if (institutionId != null) 'institution_id': institutionId,
      if (accountMask != null) 'account_mask': accountMask,
      if (accountType != null) 'account_type': accountType,
      if (mapping != null) 'mapping': mapping,
      if (dateColumn != null) 'date_column': dateColumn,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  StatementFormatsCompanion copyWith({
    Value<int>? id,
    Value<String>? signature,
    Value<String>? name,
    Value<String>? institutionId,
    Value<String>? accountMask,
    Value<String>? accountType,
    Value<String>? mapping,
    Value<String>? dateColumn,
    Value<int>? createdAt,
    Value<int>? updatedAt,
  }) {
    return StatementFormatsCompanion(
      id: id ?? this.id,
      signature: signature ?? this.signature,
      name: name ?? this.name,
      institutionId: institutionId ?? this.institutionId,
      accountMask: accountMask ?? this.accountMask,
      accountType: accountType ?? this.accountType,
      mapping: mapping ?? this.mapping,
      dateColumn: dateColumn ?? this.dateColumn,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (signature.present) {
      map['signature'] = Variable<String>(signature.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (institutionId.present) {
      map['institution_id'] = Variable<String>(institutionId.value);
    }
    if (accountMask.present) {
      map['account_mask'] = Variable<String>(accountMask.value);
    }
    if (accountType.present) {
      map['account_type'] = Variable<String>(accountType.value);
    }
    if (mapping.present) {
      map['mapping'] = Variable<String>(mapping.value);
    }
    if (dateColumn.present) {
      map['date_column'] = Variable<String>(dateColumn.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StatementFormatsCompanion(')
          ..write('id: $id, ')
          ..write('signature: $signature, ')
          ..write('name: $name, ')
          ..write('institutionId: $institutionId, ')
          ..write('accountMask: $accountMask, ')
          ..write('accountType: $accountType, ')
          ..write('mapping: $mapping, ')
          ..write('dateColumn: $dateColumn, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $StatementImportsTable extends StatementImports
    with TableInfo<$StatementImportsTable, StatementImportRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StatementImportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _formatIdMeta = const VerificationMeta(
    'formatId',
  );
  @override
  late final GeneratedColumn<int> formatId = GeneratedColumn<int>(
    'format_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileKindMeta = const VerificationMeta(
    'fileKind',
  );
  @override
  late final GeneratedColumn<String> fileKind = GeneratedColumn<String>(
    'file_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _periodFromMeta = const VerificationMeta(
    'periodFrom',
  );
  @override
  late final GeneratedColumn<String> periodFrom = GeneratedColumn<String>(
    'period_from',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _periodToMeta = const VerificationMeta(
    'periodTo',
  );
  @override
  late final GeneratedColumn<String> periodTo = GeneratedColumn<String>(
    'period_to',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _rowsMeta = const VerificationMeta('rows');
  @override
  late final GeneratedColumn<int> rows = GeneratedColumn<int>(
    'rows',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modeMeta = const VerificationMeta('mode');
  @override
  late final GeneratedColumn<String> mode = GeneratedColumn<String>(
    'mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checksMeta = const VerificationMeta('checks');
  @override
  late final GeneratedColumn<String> checks = GeneratedColumn<String>(
    'checks',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _openingMinorMeta = const VerificationMeta(
    'openingMinor',
  );
  @override
  late final GeneratedColumn<int> openingMinor = GeneratedColumn<int>(
    'opening_minor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _closingMinorMeta = const VerificationMeta(
    'closingMinor',
  );
  @override
  late final GeneratedColumn<int> closingMinor = GeneratedColumn<int>(
    'closing_minor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _failuresMeta = const VerificationMeta(
    'failures',
  );
  @override
  late final GeneratedColumn<int> failures = GeneratedColumn<int>(
    'failures',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cursorMeta = const VerificationMeta('cursor');
  @override
  late final GeneratedColumn<int> cursor = GeneratedColumn<int>(
    'cursor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _countsMeta = const VerificationMeta('counts');
  @override
  late final GeneratedColumn<String> counts = GeneratedColumn<String>(
    'counts',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedAtMeta = const VerificationMeta(
    'finishedAt',
  );
  @override
  late final GeneratedColumn<int> finishedAt = GeneratedColumn<int>(
    'finished_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _undoneAtMeta = const VerificationMeta(
    'undoneAt',
  );
  @override
  late final GeneratedColumn<int> undoneAt = GeneratedColumn<int>(
    'undone_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    formatId,
    accountId,
    fileKind,
    periodFrom,
    periodTo,
    rows,
    mode,
    checks,
    openingMinor,
    closingMinor,
    state,
    failures,
    cursor,
    counts,
    createdAt,
    finishedAt,
    undoneAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'statement_imports';
  @override
  VerificationContext validateIntegrity(
    Insertable<StatementImportRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('format_id')) {
      context.handle(
        _formatIdMeta,
        formatId.isAcceptableOrUnknown(data['format_id']!, _formatIdMeta),
      );
    } else if (isInserting) {
      context.missing(_formatIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('file_kind')) {
      context.handle(
        _fileKindMeta,
        fileKind.isAcceptableOrUnknown(data['file_kind']!, _fileKindMeta),
      );
    } else if (isInserting) {
      context.missing(_fileKindMeta);
    }
    if (data.containsKey('period_from')) {
      context.handle(
        _periodFromMeta,
        periodFrom.isAcceptableOrUnknown(data['period_from']!, _periodFromMeta),
      );
    }
    if (data.containsKey('period_to')) {
      context.handle(
        _periodToMeta,
        periodTo.isAcceptableOrUnknown(data['period_to']!, _periodToMeta),
      );
    }
    if (data.containsKey('rows')) {
      context.handle(
        _rowsMeta,
        rows.isAcceptableOrUnknown(data['rows']!, _rowsMeta),
      );
    } else if (isInserting) {
      context.missing(_rowsMeta);
    }
    if (data.containsKey('mode')) {
      context.handle(
        _modeMeta,
        mode.isAcceptableOrUnknown(data['mode']!, _modeMeta),
      );
    } else if (isInserting) {
      context.missing(_modeMeta);
    }
    if (data.containsKey('checks')) {
      context.handle(
        _checksMeta,
        checks.isAcceptableOrUnknown(data['checks']!, _checksMeta),
      );
    } else if (isInserting) {
      context.missing(_checksMeta);
    }
    if (data.containsKey('opening_minor')) {
      context.handle(
        _openingMinorMeta,
        openingMinor.isAcceptableOrUnknown(
          data['opening_minor']!,
          _openingMinorMeta,
        ),
      );
    }
    if (data.containsKey('closing_minor')) {
      context.handle(
        _closingMinorMeta,
        closingMinor.isAcceptableOrUnknown(
          data['closing_minor']!,
          _closingMinorMeta,
        ),
      );
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('failures')) {
      context.handle(
        _failuresMeta,
        failures.isAcceptableOrUnknown(data['failures']!, _failuresMeta),
      );
    }
    if (data.containsKey('cursor')) {
      context.handle(
        _cursorMeta,
        cursor.isAcceptableOrUnknown(data['cursor']!, _cursorMeta),
      );
    }
    if (data.containsKey('counts')) {
      context.handle(
        _countsMeta,
        counts.isAcceptableOrUnknown(data['counts']!, _countsMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('finished_at')) {
      context.handle(
        _finishedAtMeta,
        finishedAt.isAcceptableOrUnknown(data['finished_at']!, _finishedAtMeta),
      );
    }
    if (data.containsKey('undone_at')) {
      context.handle(
        _undoneAtMeta,
        undoneAt.isAcceptableOrUnknown(data['undone_at']!, _undoneAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StatementImportRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StatementImportRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      formatId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}format_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      fileKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_kind'],
      )!,
      periodFrom: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}period_from'],
      ),
      periodTo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}period_to'],
      ),
      rows: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}rows'],
      )!,
      mode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mode'],
      )!,
      checks: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}checks'],
      )!,
      openingMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}opening_minor'],
      ),
      closingMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}closing_minor'],
      ),
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      failures: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}failures'],
      )!,
      cursor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cursor'],
      )!,
      counts: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}counts'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      finishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}finished_at'],
      ),
      undoneAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}undone_at'],
      ),
    );
  }

  @override
  $StatementImportsTable createAlias(String alias) {
    return $StatementImportsTable(attachedDatabase, alias);
  }
}

class StatementImportRow extends DataClass
    implements Insertable<StatementImportRow> {
  final int id;
  final int formatId;
  final String accountId;

  /// `csv`, `xlsx`, `xls`, `html` (the kind sniffed).
  final String fileKind;

  /// The statement's first and last day, `YYYY-MM-DD`.
  final String? periodFrom;
  final String? periodTo;
  final int rows;

  /// `checked` or `matchOnly` (plan D3).
  final String mode;

  /// The checks' result (JSON object, counts only: never a cell).
  final String checks;
  final int? openingMinor;
  final int? closingMinor;

  /// `staged`, `deciding`, `done`, `undoing`, `undone`, or `failed` (its
  /// decide kept failing on an unexpected error: it holds no lane, Undo
  /// still works; F4e review I2).
  final String state;

  /// How many decide runs in a row failed on an unexpected error.
  final int failures;

  /// The next position the job decides (import or undo).
  final int cursor;

  /// The result's counts (JSON object), when done.
  final String? counts;
  final int createdAt;
  final int? finishedAt;
  final int? undoneAt;
  const StatementImportRow({
    required this.id,
    required this.formatId,
    required this.accountId,
    required this.fileKind,
    this.periodFrom,
    this.periodTo,
    required this.rows,
    required this.mode,
    required this.checks,
    this.openingMinor,
    this.closingMinor,
    required this.state,
    required this.failures,
    required this.cursor,
    this.counts,
    required this.createdAt,
    this.finishedAt,
    this.undoneAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['format_id'] = Variable<int>(formatId);
    map['account_id'] = Variable<String>(accountId);
    map['file_kind'] = Variable<String>(fileKind);
    if (!nullToAbsent || periodFrom != null) {
      map['period_from'] = Variable<String>(periodFrom);
    }
    if (!nullToAbsent || periodTo != null) {
      map['period_to'] = Variable<String>(periodTo);
    }
    map['rows'] = Variable<int>(rows);
    map['mode'] = Variable<String>(mode);
    map['checks'] = Variable<String>(checks);
    if (!nullToAbsent || openingMinor != null) {
      map['opening_minor'] = Variable<int>(openingMinor);
    }
    if (!nullToAbsent || closingMinor != null) {
      map['closing_minor'] = Variable<int>(closingMinor);
    }
    map['state'] = Variable<String>(state);
    map['failures'] = Variable<int>(failures);
    map['cursor'] = Variable<int>(cursor);
    if (!nullToAbsent || counts != null) {
      map['counts'] = Variable<String>(counts);
    }
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || finishedAt != null) {
      map['finished_at'] = Variable<int>(finishedAt);
    }
    if (!nullToAbsent || undoneAt != null) {
      map['undone_at'] = Variable<int>(undoneAt);
    }
    return map;
  }

  StatementImportsCompanion toCompanion(bool nullToAbsent) {
    return StatementImportsCompanion(
      id: Value(id),
      formatId: Value(formatId),
      accountId: Value(accountId),
      fileKind: Value(fileKind),
      periodFrom: periodFrom == null && nullToAbsent
          ? const Value.absent()
          : Value(periodFrom),
      periodTo: periodTo == null && nullToAbsent
          ? const Value.absent()
          : Value(periodTo),
      rows: Value(rows),
      mode: Value(mode),
      checks: Value(checks),
      openingMinor: openingMinor == null && nullToAbsent
          ? const Value.absent()
          : Value(openingMinor),
      closingMinor: closingMinor == null && nullToAbsent
          ? const Value.absent()
          : Value(closingMinor),
      state: Value(state),
      failures: Value(failures),
      cursor: Value(cursor),
      counts: counts == null && nullToAbsent
          ? const Value.absent()
          : Value(counts),
      createdAt: Value(createdAt),
      finishedAt: finishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(finishedAt),
      undoneAt: undoneAt == null && nullToAbsent
          ? const Value.absent()
          : Value(undoneAt),
    );
  }

  factory StatementImportRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StatementImportRow(
      id: serializer.fromJson<int>(json['id']),
      formatId: serializer.fromJson<int>(json['formatId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      fileKind: serializer.fromJson<String>(json['fileKind']),
      periodFrom: serializer.fromJson<String?>(json['periodFrom']),
      periodTo: serializer.fromJson<String?>(json['periodTo']),
      rows: serializer.fromJson<int>(json['rows']),
      mode: serializer.fromJson<String>(json['mode']),
      checks: serializer.fromJson<String>(json['checks']),
      openingMinor: serializer.fromJson<int?>(json['openingMinor']),
      closingMinor: serializer.fromJson<int?>(json['closingMinor']),
      state: serializer.fromJson<String>(json['state']),
      failures: serializer.fromJson<int>(json['failures']),
      cursor: serializer.fromJson<int>(json['cursor']),
      counts: serializer.fromJson<String?>(json['counts']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      finishedAt: serializer.fromJson<int?>(json['finishedAt']),
      undoneAt: serializer.fromJson<int?>(json['undoneAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'formatId': serializer.toJson<int>(formatId),
      'accountId': serializer.toJson<String>(accountId),
      'fileKind': serializer.toJson<String>(fileKind),
      'periodFrom': serializer.toJson<String?>(periodFrom),
      'periodTo': serializer.toJson<String?>(periodTo),
      'rows': serializer.toJson<int>(rows),
      'mode': serializer.toJson<String>(mode),
      'checks': serializer.toJson<String>(checks),
      'openingMinor': serializer.toJson<int?>(openingMinor),
      'closingMinor': serializer.toJson<int?>(closingMinor),
      'state': serializer.toJson<String>(state),
      'failures': serializer.toJson<int>(failures),
      'cursor': serializer.toJson<int>(cursor),
      'counts': serializer.toJson<String?>(counts),
      'createdAt': serializer.toJson<int>(createdAt),
      'finishedAt': serializer.toJson<int?>(finishedAt),
      'undoneAt': serializer.toJson<int?>(undoneAt),
    };
  }

  StatementImportRow copyWith({
    int? id,
    int? formatId,
    String? accountId,
    String? fileKind,
    Value<String?> periodFrom = const Value.absent(),
    Value<String?> periodTo = const Value.absent(),
    int? rows,
    String? mode,
    String? checks,
    Value<int?> openingMinor = const Value.absent(),
    Value<int?> closingMinor = const Value.absent(),
    String? state,
    int? failures,
    int? cursor,
    Value<String?> counts = const Value.absent(),
    int? createdAt,
    Value<int?> finishedAt = const Value.absent(),
    Value<int?> undoneAt = const Value.absent(),
  }) => StatementImportRow(
    id: id ?? this.id,
    formatId: formatId ?? this.formatId,
    accountId: accountId ?? this.accountId,
    fileKind: fileKind ?? this.fileKind,
    periodFrom: periodFrom.present ? periodFrom.value : this.periodFrom,
    periodTo: periodTo.present ? periodTo.value : this.periodTo,
    rows: rows ?? this.rows,
    mode: mode ?? this.mode,
    checks: checks ?? this.checks,
    openingMinor: openingMinor.present ? openingMinor.value : this.openingMinor,
    closingMinor: closingMinor.present ? closingMinor.value : this.closingMinor,
    state: state ?? this.state,
    failures: failures ?? this.failures,
    cursor: cursor ?? this.cursor,
    counts: counts.present ? counts.value : this.counts,
    createdAt: createdAt ?? this.createdAt,
    finishedAt: finishedAt.present ? finishedAt.value : this.finishedAt,
    undoneAt: undoneAt.present ? undoneAt.value : this.undoneAt,
  );
  StatementImportRow copyWithCompanion(StatementImportsCompanion data) {
    return StatementImportRow(
      id: data.id.present ? data.id.value : this.id,
      formatId: data.formatId.present ? data.formatId.value : this.formatId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      fileKind: data.fileKind.present ? data.fileKind.value : this.fileKind,
      periodFrom: data.periodFrom.present
          ? data.periodFrom.value
          : this.periodFrom,
      periodTo: data.periodTo.present ? data.periodTo.value : this.periodTo,
      rows: data.rows.present ? data.rows.value : this.rows,
      mode: data.mode.present ? data.mode.value : this.mode,
      checks: data.checks.present ? data.checks.value : this.checks,
      openingMinor: data.openingMinor.present
          ? data.openingMinor.value
          : this.openingMinor,
      closingMinor: data.closingMinor.present
          ? data.closingMinor.value
          : this.closingMinor,
      state: data.state.present ? data.state.value : this.state,
      failures: data.failures.present ? data.failures.value : this.failures,
      cursor: data.cursor.present ? data.cursor.value : this.cursor,
      counts: data.counts.present ? data.counts.value : this.counts,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      finishedAt: data.finishedAt.present
          ? data.finishedAt.value
          : this.finishedAt,
      undoneAt: data.undoneAt.present ? data.undoneAt.value : this.undoneAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StatementImportRow(')
          ..write('id: $id, ')
          ..write('formatId: $formatId, ')
          ..write('accountId: $accountId, ')
          ..write('fileKind: $fileKind, ')
          ..write('periodFrom: $periodFrom, ')
          ..write('periodTo: $periodTo, ')
          ..write('rows: $rows, ')
          ..write('mode: $mode, ')
          ..write('checks: $checks, ')
          ..write('openingMinor: $openingMinor, ')
          ..write('closingMinor: $closingMinor, ')
          ..write('state: $state, ')
          ..write('failures: $failures, ')
          ..write('cursor: $cursor, ')
          ..write('counts: $counts, ')
          ..write('createdAt: $createdAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('undoneAt: $undoneAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    formatId,
    accountId,
    fileKind,
    periodFrom,
    periodTo,
    rows,
    mode,
    checks,
    openingMinor,
    closingMinor,
    state,
    failures,
    cursor,
    counts,
    createdAt,
    finishedAt,
    undoneAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StatementImportRow &&
          other.id == this.id &&
          other.formatId == this.formatId &&
          other.accountId == this.accountId &&
          other.fileKind == this.fileKind &&
          other.periodFrom == this.periodFrom &&
          other.periodTo == this.periodTo &&
          other.rows == this.rows &&
          other.mode == this.mode &&
          other.checks == this.checks &&
          other.openingMinor == this.openingMinor &&
          other.closingMinor == this.closingMinor &&
          other.state == this.state &&
          other.failures == this.failures &&
          other.cursor == this.cursor &&
          other.counts == this.counts &&
          other.createdAt == this.createdAt &&
          other.finishedAt == this.finishedAt &&
          other.undoneAt == this.undoneAt);
}

class StatementImportsCompanion extends UpdateCompanion<StatementImportRow> {
  final Value<int> id;
  final Value<int> formatId;
  final Value<String> accountId;
  final Value<String> fileKind;
  final Value<String?> periodFrom;
  final Value<String?> periodTo;
  final Value<int> rows;
  final Value<String> mode;
  final Value<String> checks;
  final Value<int?> openingMinor;
  final Value<int?> closingMinor;
  final Value<String> state;
  final Value<int> failures;
  final Value<int> cursor;
  final Value<String?> counts;
  final Value<int> createdAt;
  final Value<int?> finishedAt;
  final Value<int?> undoneAt;
  const StatementImportsCompanion({
    this.id = const Value.absent(),
    this.formatId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.fileKind = const Value.absent(),
    this.periodFrom = const Value.absent(),
    this.periodTo = const Value.absent(),
    this.rows = const Value.absent(),
    this.mode = const Value.absent(),
    this.checks = const Value.absent(),
    this.openingMinor = const Value.absent(),
    this.closingMinor = const Value.absent(),
    this.state = const Value.absent(),
    this.failures = const Value.absent(),
    this.cursor = const Value.absent(),
    this.counts = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.finishedAt = const Value.absent(),
    this.undoneAt = const Value.absent(),
  });
  StatementImportsCompanion.insert({
    this.id = const Value.absent(),
    required int formatId,
    required String accountId,
    required String fileKind,
    this.periodFrom = const Value.absent(),
    this.periodTo = const Value.absent(),
    required int rows,
    required String mode,
    required String checks,
    this.openingMinor = const Value.absent(),
    this.closingMinor = const Value.absent(),
    required String state,
    this.failures = const Value.absent(),
    this.cursor = const Value.absent(),
    this.counts = const Value.absent(),
    required int createdAt,
    this.finishedAt = const Value.absent(),
    this.undoneAt = const Value.absent(),
  }) : formatId = Value(formatId),
       accountId = Value(accountId),
       fileKind = Value(fileKind),
       rows = Value(rows),
       mode = Value(mode),
       checks = Value(checks),
       state = Value(state),
       createdAt = Value(createdAt);
  static Insertable<StatementImportRow> custom({
    Expression<int>? id,
    Expression<int>? formatId,
    Expression<String>? accountId,
    Expression<String>? fileKind,
    Expression<String>? periodFrom,
    Expression<String>? periodTo,
    Expression<int>? rows,
    Expression<String>? mode,
    Expression<String>? checks,
    Expression<int>? openingMinor,
    Expression<int>? closingMinor,
    Expression<String>? state,
    Expression<int>? failures,
    Expression<int>? cursor,
    Expression<String>? counts,
    Expression<int>? createdAt,
    Expression<int>? finishedAt,
    Expression<int>? undoneAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (formatId != null) 'format_id': formatId,
      if (accountId != null) 'account_id': accountId,
      if (fileKind != null) 'file_kind': fileKind,
      if (periodFrom != null) 'period_from': periodFrom,
      if (periodTo != null) 'period_to': periodTo,
      if (rows != null) 'rows': rows,
      if (mode != null) 'mode': mode,
      if (checks != null) 'checks': checks,
      if (openingMinor != null) 'opening_minor': openingMinor,
      if (closingMinor != null) 'closing_minor': closingMinor,
      if (state != null) 'state': state,
      if (failures != null) 'failures': failures,
      if (cursor != null) 'cursor': cursor,
      if (counts != null) 'counts': counts,
      if (createdAt != null) 'created_at': createdAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      if (undoneAt != null) 'undone_at': undoneAt,
    });
  }

  StatementImportsCompanion copyWith({
    Value<int>? id,
    Value<int>? formatId,
    Value<String>? accountId,
    Value<String>? fileKind,
    Value<String?>? periodFrom,
    Value<String?>? periodTo,
    Value<int>? rows,
    Value<String>? mode,
    Value<String>? checks,
    Value<int?>? openingMinor,
    Value<int?>? closingMinor,
    Value<String>? state,
    Value<int>? failures,
    Value<int>? cursor,
    Value<String?>? counts,
    Value<int>? createdAt,
    Value<int?>? finishedAt,
    Value<int?>? undoneAt,
  }) {
    return StatementImportsCompanion(
      id: id ?? this.id,
      formatId: formatId ?? this.formatId,
      accountId: accountId ?? this.accountId,
      fileKind: fileKind ?? this.fileKind,
      periodFrom: periodFrom ?? this.periodFrom,
      periodTo: periodTo ?? this.periodTo,
      rows: rows ?? this.rows,
      mode: mode ?? this.mode,
      checks: checks ?? this.checks,
      openingMinor: openingMinor ?? this.openingMinor,
      closingMinor: closingMinor ?? this.closingMinor,
      state: state ?? this.state,
      failures: failures ?? this.failures,
      cursor: cursor ?? this.cursor,
      counts: counts ?? this.counts,
      createdAt: createdAt ?? this.createdAt,
      finishedAt: finishedAt ?? this.finishedAt,
      undoneAt: undoneAt ?? this.undoneAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (formatId.present) {
      map['format_id'] = Variable<int>(formatId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (fileKind.present) {
      map['file_kind'] = Variable<String>(fileKind.value);
    }
    if (periodFrom.present) {
      map['period_from'] = Variable<String>(periodFrom.value);
    }
    if (periodTo.present) {
      map['period_to'] = Variable<String>(periodTo.value);
    }
    if (rows.present) {
      map['rows'] = Variable<int>(rows.value);
    }
    if (mode.present) {
      map['mode'] = Variable<String>(mode.value);
    }
    if (checks.present) {
      map['checks'] = Variable<String>(checks.value);
    }
    if (openingMinor.present) {
      map['opening_minor'] = Variable<int>(openingMinor.value);
    }
    if (closingMinor.present) {
      map['closing_minor'] = Variable<int>(closingMinor.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (failures.present) {
      map['failures'] = Variable<int>(failures.value);
    }
    if (cursor.present) {
      map['cursor'] = Variable<int>(cursor.value);
    }
    if (counts.present) {
      map['counts'] = Variable<String>(counts.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (finishedAt.present) {
      map['finished_at'] = Variable<int>(finishedAt.value);
    }
    if (undoneAt.present) {
      map['undone_at'] = Variable<int>(undoneAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StatementImportsCompanion(')
          ..write('id: $id, ')
          ..write('formatId: $formatId, ')
          ..write('accountId: $accountId, ')
          ..write('fileKind: $fileKind, ')
          ..write('periodFrom: $periodFrom, ')
          ..write('periodTo: $periodTo, ')
          ..write('rows: $rows, ')
          ..write('mode: $mode, ')
          ..write('checks: $checks, ')
          ..write('openingMinor: $openingMinor, ')
          ..write('closingMinor: $closingMinor, ')
          ..write('state: $state, ')
          ..write('failures: $failures, ')
          ..write('cursor: $cursor, ')
          ..write('counts: $counts, ')
          ..write('createdAt: $createdAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('undoneAt: $undoneAt')
          ..write(')'))
        .toString();
  }
}

class $StatementRowsTable extends StatementRows
    with TableInfo<$StatementRowsTable, StatementRowRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StatementRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dayMeta = const VerificationMeta('day');
  @override
  late final GeneratedColumn<String> day = GeneratedColumn<String>(
    'day',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _amountMinorMeta = const VerificationMeta(
    'amountMinor',
  );
  @override
  late final GeneratedColumn<int> amountMinor = GeneratedColumn<int>(
    'amount_minor',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _balanceMinorMeta = const VerificationMeta(
    'balanceMinor',
  );
  @override
  late final GeneratedColumn<int> balanceMinor = GeneratedColumn<int>(
    'balance_minor',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _valueDayMeta = const VerificationMeta(
    'valueDay',
  );
  @override
  late final GeneratedColumn<String> valueDay = GeneratedColumn<String>(
    'value_day',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _narrationMeta = const VerificationMeta(
    'narration',
  );
  @override
  late final GeneratedColumn<String> narration = GeneratedColumn<String>(
    'narration',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _referenceMeta = const VerificationMeta(
    'reference',
  );
  @override
  late final GeneratedColumn<String> reference = GeneratedColumn<String>(
    'reference',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    messageId,
    accountId,
    day,
    amountMinor,
    direction,
    balanceMinor,
    valueDay,
    narration,
    reference,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'statement_rows';
  @override
  VerificationContext validateIntegrity(
    Insertable<StatementRowRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('day')) {
      context.handle(
        _dayMeta,
        day.isAcceptableOrUnknown(data['day']!, _dayMeta),
      );
    } else if (isInserting) {
      context.missing(_dayMeta);
    }
    if (data.containsKey('amount_minor')) {
      context.handle(
        _amountMinorMeta,
        amountMinor.isAcceptableOrUnknown(
          data['amount_minor']!,
          _amountMinorMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_amountMinorMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    } else if (isInserting) {
      context.missing(_directionMeta);
    }
    if (data.containsKey('balance_minor')) {
      context.handle(
        _balanceMinorMeta,
        balanceMinor.isAcceptableOrUnknown(
          data['balance_minor']!,
          _balanceMinorMeta,
        ),
      );
    }
    if (data.containsKey('value_day')) {
      context.handle(
        _valueDayMeta,
        valueDay.isAcceptableOrUnknown(data['value_day']!, _valueDayMeta),
      );
    }
    if (data.containsKey('narration')) {
      context.handle(
        _narrationMeta,
        narration.isAcceptableOrUnknown(data['narration']!, _narrationMeta),
      );
    } else if (isInserting) {
      context.missing(_narrationMeta);
    }
    if (data.containsKey('reference')) {
      context.handle(
        _referenceMeta,
        reference.isAcceptableOrUnknown(data['reference']!, _referenceMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId};
  @override
  StatementRowRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StatementRowRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      day: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}day'],
      )!,
      amountMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}amount_minor'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      balanceMinor: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}balance_minor'],
      ),
      valueDay: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value_day'],
      ),
      narration: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}narration'],
      )!,
      reference: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference'],
      ),
    );
  }

  @override
  $StatementRowsTable createAlias(String alias) {
    return $StatementRowsTable(attachedDatabase, alias);
  }
}

class StatementRowRow extends DataClass implements Insertable<StatementRowRow> {
  final String messageId;
  final String accountId;

  /// The transaction date, `YYYY-MM-DD`.
  final String day;
  final int amountMinor;

  /// `Direction.name`.
  final String direction;
  final int? balanceMinor;
  final String? valueDay;
  final String narration;
  final String? reference;
  const StatementRowRow({
    required this.messageId,
    required this.accountId,
    required this.day,
    required this.amountMinor,
    required this.direction,
    this.balanceMinor,
    this.valueDay,
    required this.narration,
    this.reference,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['account_id'] = Variable<String>(accountId);
    map['day'] = Variable<String>(day);
    map['amount_minor'] = Variable<int>(amountMinor);
    map['direction'] = Variable<String>(direction);
    if (!nullToAbsent || balanceMinor != null) {
      map['balance_minor'] = Variable<int>(balanceMinor);
    }
    if (!nullToAbsent || valueDay != null) {
      map['value_day'] = Variable<String>(valueDay);
    }
    map['narration'] = Variable<String>(narration);
    if (!nullToAbsent || reference != null) {
      map['reference'] = Variable<String>(reference);
    }
    return map;
  }

  StatementRowsCompanion toCompanion(bool nullToAbsent) {
    return StatementRowsCompanion(
      messageId: Value(messageId),
      accountId: Value(accountId),
      day: Value(day),
      amountMinor: Value(amountMinor),
      direction: Value(direction),
      balanceMinor: balanceMinor == null && nullToAbsent
          ? const Value.absent()
          : Value(balanceMinor),
      valueDay: valueDay == null && nullToAbsent
          ? const Value.absent()
          : Value(valueDay),
      narration: Value(narration),
      reference: reference == null && nullToAbsent
          ? const Value.absent()
          : Value(reference),
    );
  }

  factory StatementRowRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StatementRowRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      day: serializer.fromJson<String>(json['day']),
      amountMinor: serializer.fromJson<int>(json['amountMinor']),
      direction: serializer.fromJson<String>(json['direction']),
      balanceMinor: serializer.fromJson<int?>(json['balanceMinor']),
      valueDay: serializer.fromJson<String?>(json['valueDay']),
      narration: serializer.fromJson<String>(json['narration']),
      reference: serializer.fromJson<String?>(json['reference']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'accountId': serializer.toJson<String>(accountId),
      'day': serializer.toJson<String>(day),
      'amountMinor': serializer.toJson<int>(amountMinor),
      'direction': serializer.toJson<String>(direction),
      'balanceMinor': serializer.toJson<int?>(balanceMinor),
      'valueDay': serializer.toJson<String?>(valueDay),
      'narration': serializer.toJson<String>(narration),
      'reference': serializer.toJson<String?>(reference),
    };
  }

  StatementRowRow copyWith({
    String? messageId,
    String? accountId,
    String? day,
    int? amountMinor,
    String? direction,
    Value<int?> balanceMinor = const Value.absent(),
    Value<String?> valueDay = const Value.absent(),
    String? narration,
    Value<String?> reference = const Value.absent(),
  }) => StatementRowRow(
    messageId: messageId ?? this.messageId,
    accountId: accountId ?? this.accountId,
    day: day ?? this.day,
    amountMinor: amountMinor ?? this.amountMinor,
    direction: direction ?? this.direction,
    balanceMinor: balanceMinor.present ? balanceMinor.value : this.balanceMinor,
    valueDay: valueDay.present ? valueDay.value : this.valueDay,
    narration: narration ?? this.narration,
    reference: reference.present ? reference.value : this.reference,
  );
  StatementRowRow copyWithCompanion(StatementRowsCompanion data) {
    return StatementRowRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      day: data.day.present ? data.day.value : this.day,
      amountMinor: data.amountMinor.present
          ? data.amountMinor.value
          : this.amountMinor,
      direction: data.direction.present ? data.direction.value : this.direction,
      balanceMinor: data.balanceMinor.present
          ? data.balanceMinor.value
          : this.balanceMinor,
      valueDay: data.valueDay.present ? data.valueDay.value : this.valueDay,
      narration: data.narration.present ? data.narration.value : this.narration,
      reference: data.reference.present ? data.reference.value : this.reference,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StatementRowRow(')
          ..write('messageId: $messageId, ')
          ..write('accountId: $accountId, ')
          ..write('day: $day, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('direction: $direction, ')
          ..write('balanceMinor: $balanceMinor, ')
          ..write('valueDay: $valueDay, ')
          ..write('narration: $narration, ')
          ..write('reference: $reference')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    accountId,
    day,
    amountMinor,
    direction,
    balanceMinor,
    valueDay,
    narration,
    reference,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StatementRowRow &&
          other.messageId == this.messageId &&
          other.accountId == this.accountId &&
          other.day == this.day &&
          other.amountMinor == this.amountMinor &&
          other.direction == this.direction &&
          other.balanceMinor == this.balanceMinor &&
          other.valueDay == this.valueDay &&
          other.narration == this.narration &&
          other.reference == this.reference);
}

class StatementRowsCompanion extends UpdateCompanion<StatementRowRow> {
  final Value<String> messageId;
  final Value<String> accountId;
  final Value<String> day;
  final Value<int> amountMinor;
  final Value<String> direction;
  final Value<int?> balanceMinor;
  final Value<String?> valueDay;
  final Value<String> narration;
  final Value<String?> reference;
  final Value<int> rowid;
  const StatementRowsCompanion({
    this.messageId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.day = const Value.absent(),
    this.amountMinor = const Value.absent(),
    this.direction = const Value.absent(),
    this.balanceMinor = const Value.absent(),
    this.valueDay = const Value.absent(),
    this.narration = const Value.absent(),
    this.reference = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StatementRowsCompanion.insert({
    required String messageId,
    required String accountId,
    required String day,
    required int amountMinor,
    required String direction,
    this.balanceMinor = const Value.absent(),
    this.valueDay = const Value.absent(),
    required String narration,
    this.reference = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       accountId = Value(accountId),
       day = Value(day),
       amountMinor = Value(amountMinor),
       direction = Value(direction),
       narration = Value(narration);
  static Insertable<StatementRowRow> custom({
    Expression<String>? messageId,
    Expression<String>? accountId,
    Expression<String>? day,
    Expression<int>? amountMinor,
    Expression<String>? direction,
    Expression<int>? balanceMinor,
    Expression<String>? valueDay,
    Expression<String>? narration,
    Expression<String>? reference,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (accountId != null) 'account_id': accountId,
      if (day != null) 'day': day,
      if (amountMinor != null) 'amount_minor': amountMinor,
      if (direction != null) 'direction': direction,
      if (balanceMinor != null) 'balance_minor': balanceMinor,
      if (valueDay != null) 'value_day': valueDay,
      if (narration != null) 'narration': narration,
      if (reference != null) 'reference': reference,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StatementRowsCompanion copyWith({
    Value<String>? messageId,
    Value<String>? accountId,
    Value<String>? day,
    Value<int>? amountMinor,
    Value<String>? direction,
    Value<int?>? balanceMinor,
    Value<String?>? valueDay,
    Value<String>? narration,
    Value<String?>? reference,
    Value<int>? rowid,
  }) {
    return StatementRowsCompanion(
      messageId: messageId ?? this.messageId,
      accountId: accountId ?? this.accountId,
      day: day ?? this.day,
      amountMinor: amountMinor ?? this.amountMinor,
      direction: direction ?? this.direction,
      balanceMinor: balanceMinor ?? this.balanceMinor,
      valueDay: valueDay ?? this.valueDay,
      narration: narration ?? this.narration,
      reference: reference ?? this.reference,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (day.present) {
      map['day'] = Variable<String>(day.value);
    }
    if (amountMinor.present) {
      map['amount_minor'] = Variable<int>(amountMinor.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (balanceMinor.present) {
      map['balance_minor'] = Variable<int>(balanceMinor.value);
    }
    if (valueDay.present) {
      map['value_day'] = Variable<String>(valueDay.value);
    }
    if (narration.present) {
      map['narration'] = Variable<String>(narration.value);
    }
    if (reference.present) {
      map['reference'] = Variable<String>(reference.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StatementRowsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('accountId: $accountId, ')
          ..write('day: $day, ')
          ..write('amountMinor: $amountMinor, ')
          ..write('direction: $direction, ')
          ..write('balanceMinor: $balanceMinor, ')
          ..write('valueDay: $valueDay, ')
          ..write('narration: $narration, ')
          ..write('reference: $reference, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StatementRowImportsTable extends StatementRowImports
    with TableInfo<$StatementRowImportsTable, StatementRowImportRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StatementRowImportsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _importIdMeta = const VerificationMeta(
    'importId',
  );
  @override
  late final GeneratedColumn<int> importId = GeneratedColumn<int>(
    'import_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _readingMeta = const VerificationMeta(
    'reading',
  );
  @override
  late final GeneratedColumn<String> reading = GeneratedColumn<String>(
    'reading',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    messageId,
    importId,
    position,
    reading,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'statement_row_imports';
  @override
  VerificationContext validateIntegrity(
    Insertable<StatementRowImportRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('import_id')) {
      context.handle(
        _importIdMeta,
        importId.isAcceptableOrUnknown(data['import_id']!, _importIdMeta),
      );
    } else if (isInserting) {
      context.missing(_importIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('reading')) {
      context.handle(
        _readingMeta,
        reading.isAcceptableOrUnknown(data['reading']!, _readingMeta),
      );
    } else if (isInserting) {
      context.missing(_readingMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId, importId};
  @override
  StatementRowImportRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StatementRowImportRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      importId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}import_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      reading: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reading'],
      )!,
    );
  }

  @override
  $StatementRowImportsTable createAlias(String alias) {
    return $StatementRowImportsTable(attachedDatabase, alias);
  }
}

class StatementRowImportRow extends DataClass
    implements Insertable<StatementRowImportRow> {
  final String messageId;
  final int importId;
  final int position;
  final String reading;
  const StatementRowImportRow({
    required this.messageId,
    required this.importId,
    required this.position,
    required this.reading,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['import_id'] = Variable<int>(importId);
    map['position'] = Variable<int>(position);
    map['reading'] = Variable<String>(reading);
    return map;
  }

  StatementRowImportsCompanion toCompanion(bool nullToAbsent) {
    return StatementRowImportsCompanion(
      messageId: Value(messageId),
      importId: Value(importId),
      position: Value(position),
      reading: Value(reading),
    );
  }

  factory StatementRowImportRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StatementRowImportRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      importId: serializer.fromJson<int>(json['importId']),
      position: serializer.fromJson<int>(json['position']),
      reading: serializer.fromJson<String>(json['reading']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'importId': serializer.toJson<int>(importId),
      'position': serializer.toJson<int>(position),
      'reading': serializer.toJson<String>(reading),
    };
  }

  StatementRowImportRow copyWith({
    String? messageId,
    int? importId,
    int? position,
    String? reading,
  }) => StatementRowImportRow(
    messageId: messageId ?? this.messageId,
    importId: importId ?? this.importId,
    position: position ?? this.position,
    reading: reading ?? this.reading,
  );
  StatementRowImportRow copyWithCompanion(StatementRowImportsCompanion data) {
    return StatementRowImportRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      importId: data.importId.present ? data.importId.value : this.importId,
      position: data.position.present ? data.position.value : this.position,
      reading: data.reading.present ? data.reading.value : this.reading,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StatementRowImportRow(')
          ..write('messageId: $messageId, ')
          ..write('importId: $importId, ')
          ..write('position: $position, ')
          ..write('reading: $reading')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(messageId, importId, position, reading);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StatementRowImportRow &&
          other.messageId == this.messageId &&
          other.importId == this.importId &&
          other.position == this.position &&
          other.reading == this.reading);
}

class StatementRowImportsCompanion
    extends UpdateCompanion<StatementRowImportRow> {
  final Value<String> messageId;
  final Value<int> importId;
  final Value<int> position;
  final Value<String> reading;
  final Value<int> rowid;
  const StatementRowImportsCompanion({
    this.messageId = const Value.absent(),
    this.importId = const Value.absent(),
    this.position = const Value.absent(),
    this.reading = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StatementRowImportsCompanion.insert({
    required String messageId,
    required int importId,
    required int position,
    required String reading,
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       importId = Value(importId),
       position = Value(position),
       reading = Value(reading);
  static Insertable<StatementRowImportRow> custom({
    Expression<String>? messageId,
    Expression<int>? importId,
    Expression<int>? position,
    Expression<String>? reading,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (importId != null) 'import_id': importId,
      if (position != null) 'position': position,
      if (reading != null) 'reading': reading,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StatementRowImportsCompanion copyWith({
    Value<String>? messageId,
    Value<int>? importId,
    Value<int>? position,
    Value<String>? reading,
    Value<int>? rowid,
  }) {
    return StatementRowImportsCompanion(
      messageId: messageId ?? this.messageId,
      importId: importId ?? this.importId,
      position: position ?? this.position,
      reading: reading ?? this.reading,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (importId.present) {
      map['import_id'] = Variable<int>(importId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (reading.present) {
      map['reading'] = Variable<String>(reading.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StatementRowImportsCompanion(')
          ..write('messageId: $messageId, ')
          ..write('importId: $importId, ')
          ..write('position: $position, ')
          ..write('reading: $reading, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AccountLinksTable extends AccountLinks
    with TableInfo<$AccountLinksTable, AccountLinkRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AccountLinksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _aliasAccountIdMeta = const VerificationMeta(
    'aliasAccountId',
  );
  @override
  late final GeneratedColumn<String> aliasAccountId = GeneratedColumn<String>(
    'alias_account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accountIdMeta = const VerificationMeta(
    'accountId',
  );
  @override
  late final GeneratedColumn<String> accountId = GeneratedColumn<String>(
    'account_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _removedAtMeta = const VerificationMeta(
    'removedAt',
  );
  @override
  late final GeneratedColumn<int> removedAt = GeneratedColumn<int>(
    'removed_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    aliasAccountId,
    accountId,
    createdAt,
    removedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'account_links';
  @override
  VerificationContext validateIntegrity(
    Insertable<AccountLinkRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('alias_account_id')) {
      context.handle(
        _aliasAccountIdMeta,
        aliasAccountId.isAcceptableOrUnknown(
          data['alias_account_id']!,
          _aliasAccountIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_aliasAccountIdMeta);
    }
    if (data.containsKey('account_id')) {
      context.handle(
        _accountIdMeta,
        accountId.isAcceptableOrUnknown(data['account_id']!, _accountIdMeta),
      );
    } else if (isInserting) {
      context.missing(_accountIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('removed_at')) {
      context.handle(
        _removedAtMeta,
        removedAt.isAcceptableOrUnknown(data['removed_at']!, _removedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {aliasAccountId, accountId};
  @override
  AccountLinkRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AccountLinkRow(
      aliasAccountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}alias_account_id'],
      )!,
      accountId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}account_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      removedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}removed_at'],
      ),
    );
  }

  @override
  $AccountLinksTable createAlias(String alias) {
    return $AccountLinksTable(attachedDatabase, alias);
  }
}

class AccountLinkRow extends DataClass implements Insertable<AccountLinkRow> {
  final String aliasAccountId;
  final String accountId;
  final int createdAt;
  final int? removedAt;
  const AccountLinkRow({
    required this.aliasAccountId,
    required this.accountId,
    required this.createdAt,
    this.removedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['alias_account_id'] = Variable<String>(aliasAccountId);
    map['account_id'] = Variable<String>(accountId);
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || removedAt != null) {
      map['removed_at'] = Variable<int>(removedAt);
    }
    return map;
  }

  AccountLinksCompanion toCompanion(bool nullToAbsent) {
    return AccountLinksCompanion(
      aliasAccountId: Value(aliasAccountId),
      accountId: Value(accountId),
      createdAt: Value(createdAt),
      removedAt: removedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(removedAt),
    );
  }

  factory AccountLinkRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AccountLinkRow(
      aliasAccountId: serializer.fromJson<String>(json['aliasAccountId']),
      accountId: serializer.fromJson<String>(json['accountId']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      removedAt: serializer.fromJson<int?>(json['removedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'aliasAccountId': serializer.toJson<String>(aliasAccountId),
      'accountId': serializer.toJson<String>(accountId),
      'createdAt': serializer.toJson<int>(createdAt),
      'removedAt': serializer.toJson<int?>(removedAt),
    };
  }

  AccountLinkRow copyWith({
    String? aliasAccountId,
    String? accountId,
    int? createdAt,
    Value<int?> removedAt = const Value.absent(),
  }) => AccountLinkRow(
    aliasAccountId: aliasAccountId ?? this.aliasAccountId,
    accountId: accountId ?? this.accountId,
    createdAt: createdAt ?? this.createdAt,
    removedAt: removedAt.present ? removedAt.value : this.removedAt,
  );
  AccountLinkRow copyWithCompanion(AccountLinksCompanion data) {
    return AccountLinkRow(
      aliasAccountId: data.aliasAccountId.present
          ? data.aliasAccountId.value
          : this.aliasAccountId,
      accountId: data.accountId.present ? data.accountId.value : this.accountId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      removedAt: data.removedAt.present ? data.removedAt.value : this.removedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AccountLinkRow(')
          ..write('aliasAccountId: $aliasAccountId, ')
          ..write('accountId: $accountId, ')
          ..write('createdAt: $createdAt, ')
          ..write('removedAt: $removedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(aliasAccountId, accountId, createdAt, removedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AccountLinkRow &&
          other.aliasAccountId == this.aliasAccountId &&
          other.accountId == this.accountId &&
          other.createdAt == this.createdAt &&
          other.removedAt == this.removedAt);
}

class AccountLinksCompanion extends UpdateCompanion<AccountLinkRow> {
  final Value<String> aliasAccountId;
  final Value<String> accountId;
  final Value<int> createdAt;
  final Value<int?> removedAt;
  final Value<int> rowid;
  const AccountLinksCompanion({
    this.aliasAccountId = const Value.absent(),
    this.accountId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.removedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AccountLinksCompanion.insert({
    required String aliasAccountId,
    required String accountId,
    required int createdAt,
    this.removedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : aliasAccountId = Value(aliasAccountId),
       accountId = Value(accountId),
       createdAt = Value(createdAt);
  static Insertable<AccountLinkRow> custom({
    Expression<String>? aliasAccountId,
    Expression<String>? accountId,
    Expression<int>? createdAt,
    Expression<int>? removedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (aliasAccountId != null) 'alias_account_id': aliasAccountId,
      if (accountId != null) 'account_id': accountId,
      if (createdAt != null) 'created_at': createdAt,
      if (removedAt != null) 'removed_at': removedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AccountLinksCompanion copyWith({
    Value<String>? aliasAccountId,
    Value<String>? accountId,
    Value<int>? createdAt,
    Value<int?>? removedAt,
    Value<int>? rowid,
  }) {
    return AccountLinksCompanion(
      aliasAccountId: aliasAccountId ?? this.aliasAccountId,
      accountId: accountId ?? this.accountId,
      createdAt: createdAt ?? this.createdAt,
      removedAt: removedAt ?? this.removedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (aliasAccountId.present) {
      map['alias_account_id'] = Variable<String>(aliasAccountId.value);
    }
    if (accountId.present) {
      map['account_id'] = Variable<String>(accountId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (removedAt.present) {
      map['removed_at'] = Variable<int>(removedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AccountLinksCompanion(')
          ..write('aliasAccountId: $aliasAccountId, ')
          ..write('accountId: $accountId, ')
          ..write('createdAt: $createdAt, ')
          ..write('removedAt: $removedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OwnMovesTable extends OwnMoves
    with TableInfo<$OwnMovesTable, OwnMoveRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OwnMovesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _debitTxnIdMeta = const VerificationMeta(
    'debitTxnId',
  );
  @override
  late final GeneratedColumn<String> debitTxnId = GeneratedColumn<String>(
    'debit_txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _creditTxnIdMeta = const VerificationMeta(
    'creditTxnId',
  );
  @override
  late final GeneratedColumn<String> creditTxnId = GeneratedColumn<String>(
    'credit_txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pairedMeta = const VerificationMeta('paired');
  @override
  late final GeneratedColumn<bool> paired = GeneratedColumn<bool>(
    'paired',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("paired" IN (0, 1))',
    ),
  );
  static const VerificationMeta _decidedAtMeta = const VerificationMeta(
    'decidedAt',
  );
  @override
  late final GeneratedColumn<int> decidedAt = GeneratedColumn<int>(
    'decided_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    debitTxnId,
    creditTxnId,
    paired,
    decidedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'own_moves';
  @override
  VerificationContext validateIntegrity(
    Insertable<OwnMoveRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('debit_txn_id')) {
      context.handle(
        _debitTxnIdMeta,
        debitTxnId.isAcceptableOrUnknown(
          data['debit_txn_id']!,
          _debitTxnIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_debitTxnIdMeta);
    }
    if (data.containsKey('credit_txn_id')) {
      context.handle(
        _creditTxnIdMeta,
        creditTxnId.isAcceptableOrUnknown(
          data['credit_txn_id']!,
          _creditTxnIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_creditTxnIdMeta);
    }
    if (data.containsKey('paired')) {
      context.handle(
        _pairedMeta,
        paired.isAcceptableOrUnknown(data['paired']!, _pairedMeta),
      );
    } else if (isInserting) {
      context.missing(_pairedMeta);
    }
    if (data.containsKey('decided_at')) {
      context.handle(
        _decidedAtMeta,
        decidedAt.isAcceptableOrUnknown(data['decided_at']!, _decidedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_decidedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {debitTxnId, creditTxnId};
  @override
  OwnMoveRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OwnMoveRow(
      debitTxnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}debit_txn_id'],
      )!,
      creditTxnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}credit_txn_id'],
      )!,
      paired: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}paired'],
      )!,
      decidedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}decided_at'],
      )!,
    );
  }

  @override
  $OwnMovesTable createAlias(String alias) {
    return $OwnMovesTable(attachedDatabase, alias);
  }
}

class OwnMoveRow extends DataClass implements Insertable<OwnMoveRow> {
  final String debitTxnId;
  final String creditTxnId;
  final bool paired;
  final int decidedAt;
  const OwnMoveRow({
    required this.debitTxnId,
    required this.creditTxnId,
    required this.paired,
    required this.decidedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['debit_txn_id'] = Variable<String>(debitTxnId);
    map['credit_txn_id'] = Variable<String>(creditTxnId);
    map['paired'] = Variable<bool>(paired);
    map['decided_at'] = Variable<int>(decidedAt);
    return map;
  }

  OwnMovesCompanion toCompanion(bool nullToAbsent) {
    return OwnMovesCompanion(
      debitTxnId: Value(debitTxnId),
      creditTxnId: Value(creditTxnId),
      paired: Value(paired),
      decidedAt: Value(decidedAt),
    );
  }

  factory OwnMoveRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OwnMoveRow(
      debitTxnId: serializer.fromJson<String>(json['debitTxnId']),
      creditTxnId: serializer.fromJson<String>(json['creditTxnId']),
      paired: serializer.fromJson<bool>(json['paired']),
      decidedAt: serializer.fromJson<int>(json['decidedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'debitTxnId': serializer.toJson<String>(debitTxnId),
      'creditTxnId': serializer.toJson<String>(creditTxnId),
      'paired': serializer.toJson<bool>(paired),
      'decidedAt': serializer.toJson<int>(decidedAt),
    };
  }

  OwnMoveRow copyWith({
    String? debitTxnId,
    String? creditTxnId,
    bool? paired,
    int? decidedAt,
  }) => OwnMoveRow(
    debitTxnId: debitTxnId ?? this.debitTxnId,
    creditTxnId: creditTxnId ?? this.creditTxnId,
    paired: paired ?? this.paired,
    decidedAt: decidedAt ?? this.decidedAt,
  );
  OwnMoveRow copyWithCompanion(OwnMovesCompanion data) {
    return OwnMoveRow(
      debitTxnId: data.debitTxnId.present
          ? data.debitTxnId.value
          : this.debitTxnId,
      creditTxnId: data.creditTxnId.present
          ? data.creditTxnId.value
          : this.creditTxnId,
      paired: data.paired.present ? data.paired.value : this.paired,
      decidedAt: data.decidedAt.present ? data.decidedAt.value : this.decidedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OwnMoveRow(')
          ..write('debitTxnId: $debitTxnId, ')
          ..write('creditTxnId: $creditTxnId, ')
          ..write('paired: $paired, ')
          ..write('decidedAt: $decidedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(debitTxnId, creditTxnId, paired, decidedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OwnMoveRow &&
          other.debitTxnId == this.debitTxnId &&
          other.creditTxnId == this.creditTxnId &&
          other.paired == this.paired &&
          other.decidedAt == this.decidedAt);
}

class OwnMovesCompanion extends UpdateCompanion<OwnMoveRow> {
  final Value<String> debitTxnId;
  final Value<String> creditTxnId;
  final Value<bool> paired;
  final Value<int> decidedAt;
  final Value<int> rowid;
  const OwnMovesCompanion({
    this.debitTxnId = const Value.absent(),
    this.creditTxnId = const Value.absent(),
    this.paired = const Value.absent(),
    this.decidedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OwnMovesCompanion.insert({
    required String debitTxnId,
    required String creditTxnId,
    required bool paired,
    required int decidedAt,
    this.rowid = const Value.absent(),
  }) : debitTxnId = Value(debitTxnId),
       creditTxnId = Value(creditTxnId),
       paired = Value(paired),
       decidedAt = Value(decidedAt);
  static Insertable<OwnMoveRow> custom({
    Expression<String>? debitTxnId,
    Expression<String>? creditTxnId,
    Expression<bool>? paired,
    Expression<int>? decidedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (debitTxnId != null) 'debit_txn_id': debitTxnId,
      if (creditTxnId != null) 'credit_txn_id': creditTxnId,
      if (paired != null) 'paired': paired,
      if (decidedAt != null) 'decided_at': decidedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OwnMovesCompanion copyWith({
    Value<String>? debitTxnId,
    Value<String>? creditTxnId,
    Value<bool>? paired,
    Value<int>? decidedAt,
    Value<int>? rowid,
  }) {
    return OwnMovesCompanion(
      debitTxnId: debitTxnId ?? this.debitTxnId,
      creditTxnId: creditTxnId ?? this.creditTxnId,
      paired: paired ?? this.paired,
      decidedAt: decidedAt ?? this.decidedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (debitTxnId.present) {
      map['debit_txn_id'] = Variable<String>(debitTxnId.value);
    }
    if (creditTxnId.present) {
      map['credit_txn_id'] = Variable<String>(creditTxnId.value);
    }
    if (paired.present) {
      map['paired'] = Variable<bool>(paired.value);
    }
    if (decidedAt.present) {
      map['decided_at'] = Variable<int>(decidedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OwnMovesCompanion(')
          ..write('debitTxnId: $debitTxnId, ')
          ..write('creditTxnId: $creditTxnId, ')
          ..write('paired: $paired, ')
          ..write('decidedAt: $decidedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PaymentNotesTable extends PaymentNotes
    with TableInfo<$PaymentNotesTable, PaymentNoteRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PaymentNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _txnIdMeta = const VerificationMeta('txnId');
  @override
  late final GeneratedColumn<String> txnId = GeneratedColumn<String>(
    'txn_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [txnId, note, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'payment_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<PaymentNoteRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('txn_id')) {
      context.handle(
        _txnIdMeta,
        txnId.isAcceptableOrUnknown(data['txn_id']!, _txnIdMeta),
      );
    } else if (isInserting) {
      context.missing(_txnIdMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    } else if (isInserting) {
      context.missing(_noteMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {txnId};
  @override
  PaymentNoteRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PaymentNoteRow(
      txnId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}txn_id'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $PaymentNotesTable createAlias(String alias) {
    return $PaymentNotesTable(attachedDatabase, alias);
  }
}

class PaymentNoteRow extends DataClass implements Insertable<PaymentNoteRow> {
  final String txnId;
  final String note;
  final int updatedAt;
  const PaymentNoteRow({
    required this.txnId,
    required this.note,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['txn_id'] = Variable<String>(txnId);
    map['note'] = Variable<String>(note);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  PaymentNotesCompanion toCompanion(bool nullToAbsent) {
    return PaymentNotesCompanion(
      txnId: Value(txnId),
      note: Value(note),
      updatedAt: Value(updatedAt),
    );
  }

  factory PaymentNoteRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PaymentNoteRow(
      txnId: serializer.fromJson<String>(json['txnId']),
      note: serializer.fromJson<String>(json['note']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'txnId': serializer.toJson<String>(txnId),
      'note': serializer.toJson<String>(note),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  PaymentNoteRow copyWith({String? txnId, String? note, int? updatedAt}) =>
      PaymentNoteRow(
        txnId: txnId ?? this.txnId,
        note: note ?? this.note,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  PaymentNoteRow copyWithCompanion(PaymentNotesCompanion data) {
    return PaymentNoteRow(
      txnId: data.txnId.present ? data.txnId.value : this.txnId,
      note: data.note.present ? data.note.value : this.note,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PaymentNoteRow(')
          ..write('txnId: $txnId, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(txnId, note, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PaymentNoteRow &&
          other.txnId == this.txnId &&
          other.note == this.note &&
          other.updatedAt == this.updatedAt);
}

class PaymentNotesCompanion extends UpdateCompanion<PaymentNoteRow> {
  final Value<String> txnId;
  final Value<String> note;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const PaymentNotesCompanion({
    this.txnId = const Value.absent(),
    this.note = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PaymentNotesCompanion.insert({
    required String txnId,
    required String note,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : txnId = Value(txnId),
       note = Value(note),
       updatedAt = Value(updatedAt);
  static Insertable<PaymentNoteRow> custom({
    Expression<String>? txnId,
    Expression<String>? note,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (txnId != null) 'txn_id': txnId,
      if (note != null) 'note': note,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PaymentNotesCompanion copyWith({
    Value<String>? txnId,
    Value<String>? note,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return PaymentNotesCompanion(
      txnId: txnId ?? this.txnId,
      note: note ?? this.note,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (txnId.present) {
      map['txn_id'] = Variable<String>(txnId.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PaymentNotesCompanion(')
          ..write('txnId: $txnId, ')
          ..write('note: $note, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$LedgerDatabase extends GeneratedDatabase {
  _$LedgerDatabase(QueryExecutor e) : super(e);
  $LedgerDatabaseManager get managers => $LedgerDatabaseManager(this);
  late final $ObservationsTable observations = $ObservationsTable(this);
  late final $AccountsTable accounts = $AccountsTable(this);
  late final $TxnsTable txns = $TxnsTable(this);
  late final $EvidenceRowsTable evidenceRows = $EvidenceRowsTable(this);
  late final $UpcomingItemsTable upcomingItems = $UpcomingItemsTable(this);
  late final $UserDecisionsTable userDecisions = $UserDecisionsTable(this);
  late final $PeopleTable people = $PeopleTable(this);
  late final $SplitsTable splits = $SplitsTable(this);
  late final $SplitSharesTable splitShares = $SplitSharesTable(this);
  late final $ManualEntriesTable manualEntries = $ManualEntriesTable(this);
  late final $CategoryChoicesTable categoryChoices = $CategoryChoicesTable(
    this,
  );
  late final $PayeeProfilesTable payeeProfiles = $PayeeProfilesTable(this);
  late final $PayeeRawKeysTable payeeRawKeys = $PayeeRawKeysTable(this);
  late final $PersonVpasTable personVpas = $PersonVpasTable(this);
  late final $PersonVpaRefusalsTable personVpaRefusals =
      $PersonVpaRefusalsTable(this);
  late final $SplitGroupsTable splitGroups = $SplitGroupsTable(this);
  late final $GroupMembersTable groupMembers = $GroupMembersTable(this);
  late final $BlobFilesTable blobFiles = $BlobFilesTable(this);
  late final $AttachmentsTable attachments = $AttachmentsTable(this);
  late final $StatementFormatsTable statementFormats = $StatementFormatsTable(
    this,
  );
  late final $StatementImportsTable statementImports = $StatementImportsTable(
    this,
  );
  late final $StatementRowsTable statementRows = $StatementRowsTable(this);
  late final $StatementRowImportsTable statementRowImports =
      $StatementRowImportsTable(this);
  late final $AccountLinksTable accountLinks = $AccountLinksTable(this);
  late final $OwnMovesTable ownMoves = $OwnMovesTable(this);
  late final $PaymentNotesTable paymentNotes = $PaymentNotesTable(this);
  late final Index observationsTxn = Index(
    'observations_txn',
    'CREATE INDEX observations_txn ON observations (txn_id)',
  );
  late final Index observationsReview = Index(
    'observations_review',
    'CREATE INDEX observations_review ON observations (amount_minor, occurred_at) WHERE decision = \'review\'',
  );
  late final Index evidenceMessage = Index(
    'evidence_message',
    'CREATE INDEX evidence_message ON evidence (message_id)',
  );
  late final Index evidenceTxn = Index(
    'evidence_txn',
    'CREATE INDEX evidence_txn ON evidence (txn_id)',
  );
  late final Index evidenceReference = Index(
    'evidence_reference',
    'CREATE INDEX evidence_reference ON evidence (reference_key)',
  );
  late final Index evidenceTime = Index(
    'evidence_time',
    'CREATE INDEX evidence_time ON evidence (occurred_at)',
  );
  late final Index peoplePhone = Index(
    'people_phone',
    'CREATE UNIQUE INDEX people_phone ON people (phone)',
  );
  late final Index splitsGroup = Index(
    'splits_group',
    'CREATE INDEX splits_group ON splits (group_id)',
  );
  late final Index splitSharesPerson = Index(
    'split_shares_person',
    'CREATE INDEX split_shares_person ON split_shares (person_id)',
  );
  late final Index personVpasPerson = Index(
    'person_vpas_person',
    'CREATE INDEX person_vpas_person ON person_vpas (person_id)',
  );
  late final Index groupMembersPerson = Index(
    'group_members_person',
    'CREATE INDEX group_members_person ON group_members (person_id)',
  );
  late final Index attachmentsBlob = Index(
    'attachments_blob',
    'CREATE INDEX attachments_blob ON attachments (blob_hash)',
  );
  late final Index statementFormatsShape = Index(
    'statement_formats_shape',
    'CREATE UNIQUE INDEX statement_formats_shape ON statement_formats (signature, institution_id, account_mask)',
  );
  late final Index statementRowsAccountDay = Index(
    'statement_rows_account_day',
    'CREATE INDEX statement_rows_account_day ON statement_rows (account_id, day)',
  );
  late final Index statementRowImportsImport = Index(
    'statement_row_imports_import',
    'CREATE INDEX statement_row_imports_import ON statement_row_imports (import_id, position)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    observations,
    accounts,
    txns,
    evidenceRows,
    upcomingItems,
    userDecisions,
    people,
    splits,
    splitShares,
    manualEntries,
    categoryChoices,
    payeeProfiles,
    payeeRawKeys,
    personVpas,
    personVpaRefusals,
    splitGroups,
    groupMembers,
    blobFiles,
    attachments,
    statementFormats,
    statementImports,
    statementRows,
    statementRowImports,
    accountLinks,
    ownMoves,
    paymentNotes,
    observationsTxn,
    observationsReview,
    evidenceMessage,
    evidenceTxn,
    evidenceReference,
    evidenceTime,
    peoplePhone,
    splitsGroup,
    splitSharesPerson,
    personVpasPerson,
    groupMembersPerson,
    attachmentsBlob,
    statementFormatsShape,
    statementRowsAccountDay,
    statementRowImportsImport,
  ];
}

typedef $$ObservationsTableCreateCompanionBuilder =
    ObservationsCompanion Function({
      required String messageId,
      required String reader,
      required String json,
      required String kind,
      required String status,
      Value<int?> occurredAt,
      Value<int?> amountMinor,
      Value<String?> reference,
      required String decision,
      Value<String?> txnId,
      Value<String?> reason,
      Value<String?> candidates,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$ObservationsTableUpdateCompanionBuilder =
    ObservationsCompanion Function({
      Value<String> messageId,
      Value<String> reader,
      Value<String> json,
      Value<String> kind,
      Value<String> status,
      Value<int?> occurredAt,
      Value<int?> amountMinor,
      Value<String?> reference,
      Value<String> decision,
      Value<String?> txnId,
      Value<String?> reason,
      Value<String?> candidates,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$ObservationsTableFilterComposer
    extends Composer<_$LedgerDatabase, $ObservationsTable> {
  $$ObservationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reader => $composableBuilder(
    column: $table.reader,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get candidates => $composableBuilder(
    column: $table.candidates,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ObservationsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $ObservationsTable> {
  $$ObservationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reader => $composableBuilder(
    column: $table.reader,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get json => $composableBuilder(
    column: $table.json,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get candidates => $composableBuilder(
    column: $table.candidates,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ObservationsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $ObservationsTable> {
  $$ObservationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get reader =>
      $composableBuilder(column: $table.reader, builder: (column) => column);

  GeneratedColumn<String> get json =>
      $composableBuilder(column: $table.json, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reference =>
      $composableBuilder(column: $table.reference, builder: (column) => column);

  GeneratedColumn<String> get decision =>
      $composableBuilder(column: $table.decision, builder: (column) => column);

  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<String> get candidates => $composableBuilder(
    column: $table.candidates,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ObservationsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $ObservationsTable,
          ObservationRow,
          $$ObservationsTableFilterComposer,
          $$ObservationsTableOrderingComposer,
          $$ObservationsTableAnnotationComposer,
          $$ObservationsTableCreateCompanionBuilder,
          $$ObservationsTableUpdateCompanionBuilder,
          (
            ObservationRow,
            BaseReferences<
              _$LedgerDatabase,
              $ObservationsTable,
              ObservationRow
            >,
          ),
          ObservationRow,
          PrefetchHooks Function()
        > {
  $$ObservationsTableTableManager(_$LedgerDatabase db, $ObservationsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ObservationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ObservationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ObservationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<String> reader = const Value.absent(),
                Value<String> json = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int?> occurredAt = const Value.absent(),
                Value<int?> amountMinor = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                Value<String> decision = const Value.absent(),
                Value<String?> txnId = const Value.absent(),
                Value<String?> reason = const Value.absent(),
                Value<String?> candidates = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ObservationsCompanion(
                messageId: messageId,
                reader: reader,
                json: json,
                kind: kind,
                status: status,
                occurredAt: occurredAt,
                amountMinor: amountMinor,
                reference: reference,
                decision: decision,
                txnId: txnId,
                reason: reason,
                candidates: candidates,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required String reader,
                required String json,
                required String kind,
                required String status,
                Value<int?> occurredAt = const Value.absent(),
                Value<int?> amountMinor = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                required String decision,
                Value<String?> txnId = const Value.absent(),
                Value<String?> reason = const Value.absent(),
                Value<String?> candidates = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ObservationsCompanion.insert(
                messageId: messageId,
                reader: reader,
                json: json,
                kind: kind,
                status: status,
                occurredAt: occurredAt,
                amountMinor: amountMinor,
                reference: reference,
                decision: decision,
                txnId: txnId,
                reason: reason,
                candidates: candidates,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ObservationsTable, ObservationRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $ObservationsTable,
                    ObservationRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ObservationsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $ObservationsTable,
      ObservationRow,
      $$ObservationsTableFilterComposer,
      $$ObservationsTableOrderingComposer,
      $$ObservationsTableAnnotationComposer,
      $$ObservationsTableCreateCompanionBuilder,
      $$ObservationsTableUpdateCompanionBuilder,
      (
        ObservationRow,
        BaseReferences<_$LedgerDatabase, $ObservationsTable, ObservationRow>,
      ),
      ObservationRow,
      PrefetchHooks Function()
    >;
typedef $$AccountsTableCreateCompanionBuilder = AccountsCompanion Function({
  required String id,
  Value<String?> institutionId,
  Value<String?> mask,
  required String type,
  Value<int> rowid,
});
typedef $$AccountsTableUpdateCompanionBuilder = AccountsCompanion Function({
  Value<String> id,
  Value<String?> institutionId,
  Value<String?> mask,
  Value<String> type,
  Value<int> rowid,
});

class $$AccountsTableFilterComposer
    extends Composer<_$LedgerDatabase, $AccountsTable> {
  $$AccountsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mask => $composableBuilder(
    column: $table.mask,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AccountsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $AccountsTable> {
  $$AccountsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mask => $composableBuilder(
    column: $table.mask,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AccountsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $AccountsTable> {
  $$AccountsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mask =>
      $composableBuilder(column: $table.mask, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);
}

class $$AccountsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $AccountsTable,
          AccountRow,
          $$AccountsTableFilterComposer,
          $$AccountsTableOrderingComposer,
          $$AccountsTableAnnotationComposer,
          $$AccountsTableCreateCompanionBuilder,
          $$AccountsTableUpdateCompanionBuilder,
          (
            AccountRow,
            BaseReferences<_$LedgerDatabase, $AccountsTable, AccountRow>,
          ),
          AccountRow,
          PrefetchHooks Function()
        > {
  $$AccountsTableTableManager(_$LedgerDatabase db, $AccountsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AccountsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AccountsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AccountsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> institutionId = const Value.absent(),
                Value<String?> mask = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AccountsCompanion(
                id: id,
                institutionId: institutionId,
                mask: mask,
                type: type,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> institutionId = const Value.absent(),
                Value<String?> mask = const Value.absent(),
                required String type,
                Value<int> rowid = const Value.absent(),
              }) => AccountsCompanion.insert(
                id: id,
                institutionId: institutionId,
                mask: mask,
                type: type,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AccountsTable, AccountRow>(table),
                  BaseReferences<_$LedgerDatabase, $AccountsTable, AccountRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AccountsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $AccountsTable,
      AccountRow,
      $$AccountsTableFilterComposer,
      $$AccountsTableOrderingComposer,
      $$AccountsTableAnnotationComposer,
      $$AccountsTableCreateCompanionBuilder,
      $$AccountsTableUpdateCompanionBuilder,
      (
        AccountRow,
        BaseReferences<_$LedgerDatabase, $AccountsTable, AccountRow>,
      ),
      AccountRow,
      PrefetchHooks Function()
    >;
typedef $$TxnsTableCreateCompanionBuilder = TxnsCompanion Function({
  Value<int> n,
  required String id,
  required int amountMinor,
  required String currency,
  required String direction,
  required int occurredAt,
  Value<String?> accountId,
  Value<String?> counterparty,
  Value<String?> reference,
  required String state,
  required bool verified,
});
typedef $$TxnsTableUpdateCompanionBuilder = TxnsCompanion Function({
  Value<int> n,
  Value<String> id,
  Value<int> amountMinor,
  Value<String> currency,
  Value<String> direction,
  Value<int> occurredAt,
  Value<String?> accountId,
  Value<String?> counterparty,
  Value<String?> reference,
  Value<String> state,
  Value<bool> verified,
});

class $$TxnsTableFilterComposer extends Composer<_$LedgerDatabase, $TxnsTable> {
  $$TxnsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get n => $composableBuilder(
    column: $table.n,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get verified => $composableBuilder(
    column: $table.verified,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TxnsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $TxnsTable> {
  $$TxnsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get n => $composableBuilder(
    column: $table.n,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get currency => $composableBuilder(
    column: $table.currency,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get verified => $composableBuilder(
    column: $table.verified,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TxnsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $TxnsTable> {
  $$TxnsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get n =>
      $composableBuilder(column: $table.n, builder: (column) => column);

  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get currency =>
      $composableBuilder(column: $table.currency, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reference =>
      $composableBuilder(column: $table.reference, builder: (column) => column);

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<bool> get verified =>
      $composableBuilder(column: $table.verified, builder: (column) => column);
}

class $$TxnsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $TxnsTable,
          TxnRow,
          $$TxnsTableFilterComposer,
          $$TxnsTableOrderingComposer,
          $$TxnsTableAnnotationComposer,
          $$TxnsTableCreateCompanionBuilder,
          $$TxnsTableUpdateCompanionBuilder,
          (TxnRow, BaseReferences<_$LedgerDatabase, $TxnsTable, TxnRow>),
          TxnRow,
          PrefetchHooks Function()
        > {
  $$TxnsTableTableManager(_$LedgerDatabase db, $TxnsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TxnsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TxnsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TxnsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> n = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<String> currency = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<int> occurredAt = const Value.absent(),
                Value<String?> accountId = const Value.absent(),
                Value<String?> counterparty = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<bool> verified = const Value.absent(),
              }) => TxnsCompanion(
                n: n,
                id: id,
                amountMinor: amountMinor,
                currency: currency,
                direction: direction,
                occurredAt: occurredAt,
                accountId: accountId,
                counterparty: counterparty,
                reference: reference,
                state: state,
                verified: verified,
              ),
          createCompanionCallback:
              ({
                Value<int> n = const Value.absent(),
                required String id,
                required int amountMinor,
                required String currency,
                required String direction,
                required int occurredAt,
                Value<String?> accountId = const Value.absent(),
                Value<String?> counterparty = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                required String state,
                required bool verified,
              }) => TxnsCompanion.insert(
                n: n,
                id: id,
                amountMinor: amountMinor,
                currency: currency,
                direction: direction,
                occurredAt: occurredAt,
                accountId: accountId,
                counterparty: counterparty,
                reference: reference,
                state: state,
                verified: verified,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TxnsTable, TxnRow>(table),
                  BaseReferences<_$LedgerDatabase, $TxnsTable, TxnRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TxnsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $TxnsTable,
      TxnRow,
      $$TxnsTableFilterComposer,
      $$TxnsTableOrderingComposer,
      $$TxnsTableAnnotationComposer,
      $$TxnsTableCreateCompanionBuilder,
      $$TxnsTableUpdateCompanionBuilder,
      (TxnRow, BaseReferences<_$LedgerDatabase, $TxnsTable, TxnRow>),
      TxnRow,
      PrefetchHooks Function()
    >;
typedef $$EvidenceRowsTableCreateCompanionBuilder =
    EvidenceRowsCompanion Function({
      Value<int> id,
      required String messageId,
      required String source,
      required String txnId,
      required String reader,
      required String createdBy,
      Value<int?> removedAt,
      required String observation,
      Value<int?> occurredAt,
      Value<String?> referenceKey,
    });
typedef $$EvidenceRowsTableUpdateCompanionBuilder =
    EvidenceRowsCompanion Function({
      Value<int> id,
      Value<String> messageId,
      Value<String> source,
      Value<String> txnId,
      Value<String> reader,
      Value<String> createdBy,
      Value<int?> removedAt,
      Value<String> observation,
      Value<int?> occurredAt,
      Value<String?> referenceKey,
    });

class $$EvidenceRowsTableFilterComposer
    extends Composer<_$LedgerDatabase, $EvidenceRowsTable> {
  $$EvidenceRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reader => $composableBuilder(
    column: $table.reader,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get observation => $composableBuilder(
    column: $table.observation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get referenceKey => $composableBuilder(
    column: $table.referenceKey,
    builder: (column) => ColumnFilters(column),
  );
}

class $$EvidenceRowsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $EvidenceRowsTable> {
  $$EvidenceRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reader => $composableBuilder(
    column: $table.reader,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get observation => $composableBuilder(
    column: $table.observation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get referenceKey => $composableBuilder(
    column: $table.referenceKey,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$EvidenceRowsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $EvidenceRowsTable> {
  $$EvidenceRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<String> get reader =>
      $composableBuilder(column: $table.reader, builder: (column) => column);

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<int> get removedAt =>
      $composableBuilder(column: $table.removedAt, builder: (column) => column);

  GeneratedColumn<String> get observation => $composableBuilder(
    column: $table.observation,
    builder: (column) => column,
  );

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get referenceKey => $composableBuilder(
    column: $table.referenceKey,
    builder: (column) => column,
  );
}

class $$EvidenceRowsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $EvidenceRowsTable,
          EvidenceRow,
          $$EvidenceRowsTableFilterComposer,
          $$EvidenceRowsTableOrderingComposer,
          $$EvidenceRowsTableAnnotationComposer,
          $$EvidenceRowsTableCreateCompanionBuilder,
          $$EvidenceRowsTableUpdateCompanionBuilder,
          (
            EvidenceRow,
            BaseReferences<_$LedgerDatabase, $EvidenceRowsTable, EvidenceRow>,
          ),
          EvidenceRow,
          PrefetchHooks Function()
        > {
  $$EvidenceRowsTableTableManager(_$LedgerDatabase db, $EvidenceRowsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$EvidenceRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$EvidenceRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$EvidenceRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> messageId = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<String> txnId = const Value.absent(),
                Value<String> reader = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<int?> removedAt = const Value.absent(),
                Value<String> observation = const Value.absent(),
                Value<int?> occurredAt = const Value.absent(),
                Value<String?> referenceKey = const Value.absent(),
              }) => EvidenceRowsCompanion(
                id: id,
                messageId: messageId,
                source: source,
                txnId: txnId,
                reader: reader,
                createdBy: createdBy,
                removedAt: removedAt,
                observation: observation,
                occurredAt: occurredAt,
                referenceKey: referenceKey,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String messageId,
                required String source,
                required String txnId,
                required String reader,
                required String createdBy,
                Value<int?> removedAt = const Value.absent(),
                required String observation,
                Value<int?> occurredAt = const Value.absent(),
                Value<String?> referenceKey = const Value.absent(),
              }) => EvidenceRowsCompanion.insert(
                id: id,
                messageId: messageId,
                source: source,
                txnId: txnId,
                reader: reader,
                createdBy: createdBy,
                removedAt: removedAt,
                observation: observation,
                occurredAt: occurredAt,
                referenceKey: referenceKey,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$EvidenceRowsTable, EvidenceRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $EvidenceRowsTable,
                    EvidenceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$EvidenceRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $EvidenceRowsTable,
      EvidenceRow,
      $$EvidenceRowsTableFilterComposer,
      $$EvidenceRowsTableOrderingComposer,
      $$EvidenceRowsTableAnnotationComposer,
      $$EvidenceRowsTableCreateCompanionBuilder,
      $$EvidenceRowsTableUpdateCompanionBuilder,
      (
        EvidenceRow,
        BaseReferences<_$LedgerDatabase, $EvidenceRowsTable, EvidenceRow>,
      ),
      EvidenceRow,
      PrefetchHooks Function()
    >;
typedef $$UpcomingItemsTableCreateCompanionBuilder =
    UpcomingItemsCompanion Function({
      required String messageId,
      required int amountMinor,
      Value<int?> occurredAt,
      Value<String?> counterparty,
      Value<String?> institutionId,
      Value<int> rowid,
    });
typedef $$UpcomingItemsTableUpdateCompanionBuilder =
    UpcomingItemsCompanion Function({
      Value<String> messageId,
      Value<int> amountMinor,
      Value<int?> occurredAt,
      Value<String?> counterparty,
      Value<String?> institutionId,
      Value<int> rowid,
    });

class $$UpcomingItemsTableFilterComposer
    extends Composer<_$LedgerDatabase, $UpcomingItemsTable> {
  $$UpcomingItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UpcomingItemsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $UpcomingItemsTable> {
  $$UpcomingItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UpcomingItemsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $UpcomingItemsTable> {
  $$UpcomingItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get counterparty => $composableBuilder(
    column: $table.counterparty,
    builder: (column) => column,
  );

  GeneratedColumn<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => column,
  );
}

class $$UpcomingItemsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $UpcomingItemsTable,
          UpcomingRow,
          $$UpcomingItemsTableFilterComposer,
          $$UpcomingItemsTableOrderingComposer,
          $$UpcomingItemsTableAnnotationComposer,
          $$UpcomingItemsTableCreateCompanionBuilder,
          $$UpcomingItemsTableUpdateCompanionBuilder,
          (
            UpcomingRow,
            BaseReferences<_$LedgerDatabase, $UpcomingItemsTable, UpcomingRow>,
          ),
          UpcomingRow,
          PrefetchHooks Function()
        > {
  $$UpcomingItemsTableTableManager(
    _$LedgerDatabase db,
    $UpcomingItemsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UpcomingItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UpcomingItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UpcomingItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<int?> occurredAt = const Value.absent(),
                Value<String?> counterparty = const Value.absent(),
                Value<String?> institutionId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UpcomingItemsCompanion(
                messageId: messageId,
                amountMinor: amountMinor,
                occurredAt: occurredAt,
                counterparty: counterparty,
                institutionId: institutionId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required int amountMinor,
                Value<int?> occurredAt = const Value.absent(),
                Value<String?> counterparty = const Value.absent(),
                Value<String?> institutionId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UpcomingItemsCompanion.insert(
                messageId: messageId,
                amountMinor: amountMinor,
                occurredAt: occurredAt,
                counterparty: counterparty,
                institutionId: institutionId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UpcomingItemsTable, UpcomingRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $UpcomingItemsTable,
                    UpcomingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UpcomingItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $UpcomingItemsTable,
      UpcomingRow,
      $$UpcomingItemsTableFilterComposer,
      $$UpcomingItemsTableOrderingComposer,
      $$UpcomingItemsTableAnnotationComposer,
      $$UpcomingItemsTableCreateCompanionBuilder,
      $$UpcomingItemsTableUpdateCompanionBuilder,
      (
        UpcomingRow,
        BaseReferences<_$LedgerDatabase, $UpcomingItemsTable, UpcomingRow>,
      ),
      UpcomingRow,
      PrefetchHooks Function()
    >;
typedef $$UserDecisionsTableCreateCompanionBuilder =
    UserDecisionsCompanion Function({
      required String messageId,
      required String decision,
      Value<String?> txnId,
      required int decidedAt,
      Value<int> rowid,
    });
typedef $$UserDecisionsTableUpdateCompanionBuilder =
    UserDecisionsCompanion Function({
      Value<String> messageId,
      Value<String> decision,
      Value<String?> txnId,
      Value<int> decidedAt,
      Value<int> rowid,
    });

class $$UserDecisionsTableFilterComposer
    extends Composer<_$LedgerDatabase, $UserDecisionsTable> {
  $$UserDecisionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get decidedAt => $composableBuilder(
    column: $table.decidedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$UserDecisionsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $UserDecisionsTable> {
  $$UserDecisionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get decision => $composableBuilder(
    column: $table.decision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get decidedAt => $composableBuilder(
    column: $table.decidedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$UserDecisionsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $UserDecisionsTable> {
  $$UserDecisionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get decision =>
      $composableBuilder(column: $table.decision, builder: (column) => column);

  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<int> get decidedAt =>
      $composableBuilder(column: $table.decidedAt, builder: (column) => column);
}

class $$UserDecisionsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $UserDecisionsTable,
          UserDecisionRow,
          $$UserDecisionsTableFilterComposer,
          $$UserDecisionsTableOrderingComposer,
          $$UserDecisionsTableAnnotationComposer,
          $$UserDecisionsTableCreateCompanionBuilder,
          $$UserDecisionsTableUpdateCompanionBuilder,
          (
            UserDecisionRow,
            BaseReferences<
              _$LedgerDatabase,
              $UserDecisionsTable,
              UserDecisionRow
            >,
          ),
          UserDecisionRow,
          PrefetchHooks Function()
        > {
  $$UserDecisionsTableTableManager(
    _$LedgerDatabase db,
    $UserDecisionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$UserDecisionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$UserDecisionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$UserDecisionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<String> decision = const Value.absent(),
                Value<String?> txnId = const Value.absent(),
                Value<int> decidedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => UserDecisionsCompanion(
                messageId: messageId,
                decision: decision,
                txnId: txnId,
                decidedAt: decidedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required String decision,
                Value<String?> txnId = const Value.absent(),
                required int decidedAt,
                Value<int> rowid = const Value.absent(),
              }) => UserDecisionsCompanion.insert(
                messageId: messageId,
                decision: decision,
                txnId: txnId,
                decidedAt: decidedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$UserDecisionsTable, UserDecisionRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $UserDecisionsTable,
                    UserDecisionRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$UserDecisionsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $UserDecisionsTable,
      UserDecisionRow,
      $$UserDecisionsTableFilterComposer,
      $$UserDecisionsTableOrderingComposer,
      $$UserDecisionsTableAnnotationComposer,
      $$UserDecisionsTableCreateCompanionBuilder,
      $$UserDecisionsTableUpdateCompanionBuilder,
      (
        UserDecisionRow,
        BaseReferences<_$LedgerDatabase, $UserDecisionsTable, UserDecisionRow>,
      ),
      UserDecisionRow,
      PrefetchHooks Function()
    >;
typedef $$PeopleTableCreateCompanionBuilder = PeopleCompanion Function({
  Value<int> id,
  required String name,
  required String nameKey,
  required int createdAt,
  Value<String?> phone,
});
typedef $$PeopleTableUpdateCompanionBuilder = PeopleCompanion Function({
  Value<int> id,
  Value<String> name,
  Value<String> nameKey,
  Value<int> createdAt,
  Value<String?> phone,
});

class $$PeopleTableFilterComposer
    extends Composer<_$LedgerDatabase, $PeopleTable> {
  $$PeopleTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nameKey => $composableBuilder(
    column: $table.nameKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PeopleTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PeopleTable> {
  $$PeopleTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nameKey => $composableBuilder(
    column: $table.nameKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get phone => $composableBuilder(
    column: $table.phone,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeopleTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PeopleTable> {
  $$PeopleTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get nameKey =>
      $composableBuilder(column: $table.nameKey, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<String> get phone =>
      $composableBuilder(column: $table.phone, builder: (column) => column);
}

class $$PeopleTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PeopleTable,
          PersonRow,
          $$PeopleTableFilterComposer,
          $$PeopleTableOrderingComposer,
          $$PeopleTableAnnotationComposer,
          $$PeopleTableCreateCompanionBuilder,
          $$PeopleTableUpdateCompanionBuilder,
          (
            PersonRow,
            BaseReferences<_$LedgerDatabase, $PeopleTable, PersonRow>,
          ),
          PersonRow,
          PrefetchHooks Function()
        > {
  $$PeopleTableTableManager(_$LedgerDatabase db, $PeopleTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeopleTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeopleTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeopleTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> nameKey = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<String?> phone = const Value.absent(),
              }) => PeopleCompanion(
                id: id,
                name: name,
                nameKey: nameKey,
                createdAt: createdAt,
                phone: phone,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                required String nameKey,
                required int createdAt,
                Value<String?> phone = const Value.absent(),
              }) => PeopleCompanion.insert(
                id: id,
                name: name,
                nameKey: nameKey,
                createdAt: createdAt,
                phone: phone,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PeopleTable, PersonRow>(table),
                  BaseReferences<_$LedgerDatabase, $PeopleTable, PersonRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PeopleTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PeopleTable,
      PersonRow,
      $$PeopleTableFilterComposer,
      $$PeopleTableOrderingComposer,
      $$PeopleTableAnnotationComposer,
      $$PeopleTableCreateCompanionBuilder,
      $$PeopleTableUpdateCompanionBuilder,
      (PersonRow, BaseReferences<_$LedgerDatabase, $PeopleTable, PersonRow>),
      PersonRow,
      PrefetchHooks Function()
    >;
typedef $$SplitsTableCreateCompanionBuilder = SplitsCompanion Function({
  Value<int> id,
  required String txnId,
  required int totalMinor,
  required String direction,
  required String method,
  required int yourMinor,
  Value<int?> yourWeight,
  required int createdAt,
  required int updatedAt,
  Value<int?> groupId,
  Value<int?> paidBy,
  Value<String?> kind,
  Value<String?> title,
  Value<int?> occurredAt,
});
typedef $$SplitsTableUpdateCompanionBuilder = SplitsCompanion Function({
  Value<int> id,
  Value<String> txnId,
  Value<int> totalMinor,
  Value<String> direction,
  Value<String> method,
  Value<int> yourMinor,
  Value<int?> yourWeight,
  Value<int> createdAt,
  Value<int> updatedAt,
  Value<int?> groupId,
  Value<int?> paidBy,
  Value<String?> kind,
  Value<String?> title,
  Value<int?> occurredAt,
});

class $$SplitsTableFilterComposer
    extends Composer<_$LedgerDatabase, $SplitsTable> {
  $$SplitsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get totalMinor => $composableBuilder(
    column: $table.totalMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get yourMinor => $composableBuilder(
    column: $table.yourMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get yourWeight => $composableBuilder(
    column: $table.yourWeight,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get paidBy => $composableBuilder(
    column: $table.paidBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SplitsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $SplitsTable> {
  $$SplitsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get totalMinor => $composableBuilder(
    column: $table.totalMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get yourMinor => $composableBuilder(
    column: $table.yourMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get yourWeight => $composableBuilder(
    column: $table.yourWeight,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get paidBy => $composableBuilder(
    column: $table.paidBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SplitsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $SplitsTable> {
  $$SplitsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<int> get totalMinor => $composableBuilder(
    column: $table.totalMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get method =>
      $composableBuilder(column: $table.method, builder: (column) => column);

  GeneratedColumn<int> get yourMinor =>
      $composableBuilder(column: $table.yourMinor, builder: (column) => column);

  GeneratedColumn<int> get yourWeight => $composableBuilder(
    column: $table.yourWeight,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<int> get paidBy =>
      $composableBuilder(column: $table.paidBy, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );
}

class $$SplitsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $SplitsTable,
          SplitRow,
          $$SplitsTableFilterComposer,
          $$SplitsTableOrderingComposer,
          $$SplitsTableAnnotationComposer,
          $$SplitsTableCreateCompanionBuilder,
          $$SplitsTableUpdateCompanionBuilder,
          (SplitRow, BaseReferences<_$LedgerDatabase, $SplitsTable, SplitRow>),
          SplitRow,
          PrefetchHooks Function()
        > {
  $$SplitsTableTableManager(_$LedgerDatabase db, $SplitsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SplitsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SplitsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SplitsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> txnId = const Value.absent(),
                Value<int> totalMinor = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String> method = const Value.absent(),
                Value<int> yourMinor = const Value.absent(),
                Value<int?> yourWeight = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> groupId = const Value.absent(),
                Value<int?> paidBy = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<int?> occurredAt = const Value.absent(),
              }) => SplitsCompanion(
                id: id,
                txnId: txnId,
                totalMinor: totalMinor,
                direction: direction,
                method: method,
                yourMinor: yourMinor,
                yourWeight: yourWeight,
                createdAt: createdAt,
                updatedAt: updatedAt,
                groupId: groupId,
                paidBy: paidBy,
                kind: kind,
                title: title,
                occurredAt: occurredAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String txnId,
                required int totalMinor,
                required String direction,
                required String method,
                required int yourMinor,
                Value<int?> yourWeight = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int?> groupId = const Value.absent(),
                Value<int?> paidBy = const Value.absent(),
                Value<String?> kind = const Value.absent(),
                Value<String?> title = const Value.absent(),
                Value<int?> occurredAt = const Value.absent(),
              }) => SplitsCompanion.insert(
                id: id,
                txnId: txnId,
                totalMinor: totalMinor,
                direction: direction,
                method: method,
                yourMinor: yourMinor,
                yourWeight: yourWeight,
                createdAt: createdAt,
                updatedAt: updatedAt,
                groupId: groupId,
                paidBy: paidBy,
                kind: kind,
                title: title,
                occurredAt: occurredAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SplitsTable, SplitRow>(table),
                  BaseReferences<_$LedgerDatabase, $SplitsTable, SplitRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SplitsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $SplitsTable,
      SplitRow,
      $$SplitsTableFilterComposer,
      $$SplitsTableOrderingComposer,
      $$SplitsTableAnnotationComposer,
      $$SplitsTableCreateCompanionBuilder,
      $$SplitsTableUpdateCompanionBuilder,
      (SplitRow, BaseReferences<_$LedgerDatabase, $SplitsTable, SplitRow>),
      SplitRow,
      PrefetchHooks Function()
    >;
typedef $$SplitSharesTableCreateCompanionBuilder =
    SplitSharesCompanion Function({
      required int splitId,
      required int personId,
      required int position,
      required int amountMinor,
      Value<int?> weight,
      Value<int?> settledAt,
      Value<int> paidMinor,
      Value<int> rowid,
    });
typedef $$SplitSharesTableUpdateCompanionBuilder =
    SplitSharesCompanion Function({
      Value<int> splitId,
      Value<int> personId,
      Value<int> position,
      Value<int> amountMinor,
      Value<int?> weight,
      Value<int?> settledAt,
      Value<int> paidMinor,
      Value<int> rowid,
    });

class $$SplitSharesTableFilterComposer
    extends Composer<_$LedgerDatabase, $SplitSharesTable> {
  $$SplitSharesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get splitId => $composableBuilder(
    column: $table.splitId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get weight => $composableBuilder(
    column: $table.weight,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get settledAt => $composableBuilder(
    column: $table.settledAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get paidMinor => $composableBuilder(
    column: $table.paidMinor,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SplitSharesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $SplitSharesTable> {
  $$SplitSharesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get splitId => $composableBuilder(
    column: $table.splitId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get weight => $composableBuilder(
    column: $table.weight,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get settledAt => $composableBuilder(
    column: $table.settledAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get paidMinor => $composableBuilder(
    column: $table.paidMinor,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SplitSharesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $SplitSharesTable> {
  $$SplitSharesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get splitId =>
      $composableBuilder(column: $table.splitId, builder: (column) => column);

  GeneratedColumn<int> get personId =>
      $composableBuilder(column: $table.personId, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get weight =>
      $composableBuilder(column: $table.weight, builder: (column) => column);

  GeneratedColumn<int> get settledAt =>
      $composableBuilder(column: $table.settledAt, builder: (column) => column);

  GeneratedColumn<int> get paidMinor =>
      $composableBuilder(column: $table.paidMinor, builder: (column) => column);
}

class $$SplitSharesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $SplitSharesTable,
          SplitShareRow,
          $$SplitSharesTableFilterComposer,
          $$SplitSharesTableOrderingComposer,
          $$SplitSharesTableAnnotationComposer,
          $$SplitSharesTableCreateCompanionBuilder,
          $$SplitSharesTableUpdateCompanionBuilder,
          (
            SplitShareRow,
            BaseReferences<_$LedgerDatabase, $SplitSharesTable, SplitShareRow>,
          ),
          SplitShareRow,
          PrefetchHooks Function()
        > {
  $$SplitSharesTableTableManager(_$LedgerDatabase db, $SplitSharesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SplitSharesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SplitSharesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SplitSharesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> splitId = const Value.absent(),
                Value<int> personId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<int?> weight = const Value.absent(),
                Value<int?> settledAt = const Value.absent(),
                Value<int> paidMinor = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SplitSharesCompanion(
                splitId: splitId,
                personId: personId,
                position: position,
                amountMinor: amountMinor,
                weight: weight,
                settledAt: settledAt,
                paidMinor: paidMinor,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int splitId,
                required int personId,
                required int position,
                required int amountMinor,
                Value<int?> weight = const Value.absent(),
                Value<int?> settledAt = const Value.absent(),
                Value<int> paidMinor = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SplitSharesCompanion.insert(
                splitId: splitId,
                personId: personId,
                position: position,
                amountMinor: amountMinor,
                weight: weight,
                settledAt: settledAt,
                paidMinor: paidMinor,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SplitSharesTable, SplitShareRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $SplitSharesTable,
                    SplitShareRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SplitSharesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $SplitSharesTable,
      SplitShareRow,
      $$SplitSharesTableFilterComposer,
      $$SplitSharesTableOrderingComposer,
      $$SplitSharesTableAnnotationComposer,
      $$SplitSharesTableCreateCompanionBuilder,
      $$SplitSharesTableUpdateCompanionBuilder,
      (
        SplitShareRow,
        BaseReferences<_$LedgerDatabase, $SplitSharesTable, SplitShareRow>,
      ),
      SplitShareRow,
      PrefetchHooks Function()
    >;
typedef $$ManualEntriesTableCreateCompanionBuilder =
    ManualEntriesCompanion Function({
      Value<int> id,
      required int amountMinor,
      required String direction,
      Value<String?> payee,
      required int occurredAt,
      Value<String?> accountId,
      Value<String?> note,
      Value<String?> txnId,
      required int createdAt,
      required int updatedAt,
      Value<int?> deletedAt,
    });
typedef $$ManualEntriesTableUpdateCompanionBuilder =
    ManualEntriesCompanion Function({
      Value<int> id,
      Value<int> amountMinor,
      Value<String> direction,
      Value<String?> payee,
      Value<int> occurredAt,
      Value<String?> accountId,
      Value<String?> note,
      Value<String?> txnId,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int?> deletedAt,
    });

class $$ManualEntriesTableFilterComposer
    extends Composer<_$LedgerDatabase, $ManualEntriesTable> {
  $$ManualEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payee => $composableBuilder(
    column: $table.payee,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ManualEntriesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $ManualEntriesTable> {
  $$ManualEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payee => $composableBuilder(
    column: $table.payee,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ManualEntriesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $ManualEntriesTable> {
  $$ManualEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get payee =>
      $composableBuilder(column: $table.payee, builder: (column) => column);

  GeneratedColumn<int> get occurredAt => $composableBuilder(
    column: $table.occurredAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$ManualEntriesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $ManualEntriesTable,
          ManualEntryRow,
          $$ManualEntriesTableFilterComposer,
          $$ManualEntriesTableOrderingComposer,
          $$ManualEntriesTableAnnotationComposer,
          $$ManualEntriesTableCreateCompanionBuilder,
          $$ManualEntriesTableUpdateCompanionBuilder,
          (
            ManualEntryRow,
            BaseReferences<
              _$LedgerDatabase,
              $ManualEntriesTable,
              ManualEntryRow
            >,
          ),
          ManualEntryRow,
          PrefetchHooks Function()
        > {
  $$ManualEntriesTableTableManager(
    _$LedgerDatabase db,
    $ManualEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ManualEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ManualEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ManualEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String?> payee = const Value.absent(),
                Value<int> occurredAt = const Value.absent(),
                Value<String?> accountId = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> txnId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> deletedAt = const Value.absent(),
              }) => ManualEntriesCompanion(
                id: id,
                amountMinor: amountMinor,
                direction: direction,
                payee: payee,
                occurredAt: occurredAt,
                accountId: accountId,
                note: note,
                txnId: txnId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int amountMinor,
                required String direction,
                Value<String?> payee = const Value.absent(),
                required int occurredAt,
                Value<String?> accountId = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<String?> txnId = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int?> deletedAt = const Value.absent(),
              }) => ManualEntriesCompanion.insert(
                id: id,
                amountMinor: amountMinor,
                direction: direction,
                payee: payee,
                occurredAt: occurredAt,
                accountId: accountId,
                note: note,
                txnId: txnId,
                createdAt: createdAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ManualEntriesTable, ManualEntryRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $ManualEntriesTable,
                    ManualEntryRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ManualEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $ManualEntriesTable,
      ManualEntryRow,
      $$ManualEntriesTableFilterComposer,
      $$ManualEntriesTableOrderingComposer,
      $$ManualEntriesTableAnnotationComposer,
      $$ManualEntriesTableCreateCompanionBuilder,
      $$ManualEntriesTableUpdateCompanionBuilder,
      (
        ManualEntryRow,
        BaseReferences<_$LedgerDatabase, $ManualEntriesTable, ManualEntryRow>,
      ),
      ManualEntryRow,
      PrefetchHooks Function()
    >;
typedef $$CategoryChoicesTableCreateCompanionBuilder =
    CategoryChoicesCompanion Function({
      required String key,
      required String category,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$CategoryChoicesTableUpdateCompanionBuilder =
    CategoryChoicesCompanion Function({
      Value<String> key,
      Value<String> category,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$CategoryChoicesTableFilterComposer
    extends Composer<_$LedgerDatabase, $CategoryChoicesTable> {
  $$CategoryChoicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CategoryChoicesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $CategoryChoicesTable> {
  $$CategoryChoicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CategoryChoicesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $CategoryChoicesTable> {
  $$CategoryChoicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$CategoryChoicesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $CategoryChoicesTable,
          CategoryChoiceRow,
          $$CategoryChoicesTableFilterComposer,
          $$CategoryChoicesTableOrderingComposer,
          $$CategoryChoicesTableAnnotationComposer,
          $$CategoryChoicesTableCreateCompanionBuilder,
          $$CategoryChoicesTableUpdateCompanionBuilder,
          (
            CategoryChoiceRow,
            BaseReferences<
              _$LedgerDatabase,
              $CategoryChoicesTable,
              CategoryChoiceRow
            >,
          ),
          CategoryChoiceRow,
          PrefetchHooks Function()
        > {
  $$CategoryChoicesTableTableManager(
    _$LedgerDatabase db,
    $CategoryChoicesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CategoryChoicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CategoryChoicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CategoryChoicesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CategoryChoicesCompanion(
                key: key,
                category: category,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String category,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => CategoryChoicesCompanion.insert(
                key: key,
                category: category,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CategoryChoicesTable, CategoryChoiceRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $CategoryChoicesTable,
                    CategoryChoiceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CategoryChoicesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $CategoryChoicesTable,
      CategoryChoiceRow,
      $$CategoryChoicesTableFilterComposer,
      $$CategoryChoicesTableOrderingComposer,
      $$CategoryChoicesTableAnnotationComposer,
      $$CategoryChoicesTableCreateCompanionBuilder,
      $$CategoryChoicesTableUpdateCompanionBuilder,
      (
        CategoryChoiceRow,
        BaseReferences<
          _$LedgerDatabase,
          $CategoryChoicesTable,
          CategoryChoiceRow
        >,
      ),
      CategoryChoiceRow,
      PrefetchHooks Function()
    >;
typedef $$PayeeProfilesTableCreateCompanionBuilder =
    PayeeProfilesCompanion Function({
      required String direction,
      required String payeeKey,
      Value<String?> category,
      Value<int?> categoryAt,
      Value<int?> usualMinor,
      Value<String?> displayName,
      Value<int?> askedCategoryAt,
      Value<String?> fine,
      required int createdAt,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$PayeeProfilesTableUpdateCompanionBuilder =
    PayeeProfilesCompanion Function({
      Value<String> direction,
      Value<String> payeeKey,
      Value<String?> category,
      Value<int?> categoryAt,
      Value<int?> usualMinor,
      Value<String?> displayName,
      Value<int?> askedCategoryAt,
      Value<String?> fine,
      Value<int> createdAt,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$PayeeProfilesTableFilterComposer
    extends Composer<_$LedgerDatabase, $PayeeProfilesTable> {
  $$PayeeProfilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payeeKey => $composableBuilder(
    column: $table.payeeKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get categoryAt => $composableBuilder(
    column: $table.categoryAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get usualMinor => $composableBuilder(
    column: $table.usualMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get askedCategoryAt => $composableBuilder(
    column: $table.askedCategoryAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fine => $composableBuilder(
    column: $table.fine,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PayeeProfilesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PayeeProfilesTable> {
  $$PayeeProfilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payeeKey => $composableBuilder(
    column: $table.payeeKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get categoryAt => $composableBuilder(
    column: $table.categoryAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get usualMinor => $composableBuilder(
    column: $table.usualMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get askedCategoryAt => $composableBuilder(
    column: $table.askedCategoryAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fine => $composableBuilder(
    column: $table.fine,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PayeeProfilesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PayeeProfilesTable> {
  $$PayeeProfilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get payeeKey =>
      $composableBuilder(column: $table.payeeKey, builder: (column) => column);

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<int> get categoryAt => $composableBuilder(
    column: $table.categoryAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get usualMinor => $composableBuilder(
    column: $table.usualMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get askedCategoryAt => $composableBuilder(
    column: $table.askedCategoryAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fine =>
      $composableBuilder(column: $table.fine, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PayeeProfilesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PayeeProfilesTable,
          PayeeProfileRow,
          $$PayeeProfilesTableFilterComposer,
          $$PayeeProfilesTableOrderingComposer,
          $$PayeeProfilesTableAnnotationComposer,
          $$PayeeProfilesTableCreateCompanionBuilder,
          $$PayeeProfilesTableUpdateCompanionBuilder,
          (
            PayeeProfileRow,
            BaseReferences<
              _$LedgerDatabase,
              $PayeeProfilesTable,
              PayeeProfileRow
            >,
          ),
          PayeeProfileRow,
          PrefetchHooks Function()
        > {
  $$PayeeProfilesTableTableManager(
    _$LedgerDatabase db,
    $PayeeProfilesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PayeeProfilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PayeeProfilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PayeeProfilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> direction = const Value.absent(),
                Value<String> payeeKey = const Value.absent(),
                Value<String?> category = const Value.absent(),
                Value<int?> categoryAt = const Value.absent(),
                Value<int?> usualMinor = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> askedCategoryAt = const Value.absent(),
                Value<String?> fine = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PayeeProfilesCompanion(
                direction: direction,
                payeeKey: payeeKey,
                category: category,
                categoryAt: categoryAt,
                usualMinor: usualMinor,
                displayName: displayName,
                askedCategoryAt: askedCategoryAt,
                fine: fine,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String direction,
                required String payeeKey,
                Value<String?> category = const Value.absent(),
                Value<int?> categoryAt = const Value.absent(),
                Value<int?> usualMinor = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> askedCategoryAt = const Value.absent(),
                Value<String?> fine = const Value.absent(),
                required int createdAt,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PayeeProfilesCompanion.insert(
                direction: direction,
                payeeKey: payeeKey,
                category: category,
                categoryAt: categoryAt,
                usualMinor: usualMinor,
                displayName: displayName,
                askedCategoryAt: askedCategoryAt,
                fine: fine,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PayeeProfilesTable, PayeeProfileRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $PayeeProfilesTable,
                    PayeeProfileRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PayeeProfilesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PayeeProfilesTable,
      PayeeProfileRow,
      $$PayeeProfilesTableFilterComposer,
      $$PayeeProfilesTableOrderingComposer,
      $$PayeeProfilesTableAnnotationComposer,
      $$PayeeProfilesTableCreateCompanionBuilder,
      $$PayeeProfilesTableUpdateCompanionBuilder,
      (
        PayeeProfileRow,
        BaseReferences<_$LedgerDatabase, $PayeeProfilesTable, PayeeProfileRow>,
      ),
      PayeeProfileRow,
      PrefetchHooks Function()
    >;
typedef $$PayeeRawKeysTableCreateCompanionBuilder =
    PayeeRawKeysCompanion Function({
      required String direction,
      required String payeeKey,
      required String rawKey,
      required int addedAt,
      Value<int> rowid,
    });
typedef $$PayeeRawKeysTableUpdateCompanionBuilder =
    PayeeRawKeysCompanion Function({
      Value<String> direction,
      Value<String> payeeKey,
      Value<String> rawKey,
      Value<int> addedAt,
      Value<int> rowid,
    });

class $$PayeeRawKeysTableFilterComposer
    extends Composer<_$LedgerDatabase, $PayeeRawKeysTable> {
  $$PayeeRawKeysTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payeeKey => $composableBuilder(
    column: $table.payeeKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rawKey => $composableBuilder(
    column: $table.rawKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PayeeRawKeysTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PayeeRawKeysTable> {
  $$PayeeRawKeysTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payeeKey => $composableBuilder(
    column: $table.payeeKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rawKey => $composableBuilder(
    column: $table.rawKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PayeeRawKeysTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PayeeRawKeysTable> {
  $$PayeeRawKeysTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get payeeKey =>
      $composableBuilder(column: $table.payeeKey, builder: (column) => column);

  GeneratedColumn<String> get rawKey =>
      $composableBuilder(column: $table.rawKey, builder: (column) => column);

  GeneratedColumn<int> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$PayeeRawKeysTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PayeeRawKeysTable,
          PayeeRawKeyRow,
          $$PayeeRawKeysTableFilterComposer,
          $$PayeeRawKeysTableOrderingComposer,
          $$PayeeRawKeysTableAnnotationComposer,
          $$PayeeRawKeysTableCreateCompanionBuilder,
          $$PayeeRawKeysTableUpdateCompanionBuilder,
          (
            PayeeRawKeyRow,
            BaseReferences<
              _$LedgerDatabase,
              $PayeeRawKeysTable,
              PayeeRawKeyRow
            >,
          ),
          PayeeRawKeyRow,
          PrefetchHooks Function()
        > {
  $$PayeeRawKeysTableTableManager(_$LedgerDatabase db, $PayeeRawKeysTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PayeeRawKeysTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PayeeRawKeysTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PayeeRawKeysTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> direction = const Value.absent(),
                Value<String> payeeKey = const Value.absent(),
                Value<String> rawKey = const Value.absent(),
                Value<int> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PayeeRawKeysCompanion(
                direction: direction,
                payeeKey: payeeKey,
                rawKey: rawKey,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String direction,
                required String payeeKey,
                required String rawKey,
                required int addedAt,
                Value<int> rowid = const Value.absent(),
              }) => PayeeRawKeysCompanion.insert(
                direction: direction,
                payeeKey: payeeKey,
                rawKey: rawKey,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PayeeRawKeysTable, PayeeRawKeyRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $PayeeRawKeysTable,
                    PayeeRawKeyRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PayeeRawKeysTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PayeeRawKeysTable,
      PayeeRawKeyRow,
      $$PayeeRawKeysTableFilterComposer,
      $$PayeeRawKeysTableOrderingComposer,
      $$PayeeRawKeysTableAnnotationComposer,
      $$PayeeRawKeysTableCreateCompanionBuilder,
      $$PayeeRawKeysTableUpdateCompanionBuilder,
      (
        PayeeRawKeyRow,
        BaseReferences<_$LedgerDatabase, $PayeeRawKeysTable, PayeeRawKeyRow>,
      ),
      PayeeRawKeyRow,
      PrefetchHooks Function()
    >;
typedef $$PersonVpasTableCreateCompanionBuilder = PersonVpasCompanion Function({
  required String vpa,
  required int personId,
  required int addedAt,
  Value<int> rowid,
});
typedef $$PersonVpasTableUpdateCompanionBuilder = PersonVpasCompanion Function({
  Value<String> vpa,
  Value<int> personId,
  Value<int> addedAt,
  Value<int> rowid,
});

class $$PersonVpasTableFilterComposer
    extends Composer<_$LedgerDatabase, $PersonVpasTable> {
  $$PersonVpasTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get vpa => $composableBuilder(
    column: $table.vpa,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PersonVpasTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PersonVpasTable> {
  $$PersonVpasTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get vpa => $composableBuilder(
    column: $table.vpa,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PersonVpasTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PersonVpasTable> {
  $$PersonVpasTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get vpa =>
      $composableBuilder(column: $table.vpa, builder: (column) => column);

  GeneratedColumn<int> get personId =>
      $composableBuilder(column: $table.personId, builder: (column) => column);

  GeneratedColumn<int> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$PersonVpasTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PersonVpasTable,
          PersonVpaRow,
          $$PersonVpasTableFilterComposer,
          $$PersonVpasTableOrderingComposer,
          $$PersonVpasTableAnnotationComposer,
          $$PersonVpasTableCreateCompanionBuilder,
          $$PersonVpasTableUpdateCompanionBuilder,
          (
            PersonVpaRow,
            BaseReferences<_$LedgerDatabase, $PersonVpasTable, PersonVpaRow>,
          ),
          PersonVpaRow,
          PrefetchHooks Function()
        > {
  $$PersonVpasTableTableManager(_$LedgerDatabase db, $PersonVpasTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PersonVpasTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PersonVpasTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PersonVpasTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> vpa = const Value.absent(),
                Value<int> personId = const Value.absent(),
                Value<int> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PersonVpasCompanion(
                vpa: vpa,
                personId: personId,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String vpa,
                required int personId,
                required int addedAt,
                Value<int> rowid = const Value.absent(),
              }) => PersonVpasCompanion.insert(
                vpa: vpa,
                personId: personId,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PersonVpasTable, PersonVpaRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $PersonVpasTable,
                    PersonVpaRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PersonVpasTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PersonVpasTable,
      PersonVpaRow,
      $$PersonVpasTableFilterComposer,
      $$PersonVpasTableOrderingComposer,
      $$PersonVpasTableAnnotationComposer,
      $$PersonVpasTableCreateCompanionBuilder,
      $$PersonVpasTableUpdateCompanionBuilder,
      (
        PersonVpaRow,
        BaseReferences<_$LedgerDatabase, $PersonVpasTable, PersonVpaRow>,
      ),
      PersonVpaRow,
      PrefetchHooks Function()
    >;
typedef $$PersonVpaRefusalsTableCreateCompanionBuilder =
    PersonVpaRefusalsCompanion Function({
      required String vpa,
      required int personId,
      required int refusedAt,
      Value<int> rowid,
    });
typedef $$PersonVpaRefusalsTableUpdateCompanionBuilder =
    PersonVpaRefusalsCompanion Function({
      Value<String> vpa,
      Value<int> personId,
      Value<int> refusedAt,
      Value<int> rowid,
    });

class $$PersonVpaRefusalsTableFilterComposer
    extends Composer<_$LedgerDatabase, $PersonVpaRefusalsTable> {
  $$PersonVpaRefusalsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get vpa => $composableBuilder(
    column: $table.vpa,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get refusedAt => $composableBuilder(
    column: $table.refusedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PersonVpaRefusalsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PersonVpaRefusalsTable> {
  $$PersonVpaRefusalsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get vpa => $composableBuilder(
    column: $table.vpa,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get refusedAt => $composableBuilder(
    column: $table.refusedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PersonVpaRefusalsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PersonVpaRefusalsTable> {
  $$PersonVpaRefusalsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get vpa =>
      $composableBuilder(column: $table.vpa, builder: (column) => column);

  GeneratedColumn<int> get personId =>
      $composableBuilder(column: $table.personId, builder: (column) => column);

  GeneratedColumn<int> get refusedAt =>
      $composableBuilder(column: $table.refusedAt, builder: (column) => column);
}

class $$PersonVpaRefusalsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PersonVpaRefusalsTable,
          PersonVpaRefusalRow,
          $$PersonVpaRefusalsTableFilterComposer,
          $$PersonVpaRefusalsTableOrderingComposer,
          $$PersonVpaRefusalsTableAnnotationComposer,
          $$PersonVpaRefusalsTableCreateCompanionBuilder,
          $$PersonVpaRefusalsTableUpdateCompanionBuilder,
          (
            PersonVpaRefusalRow,
            BaseReferences<
              _$LedgerDatabase,
              $PersonVpaRefusalsTable,
              PersonVpaRefusalRow
            >,
          ),
          PersonVpaRefusalRow,
          PrefetchHooks Function()
        > {
  $$PersonVpaRefusalsTableTableManager(
    _$LedgerDatabase db,
    $PersonVpaRefusalsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PersonVpaRefusalsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PersonVpaRefusalsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PersonVpaRefusalsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> vpa = const Value.absent(),
                Value<int> personId = const Value.absent(),
                Value<int> refusedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PersonVpaRefusalsCompanion(
                vpa: vpa,
                personId: personId,
                refusedAt: refusedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String vpa,
                required int personId,
                required int refusedAt,
                Value<int> rowid = const Value.absent(),
              }) => PersonVpaRefusalsCompanion.insert(
                vpa: vpa,
                personId: personId,
                refusedAt: refusedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PersonVpaRefusalsTable, PersonVpaRefusalRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LedgerDatabase,
                    $PersonVpaRefusalsTable,
                    PersonVpaRefusalRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PersonVpaRefusalsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PersonVpaRefusalsTable,
      PersonVpaRefusalRow,
      $$PersonVpaRefusalsTableFilterComposer,
      $$PersonVpaRefusalsTableOrderingComposer,
      $$PersonVpaRefusalsTableAnnotationComposer,
      $$PersonVpaRefusalsTableCreateCompanionBuilder,
      $$PersonVpaRefusalsTableUpdateCompanionBuilder,
      (
        PersonVpaRefusalRow,
        BaseReferences<
          _$LedgerDatabase,
          $PersonVpaRefusalsTable,
          PersonVpaRefusalRow
        >,
      ),
      PersonVpaRefusalRow,
      PrefetchHooks Function()
    >;
typedef $$SplitGroupsTableCreateCompanionBuilder =
    SplitGroupsCompanion Function({
      Value<int> id,
      required String name,
      Value<int?> startsOn,
      Value<int?> endsOn,
      Value<int?> archivedAt,
      required int createdAt,
      required int updatedAt,
    });
typedef $$SplitGroupsTableUpdateCompanionBuilder =
    SplitGroupsCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<int?> startsOn,
      Value<int?> endsOn,
      Value<int?> archivedAt,
      Value<int> createdAt,
      Value<int> updatedAt,
    });

class $$SplitGroupsTableFilterComposer
    extends Composer<_$LedgerDatabase, $SplitGroupsTable> {
  $$SplitGroupsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startsOn => $composableBuilder(
    column: $table.startsOn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endsOn => $composableBuilder(
    column: $table.endsOn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SplitGroupsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $SplitGroupsTable> {
  $$SplitGroupsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startsOn => $composableBuilder(
    column: $table.startsOn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endsOn => $composableBuilder(
    column: $table.endsOn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SplitGroupsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $SplitGroupsTable> {
  $$SplitGroupsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get startsOn =>
      $composableBuilder(column: $table.startsOn, builder: (column) => column);

  GeneratedColumn<int> get endsOn =>
      $composableBuilder(column: $table.endsOn, builder: (column) => column);

  GeneratedColumn<int> get archivedAt => $composableBuilder(
    column: $table.archivedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SplitGroupsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $SplitGroupsTable,
          GroupRow,
          $$SplitGroupsTableFilterComposer,
          $$SplitGroupsTableOrderingComposer,
          $$SplitGroupsTableAnnotationComposer,
          $$SplitGroupsTableCreateCompanionBuilder,
          $$SplitGroupsTableUpdateCompanionBuilder,
          (
            GroupRow,
            BaseReferences<_$LedgerDatabase, $SplitGroupsTable, GroupRow>,
          ),
          GroupRow,
          PrefetchHooks Function()
        > {
  $$SplitGroupsTableTableManager(_$LedgerDatabase db, $SplitGroupsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SplitGroupsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SplitGroupsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SplitGroupsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int?> startsOn = const Value.absent(),
                Value<int?> endsOn = const Value.absent(),
                Value<int?> archivedAt = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => SplitGroupsCompanion(
                id: id,
                name: name,
                startsOn: startsOn,
                endsOn: endsOn,
                archivedAt: archivedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<int?> startsOn = const Value.absent(),
                Value<int?> endsOn = const Value.absent(),
                Value<int?> archivedAt = const Value.absent(),
                required int createdAt,
                required int updatedAt,
              }) => SplitGroupsCompanion.insert(
                id: id,
                name: name,
                startsOn: startsOn,
                endsOn: endsOn,
                archivedAt: archivedAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SplitGroupsTable, GroupRow>(table),
                  BaseReferences<_$LedgerDatabase, $SplitGroupsTable, GroupRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SplitGroupsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $SplitGroupsTable,
      GroupRow,
      $$SplitGroupsTableFilterComposer,
      $$SplitGroupsTableOrderingComposer,
      $$SplitGroupsTableAnnotationComposer,
      $$SplitGroupsTableCreateCompanionBuilder,
      $$SplitGroupsTableUpdateCompanionBuilder,
      (GroupRow, BaseReferences<_$LedgerDatabase, $SplitGroupsTable, GroupRow>),
      GroupRow,
      PrefetchHooks Function()
    >;
typedef $$GroupMembersTableCreateCompanionBuilder =
    GroupMembersCompanion Function({
      required int groupId,
      required int personId,
      required int addedAt,
      Value<int> rowid,
    });
typedef $$GroupMembersTableUpdateCompanionBuilder =
    GroupMembersCompanion Function({
      Value<int> groupId,
      Value<int> personId,
      Value<int> addedAt,
      Value<int> rowid,
    });

class $$GroupMembersTableFilterComposer
    extends Composer<_$LedgerDatabase, $GroupMembersTable> {
  $$GroupMembersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$GroupMembersTableOrderingComposer
    extends Composer<_$LedgerDatabase, $GroupMembersTable> {
  $$GroupMembersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get groupId => $composableBuilder(
    column: $table.groupId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get personId => $composableBuilder(
    column: $table.personId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$GroupMembersTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $GroupMembersTable> {
  $$GroupMembersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get groupId =>
      $composableBuilder(column: $table.groupId, builder: (column) => column);

  GeneratedColumn<int> get personId =>
      $composableBuilder(column: $table.personId, builder: (column) => column);

  GeneratedColumn<int> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);
}

class $$GroupMembersTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $GroupMembersTable,
          GroupMemberRow,
          $$GroupMembersTableFilterComposer,
          $$GroupMembersTableOrderingComposer,
          $$GroupMembersTableAnnotationComposer,
          $$GroupMembersTableCreateCompanionBuilder,
          $$GroupMembersTableUpdateCompanionBuilder,
          (
            GroupMemberRow,
            BaseReferences<
              _$LedgerDatabase,
              $GroupMembersTable,
              GroupMemberRow
            >,
          ),
          GroupMemberRow,
          PrefetchHooks Function()
        > {
  $$GroupMembersTableTableManager(_$LedgerDatabase db, $GroupMembersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$GroupMembersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$GroupMembersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$GroupMembersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> groupId = const Value.absent(),
                Value<int> personId = const Value.absent(),
                Value<int> addedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => GroupMembersCompanion(
                groupId: groupId,
                personId: personId,
                addedAt: addedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int groupId,
                required int personId,
                required int addedAt,
                Value<int> rowid = const Value.absent(),
              }) => GroupMembersCompanion.insert(
                groupId: groupId,
                personId: personId,
                addedAt: addedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$GroupMembersTable, GroupMemberRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $GroupMembersTable,
                    GroupMemberRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$GroupMembersTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $GroupMembersTable,
      GroupMemberRow,
      $$GroupMembersTableFilterComposer,
      $$GroupMembersTableOrderingComposer,
      $$GroupMembersTableAnnotationComposer,
      $$GroupMembersTableCreateCompanionBuilder,
      $$GroupMembersTableUpdateCompanionBuilder,
      (
        GroupMemberRow,
        BaseReferences<_$LedgerDatabase, $GroupMembersTable, GroupMemberRow>,
      ),
      GroupMemberRow,
      PrefetchHooks Function()
    >;
typedef $$BlobFilesTableCreateCompanionBuilder = BlobFilesCompanion Function({
  required String hash,
  required String key,
  required int size,
  required String mime,
  required int createdAt,
  Value<int> rowid,
});
typedef $$BlobFilesTableUpdateCompanionBuilder = BlobFilesCompanion Function({
  Value<String> hash,
  Value<String> key,
  Value<int> size,
  Value<String> mime,
  Value<int> createdAt,
  Value<int> rowid,
});

class $$BlobFilesTableFilterComposer
    extends Composer<_$LedgerDatabase, $BlobFilesTable> {
  $$BlobFilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get hash => $composableBuilder(
    column: $table.hash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BlobFilesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $BlobFilesTable> {
  $$BlobFilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get hash => $composableBuilder(
    column: $table.hash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mime => $composableBuilder(
    column: $table.mime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BlobFilesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $BlobFilesTable> {
  $$BlobFilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get hash =>
      $composableBuilder(column: $table.hash, builder: (column) => column);

  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get mime =>
      $composableBuilder(column: $table.mime, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$BlobFilesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $BlobFilesTable,
          BlobFileRow,
          $$BlobFilesTableFilterComposer,
          $$BlobFilesTableOrderingComposer,
          $$BlobFilesTableAnnotationComposer,
          $$BlobFilesTableCreateCompanionBuilder,
          $$BlobFilesTableUpdateCompanionBuilder,
          (
            BlobFileRow,
            BaseReferences<_$LedgerDatabase, $BlobFilesTable, BlobFileRow>,
          ),
          BlobFileRow,
          PrefetchHooks Function()
        > {
  $$BlobFilesTableTableManager(_$LedgerDatabase db, $BlobFilesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BlobFilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BlobFilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BlobFilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> hash = const Value.absent(),
                Value<String> key = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<String> mime = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BlobFilesCompanion(
                hash: hash,
                key: key,
                size: size,
                mime: mime,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String hash,
                required String key,
                required int size,
                required String mime,
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => BlobFilesCompanion.insert(
                hash: hash,
                key: key,
                size: size,
                mime: mime,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BlobFilesTable, BlobFileRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $BlobFilesTable,
                    BlobFileRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BlobFilesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $BlobFilesTable,
      BlobFileRow,
      $$BlobFilesTableFilterComposer,
      $$BlobFilesTableOrderingComposer,
      $$BlobFilesTableAnnotationComposer,
      $$BlobFilesTableCreateCompanionBuilder,
      $$BlobFilesTableUpdateCompanionBuilder,
      (
        BlobFileRow,
        BaseReferences<_$LedgerDatabase, $BlobFilesTable, BlobFileRow>,
      ),
      BlobFileRow,
      PrefetchHooks Function()
    >;
typedef $$AttachmentsTableCreateCompanionBuilder =
    AttachmentsCompanion Function({
      required String txnId,
      required String blobHash,
      required int position,
      required int addedAt,
      Value<int?> removedAt,
      Value<int> rowid,
    });
typedef $$AttachmentsTableUpdateCompanionBuilder =
    AttachmentsCompanion Function({
      Value<String> txnId,
      Value<String> blobHash,
      Value<int> position,
      Value<int> addedAt,
      Value<int?> removedAt,
      Value<int> rowid,
    });

class $$AttachmentsTableFilterComposer
    extends Composer<_$LedgerDatabase, $AttachmentsTable> {
  $$AttachmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get blobHash => $composableBuilder(
    column: $table.blobHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AttachmentsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $AttachmentsTable> {
  $$AttachmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get blobHash => $composableBuilder(
    column: $table.blobHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AttachmentsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $AttachmentsTable> {
  $$AttachmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<String> get blobHash =>
      $composableBuilder(column: $table.blobHash, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<int> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<int> get removedAt =>
      $composableBuilder(column: $table.removedAt, builder: (column) => column);
}

class $$AttachmentsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $AttachmentsTable,
          AttachmentRow,
          $$AttachmentsTableFilterComposer,
          $$AttachmentsTableOrderingComposer,
          $$AttachmentsTableAnnotationComposer,
          $$AttachmentsTableCreateCompanionBuilder,
          $$AttachmentsTableUpdateCompanionBuilder,
          (
            AttachmentRow,
            BaseReferences<_$LedgerDatabase, $AttachmentsTable, AttachmentRow>,
          ),
          AttachmentRow,
          PrefetchHooks Function()
        > {
  $$AttachmentsTableTableManager(_$LedgerDatabase db, $AttachmentsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AttachmentsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AttachmentsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AttachmentsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> txnId = const Value.absent(),
                Value<String> blobHash = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> addedAt = const Value.absent(),
                Value<int?> removedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion(
                txnId: txnId,
                blobHash: blobHash,
                position: position,
                addedAt: addedAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String txnId,
                required String blobHash,
                required int position,
                required int addedAt,
                Value<int?> removedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AttachmentsCompanion.insert(
                txnId: txnId,
                blobHash: blobHash,
                position: position,
                addedAt: addedAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AttachmentsTable, AttachmentRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $AttachmentsTable,
                    AttachmentRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AttachmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $AttachmentsTable,
      AttachmentRow,
      $$AttachmentsTableFilterComposer,
      $$AttachmentsTableOrderingComposer,
      $$AttachmentsTableAnnotationComposer,
      $$AttachmentsTableCreateCompanionBuilder,
      $$AttachmentsTableUpdateCompanionBuilder,
      (
        AttachmentRow,
        BaseReferences<_$LedgerDatabase, $AttachmentsTable, AttachmentRow>,
      ),
      AttachmentRow,
      PrefetchHooks Function()
    >;
typedef $$StatementFormatsTableCreateCompanionBuilder =
    StatementFormatsCompanion Function({
      Value<int> id,
      required String signature,
      required String name,
      required String institutionId,
      required String accountMask,
      required String accountType,
      required String mapping,
      Value<String> dateColumn,
      required int createdAt,
      required int updatedAt,
    });
typedef $$StatementFormatsTableUpdateCompanionBuilder =
    StatementFormatsCompanion Function({
      Value<int> id,
      Value<String> signature,
      Value<String> name,
      Value<String> institutionId,
      Value<String> accountMask,
      Value<String> accountType,
      Value<String> mapping,
      Value<String> dateColumn,
      Value<int> createdAt,
      Value<int> updatedAt,
    });

class $$StatementFormatsTableFilterComposer
    extends Composer<_$LedgerDatabase, $StatementFormatsTable> {
  $$StatementFormatsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountMask => $composableBuilder(
    column: $table.accountMask,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountType => $composableBuilder(
    column: $table.accountType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mapping => $composableBuilder(
    column: $table.mapping,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dateColumn => $composableBuilder(
    column: $table.dateColumn,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StatementFormatsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $StatementFormatsTable> {
  $$StatementFormatsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountMask => $composableBuilder(
    column: $table.accountMask,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountType => $composableBuilder(
    column: $table.accountType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mapping => $composableBuilder(
    column: $table.mapping,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dateColumn => $composableBuilder(
    column: $table.dateColumn,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StatementFormatsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $StatementFormatsTable> {
  $$StatementFormatsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get signature =>
      $composableBuilder(column: $table.signature, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get institutionId => $composableBuilder(
    column: $table.institutionId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountMask => $composableBuilder(
    column: $table.accountMask,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountType => $composableBuilder(
    column: $table.accountType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mapping =>
      $composableBuilder(column: $table.mapping, builder: (column) => column);

  GeneratedColumn<String> get dateColumn => $composableBuilder(
    column: $table.dateColumn,
    builder: (column) => column,
  );

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$StatementFormatsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $StatementFormatsTable,
          StatementFormatRow,
          $$StatementFormatsTableFilterComposer,
          $$StatementFormatsTableOrderingComposer,
          $$StatementFormatsTableAnnotationComposer,
          $$StatementFormatsTableCreateCompanionBuilder,
          $$StatementFormatsTableUpdateCompanionBuilder,
          (
            StatementFormatRow,
            BaseReferences<
              _$LedgerDatabase,
              $StatementFormatsTable,
              StatementFormatRow
            >,
          ),
          StatementFormatRow,
          PrefetchHooks Function()
        > {
  $$StatementFormatsTableTableManager(
    _$LedgerDatabase db,
    $StatementFormatsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StatementFormatsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StatementFormatsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StatementFormatsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> signature = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> institutionId = const Value.absent(),
                Value<String> accountMask = const Value.absent(),
                Value<String> accountType = const Value.absent(),
                Value<String> mapping = const Value.absent(),
                Value<String> dateColumn = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
              }) => StatementFormatsCompanion(
                id: id,
                signature: signature,
                name: name,
                institutionId: institutionId,
                accountMask: accountMask,
                accountType: accountType,
                mapping: mapping,
                dateColumn: dateColumn,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String signature,
                required String name,
                required String institutionId,
                required String accountMask,
                required String accountType,
                required String mapping,
                Value<String> dateColumn = const Value.absent(),
                required int createdAt,
                required int updatedAt,
              }) => StatementFormatsCompanion.insert(
                id: id,
                signature: signature,
                name: name,
                institutionId: institutionId,
                accountMask: accountMask,
                accountType: accountType,
                mapping: mapping,
                dateColumn: dateColumn,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StatementFormatsTable, StatementFormatRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LedgerDatabase,
                    $StatementFormatsTable,
                    StatementFormatRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StatementFormatsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $StatementFormatsTable,
      StatementFormatRow,
      $$StatementFormatsTableFilterComposer,
      $$StatementFormatsTableOrderingComposer,
      $$StatementFormatsTableAnnotationComposer,
      $$StatementFormatsTableCreateCompanionBuilder,
      $$StatementFormatsTableUpdateCompanionBuilder,
      (
        StatementFormatRow,
        BaseReferences<
          _$LedgerDatabase,
          $StatementFormatsTable,
          StatementFormatRow
        >,
      ),
      StatementFormatRow,
      PrefetchHooks Function()
    >;
typedef $$StatementImportsTableCreateCompanionBuilder =
    StatementImportsCompanion Function({
      Value<int> id,
      required int formatId,
      required String accountId,
      required String fileKind,
      Value<String?> periodFrom,
      Value<String?> periodTo,
      required int rows,
      required String mode,
      required String checks,
      Value<int?> openingMinor,
      Value<int?> closingMinor,
      required String state,
      Value<int> failures,
      Value<int> cursor,
      Value<String?> counts,
      required int createdAt,
      Value<int?> finishedAt,
      Value<int?> undoneAt,
    });
typedef $$StatementImportsTableUpdateCompanionBuilder =
    StatementImportsCompanion Function({
      Value<int> id,
      Value<int> formatId,
      Value<String> accountId,
      Value<String> fileKind,
      Value<String?> periodFrom,
      Value<String?> periodTo,
      Value<int> rows,
      Value<String> mode,
      Value<String> checks,
      Value<int?> openingMinor,
      Value<int?> closingMinor,
      Value<String> state,
      Value<int> failures,
      Value<int> cursor,
      Value<String?> counts,
      Value<int> createdAt,
      Value<int?> finishedAt,
      Value<int?> undoneAt,
    });

class $$StatementImportsTableFilterComposer
    extends Composer<_$LedgerDatabase, $StatementImportsTable> {
  $$StatementImportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get formatId => $composableBuilder(
    column: $table.formatId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileKind => $composableBuilder(
    column: $table.fileKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get periodFrom => $composableBuilder(
    column: $table.periodFrom,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get periodTo => $composableBuilder(
    column: $table.periodTo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get rows => $composableBuilder(
    column: $table.rows,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get checks => $composableBuilder(
    column: $table.checks,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get openingMinor => $composableBuilder(
    column: $table.openingMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get closingMinor => $composableBuilder(
    column: $table.closingMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get failures => $composableBuilder(
    column: $table.failures,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get counts => $composableBuilder(
    column: $table.counts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get undoneAt => $composableBuilder(
    column: $table.undoneAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StatementImportsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $StatementImportsTable> {
  $$StatementImportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get formatId => $composableBuilder(
    column: $table.formatId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileKind => $composableBuilder(
    column: $table.fileKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get periodFrom => $composableBuilder(
    column: $table.periodFrom,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get periodTo => $composableBuilder(
    column: $table.periodTo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get rows => $composableBuilder(
    column: $table.rows,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mode => $composableBuilder(
    column: $table.mode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get checks => $composableBuilder(
    column: $table.checks,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get openingMinor => $composableBuilder(
    column: $table.openingMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get closingMinor => $composableBuilder(
    column: $table.closingMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get failures => $composableBuilder(
    column: $table.failures,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get counts => $composableBuilder(
    column: $table.counts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get undoneAt => $composableBuilder(
    column: $table.undoneAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StatementImportsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $StatementImportsTable> {
  $$StatementImportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get formatId =>
      $composableBuilder(column: $table.formatId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get fileKind =>
      $composableBuilder(column: $table.fileKind, builder: (column) => column);

  GeneratedColumn<String> get periodFrom => $composableBuilder(
    column: $table.periodFrom,
    builder: (column) => column,
  );

  GeneratedColumn<String> get periodTo =>
      $composableBuilder(column: $table.periodTo, builder: (column) => column);

  GeneratedColumn<int> get rows =>
      $composableBuilder(column: $table.rows, builder: (column) => column);

  GeneratedColumn<String> get mode =>
      $composableBuilder(column: $table.mode, builder: (column) => column);

  GeneratedColumn<String> get checks =>
      $composableBuilder(column: $table.checks, builder: (column) => column);

  GeneratedColumn<int> get openingMinor => $composableBuilder(
    column: $table.openingMinor,
    builder: (column) => column,
  );

  GeneratedColumn<int> get closingMinor => $composableBuilder(
    column: $table.closingMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get failures =>
      $composableBuilder(column: $table.failures, builder: (column) => column);

  GeneratedColumn<int> get cursor =>
      $composableBuilder(column: $table.cursor, builder: (column) => column);

  GeneratedColumn<String> get counts =>
      $composableBuilder(column: $table.counts, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get undoneAt =>
      $composableBuilder(column: $table.undoneAt, builder: (column) => column);
}

class $$StatementImportsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $StatementImportsTable,
          StatementImportRow,
          $$StatementImportsTableFilterComposer,
          $$StatementImportsTableOrderingComposer,
          $$StatementImportsTableAnnotationComposer,
          $$StatementImportsTableCreateCompanionBuilder,
          $$StatementImportsTableUpdateCompanionBuilder,
          (
            StatementImportRow,
            BaseReferences<
              _$LedgerDatabase,
              $StatementImportsTable,
              StatementImportRow
            >,
          ),
          StatementImportRow,
          PrefetchHooks Function()
        > {
  $$StatementImportsTableTableManager(
    _$LedgerDatabase db,
    $StatementImportsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StatementImportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StatementImportsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StatementImportsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> formatId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> fileKind = const Value.absent(),
                Value<String?> periodFrom = const Value.absent(),
                Value<String?> periodTo = const Value.absent(),
                Value<int> rows = const Value.absent(),
                Value<String> mode = const Value.absent(),
                Value<String> checks = const Value.absent(),
                Value<int?> openingMinor = const Value.absent(),
                Value<int?> closingMinor = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> failures = const Value.absent(),
                Value<int> cursor = const Value.absent(),
                Value<String?> counts = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> finishedAt = const Value.absent(),
                Value<int?> undoneAt = const Value.absent(),
              }) => StatementImportsCompanion(
                id: id,
                formatId: formatId,
                accountId: accountId,
                fileKind: fileKind,
                periodFrom: periodFrom,
                periodTo: periodTo,
                rows: rows,
                mode: mode,
                checks: checks,
                openingMinor: openingMinor,
                closingMinor: closingMinor,
                state: state,
                failures: failures,
                cursor: cursor,
                counts: counts,
                createdAt: createdAt,
                finishedAt: finishedAt,
                undoneAt: undoneAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int formatId,
                required String accountId,
                required String fileKind,
                Value<String?> periodFrom = const Value.absent(),
                Value<String?> periodTo = const Value.absent(),
                required int rows,
                required String mode,
                required String checks,
                Value<int?> openingMinor = const Value.absent(),
                Value<int?> closingMinor = const Value.absent(),
                required String state,
                Value<int> failures = const Value.absent(),
                Value<int> cursor = const Value.absent(),
                Value<String?> counts = const Value.absent(),
                required int createdAt,
                Value<int?> finishedAt = const Value.absent(),
                Value<int?> undoneAt = const Value.absent(),
              }) => StatementImportsCompanion.insert(
                id: id,
                formatId: formatId,
                accountId: accountId,
                fileKind: fileKind,
                periodFrom: periodFrom,
                periodTo: periodTo,
                rows: rows,
                mode: mode,
                checks: checks,
                openingMinor: openingMinor,
                closingMinor: closingMinor,
                state: state,
                failures: failures,
                cursor: cursor,
                counts: counts,
                createdAt: createdAt,
                finishedAt: finishedAt,
                undoneAt: undoneAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StatementImportsTable, StatementImportRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LedgerDatabase,
                    $StatementImportsTable,
                    StatementImportRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StatementImportsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $StatementImportsTable,
      StatementImportRow,
      $$StatementImportsTableFilterComposer,
      $$StatementImportsTableOrderingComposer,
      $$StatementImportsTableAnnotationComposer,
      $$StatementImportsTableCreateCompanionBuilder,
      $$StatementImportsTableUpdateCompanionBuilder,
      (
        StatementImportRow,
        BaseReferences<
          _$LedgerDatabase,
          $StatementImportsTable,
          StatementImportRow
        >,
      ),
      StatementImportRow,
      PrefetchHooks Function()
    >;
typedef $$StatementRowsTableCreateCompanionBuilder =
    StatementRowsCompanion Function({
      required String messageId,
      required String accountId,
      required String day,
      required int amountMinor,
      required String direction,
      Value<int?> balanceMinor,
      Value<String?> valueDay,
      required String narration,
      Value<String?> reference,
      Value<int> rowid,
    });
typedef $$StatementRowsTableUpdateCompanionBuilder =
    StatementRowsCompanion Function({
      Value<String> messageId,
      Value<String> accountId,
      Value<String> day,
      Value<int> amountMinor,
      Value<String> direction,
      Value<int?> balanceMinor,
      Value<String?> valueDay,
      Value<String> narration,
      Value<String?> reference,
      Value<int> rowid,
    });

class $$StatementRowsTableFilterComposer
    extends Composer<_$LedgerDatabase, $StatementRowsTable> {
  $$StatementRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get day => $composableBuilder(
    column: $table.day,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get balanceMinor => $composableBuilder(
    column: $table.balanceMinor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get valueDay => $composableBuilder(
    column: $table.valueDay,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get narration => $composableBuilder(
    column: $table.narration,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StatementRowsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $StatementRowsTable> {
  $$StatementRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get day => $composableBuilder(
    column: $table.day,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get balanceMinor => $composableBuilder(
    column: $table.balanceMinor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get valueDay => $composableBuilder(
    column: $table.valueDay,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get narration => $composableBuilder(
    column: $table.narration,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StatementRowsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $StatementRowsTable> {
  $$StatementRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<String> get day =>
      $composableBuilder(column: $table.day, builder: (column) => column);

  GeneratedColumn<int> get amountMinor => $composableBuilder(
    column: $table.amountMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<int> get balanceMinor => $composableBuilder(
    column: $table.balanceMinor,
    builder: (column) => column,
  );

  GeneratedColumn<String> get valueDay =>
      $composableBuilder(column: $table.valueDay, builder: (column) => column);

  GeneratedColumn<String> get narration =>
      $composableBuilder(column: $table.narration, builder: (column) => column);

  GeneratedColumn<String> get reference =>
      $composableBuilder(column: $table.reference, builder: (column) => column);
}

class $$StatementRowsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $StatementRowsTable,
          StatementRowRow,
          $$StatementRowsTableFilterComposer,
          $$StatementRowsTableOrderingComposer,
          $$StatementRowsTableAnnotationComposer,
          $$StatementRowsTableCreateCompanionBuilder,
          $$StatementRowsTableUpdateCompanionBuilder,
          (
            StatementRowRow,
            BaseReferences<
              _$LedgerDatabase,
              $StatementRowsTable,
              StatementRowRow
            >,
          ),
          StatementRowRow,
          PrefetchHooks Function()
        > {
  $$StatementRowsTableTableManager(
    _$LedgerDatabase db,
    $StatementRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StatementRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StatementRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StatementRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<String> day = const Value.absent(),
                Value<int> amountMinor = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<int?> balanceMinor = const Value.absent(),
                Value<String?> valueDay = const Value.absent(),
                Value<String> narration = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StatementRowsCompanion(
                messageId: messageId,
                accountId: accountId,
                day: day,
                amountMinor: amountMinor,
                direction: direction,
                balanceMinor: balanceMinor,
                valueDay: valueDay,
                narration: narration,
                reference: reference,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required String accountId,
                required String day,
                required int amountMinor,
                required String direction,
                Value<int?> balanceMinor = const Value.absent(),
                Value<String?> valueDay = const Value.absent(),
                required String narration,
                Value<String?> reference = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StatementRowsCompanion.insert(
                messageId: messageId,
                accountId: accountId,
                day: day,
                amountMinor: amountMinor,
                direction: direction,
                balanceMinor: balanceMinor,
                valueDay: valueDay,
                narration: narration,
                reference: reference,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StatementRowsTable, StatementRowRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $StatementRowsTable,
                    StatementRowRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StatementRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $StatementRowsTable,
      StatementRowRow,
      $$StatementRowsTableFilterComposer,
      $$StatementRowsTableOrderingComposer,
      $$StatementRowsTableAnnotationComposer,
      $$StatementRowsTableCreateCompanionBuilder,
      $$StatementRowsTableUpdateCompanionBuilder,
      (
        StatementRowRow,
        BaseReferences<_$LedgerDatabase, $StatementRowsTable, StatementRowRow>,
      ),
      StatementRowRow,
      PrefetchHooks Function()
    >;
typedef $$StatementRowImportsTableCreateCompanionBuilder =
    StatementRowImportsCompanion Function({
      required String messageId,
      required int importId,
      required int position,
      required String reading,
      Value<int> rowid,
    });
typedef $$StatementRowImportsTableUpdateCompanionBuilder =
    StatementRowImportsCompanion Function({
      Value<String> messageId,
      Value<int> importId,
      Value<int> position,
      Value<String> reading,
      Value<int> rowid,
    });

class $$StatementRowImportsTableFilterComposer
    extends Composer<_$LedgerDatabase, $StatementRowImportsTable> {
  $$StatementRowImportsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get importId => $composableBuilder(
    column: $table.importId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reading => $composableBuilder(
    column: $table.reading,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StatementRowImportsTableOrderingComposer
    extends Composer<_$LedgerDatabase, $StatementRowImportsTable> {
  $$StatementRowImportsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get importId => $composableBuilder(
    column: $table.importId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reading => $composableBuilder(
    column: $table.reading,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StatementRowImportsTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $StatementRowImportsTable> {
  $$StatementRowImportsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<int> get importId =>
      $composableBuilder(column: $table.importId, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get reading =>
      $composableBuilder(column: $table.reading, builder: (column) => column);
}

class $$StatementRowImportsTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $StatementRowImportsTable,
          StatementRowImportRow,
          $$StatementRowImportsTableFilterComposer,
          $$StatementRowImportsTableOrderingComposer,
          $$StatementRowImportsTableAnnotationComposer,
          $$StatementRowImportsTableCreateCompanionBuilder,
          $$StatementRowImportsTableUpdateCompanionBuilder,
          (
            StatementRowImportRow,
            BaseReferences<
              _$LedgerDatabase,
              $StatementRowImportsTable,
              StatementRowImportRow
            >,
          ),
          StatementRowImportRow,
          PrefetchHooks Function()
        > {
  $$StatementRowImportsTableTableManager(
    _$LedgerDatabase db,
    $StatementRowImportsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StatementRowImportsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StatementRowImportsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$StatementRowImportsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<int> importId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> reading = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StatementRowImportsCompanion(
                messageId: messageId,
                importId: importId,
                position: position,
                reading: reading,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required int importId,
                required int position,
                required String reading,
                Value<int> rowid = const Value.absent(),
              }) => StatementRowImportsCompanion.insert(
                messageId: messageId,
                importId: importId,
                position: position,
                reading: reading,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StatementRowImportsTable, StatementRowImportRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LedgerDatabase,
                    $StatementRowImportsTable,
                    StatementRowImportRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StatementRowImportsTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $StatementRowImportsTable,
      StatementRowImportRow,
      $$StatementRowImportsTableFilterComposer,
      $$StatementRowImportsTableOrderingComposer,
      $$StatementRowImportsTableAnnotationComposer,
      $$StatementRowImportsTableCreateCompanionBuilder,
      $$StatementRowImportsTableUpdateCompanionBuilder,
      (
        StatementRowImportRow,
        BaseReferences<
          _$LedgerDatabase,
          $StatementRowImportsTable,
          StatementRowImportRow
        >,
      ),
      StatementRowImportRow,
      PrefetchHooks Function()
    >;
typedef $$AccountLinksTableCreateCompanionBuilder =
    AccountLinksCompanion Function({
      required String aliasAccountId,
      required String accountId,
      required int createdAt,
      Value<int?> removedAt,
      Value<int> rowid,
    });
typedef $$AccountLinksTableUpdateCompanionBuilder =
    AccountLinksCompanion Function({
      Value<String> aliasAccountId,
      Value<String> accountId,
      Value<int> createdAt,
      Value<int?> removedAt,
      Value<int> rowid,
    });

class $$AccountLinksTableFilterComposer
    extends Composer<_$LedgerDatabase, $AccountLinksTable> {
  $$AccountLinksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get aliasAccountId => $composableBuilder(
    column: $table.aliasAccountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AccountLinksTableOrderingComposer
    extends Composer<_$LedgerDatabase, $AccountLinksTable> {
  $$AccountLinksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get aliasAccountId => $composableBuilder(
    column: $table.aliasAccountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accountId => $composableBuilder(
    column: $table.accountId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AccountLinksTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $AccountLinksTable> {
  $$AccountLinksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get aliasAccountId => $composableBuilder(
    column: $table.aliasAccountId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accountId =>
      $composableBuilder(column: $table.accountId, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get removedAt =>
      $composableBuilder(column: $table.removedAt, builder: (column) => column);
}

class $$AccountLinksTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $AccountLinksTable,
          AccountLinkRow,
          $$AccountLinksTableFilterComposer,
          $$AccountLinksTableOrderingComposer,
          $$AccountLinksTableAnnotationComposer,
          $$AccountLinksTableCreateCompanionBuilder,
          $$AccountLinksTableUpdateCompanionBuilder,
          (
            AccountLinkRow,
            BaseReferences<
              _$LedgerDatabase,
              $AccountLinksTable,
              AccountLinkRow
            >,
          ),
          AccountLinkRow,
          PrefetchHooks Function()
        > {
  $$AccountLinksTableTableManager(_$LedgerDatabase db, $AccountLinksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AccountLinksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AccountLinksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AccountLinksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> aliasAccountId = const Value.absent(),
                Value<String> accountId = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> removedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AccountLinksCompanion(
                aliasAccountId: aliasAccountId,
                accountId: accountId,
                createdAt: createdAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String aliasAccountId,
                required String accountId,
                required int createdAt,
                Value<int?> removedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AccountLinksCompanion.insert(
                aliasAccountId: aliasAccountId,
                accountId: accountId,
                createdAt: createdAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AccountLinksTable, AccountLinkRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $AccountLinksTable,
                    AccountLinkRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AccountLinksTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $AccountLinksTable,
      AccountLinkRow,
      $$AccountLinksTableFilterComposer,
      $$AccountLinksTableOrderingComposer,
      $$AccountLinksTableAnnotationComposer,
      $$AccountLinksTableCreateCompanionBuilder,
      $$AccountLinksTableUpdateCompanionBuilder,
      (
        AccountLinkRow,
        BaseReferences<_$LedgerDatabase, $AccountLinksTable, AccountLinkRow>,
      ),
      AccountLinkRow,
      PrefetchHooks Function()
    >;
typedef $$OwnMovesTableCreateCompanionBuilder = OwnMovesCompanion Function({
  required String debitTxnId,
  required String creditTxnId,
  required bool paired,
  required int decidedAt,
  Value<int> rowid,
});
typedef $$OwnMovesTableUpdateCompanionBuilder = OwnMovesCompanion Function({
  Value<String> debitTxnId,
  Value<String> creditTxnId,
  Value<bool> paired,
  Value<int> decidedAt,
  Value<int> rowid,
});

class $$OwnMovesTableFilterComposer
    extends Composer<_$LedgerDatabase, $OwnMovesTable> {
  $$OwnMovesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get debitTxnId => $composableBuilder(
    column: $table.debitTxnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get creditTxnId => $composableBuilder(
    column: $table.creditTxnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get paired => $composableBuilder(
    column: $table.paired,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get decidedAt => $composableBuilder(
    column: $table.decidedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OwnMovesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $OwnMovesTable> {
  $$OwnMovesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get debitTxnId => $composableBuilder(
    column: $table.debitTxnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get creditTxnId => $composableBuilder(
    column: $table.creditTxnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get paired => $composableBuilder(
    column: $table.paired,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get decidedAt => $composableBuilder(
    column: $table.decidedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OwnMovesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $OwnMovesTable> {
  $$OwnMovesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get debitTxnId => $composableBuilder(
    column: $table.debitTxnId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get creditTxnId => $composableBuilder(
    column: $table.creditTxnId,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get paired =>
      $composableBuilder(column: $table.paired, builder: (column) => column);

  GeneratedColumn<int> get decidedAt =>
      $composableBuilder(column: $table.decidedAt, builder: (column) => column);
}

class $$OwnMovesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $OwnMovesTable,
          OwnMoveRow,
          $$OwnMovesTableFilterComposer,
          $$OwnMovesTableOrderingComposer,
          $$OwnMovesTableAnnotationComposer,
          $$OwnMovesTableCreateCompanionBuilder,
          $$OwnMovesTableUpdateCompanionBuilder,
          (
            OwnMoveRow,
            BaseReferences<_$LedgerDatabase, $OwnMovesTable, OwnMoveRow>,
          ),
          OwnMoveRow,
          PrefetchHooks Function()
        > {
  $$OwnMovesTableTableManager(_$LedgerDatabase db, $OwnMovesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OwnMovesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OwnMovesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OwnMovesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> debitTxnId = const Value.absent(),
                Value<String> creditTxnId = const Value.absent(),
                Value<bool> paired = const Value.absent(),
                Value<int> decidedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OwnMovesCompanion(
                debitTxnId: debitTxnId,
                creditTxnId: creditTxnId,
                paired: paired,
                decidedAt: decidedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String debitTxnId,
                required String creditTxnId,
                required bool paired,
                required int decidedAt,
                Value<int> rowid = const Value.absent(),
              }) => OwnMovesCompanion.insert(
                debitTxnId: debitTxnId,
                creditTxnId: creditTxnId,
                paired: paired,
                decidedAt: decidedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OwnMovesTable, OwnMoveRow>(table),
                  BaseReferences<_$LedgerDatabase, $OwnMovesTable, OwnMoveRow>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OwnMovesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $OwnMovesTable,
      OwnMoveRow,
      $$OwnMovesTableFilterComposer,
      $$OwnMovesTableOrderingComposer,
      $$OwnMovesTableAnnotationComposer,
      $$OwnMovesTableCreateCompanionBuilder,
      $$OwnMovesTableUpdateCompanionBuilder,
      (
        OwnMoveRow,
        BaseReferences<_$LedgerDatabase, $OwnMovesTable, OwnMoveRow>,
      ),
      OwnMoveRow,
      PrefetchHooks Function()
    >;
typedef $$PaymentNotesTableCreateCompanionBuilder =
    PaymentNotesCompanion Function({
      required String txnId,
      required String note,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$PaymentNotesTableUpdateCompanionBuilder =
    PaymentNotesCompanion Function({
      Value<String> txnId,
      Value<String> note,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$PaymentNotesTableFilterComposer
    extends Composer<_$LedgerDatabase, $PaymentNotesTable> {
  $$PaymentNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PaymentNotesTableOrderingComposer
    extends Composer<_$LedgerDatabase, $PaymentNotesTable> {
  $$PaymentNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get txnId => $composableBuilder(
    column: $table.txnId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PaymentNotesTableAnnotationComposer
    extends Composer<_$LedgerDatabase, $PaymentNotesTable> {
  $$PaymentNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get txnId =>
      $composableBuilder(column: $table.txnId, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$PaymentNotesTableTableManager
    extends
        RootTableManager<
          _$LedgerDatabase,
          $PaymentNotesTable,
          PaymentNoteRow,
          $$PaymentNotesTableFilterComposer,
          $$PaymentNotesTableOrderingComposer,
          $$PaymentNotesTableAnnotationComposer,
          $$PaymentNotesTableCreateCompanionBuilder,
          $$PaymentNotesTableUpdateCompanionBuilder,
          (
            PaymentNoteRow,
            BaseReferences<
              _$LedgerDatabase,
              $PaymentNotesTable,
              PaymentNoteRow
            >,
          ),
          PaymentNoteRow,
          PrefetchHooks Function()
        > {
  $$PaymentNotesTableTableManager(_$LedgerDatabase db, $PaymentNotesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PaymentNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PaymentNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PaymentNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> txnId = const Value.absent(),
                Value<String> note = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PaymentNotesCompanion(
                txnId: txnId,
                note: note,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String txnId,
                required String note,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => PaymentNotesCompanion.insert(
                txnId: txnId,
                note: note,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PaymentNotesTable, PaymentNoteRow>(table),
                  BaseReferences<
                    _$LedgerDatabase,
                    $PaymentNotesTable,
                    PaymentNoteRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PaymentNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$LedgerDatabase,
      $PaymentNotesTable,
      PaymentNoteRow,
      $$PaymentNotesTableFilterComposer,
      $$PaymentNotesTableOrderingComposer,
      $$PaymentNotesTableAnnotationComposer,
      $$PaymentNotesTableCreateCompanionBuilder,
      $$PaymentNotesTableUpdateCompanionBuilder,
      (
        PaymentNoteRow,
        BaseReferences<_$LedgerDatabase, $PaymentNotesTable, PaymentNoteRow>,
      ),
      PaymentNoteRow,
      PrefetchHooks Function()
    >;

class $LedgerDatabaseManager {
  final _$LedgerDatabase _db;
  $LedgerDatabaseManager(this._db);
  $$ObservationsTableTableManager get observations =>
      $$ObservationsTableTableManager(_db, _db.observations);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db, _db.accounts);
  $$TxnsTableTableManager get txns => $$TxnsTableTableManager(_db, _db.txns);
  $$EvidenceRowsTableTableManager get evidenceRows =>
      $$EvidenceRowsTableTableManager(_db, _db.evidenceRows);
  $$UpcomingItemsTableTableManager get upcomingItems =>
      $$UpcomingItemsTableTableManager(_db, _db.upcomingItems);
  $$UserDecisionsTableTableManager get userDecisions =>
      $$UserDecisionsTableTableManager(_db, _db.userDecisions);
  $$PeopleTableTableManager get people =>
      $$PeopleTableTableManager(_db, _db.people);
  $$SplitsTableTableManager get splits =>
      $$SplitsTableTableManager(_db, _db.splits);
  $$SplitSharesTableTableManager get splitShares =>
      $$SplitSharesTableTableManager(_db, _db.splitShares);
  $$ManualEntriesTableTableManager get manualEntries =>
      $$ManualEntriesTableTableManager(_db, _db.manualEntries);
  $$CategoryChoicesTableTableManager get categoryChoices =>
      $$CategoryChoicesTableTableManager(_db, _db.categoryChoices);
  $$PayeeProfilesTableTableManager get payeeProfiles =>
      $$PayeeProfilesTableTableManager(_db, _db.payeeProfiles);
  $$PayeeRawKeysTableTableManager get payeeRawKeys =>
      $$PayeeRawKeysTableTableManager(_db, _db.payeeRawKeys);
  $$PersonVpasTableTableManager get personVpas =>
      $$PersonVpasTableTableManager(_db, _db.personVpas);
  $$PersonVpaRefusalsTableTableManager get personVpaRefusals =>
      $$PersonVpaRefusalsTableTableManager(_db, _db.personVpaRefusals);
  $$SplitGroupsTableTableManager get splitGroups =>
      $$SplitGroupsTableTableManager(_db, _db.splitGroups);
  $$GroupMembersTableTableManager get groupMembers =>
      $$GroupMembersTableTableManager(_db, _db.groupMembers);
  $$BlobFilesTableTableManager get blobFiles =>
      $$BlobFilesTableTableManager(_db, _db.blobFiles);
  $$AttachmentsTableTableManager get attachments =>
      $$AttachmentsTableTableManager(_db, _db.attachments);
  $$StatementFormatsTableTableManager get statementFormats =>
      $$StatementFormatsTableTableManager(_db, _db.statementFormats);
  $$StatementImportsTableTableManager get statementImports =>
      $$StatementImportsTableTableManager(_db, _db.statementImports);
  $$StatementRowsTableTableManager get statementRows =>
      $$StatementRowsTableTableManager(_db, _db.statementRows);
  $$StatementRowImportsTableTableManager get statementRowImports =>
      $$StatementRowImportsTableTableManager(_db, _db.statementRowImports);
  $$AccountLinksTableTableManager get accountLinks =>
      $$AccountLinksTableTableManager(_db, _db.accountLinks);
  $$OwnMovesTableTableManager get ownMoves =>
      $$OwnMovesTableTableManager(_db, _db.ownMoves);
  $$PaymentNotesTableTableManager get paymentNotes =>
      $$PaymentNotesTableTableManager(_db, _db.paymentNotes);
}
