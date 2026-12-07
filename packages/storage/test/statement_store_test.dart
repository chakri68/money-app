// F4d statement storage: formats, imports, rows, undo, "Add all", links,
// account types, parity with MemoryLedger. All rows, narrations, accounts
// and amounts here are synthetic test data.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart' hide Skip;

import 'ledger_store_test.dart' show fixedClock;

const bank = 'acme';
const mapping = '{"v":2,"roles":{},"directionConfirmed":true}';

Future<StatementFormatRecord> saveFormat(
  LedgerStore s, {
  String mask = '2222',
  AccountType type = AccountType.bank,
  String signature = 'shape-1',
  String institution = bank,
}) => s.saveStatementFormat(
  signature: signature,
  name: 'Acme savings, CSV',
  institutionId: institution,
  accountMask: mask,
  accountType: type,
  mappingJson: mapping,
);

/// A row as `packages/statements` builds it (plan D1), for format [f].
StatementRowInput rowOf(
  StatementFormatRecord f,
  String key, {
  StatementImportMode mode = StatementImportMode.checked,
  required int day,
  int month = 12,
  int amount = 50000,
  Direction direction = Direction.debit,
  String? reference,
  String narration = 'UPI-ACME STORE-acmestore@okbank',
  int? balance,
}) {
  final at = DateTime(2026, month, day, 12);
  final m = SourceMessage(
    id: 'stmt:$key',
    source: MessageSource.statement,
    sender: f.name,
    senderKey: 'statement',
    institutionId: f.institutionId,
    sentAt: at,
    receivedAt: at,
    body: narration,
  );
  final o = Observation(
    status: ObservationStatus.parsed,
    parser: f.readerFor(mode),
    amountMinor: amount,
    direction: direction,
    accountLast4: f.accountMask,
    reference: reference,
    counterparty: narration,
    amountChecked: true,
  ).withMessage(m);
  return StatementRowInput(message: m, reading: o, balanceMinor: balance);
}

SourceMessage smsMessage(String id, DateTime at, {String? institution = bank}) => SourceMessage(
  id: id,
  source: MessageSource.sms,
  sender: 'AX-ACMEBK',
  senderKey: 'acmebk',
  institutionId: institution,
  sentAt: at,
  receivedAt: at,
  body: '',
);

Observation smsReading({
  int amount = 50000,
  Direction direction = Direction.debit,
  String? account = '2222',
  String parser = 'ai:g',
  CardBill? bill,
}) => Observation(
  status: ObservationStatus.parsed,
  parser: parser,
  kind: bill == null ? ObservationKind.transaction : ObservationKind.upcoming,
  amountMinor: amount,
  direction: bill == null ? direction : null,
  accountLast4: account,
  counterparty: 'acmestore@okbank',
  bill: bill,
);

Future<Decision> recSms(LedgerStore s, String id, DateTime at, Observation o) => s.record(smsMessage(id, at), o);

