part of 'ledger_store.dart';

/// Statement import in the ledger (F4d, plan §7): saved formats, staging an
/// import's rows in one write, deciding them in resumable batches, undo as
/// a revision, "Add all", account links. Rows are recorded through
/// [LedgerStore.record] like any message (plan D1). Nothing here logs a
/// cell, a narration or account digits.
extension StatementStore on LedgerStore {
  // --- Formats -----------------------------------------------------------------

  /// Saves the format of one file shape of one account (F4c R1: the
  /// institution, required, and the account's last 4 are fixed per format),
  /// or updates the one saved for the same shape and account (a new name or
  /// mapping, the owner's confirmation). [mappingJson] is
  /// `StatementMapping.toJson()` encoded: a JSON object with `"v": 2`.
  /// Throws [ArgumentError] for a blank institution or mask, an account type
  /// other than bank, card or wallet, or a mapping that is not v2 JSON.
  Future<StatementFormatRecord> saveStatementFormat({
    required String signature,
    required String name,
    required String institutionId,
    required String accountMask,
    required AccountType accountType,
    required String mappingJson,
    StatementDateColumn dateColumn = StatementDateColumn.transaction,
  }) => _db.transaction(() async {
    await _writeLock();
    final inst = institutionId.trim();
    final mask = accountMask.trim();
    if (inst.isEmpty) throw ArgumentError.value('', 'institutionId', 'required');
    if (mask.isEmpty) throw ArgumentError.value('', 'accountMask', 'required');
    if (accountType == AccountType.unknown) throw ArgumentError.value(accountType, 'accountType');
    if (signature.isEmpty) throw ArgumentError.value('', 'signature', 'required');
    _checkMapping(mappingJson);
    final now = _clock().millisecondsSinceEpoch;
    final had =
        await (_db.select(_db.statementFormats)
              ..where((f) => f.signature.equals(signature) & f.institutionId.equals(inst) & f.accountMask.equals(mask)))
            .getSingleOrNull();
    if (had == null) {
      final id = await _db
          .into(_db.statementFormats)
          .insert(
            StatementFormatsCompanion.insert(
              signature: signature,
              name: name,
              institutionId: inst,
              accountMask: mask,
              accountType: accountType.name,
              mapping: mappingJson,
              dateColumn: Value(dateColumn.name),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return (await statementFormat(id))!;
    }
    await (_db.update(_db.statementFormats)..where((f) => f.id.equals(had.id))).write(
      StatementFormatsCompanion(
        name: Value(name),
        accountType: Value(accountType.name),
        mapping: Value(mappingJson),
        dateColumn: Value(dateColumn.name),
        updatedAt: Value(now),
      ),
    );
    // The owner changed the account's type on its format: their word, so
    // the account's type follows (F4d review M2), whatever it was.
    if (had.accountType != accountType.name) {
      await _forceAccountType(accountIdFor(inst, mask), inst, mask, accountType);
    }
    return (await statementFormat(had.id))!;
  });

  /// The owner corrects account [accountId]'s type (F4d review M2: the
  /// type set from an import or a card bill is never changed otherwise).
  /// Whether two accounts may be one depends on their types, so:
  /// - links between this account and one whose known type now differs are
  ///   **dropped** (marked removed, as [removeAccountLink]; `addAccountLink`
  ///   would have refused them; re-review G4);
  /// - the messages waiting as "recorded on another account?" are decided
  ///   again;
  /// - statement rows that are a payment by themselves near this account's
  ///   payments (same amount and direction, within 3 days, on another
  ///   account) are decided again from scratch (withdrawn, then their kept
  ///   reading), so a second payment the wrong type caused goes back to
  ///   the question (re-review G3). A row the owner decided keeps it.
  /// Throws [ArgumentError] for `unknown`, [StateError] for an account the
  /// ledger does not have.
  Future<void> setAccountType(String accountId, AccountType type) async {
    if (type == AccountType.unknown) throw ArgumentError.value(type, 'type');
    final changed = await _db.transaction(() async {
      await _writeLock();
      final a = await (_db.select(_db.accounts)..where((x) => x.id.equals(accountId))).getSingleOrNull();
      if (a == null) throw StateError('no such account');
      if (a.type == type.name) return false;
      await _forceAccountType(accountId, a.institutionId, a.mask ?? '', type);
      final links = await (_db.select(_db.accountLinks)..where(
            (l) => l.removedAt.isNull() & (l.aliasAccountId.equals(accountId) | l.accountId.equals(accountId)),
          ))
          .get();
      for (final l in links) {
        final other = l.aliasAccountId == accountId ? l.accountId : l.aliasAccountId;
        final o = await (_db.select(_db.accounts)..where((x) => x.id.equals(other))).getSingleOrNull();
        if (o == null || !typesDiffer(type, AccountType.values.byName(o.type))) continue;
        await (_db.update(_db.accountLinks)..where(
              (x) => x.aliasAccountId.equals(l.aliasAccountId) & x.accountId.equals(l.accountId),
            ))
            .write(AccountLinksCompanion(removedAt: Value(_clock().millisecondsSinceEpoch)));
      }
      return true;
    });
    // The same type again changes nothing (re-review 2: no churn).
    if (!changed) return;
    await _rerecordReviews(reviewOtherAccount);
    await _repairRowsNear(accountId);
  }

  /// Statement rows that are their payment's only evidence, with no
  /// decision of the owner's, on another account than [accountId], near
  /// one of [accountId]'s posted payments (same amount and direction,
  /// within [statementWindowDays] calendar days): each decided again from
  /// scratch. One scan of the rows' observations (an owner action, rare).
  Future<void> _repairRowsNear(String accountId) async {
    final payments = await (_db.select(
      _db.txns,
    )..where((t) => t.accountId.equals(accountId) & t.state.equals(TxnState.posted.name))).get();
    if (payments.isEmpty) return;
    final byAmount = <int, List<TxnRow>>{};
    for (final t in payments) {
      (byAmount[t.amountMinor] ??= []).add(t);
    }
    final rows =
        await (_db.select(_db.observations)
              ..where((o) => o.messageId.like('stmt:%') & o.txnId.isNotNull() & o.amountMinor.isIn(byAmount.keys))
              ..orderBy([(o) => OrderingTerm(expression: o.messageId)]))
            .get();
    for (final r in rows) {
      final o = _record(r).observation;
      final at = o.occurredAt;
      if (at == null || accountOf(o)?.id == accountId) continue;
      final near = byAmount[r.amountMinor]!.any(
        (t) =>
            t.direction == o.direction?.name &&
            t.id != r.txnId &&
            _calendarDayGap(DateTime.fromMillisecondsSinceEpoch(t.occurredAt, isUtc: true), at) <= statementWindowDays,
      );
      if (!near || await userDecision(r.messageId) != null) continue;
      final others = await (_db.select(
        _db.evidenceRows,
      )..where((e) => e.txnId.equals(r.txnId!) & e.removedAt.isNull() & e.messageId.equals(r.messageId).not())).get();
      if (others.isNotEmpty) continue;
      await _db.transaction(() async {
        await _writeLock();
        // Only when the row would be decided otherwise than as its own
        // payment: a separate payment keeps its id, its category, label and
        // split (re-review 2).
        if (await _decidesAsNew(r.messageId, o, r.reader)) return;
        final now = _clock();
        final w = withdrawnStatementReading(o);
        await _decideAndApply(r.messageId, w, now, (mem) => mem.record(r.messageId, w, reader: r.reader));
        await _decideAndApply(r.messageId, o, now, (mem) => mem.record(r.messageId, o, reader: r.reader));
      });
    }
  }

  Future<void> _forceAccountType(String id, String? institutionId, String mask, AccountType type) async {
    await _setAccountType(id, institutionId, mask, type);
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(AccountsCompanion(type: Value(type.name)));
  }

  Future<StatementFormatRecord?> statementFormat(int id) async {
    final r = await (_db.select(_db.statementFormats)..where((f) => f.id.equals(id))).getSingleOrNull();
    return r == null ? null : _format(r);
  }

  /// The formats saved for file shape [signature] (one per account).
  Future<List<StatementFormatRecord>> statementFormatsBySignature(String signature) async => [
    for (final r
        in await (_db.select(_db.statementFormats)
              ..where((f) => f.signature.equals(signature))
              ..orderBy([(f) => OrderingTerm(expression: f.id)]))
            .get())
      _format(r),
  ];

  // --- Imports -------------------------------------------------------------------

  /// Stages an import of [rows] (oldest first; they are kept in that order,
  /// stably by day) of format [formatId] in [mode], in one write: the
  /// import, each row (a row already stored keeps its row and gains this
  /// import), and its reading for this import. Nothing is decided here
  /// (the job does it: [decideImportRows]). The account gets the format's
  /// type if it has none yet. Returns the import's id.
  ///
  /// Every row must be a statement row of this format's account and mode:
  /// message id `stmt:…`, source statement, the format's institution, a
  /// parsed transaction reading with a checked amount above zero, the
  /// format's last 4, and the reader `formatRecord.readerFor(mode)`; one
  /// message id at most once. Otherwise [ArgumentError], and nothing is
  /// written.
  Future<int> stageImport({
    required int formatId,
    required StatementImportMode mode,
    required String fileKind,
    required List<StatementRowInput> rows,
    DateTime? periodFrom,
    DateTime? periodTo,
    String checksJson = '{}',
    int? openingMinor,
    int? closingMinor,
  }) => _stageImport(
    formatId: formatId,
    mode: mode,
    fileKind: fileKind,
    rows: rows,
    periodFrom: periodFrom,
    periodTo: periodTo,
    checksJson: checksJson,
    openingMinor: openingMinor,
    closingMinor: closingMinor,
    verifyKeys: true,
  );

  /// [stageImport] without the key check: for tests whose rows have short,
  /// readable ids (`stmt:a`) only. Never called from `lib/` (the analyzer
  /// flags any use outside tests; F4e re-review M5).
  @visibleForTesting
  Future<int> stageImportUnverified({
    required int formatId,
    required StatementImportMode mode,
    required String fileKind,
    required List<StatementRowInput> rows,
    DateTime? periodFrom,
    DateTime? periodTo,
    String checksJson = '{}',
    int? openingMinor,
    int? closingMinor,
  }) => _stageImport(
    formatId: formatId,
    mode: mode,
    fileKind: fileKind,
    rows: rows,
    periodFrom: periodFrom,
    periodTo: periodTo,
    checksJson: checksJson,
    openingMinor: openingMinor,
    closingMinor: closingMinor,
    verifyKeys: false,
  );

  Future<int> _stageImport({
    required int formatId,
    required StatementImportMode mode,
    required String fileKind,
    required List<StatementRowInput> rows,
    DateTime? periodFrom,
    DateTime? periodTo,
    required String checksJson,
    int? openingMinor,
    int? closingMinor,
    required bool verifyKeys,
  }) => _db.transaction(() async {
    await _writeLock();
    final format = await statementFormat(formatId);
    if (format == null) throw ArgumentError.value(formatId, 'formatId', 'no such format');
    _checkChecks(checksJson);
    final reader = format.readerFor(mode);
    final seen = <String>{};
    final ordered = <(StatementRowInput, Observation, String)>[];
    for (final r in rows) {
      final m = r.message;
      final o = r.reading.withMessage(m);
      final ok =
          m.id.startsWith(statementMessagePrefix) &&
          m.source == MessageSource.statement &&
          m.institutionId == format.institutionId &&
          o.parser == reader &&
          o.movesMoney &&
          o.amountChecked &&
          (o.amountMinor ?? 0) > 0 &&
          o.direction != null &&
          o.accountLast4?.trim() == format.accountMask &&
          o.occurredAt != null;
      if (!ok) throw ArgumentError('a row does not belong to this format, account or mode');
      if (!seen.add(m.id)) throw ArgumentError('a row is in the import twice');
      ordered.add((r, o, statementDay(o.occurredAt!)));
    }
    final byDay = [for (var i = 0; i < ordered.length; i++) (i, ordered[i])]
      ..sort((a, b) {
        final c = a.$2.$3.compareTo(b.$2.$3);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    // Every row's key is made again here from its own fields and the
    // format's account (D4: `v1|account|day|direction|paise|balance or -`
    // and the ordinal of identical tuples before it, oldest first; F4e
    // review M5): an id that does not match its row is refused.
    if (verifyKeys) {
      final seen = <String, int>{};
      for (final (_, (input, o, day)) in byDay) {
        final t = [
          'v1',
          format.accountId,
          day,
          o.direction == Direction.debit ? 'debit' : 'credit',
          '${o.amountMinor}',
          input.balanceMinor == null ? '-' : '${input.balanceMinor}',
        ].join('|');
        final ordinal = seen[t] ?? 0;
        seen[t] = ordinal + 1;
        final key = sha256.convert(utf8.encode('$t|$ordinal')).toString().substring(0, 32);
        if (input.message.id != '$statementMessagePrefix$key') throw ArgumentError("a row's id does not match it");
      }
    }
    final now = _clock().millisecondsSinceEpoch;
    final id = await _db
        .into(_db.statementImports)
        .insert(
          StatementImportsCompanion.insert(
            formatId: format.id,
            accountId: format.accountId,
            fileKind: fileKind,
            periodFrom: Value(periodFrom == null ? null : statementDay(periodFrom)),
            periodTo: Value(periodTo == null ? null : statementDay(periodTo)),
            rows: rows.length,
            mode: mode.name,
            checks: checksJson,
            openingMinor: Value(openingMinor),
            closingMinor: Value(closingMinor),
            state: StatementImportState.staged.name,
            createdAt: now,
          ),
        );
    for (var p = 0; p < byDay.length; p++) {
      final (input, o, day) = byDay[p].$2;
      await _db
          .into(_db.statementRows)
          .insert(
            StatementRowsCompanion.insert(
              messageId: input.message.id,
              accountId: format.accountId,
              day: day,
              amountMinor: o.amountMinor!,
              direction: o.direction!.name,
              balanceMinor: Value(input.balanceMinor),
              valueDay: Value(input.valueDay == null ? null : statementDay(input.valueDay!)),
              narration: input.message.body,
              reference: Value(o.reference),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      await _db
          .into(_db.statementRowImports)
          .insert(
            StatementRowImportsCompanion.insert(
              messageId: input.message.id,
              importId: id,
              position: p,
              reading: jsonEncode(o.toJson()),
            ),
          );
    }
    await _setAccountType(format.accountId, format.institutionId, format.accountMask, format.accountType);
    return id;
  });

  /// How [rows] (a new file of format [formatId], not staged yet) differ
  /// from what earlier live imports of the same account hold where their
  /// periods overlap (plan §3.6.4): rows added or missing there, rows with
  /// the same key and another narration, and whether an overlapping
  /// import's format dates its rows by another column (R4). Null when
  /// nothing differs (no overlap, or the same rows again). Counts only;
  /// read-only. Indexed by account and day.
  Future<StatementOverlap?> statementOverlap(int formatId, List<StatementRowInput> rows) async {
    final format = await statementFormat(formatId);
    if (format == null) throw ArgumentError.value(formatId, 'formatId', 'no such format');
    if (rows.isEmpty) return null;
    final days = [for (final r in rows) statementDay(r.message.sentAt)]..sort();
    final from = days.first;
    final to = days.last;
    final imports =
        await (_db.select(_db.statementImports)
              ..where(
                (i) => i.accountId.equals(format.accountId) & i.state.isNotIn(const ['undoing', 'undone']),
              )
              ..orderBy([(i) => OrderingTerm(expression: i.id)]))
            .get();
    final ranges = <(String, String)>[];
    final covering = <int>[];
    // The earlier imports' last days: a statement downloaded mid-day ends
    // with a partial day, so the next one adds rows there (F4e review M4).
    final lastDays = <String>{};
    var differ = false;
    for (final i in imports) {
      var pf = i.periodFrom;
      var pt = i.periodTo;
      if (pf == null || pt == null) {
        final span = await _db
            .customSelect(
              'SELECT min(r.day) AS lo, max(r.day) AS hi FROM statement_rows r '
              'JOIN statement_row_imports ri ON ri.message_id = r.message_id WHERE ri.import_id = ?1',
              variables: [Variable.withInt(i.id)],
              readsFrom: {_db.statementRows, _db.statementRowImports},
            )
            .getSingle();
        pf = span.read<String?>('lo');
        pt = span.read<String?>('hi');
        if (pf == null || pt == null) continue;
      }
      final lo = pf.compareTo(from) > 0 ? pf : from;
      final hi = pt.compareTo(to) < 0 ? pt : to;
      if (lo.compareTo(hi) > 0) continue;
      ranges.add((lo, hi));
      covering.add(i.id);
      lastDays.add(pt);
      final f = await statementFormat(i.formatId);
      if (f != null && f.dateColumn != format.dateColumn) differ = true;
    }
    if (ranges.isEmpty) return null;
    bool inside(String day) => ranges.any((r) => day.compareTo(r.$1) >= 0 && day.compareTo(r.$2) <= 0);
    final stored = <String, StatementRowRow>{};
    for (final (lo, hi) in ranges) {
      final found = await _db
          .customSelect(
            'SELECT r.* FROM statement_rows r WHERE r.account_id = ?1 AND r.day BETWEEN ?2 AND ?3 '
            'AND EXISTS (SELECT 1 FROM statement_row_imports ri JOIN statement_imports i ON i.id = ri.import_id '
            "WHERE ri.message_id = r.message_id AND i.state NOT IN ('undoing', 'undone'))",
            variables: [Variable.withString(format.accountId), Variable.withString(lo), Variable.withString(hi)],
            readsFrom: {_db.statementRows, _db.statementRowImports, _db.statementImports},
          )
          .get();
      for (final r in found) {
        final row = _db.statementRows.map(r.data);
        stored[row.messageId] = row;
      }
    }
    final fresh = {
      for (final r in rows)
        if (inside(statementDay(r.message.sentAt))) r.message.id: r,
    };
    var changed = 0;
    final addedMoves = <(String, String, int)>[];
    for (final MapEntry(key: id, value: r) in fresh.entries) {
      final had = stored[id];
      if (had == null) {
        addedMoves.add((statementDay(r.message.sentAt), r.reading.direction!.name, r.reading.amountMinor!));
      } else if (had.narration != r.message.body) {
        changed++;
      }
    }
    final missingMoves = [
      for (final row in stored.values)
        if (!fresh.containsKey(row.messageId)) (row.day, row.direction, row.amountMinor),
    ];
    var otherKeys = 0;
    final pool = [...missingMoves];
    for (final m in addedMoves) {
      final i = pool.indexOf(m);
      if (i >= 0) {
        pool.removeAt(i);
        otherKeys++;
      }
    }
    // Rows only added, and only on an earlier import's last day: that day
    // was partial; expected, not a difference.
    if (missingMoves.isEmpty && changed == 0) addedMoves.removeWhere((m) => lastDays.contains(m.$1));
    if (addedMoves.isEmpty && missingMoves.isEmpty && changed == 0 && !differ) return null;
    final allDays = [for (final r in ranges) ...[r.$1, r.$2]]..sort();
    return StatementOverlap(
      from: allDays.first,
      to: allDays.last,
      importIds: covering,
      added: addedMoves.length,
      missing: missingMoves.length,
      changed: changed,
      otherKeys: otherKeys,
      dateColumnsDiffer: differ,
    );
  }

  Future<StatementImportRecord?> statementImport(int id) async {
    final r = await (_db.select(_db.statementImports)..where((i) => i.id.equals(id))).getSingleOrNull();
    return r == null ? null : _import(r);
  }

  /// Every import, newest first.
  Future<List<StatementImportRecord>> statementImports() async => [
    for (final r in await (_db.select(_db.statementImports)..orderBy([(i) => OrderingTerm.desc(i.id)])).get())
      _import(r),
  ];

  /// Import [importId]'s rows from position [from] (at most [limit]), in
  /// order, as the messages and readings the decide job records.
  Future<List<(SourceMessage, Observation)>> importRows(int importId, {int from = 0, int? limit}) async {
    final imp = await statementImport(importId);
    if (imp == null) return const [];
    final format = await statementFormat(imp.formatId);
    final q =
        _db.select(_db.statementRowImports).join([
            innerJoin(_db.statementRows, _db.statementRows.messageId.equalsExp(_db.statementRowImports.messageId)),
          ])
          ..where(
            _db.statementRowImports.importId.equals(importId) &
                _db.statementRowImports.position.isBiggerOrEqualValue(from),
          )
          ..orderBy([OrderingTerm(expression: _db.statementRowImports.position)]);
    if (limit != null) q.limit(limit);
    return [
      for (final r in await q.get())
        _rowMessage(r.readTable(_db.statementRows), r.readTable(_db.statementRowImports), format),
    ];
  }

  /// [importRows], but a membership reading that cannot be read is null.
  Future<List<(SourceMessage, Observation?)>> _importRowsLenient(int importId, {int from = 0, int? limit}) async {
    final imp = await statementImport(importId);
    if (imp == null) return const [];
    final format = await statementFormat(imp.formatId);
    final q = _db.select(_db.statementRowImports).join([
      innerJoin(_db.statementRows, _db.statementRows.messageId.equalsExp(_db.statementRowImports.messageId)),
    ])
      ..where(_db.statementRowImports.importId.equals(importId) & _db.statementRowImports.position.isBiggerOrEqualValue(from))
      ..orderBy([OrderingTerm(expression: _db.statementRowImports.position)]);
    if (limit != null) q.limit(limit);
    return [
      for (final r in await q.get())
        _rowMessageLenient(r.readTable(_db.statementRows), r.readTable(_db.statementRowImports), format),
    ];
  }

  /// Decides up to [max] more rows of import [importId] from its cursor
  /// (resumable: a row recorded again is a `Skip`), saving the cursor after
  /// each. When the last is decided, the import is `done` with its counts.
  /// An import being undone or undone is left alone.
  ///
  /// Imports and undos run in one lane (F4d review M1): while another
  /// import is deciding or undoing, this throws [StatementLaneBusy] and
  /// changes nothing. [unfinishedImports] lists what to resume.
  Future<StatementProgress> decideImportRows(int importId, {int max = 100}) async {
    final imp = await statementImport(importId);
    if (imp == null) throw StateError('no such import');
    if (imp.state == StatementImportState.undoing || imp.state == StatementImportState.undone) {
      return (done: imp.cursor, total: imp.rows);
    }
    if (imp.state == StatementImportState.done) return (done: imp.rows, total: imp.rows);
    // A failed import is not decided again (Undo is what is left).
    if (imp.state == StatementImportState.failed) return (done: imp.cursor, total: imp.rows);
    await _claimLane(importId, StatementImportState.deciding);
    var cursor = imp.cursor;
    // Nearby re-decides once per chunk, not once per row (F4d re-review).
    _deferNearby++;
    try {
      for (final (m, o) in await importRows(importId, from: cursor, limit: max)) {
        await record(m, o);
        cursor++;
        await _setImport(importId, cursor: cursor);
      }
    } finally {
      _deferNearby--;
    }
    if (_deferNearby == 0) await _flushNearby();
    // A batch done: the failures counted so far were passing (F4e re-review).
    if (imp.failures > 0) await _setImport(importId, failures: 0);
    if (cursor >= imp.rows) {
      final counts = await statementCounts(importId);
      await _setImport(importId, state: StatementImportState.done, counts: counts, finishedAt: _clock(), failures: 0);
    }
    return (done: cursor, total: imp.rows);
  }

  /// Import [importId]'s result now, from its rows' current decisions.
  Future<StatementCounts> statementCounts(int importId) async {
    final ids = [
      for (final r in await (_db.select(_db.statementRowImports)..where((x) => x.importId.equals(importId))).get())
        r.messageId,
    ];
    var matched = 0, added = 0, review = 0, other = 0;
    for (final id in ids) {
      final o = await observation(id);
      if (o == null) {
        other++;
      } else if (o.decision == 'review') {
        review++;
      } else if (o.txnId case final t?) {
        final others = await (_db.select(
          _db.evidenceRows,
        )..where((e) => e.txnId.equals(t) & e.removedAt.isNull() & e.messageId.equals(id).not())).get();
        others.isEmpty ? added++ : matched++;
      } else {
        other++;
      }
    }
    return StatementCounts(rows: ids.length, matched: matched, added: added, review: review, other: other);
  }

  /// What "Add all" would post for import [importId], by direction: its
  /// rows waiting as "not on any message" now (the dialog's one line, so a
  /// swapped mapping shows before it posts; F4f re-review). Counts only, in
  /// one grouped query (F4g review nit).
  Future<({int moneyOut, int moneyIn})> addAllSummary(int importId) async {
    final rows = await _db
        .customSelect(
          "SELECT json_extract(o.json, '\$.direction') AS d, COUNT(*) AS n FROM statement_row_imports ri "
          'JOIN observations o ON o.message_id = ri.message_id '
          "WHERE ri.import_id = ? AND o.decision = 'review' AND o.reason = ? GROUP BY d",
          variables: [Variable.withInt(importId), Variable.withString(reviewNotOnAnyMessage)],
          readsFrom: {_db.statementRowImports, _db.observations},
        )
        .get();
    final by = {for (final r in rows) r.read<String?>('d'): r.read<int>('n')};
    return (moneyOut: by[Direction.debit.name] ?? 0, moneyIn: by[Direction.credit.name] ?? 0);
  }

  /// "Add all as payments" (owner answer 3) for import [importId]: each row
  /// waiting in Review as "not on any message" is decided again first (a
  /// checked import or a message may have posted it since: F4c R2), and
  /// only a row still waiting so is settled **It's a payment**. Returns how
  /// many were settled.
  Future<int> addAllStatementRows(int importId) async {
    var settled = 0;
    for (final (m, _) in await importRows(importId)) {
      final before = await observation(m.id);
      if (before == null || before.decision != 'review' || before.reason != reviewNotOnAnyMessage) continue;
      await _rerecord(m.id);
      final now = await observation(m.id);
      if (now?.decision != 'review' || now?.reason != reviewNotOnAnyMessage) continue;
      await settle(m.id, const ItsPayment());
      settled++;
    }
    return settled;
  }

  // --- Undo (a revision, plan D11) ---------------------------------------------

  /// Starts undoing import [importId]: its state is `undoing` and its cursor
  /// starts again; [undoImportRows] then withdraws its rows. In the one
  /// lane with imports: [StatementLaneBusy] while another import is
  /// deciding or undoing.
  Future<void> beginUndo(int importId) async {
    final imp = await statementImport(importId);
    if (imp == null) throw StateError('no such import');
    if (imp.state == StatementImportState.undone || imp.state == StatementImportState.undoing) return;
    await _claimLane(importId, StatementImportState.undoing, cursor: 0);
    // Undo again after a failed import or a failed undo: a fresh count.
    if (imp.failures > 0) await _setImport(importId, failures: 0);
  }

  /// The decide run of import [importId] failed on an unexpected error: one
  /// more failure; at [maxImportFailures] the import is `failed`, which
  /// holds no lane and is not resumed (Undo still works). Returns the
  /// import as it is now (F4e review I2).
  Future<StatementImportRecord> noteImportFailure(int importId) => _db.transaction(() async {
    await _writeLock();
    final imp = await statementImport(importId);
    if (imp == null) throw StateError('no such import');
    final n = imp.failures + 1;
    // An undo that keeps failing ends failed too: the lane is released, the
    // rows withdrawn so far stay withdrawn, and Undo starts it again (F4e
    // re-review).
    final fail = n >= maxImportFailures;
    await _setImport(importId, failures: n, state: fail ? StatementImportState.failed : null);
    return (await statementImport(importId))!;
  });

  /// Imports not finished (staged, deciding, undoing), oldest first: what
  /// the job resumes, also after a restore (the job's own run record is
  /// device-only KV and does not travel; F4d review M4).
  Future<List<StatementImportRecord>> unfinishedImports() async => [
    for (final r
        in await (_db.select(_db.statementImports)
              ..where((i) => i.state.isIn([for (final s in ['staged', 'deciding', 'undoing']) s]))
              ..orderBy([(i) => OrderingTerm(expression: i.id)]))
            .get())
      _import(r),
  ];

  /// Moves import [importId] to [state] unless another import is deciding
  /// or undoing ([StatementLaneBusy]); one write, so two engines cannot
  /// both claim the lane.
  Future<void> _claimLane(int importId, StatementImportState state, {int? cursor}) => _db.transaction(() async {
    await _writeLock();
    final other =
        await (_db.select(_db.statementImports)
              ..where((i) => i.state.isIn(const ['deciding', 'undoing']) & i.id.equals(importId).not())
              ..limit(1))
            .getSingleOrNull();
    if (other != null) throw StatementLaneBusy(other.id);
    await _setImport(importId, state: state, cursor: cursor);
  });

  /// The rows of import [importId] that no other live import (not undoing
  /// or undone) has, in order: the ones its undo withdraws. [from] and
  /// [limit] bound the positions looked at (one batch of an undo).
  Future<List<String>> rowsOnlyIn(int importId, {int from = 0, int? limit}) async {
    final rows = await _db
        .customSelect(
          'SELECT ri.message_id FROM statement_row_imports ri WHERE ri.import_id = ?1 '
          'AND ri.position >= ?2 AND ri.position < ?3 '
          'AND NOT EXISTS (SELECT 1 FROM statement_row_imports o JOIN statement_imports i ON i.id = o.import_id '
          "WHERE o.message_id = ri.message_id AND o.import_id <> ?1 AND i.state NOT IN ('undoing', 'undone')) "
          'ORDER BY ri.position',
          variables: [
            Variable.withInt(importId),
            Variable.withInt(from),
            Variable.withInt(limit == null ? 1 << 62 : from + limit),
          ],
          readsFrom: {_db.statementRowImports, _db.statementImports},
        )
        .get();
    return [for (final r in rows) r.read<String>('message_id')];
  }

  /// Withdraws up to [max] more of import [importId]'s rows from its cursor
  /// (it must be undoing): each row only it has gets its withdrawn reading
  /// (`withdrawnStatementReading`), so its payment is voided unless other
  /// evidence backs it (splits, receipts and categories follow the existing
  /// rules); rows another live import has stay. When the last is done the
  /// import is `undone`. Resumable.
  Future<StatementProgress> undoImportRows(int importId, {int max = 100}) async {
    final imp = await statementImport(importId);
    if (imp == null) throw StateError('no such import');
    if (imp.state == StatementImportState.undone) return (done: imp.rows, total: imp.rows);
    if (imp.state != StatementImportState.undoing) throw StateError('the import is not being undone');
    final only = (await rowsOnlyIn(importId, from: imp.cursor, limit: max)).toSet();
    var cursor = imp.cursor;
    for (final (m, read) in await _importRowsLenient(importId, from: cursor, limit: max)) {
      // A reading this import saved that cannot be read (a damaged row, the
      // reason a decide failed): the row's stored reading instead; none
      // (never recorded): nothing to withdraw.
      final o = read ?? (await observation(m.id))?.observation;
      if (o == null) {
        // Nothing recorded for it.
      } else if (only.contains(m.id)) {
        // Any of the row's readings will do: a withdrawn reading moves no
        // money and always replaces the kept one.
        await record(m, withdrawnStatementReading(o));
      } else {
        await _yieldTrust(m, importId, o.parser);
      }
      cursor++;
      await _setImport(importId, cursor: cursor);
    }
    if (imp.failures > 0) await _setImport(importId, failures: 0);
    if (cursor >= imp.rows) {
      await _setImport(importId, state: StatementImportState.undone, undoneAt: _clock());
    }
    return (done: cursor, total: imp.rows);
  }

  /// A row import [importId] (reader [reader]) shares with live imports:
  /// when its kept reading is this import's and no live import reads it so,
  /// it takes a live import's reading (F4d review I1: the undone import's
  /// trust goes with it). A checked one replaces it directly; a match-only
  /// one only after the kept reading is withdrawn (R6 would keep the
  /// checked one), so the row then attaches or waits, never posts alone.
  Future<void> _yieldTrust(SourceMessage m, int importId, String reader) async {
    final stored = await observation(m.id);
    if (stored == null || stored.reader != reader) return;
    final live = [
      for (final r
          in await _db
              .customSelect(
                'SELECT ri.reading FROM statement_row_imports ri JOIN statement_imports i ON i.id = ri.import_id '
                "WHERE ri.message_id = ?1 AND ri.import_id <> ?2 AND i.state NOT IN ('undoing', 'undone') "
                'ORDER BY ri.import_id',
                variables: [Variable.withString(m.id), Variable.withInt(importId)],
                readsFrom: {_db.statementRowImports, _db.statementImports},
              )
              .get())
        Observation.fromJson(jsonDecode(r.read<String>('reading')) as Map<String, Object?>),
    ];
    if (live.isEmpty || live.any((x) => x.parser == reader)) return;
    final best = live.firstWhere((x) => isCheckedStatementReader(x.parser), orElse: () => live.first);
    if (!isCheckedStatementReader(best.parser)) await record(m, withdrawnStatementReading(stored.observation));
    await record(m, best);
  }

  // --- Rows, reviews and links -------------------------------------------------

  /// Stored statement row [messageId] (its narration is the row's "message
  /// text"), or null.
  Future<StatementRowRecord?> statementRow(String messageId) async {
    final r = await (_db.select(_db.statementRows)..where((x) => x.messageId.equals(messageId))).getSingleOrNull();
    if (r == null) return null;
    final imports = [
      for (final x
          in await (_db.select(_db.statementRowImports)
                ..where((x) => x.messageId.equals(messageId))
                ..orderBy([(x) => OrderingTerm(expression: x.importId)]))
              .get())
        x.importId,
    ];
    return StatementRowRecord(
      messageId: r.messageId,
      accountId: r.accountId,
      day: r.day,
      amountMinor: r.amountMinor,
      direction: Direction.values.byName(r.direction),
      balanceMinor: r.balanceMinor,
      valueDay: r.valueDay,
      narration: r.narration,
      reference: r.reference,
      importIds: imports,
    );
  }

  // --- Enrichment (F4g) -----------------------------------------------------

  /// Statement rows the names pass may name (F4g), newest first: rows
  /// waiting in Review, and rows of posted payments only statements back
  /// (no message, no hand entry). With each, its narration, direction and
  /// the name and category its reading has now (null before a name).
  Future<List<StatementNameCandidate>> statementRowsToName() async {
    final rows = await _db
        .customSelect(
          'SELECT o.message_id AS m, o.json AS j, r.narration AS n FROM observations o '
          'JOIN statement_rows r ON r.message_id = o.message_id '
          "WHERE o.message_id LIKE 'stmt:%' AND (o.decision = 'review' OR (o.txn_id IS NOT NULL AND o.txn_id IN ("
          "SELECT e.txn_id FROM evidence e JOIN txns t ON t.id = e.txn_id AND t.state = 'posted' "
          "WHERE e.removed_at IS NULL GROUP BY e.txn_id HAVING SUM(e.source != 'statement') = 0))) "
          'ORDER BY r.day DESC, o.message_id DESC',
          readsFrom: {_db.observations, _db.statementRows, _db.evidenceRows, _db.txns},
        )
        .get();
    return [
      for (final r in rows)
        if (Observation.fromJson(jsonDecode(r.read<String>('j')) as Map<String, Object?>) case final o
            when o.movesMoney && o.direction != null)
          StatementNameCandidate(
            messageId: r.read<String>('m'),
            narration: r.read<String>('n'),
            direction: o.direction!,
            merchant: o.merchantSuggestion,
            category: o.categorySuggestion,
          ),
    ];
  }

  /// A cheap fingerprint of what [statementRowsToName] may list (F4g
  /// re-review): the statement rows waiting in Review (their count and the
  /// sum of their row ids, on the review index) and how many evidence links were ever
  /// removed (a payment losing its message, "Not a payment", a re-read
  /// that detaches, a voided candidate). New links (a late SMS) only take
  /// rows off the list, so they leave it as it is.
  Future<String> statementNamesFingerprint() async {
    final r = await _db
        .customSelect(
          "SELECT (SELECT COUNT(*) FROM observations WHERE decision = 'review' AND message_id LIKE 'stmt:%') AS n, "
          // A sum of the rows' ids, so a row leaving while another enters
          // still changes it (F4h review nit).
          "(SELECT TOTAL(rowid) FROM observations WHERE decision = 'review' AND message_id LIKE 'stmt:%') AS m, "
          '(SELECT COUNT(*) FROM evidence WHERE removed_at IS NOT NULL) AS x',
          readsFrom: {_db.observations, _db.evidenceRows},
        )
        .getSingle();
    return '${r.read<int>('n')}|${r.read<double>('m').toInt()}|${r.read<int>('x')}';
  }

  /// The names pass's display fields for statement row [messageId]: its
  /// reading keeps every other field and is decided again (the same
  /// payment, refreshed), and its stored readings carry them too. Null
  /// clears. Display fields only (ADR-003).
  Future<void> nameStatementRow(String messageId, {String? merchant, String? category}) => _db.transaction(() async {
    await _writeLock();
    Map<String, Object?> named(String json) => {
      ...(jsonDecode(json) as Map<String, Object?>),
      'merchantSuggestion': merchant,
      'categorySuggestion': category,
    };
    for (final x in await (_db.select(_db.statementRowImports)..where((x) => x.messageId.equals(messageId))).get()) {
      await (_db.update(_db.statementRowImports)
            ..where((y) => y.messageId.equals(messageId) & y.importId.equals(x.importId)))
          .write(StatementRowImportsCompanion(reading: Value(jsonEncode(named(x.reading)))));
    }
    final r = await (_db.select(_db.observations)..where((o) => o.messageId.equals(messageId))).getSingleOrNull();
    if (r == null) return;
    final o = Observation.fromJson(named(r.json));
    await (_db.update(_db.observations)..where((x) => x.messageId.equals(messageId))).write(
      ObservationsCompanion(json: Value(jsonEncode(o.toJson()))),
    );
    await _decideAndApply(messageId, o, _clock(), (mem) => mem.record(messageId, o, reader: r.reader));
  });

  /// Per import, its rows and how many of them a message backs now: the
  /// row's payment has live evidence from an SMS, an email or a
  /// notification (never another statement or a hand entry). One grouped
  /// query, read fresh each time (F4g review I3: never the counts frozen
  /// when the import finished).
  Future<Map<int, ({int rows, int covered})>> statementCoverageCounts() async {
    final rows = await _db
        .customSelect(
          'SELECT ri.import_id AS i, COUNT(*) AS n, SUM(CASE WHEN EXISTS ('
          'SELECT 1 FROM evidence e WHERE e.txn_id = o.txn_id AND e.removed_at IS NULL '
          "AND e.source IN ('sms', 'email', 'notification')) THEN 1 ELSE 0 END) AS c "
          'FROM statement_row_imports ri JOIN observations o ON o.message_id = ri.message_id '
          'GROUP BY ri.import_id',
          readsFrom: {_db.statementRowImports, _db.observations, _db.evidenceRows},
        )
        .get();
    return {for (final r in rows) r.read<int>('i'): (rows: r.read<int>('n'), covered: r.read<int>('c'))};
  }

  /// Each account's latest balance a statement gives (F4g): from its
  /// newest finished import (by period end) the last row with a balance,
  /// by the file's own order (newest-first files read backwards). As the
  /// statement prints it: what is held, or owed for a card.
  Future<List<StatementBalance>> latestStatementBalances() async {
    final out = <StatementBalance>[];
    final seen = <String>{};
    int newer(StatementImportRecord a, StatementImportRecord b) {
      final by = (b.periodTo ?? '').compareTo(a.periodTo ?? '');
      return by != 0 ? by : b.id.compareTo(a.id);
    }

    final done = [
      for (final i in await statementImports())
        if (i.state == StatementImportState.done) i,
    ]..sort(newer);
    for (final imp in done) {
      if (seen.contains(imp.accountId)) continue;
      final rows = [
        for (final r in await _db
            .customSelect(
              'SELECT r.day AS d, r.balance_minor AS b, r.amount_minor AS a FROM statement_row_imports ri '
              'JOIN statement_rows r ON r.message_id = ri.message_id '
              'WHERE ri.import_id = ? AND r.balance_minor IS NOT NULL ORDER BY ri.position',
              variables: [Variable.withInt(imp.id)],
              readsFrom: {_db.statementRowImports, _db.statementRows},
            )
            .get())
          (day: r.read<String>('d'), balance: r.read<int>('b'), amount: r.read<int>('a')),
      ];
      if (rows.isNotEmpty) {
        // Rows are kept by day; within the last day the closing row is the
        // one no other row of that day follows (its balance moved on from
        // it by its own amount, either way: held or owed).
        final lastDay = rows.map((r) => r.day).reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
        final day = [for (final r in rows) if (r.day == lastDay) r];
        final closing = [
          for (final x in day)
            if (!day.any((y) => !identical(x, y) && (y.balance - x.balance).abs() == y.amount)) x,
        ];
        final last = closing.length == 1 ? closing.single : day.last;
        out.add(
          StatementBalance(
            accountId: imp.accountId,
            day: lastDay,
            balanceMinor: last.balance,
            importId: imp.id,
            checked: imp.mode == StatementImportMode.checked && !imp.checksFailed,
          ),
        );
        seen.add(imp.accountId);
      } else if (imp.closingMinor case final closing? when imp.periodTo != null) {
        // No balance column: the closing balance the statement printed.
        out.add(
          StatementBalance(
            accountId: imp.accountId,
            day: imp.periodTo!,
            balanceMinor: closing,
            importId: imp.id,
            checked: imp.mode == StatementImportMode.checked && !imp.checksFailed,
          ),
        );
        seen.add(imp.accountId);
      }
    }
    return out;
  }

  /// The latest import of each statement row waiting in Review, by message
  /// id: one query however many rows wait (the Review snapshot, F4f review
  /// I3; [statementImports] gives the imports themselves).
  Future<Map<String, int>> reviewRowImports() async {
    final rows = await _db
        .customSelect(
          'SELECT ri.message_id AS m, MAX(ri.import_id) AS i FROM statement_row_imports ri '
          "WHERE ri.message_id IN (SELECT DISTINCT message_id FROM observations WHERE decision = 'review' "
          "AND message_id LIKE 'stmt:%') GROUP BY ri.message_id",
          readsFrom: {_db.statementRowImports, _db.observations},
        )
        .get();
    return {for (final r in rows) r.read<String>('m'): r.read<int>('i')};
  }

  /// Statement rows waiting in Review are decided again from their stored
  /// (kept) readings: a payment posted since (a checked import, a late SMS)
  /// takes them (F4c R2; the reconcile pass calls this). Returns how many
  /// changed decision.
  Future<int> redecideStatementReviews() async {
    var changed = 0;
    for (final r in await (_db.select(
      _db.observations,
    )..where((o) => o.decision.equals('review') & o.messageId.like('stmt:%'))).get()) {
      await _rerecord(r.messageId);
      if ((await observation(r.messageId))?.decision != 'review') changed++;
    }
    return changed;
  }

  /// Remembers that [link]'s accounts are one (from a settled D6e review),
  /// then decides again every message waiting in Review as "recorded on
  /// another account?" (the link may settle it). One write per message.
  Future<void> addAccountLink(AccountLink link) async {
    if (link.alias == link.account) throw ArgumentError('an account is not linked to itself');
    await _db.transaction(() async {
      await _writeLock();
      // As `proposedAccountLink`: never two accounts whose known types
      // differ (a credit card is no card on a bank account; F4d review M3).
      final types = {
        for (final a in await (_db.select(
          _db.accounts,
        )..where((a) => a.id.isIn([link.alias, link.account]))).get())
          a.id: AccountType.values.byName(a.type),
      };
      if (typesDiffer(types[link.alias], types[link.account])) {
        throw ArgumentError('accounts of different types are not one account');
      }
      await _db
          .into(_db.accountLinks)
          .insertOnConflictUpdate(
            AccountLinksCompanion.insert(
              aliasAccountId: link.alias,
              accountId: link.account,
              createdAt: _clock().millisecondsSinceEpoch,
              removedAt: const Value(null),
            ),
          );
    });
    await _rerecordReviews(reviewOtherAccount);
  }

  /// Every message waiting in Review for [reason], decided again.
  Future<void> _rerecordReviews(String reason) async {
    for (final r in await (_db.select(
      _db.observations,
    )..where((o) => o.decision.equals('review') & o.reason.equals(reason))).get()) {
      await _rerecord(r.messageId);
    }
  }

  /// Forgets [link] (its row is kept, marked removed). Payments already
  /// merged under it stay; later decisions no longer read it.
  Future<void> removeAccountLink(AccountLink link) => _db.transaction(() async {
    await _writeLock();
    await (_db.update(_db.accountLinks)
          ..where((l) => l.aliasAccountId.equals(link.alias) & l.accountId.equals(link.account) & l.removedAt.isNull()))
        .write(AccountLinksCompanion(removedAt: Value(_clock().millisecondsSinceEpoch)));
  });

  /// The owner's live account links.
  Future<List<AccountLink>> accountLinks() async => [
    for (final r in await (_db.select(_db.accountLinks)..where((l) => l.removedAt.isNull())).get())
      (alias: r.aliasAccountId, account: r.accountId),
  ];

  // --- Helpers -------------------------------------------------------------------

  /// Decides message [messageId] again from its stored reading and reader,
  /// in one write.
  Future<void> _rerecord(String messageId) => _db.transaction(() async {
    await _writeLock();
    final r = await (_db.select(_db.observations)..where((o) => o.messageId.equals(messageId))).getSingleOrNull();
    if (r == null) return;
    final o = _record(r).observation;
    await _decideAndApply(messageId, o, _clock(), (mem) => mem.record(messageId, o, reader: r.reader));
  });

  Future<void> _setImport(
    int id, {
    StatementImportState? state,
    int? cursor,
    StatementCounts? counts,
    DateTime? finishedAt,
    DateTime? undoneAt,
    int? failures,
  }) => (_db.update(_db.statementImports)..where((i) => i.id.equals(id))).write(
    StatementImportsCompanion(
      failures: failures == null ? const Value.absent() : Value(failures),
      state: state == null ? const Value.absent() : Value(state.name),
      cursor: cursor == null ? const Value.absent() : Value(cursor),
      counts: counts == null ? const Value.absent() : Value(jsonEncode(counts.toJson())),
      finishedAt: finishedAt == null ? const Value.absent() : Value(finishedAt.millisecondsSinceEpoch),
      undoneAt: undoneAt == null ? const Value.absent() : Value(undoneAt.millisecondsSinceEpoch),
    ),
  );
}

extension on LedgerStore {
  /// What row [messageId] (reading [o] by [reader]) would be decided as if
  /// it were not linked: a new payment? A read only.
  Future<bool> _decidesAsNew(String messageId, Observation o, String reader) async {
    final ws = await _WorkingSet.load(_db, messageId, o);
    final mem = MemoryLedger(redecideRows: false)
      ..load(
        txns: ws.txns.values,
        evidence: [
          for (final e in ws.evidence)
            if (e.messageId != messageId) e,
        ],
        accounts: ws.accounts.values,
        accountLinks: ws.links,
      );
    return decide(messageId, o, mem, reader: reader) is NewTxn;
  }
}

int _calendarDayGap(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return DateTime.utc(x.year, x.month, x.day).difference(DateTime.utc(y.year, y.month, y.day)).inDays.abs();
}

/// The checks saved on an import are counts and flags only (F4d review
/// M5): a JSON object whose values are numbers, booleans or null, one
/// level of nesting at most, at most 64 keys; never a string (a cell or a
/// narration must not end up there).
void _checkChecks(String json) {
  Object? j;
  try {
    j = jsonDecode(json);
  } on FormatException {
    throw ArgumentError.value('…', 'checksJson', 'not JSON');
  }
  bool plain(Object? v) => v == null || v is num || v is bool;
  bool ok(Object? v, int depth) => switch (v) {
    final Map<String, Object?> m when m.length <= 64 => m.values.every((x) => plain(x) || (depth < 1 && ok(x, depth + 1))),
    _ => false,
  };
  if (!ok(j, 0)) throw ArgumentError.value('…', 'checksJson', 'counts and flags only');
}

void _checkMapping(String json) {
  Object? j;
  try {
    j = jsonDecode(json);
  } on FormatException {
    throw ArgumentError.value('…', 'mappingJson', 'not JSON');
  }
  if (j is! Map || j['v'] != 2) throw ArgumentError.value('…', 'mappingJson', 'not a v2 mapping');
}

StatementFormatRecord _format(StatementFormatRow r) => StatementFormatRecord(
  id: r.id,
  signature: r.signature,
  name: r.name,
  institutionId: r.institutionId,
  accountMask: r.accountMask,
  accountType: AccountType.values.byName(r.accountType),
  mappingJson: r.mapping,
  dateColumn: StatementDateColumn.values.asNameMap()[r.dateColumn] ?? StatementDateColumn.transaction,
  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
);

StatementImportRecord _import(StatementImportRow r) => StatementImportRecord(
  id: r.id,
  formatId: r.formatId,
  accountId: r.accountId,
  fileKind: r.fileKind,
  periodFrom: r.periodFrom,
  periodTo: r.periodTo,
  rows: r.rows,
  mode: StatementImportMode.values.byName(r.mode),
  checksJson: r.checks,
  openingMinor: r.openingMinor,
  closingMinor: r.closingMinor,
  state: StatementImportState.values.byName(r.state),
  cursor: r.cursor,
  counts: StatementCounts.fromJson(r.counts),
  failures: r.failures,
  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
  finishedAt: _time(r.finishedAt),
  undoneAt: _time(r.undoneAt),
);

(SourceMessage, Observation?) _rowMessageLenient(StatementRowRow row, StatementRowImportRow member, StatementFormatRecord? f) {
  try {
    return _rowMessage(row, member, f);
  } on Object {
    final at = statementNoon(row.day) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final m = SourceMessage(
      id: row.messageId,
      source: MessageSource.statement,
      sender: f?.name ?? 'Statement',
      senderKey: 'statement',
      institutionId: f?.institutionId,
      sentAt: at,
      receivedAt: at,
      body: row.narration,
    );
    return (m, null);
  }
}

/// The message and reading the job records for a row of one import.
(SourceMessage, Observation) _rowMessage(StatementRowRow row, StatementRowImportRow member, StatementFormatRecord? f) {
  final reading = Observation.fromJson(jsonDecode(member.reading) as Map<String, Object?>);
  final at = reading.occurredAt ?? statementNoon(row.day)!;
  final m = SourceMessage(
    id: row.messageId,
    source: MessageSource.statement,
    sender: f?.name ?? 'Statement',
    senderKey: 'statement',
    institutionId: f?.institutionId ?? reading.institutionId,
    sentAt: at,
    receivedAt: at,
    body: row.narration,
  );
  return (m, reading);
}