Future<int> importAll(LedgerStore s, StatementFormatRecord f, List<StatementRowInput> rows, {
  StatementImportMode mode = StatementImportMode.checked,
}) async {
  final id = await s.stageImportUnverified(formatId: f.id, mode: mode, fileKind: 'csv', rows: rows);
  while (true) {
    final p = await s.decideImportRows(id, max: 3);
    if (p.done >= p.total) break;
  }
  return id;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late LedgerStore store;
  setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock));
  tearDown(() => store.close());

  group('formats (F4c R1: institution and account fixed per format)', () {
    test('the institution and the mask are required; the mapping must be v2', () async {
      expect(() => saveFormat(store, institution: ' '), throwsArgumentError);
      expect(() => saveFormat(store, mask: ''), throwsArgumentError);
      expect(
        () => store.saveStatementFormat(
          signature: 's',
          name: 'n',
          institutionId: bank,
          accountMask: '2222',
          accountType: AccountType.bank,
          mappingJson: '{"v":1}',
        ),
        throwsArgumentError,
      );
      expect(() => saveFormat(store, type: AccountType.unknown), throwsArgumentError);
    });

    test('one format per shape and account; saving again updates it', () async {
      final a = await saveFormat(store);
      final again = await saveFormat(store);
      expect(again.id, a.id);
      final other = await saveFormat(store, mask: '3333');
      expect(other.id, isNot(a.id));
      expect([for (final f in await store.statementFormatsBySignature('shape-1')) f.accountMask], ['2222', '3333']);
      expect(a.readerFor(StatementImportMode.checked), 'statement:${a.id}');
      expect(a.readerFor(StatementImportMode.matchOnly), 'statement-unchecked:${a.id}');
      expect(a.accountId, accountIdFor(bank, '2222'));
    });

    test('a row of another institution, account or mode is refused; nothing is written', () async {
      final f = await saveFormat(store);
      final good = rowOf(f, 'a', day: 5);
      final otherBank = StatementRowInput(
        message: SourceMessage(
          id: 'stmt:b',
          source: MessageSource.statement,
          sender: 'x',
          senderKey: 'statement',
          institutionId: null,
          sentAt: DateTime(2026, 12, 5, 12),
          receivedAt: DateTime(2026, 12, 5, 12),
          body: 'x',
        ),
        reading: good.reading,
      );
      final matchOnlyRow = rowOf(f, 'c', day: 5, mode: StatementImportMode.matchOnly);
      final otherFormat = rowOf(await saveFormat(store, mask: '9999'), 'd', day: 5);
      for (final bad in [otherBank, matchOnlyRow, otherFormat]) {
        expect(
          () => store.stageImportUnverified(formatId: f.id, mode: StatementImportMode.checked, fileKind: 'csv', rows: [good, bad]),
          throwsArgumentError,
        );
      }
      expect(
        () => store.stageImportUnverified(formatId: f.id, mode: StatementImportMode.checked, fileKind: 'csv', rows: [good, good]),
        throwsArgumentError,
      );
      expect(await store.statementImports(), isEmpty);
      expect(await store.statementRow('stmt:a'), isNull);
    });
  });

  group('imports', () {
    test('staged in one write, decided in resumable batches, counted', () async {
      final f = await saveFormat(store);
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 9), smsReading(parser: genericParserId));
      final rows = [
        rowOf(f, 'b', day: 9, amount: 7000, balance: 100),
        rowOf(f, 'a', day: 5, balance: 200),
        rowOf(f, 'c', day: 7, amount: 1200),
      ];
      final id = await store.stageImportUnverified(formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: rows,
        periodFrom: DateTime(2026, 12, 1),
        periodTo: DateTime(2026, 12, 10),
        checksJson: '{"v":1,"continuity":1,"rows":3,"directionUnconfirmed":false}',
      );
      var imp = (await store.statementImport(id))!;
      expect(imp.state, StatementImportState.staged);
      expect((imp.rows, imp.periodFrom, imp.periodTo), (3, '2026-12-01', '2026-12-10'));
      // Ordered by day (oldest first).
      expect([for (final (m, _) in await store.importRows(id)) m.id], ['stmt:a', 'stmt:c', 'stmt:b']);
      expect((await store.statementRow('stmt:a'))!.narration, 'UPI-ACME STORE-acmestore@okbank');
      expect((await store.statementRow('stmt:a'))!.day, '2026-12-05');

      expect(await store.decideImportRows(id, max: 2), (done: 2, total: 3));
      imp = (await store.statementImport(id))!;
      expect((imp.state, imp.cursor), (StatementImportState.deciding, 2));
      expect(await store.decideImportRows(id, max: 2), (done: 3, total: 3));
      imp = (await store.statementImport(id))!;
      expect(imp.state, StatementImportState.done);
      expect(imp.counts, const StatementCounts(rows: 3, matched: 1, added: 2, review: 0, other: 0));
      expect(await store.posted(), hasLength(3));
      final smsTxn = (await store.observation('sms:1'))!.txnId!;
      expect((await store.txn(smsTxn))!.verified, isTrue, reason: 'a checked row verifies');
      // The account is a bank account now.
      expect((await store.accounts()).singleWhere((a) => a.id == f.accountId).type, AccountType.bank);
      // Done: deciding again changes nothing.
      expect(await store.decideImportRows(id), (done: 3, total: 3));
    });

    test('a run cut after a record, before its cursor was saved, resumes with a Skip', () async {
      final f = await saveFormat(store);
      final id = await store.stageImportUnverified(formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 100)],
      );
      // The first row recorded, its cursor never saved.
      final (m, o) = (await store.importRows(id)).first;
      await store.record(m, o);
      await store.decideImportRows(id);
      expect(await store.posted(), hasLength(2));
    });

    test('statement-only payments are flagged for the app (no nudges, D12)', () async {
      final f = await saveFormat(store);
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 9), smsReading());
      await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 8, amount: 999)]);
      final posted = await store.postedBetween();
      expect({for (final p in posted) p.txn.amountMinor: p.statementOnly}, {50000: false, 999: true});
    });

    test('the same rows from an overlapping import of the same format count once', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 15, amount: 700)]);
      final second = await importAll(store, f, [rowOf(f, 'b', day: 15, amount: 700), rowOf(f, 'c', day: 25, amount: 9)]);
      expect(await store.posted(), hasLength(3));
      expect((await store.statementRow('stmt:b'))!.importIds, hasLength(2));
      expect((await store.statementImport(second))!.counts!.added, 2, reason: 'b is its payment\'s only evidence');
    });
  });

  group('F4e: checks, overlap, date column', () {
    test('the checks saved are counts and flags only (M5)', () async {
      final f = await saveFormat(store);
      for (final bad in ['{"continuity":"passed"}', '[1]', '{"a":{"b":{"c":1}}}', 'not json']) {
        await expectLater(
          store.stageImportUnverified(formatId: f.id,
            mode: StatementImportMode.checked,
            fileKind: 'csv',
            rows: [rowOf(f, 'a', day: 5)],
            checksJson: bad,
          ),
          throwsArgumentError,
          reason: bad,
        );
      }
      expect(await store.statementImports(), isEmpty);
      await store.stageImportUnverified(formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'a', day: 5)],
        checksJson: '{"v":1,"rows":1,"nested":{"x":null,"y":true}}',
      );
    });

    test('the date column is saved per format (R4)', () async {
      final f = await saveFormat(store);
      expect(f.dateColumn, StatementDateColumn.transaction);
      final v = await store.saveStatementFormat(
        signature: 'shape-v',
        name: 'n',
        institutionId: bank,
        accountMask: '2222',
        accountType: AccountType.bank,
        mappingJson: mapping,
        dateColumn: StatementDateColumn.value,
      );
      expect((await store.statementFormat(v.id))!.dateColumn, StatementDateColumn.value);
    });

    test('overlap: none, the same rows again, and a file that differs', () async {
      final f = await saveFormat(store);
      expect(await store.statementOverlap(f.id, [rowOf(f, 'a', day: 5)]), isNull, reason: 'nothing imported yet');
      await importAll(store, f, [
        rowOf(f, 'a', day: 5),
        rowOf(f, 'b', day: 6, amount: 700),
        rowOf(f, 'c', day: 8, amount: 900),
      ]);
      // The same rows again: nothing to say.
      expect(
        await store.statementOverlap(f.id, [rowOf(f, 'b', day: 6, amount: 700), rowOf(f, 'c', day: 8, amount: 900)]),
        isNull,
      );
      // Outside the earlier period: no overlap.
      expect(await store.statementOverlap(f.id, [rowOf(f, 'z', day: 20, amount: 1)]), isNull);
      // Days 6–10: b again with another narration, c missing, d new, and
      // c's movement under another key.
      final o = (await store.statementOverlap(f.id, [
        rowOf(f, 'b', day: 6, amount: 700, narration: 'OTHER TEXT'),
        rowOf(f, 'c2', day: 8, amount: 900),
        rowOf(f, 'd', day: 7, amount: 1),
        rowOf(f, 'e', day: 10, amount: 2),
      ]))!;
      expect((o.from, o.to), ('2026-12-06', '2026-12-08'));
      expect((o.added, o.missing, o.changed, o.otherKeys, o.dateColumnsDiffer), (2, 1, 1, 1, false));
      expect(o.importIds, hasLength(1));
    });

    test('overlap: another format of the account dated by the value date is flagged; undone imports do not count', () async {
      final f = await saveFormat(store);
      final first = await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 700)]);
      final v = await store.saveStatementFormat(
        signature: 'shape-v',
        name: 'n',
        institutionId: bank,
        accountMask: '2222',
        accountType: AccountType.bank,
        mappingJson: mapping,
        dateColumn: StatementDateColumn.value,
      );
      final o = (await store.statementOverlap(v.id, [rowOf(v, 'a', day: 5), rowOf(v, 'b', day: 6, amount: 700)]))!;
      expect((o.added, o.missing, o.changed, o.dateColumnsDiffer), (0, 0, 0, true));
      await store.beginUndo(first);
      await store.undoImportRows(first);
      expect(await store.statementOverlap(v.id, [rowOf(v, 'x', day: 5, amount: 3)]), isNull);
    });
  });

  group('F4e fix wave', () {
    /// A row whose id is its real key (D4), [ordinal] among identical ones.
    StatementRowInput keyed(StatementFormatRecord f, {required int day, int amount = 50000, int? balance, int ordinal = 0}) {
      final t = ['v1', f.accountId, '2026-12-${day.toString().padLeft(2, '0')}', 'debit', '$amount', balance == null ? '-' : '$balance']
          .join('|');
      final key = sha256.convert(utf8.encode('$t|$ordinal')).toString().substring(0, 32);
      return rowOf(f, key, day: day, amount: amount, balance: balance);
    }

    test('M5: storage makes each key again from its row and refuses one that does not match', () async {
      final f = await saveFormat(store);
      final good = [keyed(f, day: 5, balance: 100), keyed(f, day: 5, balance: 100, ordinal: 1), keyed(f, day: 6)];
      final id = await store.stageImport(formatId: f.id, mode: StatementImportMode.checked, fileKind: 'csv', rows: good);
      expect(id, isPositive);
      // A short id; an id made for another amount; the second of identical
      // rows' id on a row alone (its ordinal is 0).
      final other = keyed(f, day: 5, amount: 1);
      final row = keyed(f, day: 5);
      for (final bad in [
        rowOf(f, 'a', day: 5),
        StatementRowInput(message: other.message, reading: row.reading.withMessage(other.message)),
        keyed(f, day: 8, ordinal: 1),
      ]) {
        await expectLater(
          store.stageImport(formatId: f.id, mode: StatementImportMode.checked, fileKind: 'csv', rows: [bad]),
          throwsArgumentError,
        );
      }
      expect(await store.statementImports(), hasLength(1));
    });

    test('I2: a decide that keeps failing ends failed, releases the lane, and can still be undone', () async {
      final f = await saveFormat(store);
      final a = await store.stageImportUnverified(
        formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 7)],
      );
      expect(await store.decideImportRows(a, max: 1), (done: 1, total: 2));
      final other = await store.stageImportUnverified(
        formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'c', day: 9, amount: 9)],
      );
      await expectLater(store.decideImportRows(other), throwsA(isA<StatementLaneBusy>()));
      for (var i = 1; i < maxImportFailures; i++) {
        expect((await store.noteImportFailure(a)).state, StatementImportState.deciding);
      }
      final failed = await store.noteImportFailure(a);
      expect((failed.state, failed.failures), (StatementImportState.failed, maxImportFailures));
      expect([for (final i in await store.unfinishedImports()) i.id], [other]);
      expect(await store.decideImportRows(a), (done: 1, total: 2), reason: 'never decided again');
      expect(await store.decideImportRows(other), (done: 1, total: 1));
      await store.beginUndo(a);
      expect((await store.undoImportRows(a)).done, 2);
      expect((await store.statementImport(a))!.state, StatementImportState.undone);
      expect(await store.posted(), hasLength(1));
    });

    test('I2: undo of an import whose saved reading cannot be read still withdraws its rows', () async {
      final dir = Directory.systemTemp.createTempSync('damaged_reading');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/l.db');
      var s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      final f = await saveFormat(s);
      final id = await importAll(s, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 7)]);
      await s.close();
      final raw = sqlite3.open(file.path);
      raw.execute("UPDATE statement_row_imports SET reading = 'not json' WHERE message_id = 'stmt:a'");
      raw.close();
      s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      await s.beginUndo(id);
      await s.undoImportRows(id);
      expect(await s.posted(), isEmpty);
      await s.close();
    });

    test('re-review: an undo that keeps failing ends failed, frees the lane, and Undo starts it again', () async {
      final f = await saveFormat(store);
      final a = await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 7)]);
      await store.beginUndo(a);
      for (var i = 0; i < maxImportFailures; i++) {
        await store.noteImportFailure(a);
      }
      expect((await store.statementImport(a))!.state, StatementImportState.failed);
      // The lane is free: another import is decided.
      final b = await store.stageImportUnverified(
        formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'c', day: 9, amount: 9)],
      );
      expect(await store.decideImportRows(b), (done: 1, total: 1));
      await store.beginUndo(a);
      final again = (await store.statementImport(a))!;
      expect((again.state, again.failures, again.cursor), (StatementImportState.undoing, 0, 0));
      await store.undoImportRows(a);
      expect((await store.statementImport(a))!.state, StatementImportState.undone);
      expect(await store.posted(), hasLength(1));
    });

    test('re-review: a batch decided resets the failures counted before it', () async {
      final f = await saveFormat(store);
      final a = await store.stageImportUnverified(
        formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 7), rowOf(f, 'c', day: 7, amount: 8)],
      );
      await store.decideImportRows(a, max: 1);
      await store.noteImportFailure(a);
      await store.noteImportFailure(a);
      expect((await store.statementImport(a))!.failures, 2);
      await store.decideImportRows(a, max: 1);
      expect((await store.statementImport(a))!.failures, 0);
      // Two more failures, then progress: never failed for good.
      await store.noteImportFailure(a);
      await store.noteImportFailure(a);
      await store.decideImportRows(a, max: 1);
      expect((await store.statementImport(a))!.state, StatementImportState.done);
    });

    test('M4: rows added only on an earlier import\'s last day (a partial day) are expected', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 700)]);
      // The next statement: day 6 complete (one more row), then days 7–9.
      final next = [
        rowOf(f, 'b', day: 6, amount: 700),
        rowOf(f, 'b2', day: 6, amount: 701),
        rowOf(f, 'c', day: 7, amount: 1),
        rowOf(f, 'd', day: 9, amount: 2),
      ];
      expect(await store.statementOverlap(f.id, next), isNull);
      // A row added inside the earlier period (not its last day) still counts.
      final inside = [rowOf(f, 'a', day: 5), rowOf(f, 'a2', day: 5, amount: 3), rowOf(f, 'b', day: 6, amount: 700)];
      expect((await store.statementOverlap(f.id, inside))!.added, 1);
    });
  });

  group('undo (a revision, plan D11)', () {
    test('rows only it has are withdrawn; rows another live import has stay; messages keep theirs', () async {
      final f = await saveFormat(store);
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 9), smsReading());
      final first = await importAll(store, f, [
        rowOf(f, 'a', day: 5),
        rowOf(f, 'b', day: 6, amount: 1100),
        rowOf(f, 'c', day: 7, amount: 1200),
      ]);
      await importAll(store, f, [rowOf(f, 'c', day: 7, amount: 1200)]);
      expect(await store.posted(), hasLength(3));
      expect(await store.rowsOnlyIn(first), ['stmt:a', 'stmt:b']);

      await store.beginUndo(first);
      expect(await store.undoImportRows(first, max: 1), (done: 1, total: 3));
      expect(await store.undoImportRows(first), (done: 3, total: 3));
      final imp = (await store.statementImport(first))!;
      expect(imp.state, StatementImportState.undone);
      expect(imp.undoneAt, isNotNull);
      expect({for (final t in await store.posted()) t.amountMinor}, {50000, 1200});
      expect((await store.statementRow('stmt:b')), isNotNull, reason: 'kept: a revision, not a delete');
      expect((await store.observation('stmt:b'))!.observation.movesMoney, isFalse);

      // Re-import: the rows come back.
      await importAll(store, f, [rowOf(f, 'a', day: 5), rowOf(f, 'b', day: 6, amount: 1100)]);
      expect({for (final t in await store.posted()) t.amountMinor}, {50000, 1100, 1200});
      expect(await store.posted(), hasLength(3));
    });

    test('undo wins over the owner\'s decision; it stands again on re-import', () async {
      final f = await saveFormat(store);
      final rows = [rowOf(f, 'a', day: 5, mode: StatementImportMode.matchOnly)];
      final id = await importAll(store, f, rows, mode: StatementImportMode.matchOnly);
      expect((await store.reviews()).keys, ['stmt:a']);
      expect(await store.settle('stmt:a', const ItsPayment()), const NewTxn());
      await store.beginUndo(id);
      await store.undoImportRows(id);
      expect(await store.posted(), isEmpty);
      await importAll(store, f, rows, mode: StatementImportMode.matchOnly);
      expect(await store.posted(), hasLength(1));
    });
  });

  group('F4g enrichment', () {
    test('the names fingerprint changes when one row leaves Review and another enters (F4h review nit)', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [
        rowOf(f, 'b', day: 5, amount: 700, mode: StatementImportMode.matchOnly),
        rowOf(f, 'c', day: 6, amount: 800, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      final before = await store.statementNamesFingerprint();
      // b leaves Review (settled); a, with a smaller id, enters: the count
      // and the largest id are the same.
      await store.settle('stmt:b', const ItsPayment());
      final settled = await store.statementNamesFingerprint();
      await importAll(store, f, [rowOf(f, 'a', day: 7, amount: 900, mode: StatementImportMode.matchOnly)],
          mode: StatementImportMode.matchOnly);
      final after = await store.statementNamesFingerprint();
      expect(settled, isNot(before));
      expect(after.split('|').first, before.split('|').first, reason: 'the same count');
      expect(after, isNot(before));
    });

    test('names: statement-only payments and rows in Review, never a payment a message backs', () async {
      final f = await saveFormat(store);
      // An SMS backs the payment of the 5th; the 6th and 7th only the statement.
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 9), smsReading(amount: 50000));
      await importAll(store, f, [
        rowOf(f, 'a', day: 5, amount: 50000),
        rowOf(f, 'b', day: 6, amount: 700, narration: 'POS 512345XXXXXX1111 SAMPLE MART'),
        rowOf(f, 'c', day: 7, amount: 900, direction: Direction.credit, narration: 'NEFT CR-ACME CORP'),
      ]);
      await importAll(store, f, [
        rowOf(f, 'w', day: 9, amount: 1100, mode: StatementImportMode.matchOnly, narration: 'ATM WDL SAMPLE CITY'),
      ], mode: StatementImportMode.matchOnly);
      final c = await store.statementRowsToName();
      expect([for (final x in c) x.messageId], ['stmt:w', 'stmt:c', 'stmt:b']);
      expect((c.last.narration, c.last.direction, c.last.merchant), ('POS 512345XXXXXX1111 SAMPLE MART', Direction.debit, null));
      expect('$c', isNot(contains('SAMPLE')), reason: 'never the narration in a string');
    });

    test('a name is a display field: the same payment, shown below any message reader', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'b', day: 6, amount: 700, narration: 'POS 512345XXXXXX1111 SAMPLE MART')]);
      final before = (await store.postedBetween()).single;
      await store.nameStatementRow('stmt:b', merchant: 'Sample Mart', category: 'groceries');
      final after = (await store.postedBetween()).single;
      expect(after.txn.id, before.txn.id);
      expect((after.merchant, after.category, after.txn.amountMinor), ('Sample Mart', 'groceries', 700));
      expect((await store.statementRowsToName()).single.merchant, 'Sample Mart');
      // Decided again from its stored reading (a re-import): the name stays.
      await importAll(store, f, [rowOf(f, 'b', day: 6, amount: 700, narration: 'POS 512345XXXXXX1111 SAMPLE MART')]);
      expect((await store.postedBetween()).single.merchant, 'Sample Mart');

      // A message's name wins over a statement's (`_readerRank`).
      final g = await saveFormat(store, mask: '3333');
      await recSms(
        store,
        'sms:2',
        DateTime(2026, 12, 8, 9),
        Observation(
          status: ObservationStatus.parsed,
          parser: 'generic',
          amountMinor: 4200,
          direction: Direction.debit,
          accountLast4: '3333',
          counterparty: 'acmestore@okbank',
          merchantSuggestion: 'Acme Store',
        ),
      );
      await importAll(store, g, [rowOf(g, 'm', day: 8, amount: 4200)]);
      await store.nameStatementRow('stmt:m', merchant: 'Acme', category: 'shopping');
      final matched = (await store.postedBetween()).singleWhere((p) => p.txn.amountMinor == 4200);
      expect(matched.merchant, 'Acme Store');
    });

    test('I3: coverage counts message evidence only, read fresh: another import or a hand entry never covers', () async {
      final f = await saveFormat(store);
      final a = await importAll(store, f, [rowOf(f, 'x', day: 5, amount: 700), rowOf(f, 'y', day: 6, amount: 800)]);
      // Another export of the same rows (other keys): it matches import a's payments.
      final g = await saveFormat(store, signature: 'shape-2');
      final b = await importAll(store, g, [rowOf(g, 'x2', day: 5, amount: 700), rowOf(g, 'y2', day: 6, amount: 800)]);
      expect((await store.statementImport(b))!.counts!.matched, 2, reason: 'matched, but by a statement');
      var c = await store.statementCoverageCounts();
      expect((c[a], c[b]), ((rows: 2, covered: 0), (rows: 2, covered: 0)));
      // A late SMS for the 5th: both imports' row of it is covered now.
      await recSms(store, 'sms:late', DateTime(2026, 12, 5, 9), smsReading(amount: 700));
      c = await store.statementCoverageCounts();
      expect((c[a]!.covered, c[b]!.covered), (1, 1));
    });

    test('M4: a balance from a file whose checks failed or could not run is marked', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'u', day: 3, amount: 100, balance: 900, mode: StatementImportMode.matchOnly)],
          mode: StatementImportMode.matchOnly);
      expect((await store.latestStatementBalances()).single.checked, isFalse);
    });

    test('balances: the newest import\'s last balance, in the file\'s own order', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [
        rowOf(f, 'o1', day: 1, amount: 100, balance: 900),
        rowOf(f, 'o2', day: 2, amount: 100, balance: 800),
      ]);
      // A newest-first file: its first row is the latest.
      await importAll(store, f, [
        rowOf(f, 'n3', day: 12, amount: 100, balance: 600),
        rowOf(f, 'n2', day: 12, amount: 250, balance: 700),
        rowOf(f, 'n1', day: 10, amount: 100, balance: 950),
      ]);
      final b = (await store.latestStatementBalances()).single;
      expect((b.accountId, b.day, b.balanceMinor), (f.accountId, '2026-12-12', 600));
    });
  });

  group('reviews (F4c R2) and "Add all"', () {
    test('F4f I3: the latest import of every row waiting in Review, in one query', () async {
      final f = await saveFormat(store);
      final a = await importAll(store, f, [
        rowOf(f, 'r1', day: 5, mode: StatementImportMode.matchOnly),
        rowOf(f, 'r2', day: 9, amount: 800, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect(await store.reviewRowImports(), {'stmt:r1': a, 'stmt:r2': a});
      // The same file again: its rows' latest import is the new one.
      final b = await importAll(store, f, [
        rowOf(f, 'r1', day: 5, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect(await store.reviewRowImports(), {'stmt:r1': b, 'stmt:r2': a});
      // A row settled no longer waits.
      await store.settle('stmt:r2', const ItsPayment());
      expect(await store.reviewRowImports(), {'stmt:r1': b});
    });

    test('"Add all" re-decides first: a row a checked import posted since is not added twice', () async {
      final f = await saveFormat(store);
      final mo = await importAll(store, f, [
        rowOf(f, 'm1', day: 5, mode: StatementImportMode.matchOnly),
        rowOf(f, 'm2', day: 9, amount: 800, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect((await store.statementImport(mo))!.counts!.review, 2);
      final mi = await importAll(store, f, [
        rowOf(f, 'i1', day: 7, amount: 900, direction: Direction.credit, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect(await store.addAllSummary(mi), (moneyOut: 0, moneyIn: 1));
      expect(await store.addAllSummary(mo), (moneyOut: 2, moneyIn: 0));
      // A checked export of the same period, with other keys (a balance).
      await importAll(store, f, [rowOf(f, 'k1', day: 5)]);
      expect(await store.posted(), hasLength(1));
      expect(await store.addAllStatementRows(mo), 1, reason: 'only m2 is still not on anything');
      expect(await store.addAllSummary(mo), (moneyOut: 0, moneyIn: 0), reason: 'nothing left to add');
      expect(await store.posted(), hasLength(2));
      expect((await store.observation('stmt:m1'))!.txnId, (await store.observation('stmt:k1'))!.txnId);
    });

    test('a late SMS takes the row waiting "add it?" at once (C1)', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'm', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      expect((await store.observation('stmt:m'))!.decision, 'review');
      await recSms(store, 'sms:1', DateTime(2026, 12, 6, 9), smsReading());
      expect((await store.observation('stmt:m'))!.txnId, (await store.observation('sms:1'))!.txnId);
      expect(await store.redecideStatementReviews(), 0);
    });

    test('the reconcile pass re-decides a stale statement review (left by an older build)', () async {
      final dir = Directory.systemTemp.createTempSync('stale_review');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/l.db');
      var s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      final f = await saveFormat(s);
      await importAll(s, f, [rowOf(f, 'm', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      await recSms(s, 'sms:1', DateTime(2026, 12, 6, 9), smsReading());
      await s.close();
      // As an older build left it: the row waiting, unlinked, beside the SMS payment.
      final raw = sqlite3.open(file.path);
      raw.execute("DELETE FROM evidence WHERE message_id = 'stmt:m'");
      raw.execute(
        "UPDATE observations SET decision = 'review', txn_id = NULL, reason = ?, candidates = '[]' "
        "WHERE message_id = 'stmt:m'",
        [reviewNotOnAnyMessage],
      );
      raw.close();
      s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      expect(await s.redecideStatementReviews(), 1);
      expect((await s.observation('stmt:m'))!.txnId, (await s.observation('sms:1'))!.txnId);
      await s.close();
    });
  });

  group('R6 and I4 in the store', () {
    test('a match-only reading never replaces a checked one, stored or decided', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      final checked = (await store.observation('stmt:a'))!;
      final again = rowOf(f, 'a', day: 5, mode: StatementImportMode.matchOnly);
      expect(await store.record(again.message, again.reading), const Skip());
      expect((await store.observation('stmt:a'))!.reader, checked.reader);
      // "Not a payment", then its undo: decided from the kept reading.
      await store.settle('stmt:a', const NotPayment());
      expect(await store.posted(), isEmpty);
      expect(await store.settle('stmt:a', null), const NewTxn());
      expect((await store.posted()).single.verified, isTrue);
    });

    test('a match-only row left alone after "Not a payment" on its SMS waits in Review', () async {
      final f = await saveFormat(store);
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 9), smsReading());
      await importAll(store, f, [rowOf(f, 'a', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      expect(await store.posted(), hasLength(1));
      await store.settle('sms:1', const NotPayment());
      expect(await store.posted(), isEmpty);
      final row = (await store.observation('stmt:a'))!;
      expect((row.decision, row.reason, row.txnId), ('review', reviewNotOnAnyMessage, null));
      expect(await store.evidenceOf((await store.txns()).single.id), isEmpty);
    });
  });

  group('account types and links', () {
    test('a card bill makes its account a card; an import sets its type once; a debit card stays unknown', () async {
      await recSms(
        store,
        'sms:1',
        DateTime(2026, 12, 1, 9),
        smsReading(account: '2391', amount: 845000, bill: CardBill(card: '2391', totalMinor: 845000, dueOn: DateTime(2026, 12, 20))),
      );
      // A debit card's purchase SMS.
      await recSms(store, 'sms:2', DateTime(2026, 12, 2, 9), smsReading(account: '1111', amount: 300));
      final f = await saveFormat(store, type: AccountType.bank);
      await importAll(store, f, [rowOf(f, 'a', day: 5, amount: 77)]);
      final types = {for (final a in await store.accounts()) a.mask: a.type};
      expect(types, {'2391': AccountType.card, '1111': AccountType.unknown, '2222': AccountType.bank});
      // A known type is never changed by a later import.
      final g = await saveFormat(store, signature: 'shape-2', type: AccountType.wallet);
      await importAll(store, g, [rowOf(g, 'b', day: 6, amount: 78)]);
      expect({for (final a in await store.accounts()) a.mask: a.type}['2222'], AccountType.bank);
    });

    test('a credit card and the bank account are never asked about; links are stored and read', () async {
      await recSms(
        store,
        'sms:0',
        DateTime(2026, 11, 1, 9),
        smsReading(account: '2391', bill: CardBill(card: '2391', totalMinor: 1000, dueOn: DateTime(2026, 11, 20))),
      );
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 19), smsReading(account: '2391'));
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      expect((await store.observation('stmt:a'))!.decision, 'newTxn', reason: 'a card at the bank is no debit card');

      // A debit card ••1111 (type unknown): asked; the link remembered settles it.
      await recSms(store, 'sms:2', DateTime(2026, 12, 9, 19), smsReading(account: '1111', amount: 600));
      await importAll(store, f, [rowOf(f, 'b', day: 9, amount: 600)]);
      expect((await store.observation('stmt:b'))!.reason, reviewOtherAccount);
      final link = (alias: accountIdFor(bank, '1111'), account: f.accountId);
      await store.addAccountLink(link);
      expect(await store.accountLinks(), [link]);
      expect((await store.observation('stmt:b'))!.txnId, (await store.observation('sms:2'))!.txnId);
      // Read by later decisions.
      await recSms(store, 'sms:3', DateTime(2026, 12, 12, 19), smsReading(account: '1111', amount: 650));
      await importAll(store, f, [rowOf(f, 'c', day: 12, amount: 650)]);
      expect((await store.observation('stmt:c'))!.txnId, (await store.observation('sms:3'))!.txnId);
      await store.removeAccountLink(link);
      expect(await store.accountLinks(), isEmpty);
      await recSms(store, 'sms:4', DateTime(2026, 12, 20, 19), smsReading(account: '1111', amount: 660));
      await importAll(store, f, [rowOf(f, 'd', day: 20, amount: 660)]);
      expect((await store.observation('stmt:d'))!.reason, reviewOtherAccount);
    });
  });

  group('F4d fix wave', () {
    test('C1 S2: a match-only row, then a checked import of it: a stale Review tap is refused, never posts twice', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'm', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      // A balance-less row waits; the checked export (other key) posts it.
      final g = await saveFormat(store, signature: 'shape-2');
      await importAll(store, g, [rowOf(g, 'k', day: 5)]);
      expect(await store.posted(), hasLength(1));
      // The stale question was decided again when the payment posted.
      final k = (await store.observation('stmt:k'))!.txnId;
      expect((await store.observation('stmt:m'))!.txnId, k);
      expect(await store.reviews(), isEmpty);
      // "Add it" tapped on a Review list from before, with no flag: refused,
      // with its payment.
      await expectLater(
        store.settle('stmt:m', const ItsPayment()),
        throwsA(isA<StatementRowNotWaiting>().having((e) => e.txnId, 'txnId', k)),
      );
      expect(await store.posted(), hasLength(1));
    });

    test('G1: a row the matcher attached can still be separated, explicitly ("Not the same payment")', () async {
      final f = await saveFormat(store);
      await recSms(store, 'sms:1', DateTime(2026, 12, 6, 9), smsReading());
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      final t = (await store.observation('sms:1'))!.txnId;
      expect((await store.observation('stmt:a'))!.txnId, t);
      // Not without saying so (a stale Review tap looks the same).
      await expectLater(store.settle('stmt:a', const ItsPayment()), throwsA(isA<StatementRowNotWaiting>()));
      expect(await store.posted(), hasLength(1));
      expect(await store.settle('stmt:a', const ItsPayment(), separate: true), Detach(t!, const NewTxn()));
      expect(await store.posted(), hasLength(2));
      expect((await store.observation('stmt:a'))!.txnId, isNot(t));
    });

    test('C1 S3: the settle guard re-decides a stale review first and refuses', () async {
      final dir = Directory.systemTemp.createTempSync('settle_guard');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/l.db');
      var s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      final f = await saveFormat(s);
      await importAll(s, f, [rowOf(f, 'm', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      await recSms(s, 'sms:1', DateTime(2026, 12, 5, 9), smsReading());
      await s.close();
      // A review left stale (an older build, or a write cut short).
      final raw = sqlite3.open(file.path);
      raw.execute("DELETE FROM evidence WHERE message_id = 'stmt:m'");
      raw.execute(
        "UPDATE observations SET decision = 'review', txn_id = NULL, reason = ?, candidates = '[]' "
        "WHERE message_id = 'stmt:m'",
        [reviewNotOnAnyMessage],
      );
      raw.close();
      s = LedgerStore.open(NativeDatabase(file), clock: () => fixedClock);
      await expectLater(s.settle('stmt:m', const ItsPayment()), throwsA(isA<StatementRowNotWaiting>()));
      expect(await s.posted(), hasLength(1), reason: 'never posted twice');
      expect((await s.observation('stmt:m'))!.txnId, (await s.observation('sms:1'))!.txnId);
      expect(await s.userDecision('stmt:m'), isNull);
      await s.close();
    });

    test('C1: a row still waiting is settled as before; Same as on a D6e question too', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'm', day: 5, mode: StatementImportMode.matchOnly)], mode: StatementImportMode.matchOnly);
      expect(await store.settle('stmt:m', const ItsPayment()), const NewTxn());
      await recSms(store, 'sms:1', DateTime(2026, 12, 9, 19), smsReading(account: '1111', amount: 600));
      await importAll(store, f, [rowOf(f, 'b', day: 9, amount: 600)]);
      final card = (await store.observation('sms:1'))!.txnId!;
      expect(await store.settle('stmt:b', SameAs(card)), Attach(card));
    });

    test('I1 S8: undoing a checked import leaves a shared row match-only: it waits, it does not post', () async {
      final f = await saveFormat(store);
      final a = await importAll(store, f, [rowOf(f, 'r', day: 5), rowOf(f, 's', day: 6, amount: 900)]);
      await recSms(store, 'sms:1', DateTime(2026, 12, 6, 9), smsReading(amount: 900));
      final b = await importAll(store, f, [
        rowOf(f, 'r', day: 5, mode: StatementImportMode.matchOnly),
        rowOf(f, 's', day: 6, amount: 900, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect((await store.observation('stmt:r'))!.reader, 'statement:${f.id}', reason: 'R6 while A stands');
      await store.beginUndo(a);
      await store.undoImportRows(a);
      final r = (await store.observation('stmt:r'))!;
      expect((r.reader, r.decision, r.reason), ('statement-unchecked:${f.id}', 'review', reviewNotOnAnyMessage));
      final s2 = (await store.observation('stmt:s'))!;
      expect(s2.txnId, (await store.observation('sms:1'))!.txnId, reason: 'still on its SMS payment');
      expect([for (final t in await store.posted()) (t.amountMinor, t.verified)], [(900, true)]);
      expect((await store.statementImport(b))!.state, StatementImportState.done);
      expect((await store.statementRow('stmt:r'))!.importIds, [a, b], reason: 'a revision, not a delete');
    });

    test('I1: a row a live checked import also has stays checked', () async {
      final f = await saveFormat(store);
      final g = await saveFormat(store, signature: 'shape-2');
      final a = await importAll(store, f, [rowOf(f, 'r', day: 5)]);
      await importAll(store, g, [rowOf(g, 'r', day: 5)]);
      await store.beginUndo(a);
      await store.undoImportRows(a);
      expect((await store.posted()).single.verified, isTrue);
    });

    test('one lane: an import and an undo never run at once; unfinished imports are listed', () async {
      final f = await saveFormat(store);
      final done = await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      final next = await store.stageImportUnverified(formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'b', day: 6, amount: 1), rowOf(f, 'c', day: 7, amount: 2)],
      );
      expect([for (final i in await store.unfinishedImports()) i.id], [next]);
      expect(await store.decideImportRows(next, max: 1), (done: 1, total: 2));
      await expectLater(store.beginUndo(done), throwsA(isA<StatementLaneBusy>()));
      expect((await store.statementImport(done))!.state, StatementImportState.done);
      expect(await store.decideImportRows(next), (done: 2, total: 2));
      await store.beginUndo(done);
      final third = await store.stageImportUnverified(formatId: f.id,
        mode: StatementImportMode.checked,
        fileKind: 'csv',
        rows: [rowOf(f, 'd', day: 8, amount: 3)],
      );
      await expectLater(store.decideImportRows(third), throwsA(isA<StatementLaneBusy>()));
      expect([for (final i in await store.unfinishedImports()) (i.id, i.state)], [
        (done, StatementImportState.undoing),
        (third, StatementImportState.staged),
      ]);
      await store.undoImportRows(done);
      expect(await store.decideImportRows(third), (done: 1, total: 1));
      expect(await store.unfinishedImports(), isEmpty);
    });

    test('the owner corrects an account\'s type; a format\'s new type is the owner\'s word', () async {
      final f = await saveFormat(store, type: AccountType.card);
      await importAll(store, f, [rowOf(f, 'a', day: 5, amount: 77)]);
      Future<AccountType> type() async => (await store.accounts()).singleWhere((a) => a.id == f.accountId).type;
      expect(await type(), AccountType.card);
      await store.setAccountType(f.accountId, AccountType.bank);
      expect(await type(), AccountType.bank);
      await saveFormat(store, type: AccountType.wallet);
      expect(await type(), AccountType.wallet);
      expect(() => store.setAccountType(f.accountId, AccountType.unknown), throwsArgumentError);
      expect(() => store.setAccountType('acct:acme:0000', AccountType.bank), throwsStateError);
    });

    test('nearby re-decides run once per import chunk: 20 same-amount rows imported twice count once', () async {
      final f = await saveFormat(store);
      final g = await saveFormat(store, signature: 'shape-2');
      await importAll(store, f, [
        for (var i = 0; i < 20; i++) rowOf(f, 'm$i', day: 1 + i % 7, amount: 500, mode: StatementImportMode.matchOnly),
      ], mode: StatementImportMode.matchOnly);
      expect(await store.reviews(), hasLength(20));
      await importAll(store, g, [for (var i = 0; i < 20; i++) rowOf(g, 'k$i', day: 1 + i % 7, amount: 500)]);
      expect(await store.posted(), hasLength(20));
      expect(await store.reviews(), isEmpty, reason: 'every waiting row joined a payment at the chunk ends');
    });

    test('G3: correcting a wrong type repairs the second payment it caused (2 → 1)', () async {
      // The debit card's SMS, then the owner wrongly calls its account a card.
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 19), smsReading(account: '1111'));
      final card = accountIdFor(bank, '1111');
      await store.setAccountType(card, AccountType.card);
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      expect(await store.posted(), hasLength(2), reason: 'a credit card is never asked about');
      // Corrected: the row goes back to the question; one payment.
      await store.setAccountType(card, AccountType.bank);
      expect(await store.posted(), hasLength(1));
      final row = (await store.observation('stmt:a'))!;
      expect((row.decision, row.reason), ('review', reviewOtherAccount));
      expect(row.candidateTxnIds, [(await store.observation('sms:1'))!.txnId]);
    });

    test('G3: a correction that changes nothing for a row keeps its payment and id (no churn)', () async {
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 19), smsReading(account: '1111'));
      final card = accountIdFor(bank, '1111');
      await store.setAccountType(card, AccountType.card);
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      final id = (await store.observation('stmt:a'))!.txnId;
      // The same type again, and another type that still differs from bank.
      await store.setAccountType(card, AccountType.card);
      expect((await store.observation('stmt:a'))!.txnId, id);
      await store.setAccountType(card, AccountType.wallet);
      expect((await store.observation('stmt:a'))!.txnId, id);
      expect(await store.posted(), hasLength(2));
    });

    test('G3: a row the owner decided keeps its decision through a correction', () async {
      await recSms(store, 'sms:1', DateTime(2026, 12, 5, 19), smsReading(account: '1111'));
      final card = accountIdFor(bank, '1111');
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5)]);
      expect((await store.observation('stmt:a'))!.reason, reviewOtherAccount);
      await store.settle('stmt:a', const ItsPayment());
      await store.setAccountType(card, AccountType.bank);
      expect(await store.posted(), hasLength(2), reason: 'the owner said it is its own payment');
    });

    test('G4: a link whose accounts\' known types come to differ is dropped', () async {
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 3, amount: 11)]);
      await recSms(store, 'sms:1', DateTime(2026, 12, 4, 19), smsReading(account: '1111', amount: 12));
      final card = accountIdFor(bank, '1111');
      await store.addAccountLink((alias: card, account: f.accountId));
      expect(await store.accountLinks(), hasLength(1));
      await store.setAccountType(card, AccountType.card);
      expect(await store.accountLinks(), isEmpty, reason: 'marked removed');
      // A later row is not merged across it.
      await recSms(store, 'sms:2', DateTime(2026, 12, 9, 19), smsReading(account: '1111', amount: 600));
      await importAll(store, f, [rowOf(f, 'b', day: 9, amount: 600)]);
      expect((await store.observation('stmt:b'))!.decision, 'newTxn');
      // A link to an account of the same known type stays.
      await store.setAccountType(card, AccountType.bank);
      await store.addAccountLink((alias: card, account: f.accountId));
      await store.setAccountType(card, AccountType.bank);
      expect(await store.accountLinks(), hasLength(1));
    });

    test('a link between accounts whose known types differ is refused', () async {
      await recSms(
        store,
        'sms:0',
        DateTime(2026, 11, 1, 9),
        smsReading(account: '2391', bill: CardBill(card: '2391', totalMinor: 1000, dueOn: DateTime(2026, 11, 20))),
      );
      final f = await saveFormat(store);
      await importAll(store, f, [rowOf(f, 'a', day: 5, amount: 5)]);
      expect(
        () => store.addAccountLink((alias: accountIdFor(bank, '2391'), account: f.accountId)),
        throwsArgumentError,
      );
      expect(await store.accountLinks(), isEmpty);
    });
  });

  test('parity with MemoryLedger: repeated amounts, two formats, card SMS, settles, Not a payment, undo', () async {
    final r = Random(5);
    for (var round = 0; round < 150; round++) {
      final s = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock);
      final mem = MemoryLedger(clock: () => fixedClock);
      // Two formats of one account (another file shape of it).
      final formats = [await saveFormat(s), await saveFormat(s, signature: 'shape-2')];
      final ops = <Future<void> Function()>[];
      final memOps = <void Function()>[];
      // A follow-up (Not a payment, a withdrawal, It's a payment) runs after its parent.
      final parent = <int, int>{};
      // The last reading each row was recorded with in the reference.
      final last = <String, Observation>{};
      for (var k = 0; k < 8; k++) {
        final amount = r.nextBool() ? 50000 : 70000;
        final day = 1 + r.nextInt(5);
        if (r.nextInt(3) != 0) {
          final at = DateTime(2026, 12, day, 8 + r.nextInt(12));
          final o = smsReading(amount: amount, account: r.nextInt(3) == 0 ? '1111' : '2222');
          final m = smsMessage('sms:$k', at);
          ops.add(() async => s.record(m, o));
          memOps.add(() => mem.record(m.id, o.withMessage(m), reader: o.parser));
          if (r.nextInt(4) == 0) {
            parent[ops.length] = ops.length - 1;
            ops.add(() async => s.settle(m.id, const NotPayment()));
            memOps.add(() => mem.settle(m.id, const NotPayment(), o.withMessage(m), reader: o.parser));
          }
        }
        final f = formats[r.nextInt(2)];
        final mode = r.nextBool() ? StatementImportMode.checked : StatementImportMode.matchOnly;
        final row = rowOf(f, 'k$k', day: day, amount: amount, mode: mode);
        final id = row.message.id;
        final rowAt = ops.length;
        ops.add(() async => s.record(row.message, row.reading));
        memOps.add(() {
          last[id] = row.reading;
          mem.record(id, row.reading, reader: row.reading.parser);
        });
        if (r.nextInt(5) == 0) {
          final w = withdrawnStatementReading(row.reading);
          parent[ops.length] = rowAt;
          ops.add(() async => s.record(row.message, w));
          memOps.add(() {
            last[id] = w;
            mem.record(id, w, reader: w.parser);
          });
        }
        if (r.nextInt(4) == 0) {
          // "It's a payment" through the store's guard; the reference does
          // what the guard does: decide again, settle only if still waiting.
          parent[ops.length] = rowAt;
          // From the Review list (refused unless waiting) or the payment
          // sheet's "Not the same payment" (separate).
          final separate = r.nextBool();
          ops.add(() async {
            try {
              await s.settle(id, const ItsPayment(), separate: separate);
            } on StatementRowNotWaiting {
              // Already recorded.
            }
          });
          memOps.add(() {
            final o = last[id]!;
            if (!mem.reviews.containsKey(id)) {
              if (separate) mem.settle(id, const ItsPayment(), o, reader: o.parser);
              return;
            }
            mem.record(id, o, reader: o.parser);
            if (mem.reviews.containsKey(id)) mem.settle(id, const ItsPayment(), o, reader: o.parser);
          });
        }
      }
      // One shuffled order applied to both (same operation, same position);
      // each follow-up somewhere after its parent.
      final order = [
        for (var i = 0; i < ops.length; i++)
          if (!parent.containsKey(i)) i,
      ]..shuffle(r);
      for (final MapEntry(key: child, value: p) in parent.entries) {
        final at = order.indexOf(p) + 1;
        order.insert(at + r.nextInt(order.length - at + 1), child);
      }
      for (final i in order) {
        await ops[i]();
        memOps[i]();
      }
      final why = 'round $round';
      expect(
        [for (final t in await s.posted()) (t.id, t.amountMinor, t.verified, t.occurredAt.toUtc(), t.accountId)],
        [for (final t in mem.posted) (t.id, t.amountMinor, t.verified, t.occurredAt.toUtc(), t.accountId)],
        reason: why,
      );
      expect(
        {for (final MapEntry(:key, :value) in (await s.reviews()).entries) key: (value.reason, value.candidateTxnIds.join(','))},
        {for (final MapEntry(:key, :value) in mem.reviews.entries) key: (value.reason, value.candidateTxnIds.join(','))},
        reason: why,
      );
      for (final e in mem.evidence.where((e) => e.isLive)) {
        expect((await s.observation(e.messageId))!.txnId, e.txnId, reason: '$why ${e.messageId}');
      }
      await s.close();
    }
  });

  test('property (R1): imports of one format, overlapping, same or other mode: each movement once', () async {
    final r = Random(9);
    for (var round = 0; round < 20; round++) {
      final s = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock);
      final f = await saveFormat(s);
      // The account is fixed by the format, so a movement's key is the same
      // in every import of it (D4: account, day, direction, amount, ordinal).
      final movements = [
        for (var k = 0; k < 8; k++) (day: 1 + r.nextInt(28), amount: (1 + r.nextInt(30)) * 100, n: k),
      ];
      String key(({int day, int amount, int n}) x) => 'acct-${f.accountId}-${x.day}-${x.amount}-${x.n}';
      for (var imp = 0; imp < 3; imp++) {
        final mode = r.nextBool() ? StatementImportMode.checked : StatementImportMode.matchOnly;
        final from = r.nextInt(15);
        final rows = [
          for (final x in movements)
            if (x.day >= from && x.day <= from + 14) rowOf(f, key(x), day: x.day, amount: x.amount, mode: mode),
        ];
        if (rows.isEmpty) continue;
        await importAll(s, f, rows, mode: mode);
      }
      final posted = await s.posted();
      final keys = {for (final t in posted) (await s.evidenceOf(t.id)).map((e) => e.messageId).single};
      expect(keys.length, posted.length, reason: 'round $round: one row per payment');
      await s.close();
    }
    // And a format without an institution cannot exist.
    expect(() => saveFormat(store, institution: ''), throwsArgumentError);
  });
}
