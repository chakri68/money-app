// F4f fix wave (I2): DeviceStatements, the screens' statement actions on
// the phone, over the real F4e service and an in-memory ledger. Every
// statement, narration, account, amount and password here is synthetic.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor, QueryExecutor, QueryExecutorUser, QueryInterceptor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/perf/perf_log.dart';
import 'package:money_app/app/statements.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/capture/statement_device.dart';
import 'package:money_app/capture/statement_import.dart' hide StatementStaged;
import 'package:money_ingestion/money_ingestion.dart' show CardPayment, Direction, MessageSource, Observation, ObservationStatus, SourceMessage;
import 'package:money_storage/money_storage.dart' hide StatementImportState;

/// The agile-encrypted workbook of the statements package's tests, and its
/// (synthetic) password.
const _agilePassword = 'synthetic-pass-1';
Uint8List _agile() => File('../../packages/statements/test/fixtures/month_agile.xlsx').readAsBytesSync();

class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore();
  Uint8List bytes = Uint8List(0);
  Object? readError;

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);
  @override
  Future<void> jobProgress(int done, int total) async {}
  @override
  Future<void> jobStop(String kind) async {}
  @override
  Future<StatementPick?> statementPick() async => (uri: 'content://synthetic/1', name: null, size: bytes.length);
  @override
  Future<Uint8List> statementRead(String uri, {int? size}) async {
    if (readError case final e?) throw e;
    return bytes;
  }
}

String _money(int p) => '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';

/// A savings statement: money out and in columns, balances that follow
/// (checked), [n] rows a day apart from [startDay] of December 2026.
Uint8List bankCsv({int n = 6, int startDay = 13, String narration = 'UPI-ACME STORE', bool balance = true}) {
  final b = StringBuffer()
    ..writeln('Acme Bank Ltd')
    ..writeln('Account No :,XXXXXXXX2222')
    ..writeln()
    ..writeln('Date,Narration,Withdrawal Amt.,Deposit Amt.${balance ? ',Closing Balance' : ''}');
  var bal = 1000000;
  for (var i = 0; i < n; i++) {
    final day = startDay + i % 18;
    final amount = 10000 + 137 * (i % 7) + i;
    final out = i.isEven;
    bal += out ? -amount : amount;
    b.writeln(
      '$day/12/26,$narration $i,${out ? _money(amount) : ''},${out ? '' : _money(amount)}'
      '${balance ? ',${_money(bal)}' : ''}',
    );
  }
  return Uint8List.fromList(utf8.encode(b.toString()));
}

/// The review's card scenario (F4f review I1): a card statement with one
/// bare amount column and a balance; its dates read both ways.
Uint8List cardCsv() {
  final b = StringBuffer()
    ..writeln('Orbit Card')
    ..writeln('Card No :,XXXXXXXXXXXX2391')
    ..writeln()
    ..writeln('Date,Description,Amount,Balance');
  var owed = 100000;
  for (var i = 0; i < 6; i++) {
    final amount = 50000 + i * 1234;
    final spend = i != 3;
    owed += spend ? amount : -amount;
    b.writeln('${(i + 2).toString().padLeft(2, '0')}/12/26,SYNTHETIC SHOP $i,${_money(amount)},${_money(owed)}');
  }
  return Uint8List.fromList(utf8.encode(b.toString()));
}

const _acme = StatementAccount(
  institution: StatementInstitution('acme', 'Acme Bank'),
  last4: '2222',
  kind: StatementAccountKind.bank,
);
const _orbit = StatementAccount(
  institution: StatementInstitution('orbit', 'Orbit Card'),
  last4: '2391',
  kind: StatementAccountKind.card,
);

/// Counts the selects that read statement rows.
class _Counter extends QueryInterceptor {
  var statementReads = 0;
  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    if (statement.contains('statement_row')) statementReads++;
    return executor.runSelect(statement, args);
  }

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) => executor.ensureOpen(user);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final today = DateTime(2026, 12, 31, 10);
  late _Api api;
  late MemoryJobScheduler jobs;
  late LedgerStore ledger;
  late _Counter counter;
  late DeviceStatements device;
  late List<String> logs;
  final print0 = debugPrint;

  setUp(() {
    api = _Api();
    jobs = MemoryJobScheduler();
    counter = _Counter();
    ledger = LedgerStore.open(NativeDatabase.memory().interceptWith(counter), clock: () => today);
    device = DeviceStatements(
      api,
      service: StatementImportService(api, jobs: jobs, ledger: ledger, clock: () => today, perf: PerfLog(enabled: false)),
      clock: () => today,
    );
    logs = [];
    debugPrint = (m, {wrapWidth}) => logs.add(m ?? '');
  });
  tearDown(() async {
    debugPrint = print0;
    await ledger.close();
  });

  Future<void> runJob({Future<bool> Function()? cancelled, int batch = 100}) => runStatementImportJob(
    api,
    ledger: ledger,
    clock: () => today,
    scheduler: jobs,
    cancelled: cancelled ?? () async => false,
    perf: PerfLog(enabled: false),
    batch: batch,
  );

  Future<StatementDraft> open(Uint8List bytes, {String? password}) async {
    api.bytes = bytes;
    expect(await device.pick(), isTrue);
    final r = await device.open(password: password);
    return (r as StatementOpened).draft;
  }

  /// Opens [bytes] and stages it as [account]'s (checked, no overlap).
  Future<int> stage(Uint8List bytes, {StatementAccount account = _acme, bool unchecked = false}) async {
    final d = await open(bytes);
    final r = await device.stage(d, account, unchecked: unchecked);
    return (r as StatementStaged).importId;
  }

  group('the confirmation is tied to the mapping shown', () {
    test('confirm, check and stage refuse a draft that is not the last one shown', () async {
      final d0 = await open(cardCsv());
      expect(d0.directionNeedsConfirm, isTrue);
      expect((d0.directionSettled, d0.canImport), (false, false));
      final d1 = await device.update(d0, owed: true);
      expect(d1.owed, isTrue);
      await expectLater(device.confirmDirection(d0, d0.samples.first), throwsStateError);
      await expectLater(
        device.confirmDirection(d1, StatementSampleRow(day: DateTime(1999), out: true, amountMinor: 1)),
        throwsStateError,
        reason: 'a row the draft did not show',
      );
      await expectLater(device.check(d0, _orbit), throwsStateError);
      await expectLater(device.stage(d0, _orbit), throwsStateError);
      final d2 = await device.confirmDirection(d1, d1.samples.first);
      expect((d2.directionConfirmed, d2.directionSettled), (true, true));
      // A changed convention drops the confirmation.
      final d3 = await device.update(d2, owed: false);
      expect(d3.directionConfirmed, isFalse);
    });

    test('an ambiguous date order is not chosen until the owner chooses', () async {
      final d0 = await open(cardCsv());
      expect((d0.dateOrderAmbiguous, d0.dateOrderChosen, d0.dateOrderSettled), (true, false, false));
      final d1 = await device.update(d0, dayFirst: true);
      expect((d1.dateOrderChosen, d1.dayFirst), (true, true));
    });

    test('of two date columns, the one used shows, and swapping is read back', () async {
      final b = StringBuffer()
        ..writeln('Date,Narration,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance')
        ..writeln('13/12/26,A,14/12/26,100.00,,900.00')
        ..writeln('15/12/26,B,16/12/26,,50.00,950.00');
      final d0 = await open(Uint8List.fromList(utf8.encode(b.toString())));
      expect((d0.hasTwoDates, d0.datedByValue), (true, false));
      final d1 = await device.update(d0, column: 2, role: StatementRole.date);
      final d2 = await device.update(d1, column: 0, role: StatementRole.valueDate);
      expect(d2.datedByValue, isTrue);
      expect(d2.samples.first.day, DateTime(2026, 12, 14));
    });
  });

  group('I1: a direction not confirmed', () {
    test('is refused unasked, staged unchecked by choice, and marked so Add all warns', () async {
      var d = await open(cardCsv());
      d = await device.update(d, dayFirst: true);
      d = await device.update(d, owed: true);
      final checks = await device.check(d, _orbit);
      expect(checks.directionUnconfirmed, isTrue);
      expect(checks.failed, isTrue, reason: 'Fix the mapping or Import as unchecked, never plain Import');
      final refused = await device.stage(d, _orbit);
      expect(refused, isA<StatementChecksFailedResult>());
      final staged = await device.stage(d, _orbit, unchecked: true);
      expect(staged, isA<StatementStaged>());
      await runJob();
      await device.refresh();
      final i = device.imports.single;
      expect((i.checked, i.checksFailed), (false, true));
    });

    test('confirmed, the same card statement imports without asking', () async {
      var d = await open(cardCsv());
      d = await device.update(d, dayFirst: true);
      d = await device.update(d, owed: true);
      d = await device.confirmDirection(d, d.samples.first);
      final checks = await device.check(d, _orbit);
      expect(checks.directionUnconfirmed, isFalse);
      final r = await device.stage(d, _orbit, unchecked: checks.failed);
      expect(r, isA<StatementStaged>());
    });
  });

  group('flags into the request', () {
    test('failed checks: refused, then unchecked; an overlap: stopped, then imported anyway', () async {
      // A broken balance on the third row.
      final lines = utf8.decode(bankCsv()).split('\n');
      final cells = lines[6].split(',');
      cells[4] = '1.00';
      lines[6] = cells.join(',');
      var d = await open(Uint8List.fromList(utf8.encode(lines.join('\n'))));
      final checks = await device.check(d, _acme);
      expect((checks.failed, checks.continuity, checks.firstBadRow), (true, -1, 7));
      expect(await device.stage(d, _acme), isA<StatementChecksFailedResult>());
      expect(await device.stage(d, _acme, unchecked: true), isA<StatementStaged>());
      await runJob();

      await stage(bankCsv(n: 6, startDay: 20));
      await runJob();
      d = await open(bankCsv(n: 6, startDay: 22, narration: 'OTHER TEXT'));
      final stopped = await device.stage(d, _acme);
      expect(stopped, isA<StatementOverlaps>());
      expect(device.holdsFile, isTrue, reason: 'kept for Import anyway');
      expect(await device.stage(d, _acme, anyway: true), isA<StatementStaged>());
      await device.refresh();
      expect(device.imports, hasLength(3));
    });
  });

  group('errors', () {
    test('read errors become the password and unreadable states', () async {
      api.bytes = _agile();
      await device.pick();
      expect(await device.open(), isA<StatementNeedsPassword>().having((r) => r.wrong, 'wrong', false));
      expect(await device.open(password: 'not-it'), isA<StatementNeedsPassword>().having((r) => r.wrong, 'wrong', true));
      expect(await device.open(password: _agilePassword), isA<StatementOpened>());

      api.bytes = Uint8List.fromList([...utf8.encode('%PDF-1.7\n'), ...List.generate(64, (i) => i * 7 % 256)]);
      await device.pick();
      expect(await device.open(), isA<StatementUnreadable>());

      api.readError = PlatformException(code: 'BAD_ARGS', message: 'too large');
      await device.pick();
      expect(await device.open(), isA<StatementUnreadable>().having((r) => r.message, 'message', contains('20 MB')));
    });

    test('a busy lane is StatementBusy; a row no longer waiting is Already recorded', () async {
      final done = await stage(bankCsv(n: 3));
      await runJob();
      await stage(bankCsv(n: 4, startDay: 20));
      await runJob(batch: 2, cancelled: () async => true);
      await expectLater(device.undo(done), throwsA(isA<StatementBusy>()));
      await runJob();
      // A checked import's row is on a payment: not waiting in Review.
      final row = (await ledger.importRows(done)).first.$1.id;
      final txn = (await ledger.posted()).first.id;
      await expectLater(device.sameAs(row, txn), throwsA(isA<StatementAlreadyRecorded>()));
    });
  });

  test('M7: a paused import can be undone', () async {
    final id = await stage(bankCsv(n: 9));
    await runJob(batch: 3, cancelled: () async => true);
    await device.refresh();
    expect(device.imports.single.state, StatementImportState.deciding);
    await device.undo(id);
    await runJob();
    await device.refresh();
    expect(device.imports.single.state, StatementImportState.undone);
    expect(await ledger.posted(), isEmpty);
  });

  test('the payment sheet\'s Not the same payment makes the row its own payment', () async {
    final at = DateTime(2026, 12, 13, 9);
    await ledger.record(
      SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: ''),
      const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 10000, direction: Direction.debit, accountLast4: '2222'),
    );
    final id = await stage(bankCsv(n: 3));
    await runJob();
    expect(await ledger.posted(), hasLength(3), reason: 'the first row matched the SMS');
    final row = (await ledger.importRows(id)).first.$1.id;
    await device.separate(row);
    expect(await ledger.posted(), hasLength(4));
  });

  group('memory', () {
    test('the file is dropped after staging and on discard; the password is never kept or logged', () async {
      await open(_agile(), password: _agilePassword);
      expect(device.holdsFile, isTrue);
      device.discard();
      expect(device.holdsFile, isFalse);
      expect(await device.open(), isA<StatementUnreadable>(), reason: 'nothing to open again');

      await stage(bankCsv());
      expect(device.holdsFile, isFalse);
      for (final l in logs) {
        expect(l, isNot(contains(_agilePassword)));
        expect(l, isNot(contains('ACME STORE')));
      }
    });

    test('a file changed since its preview is not staged (fileHash)', () async {
      final d = await open(bankCsv());
      api.bytes[api.bytes.length - 3] ^= 1;
      await expectLater(device.stage(d, _acme), throwsStateError);
    });
  });

  group('F4g figures', () {
    Future<void> sms(String id, DateTime at, int amount, {Direction direction = Direction.debit}) => ledger.record(
      SourceMessage(id: id, source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: ''),
      Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: amount, direction: direction, accountLast4: '2222', counterparty: 'acmestore@okbank'),
    );

    test('the balance as printed, what was recorded since, and the payments not on the statement', () async {
      // Rows on 13–18 Dec; an SMS on the 14th the statement lacks, and two after it.
      await sms('sms:missing', DateTime(2026, 12, 14, 9), 77700);
      await sms('sms:after1', DateTime(2026, 12, 20, 9), 5000);
      await sms('sms:after2', DateTime(2026, 12, 21, 9), 9000, direction: Direction.credit);
      await stage(bankCsv(n: 6, startDay: 13));
      await runJob();
      await device.refresh();
      final i = device.imports.single;
      expect(i.notOnStatement.map((m) => (m.amountMinor, m.at.day)), [(77700, 14)]);
      expect(i.coverage, 0, reason: 'no row matched a message');
      final b = device.balances.single;
      expect((b.account, b.day, b.owed), ('Unknown bank ••2222', DateTime(2026, 12, 18), false));
      expect(b.balanceMinor, isPositive);
      expect((b.inSinceMinor, b.outSinceMinor), (9000, 5000));
    });

    test('I3: two imports of the same rows and no SMS: 0%, fresh; a late SMS raises it', () async {
      await stage(bankCsv(n: 4, startDay: 13));
      await runJob();
      // The same period again, from another export (other narrations: a
      // changed overlap, imported anyway): its rows match import 1's payments.
      final d = await open(bankCsv(n: 4, startDay: 13, narration: 'OTHER TEXT'));
      final r = await device.stage(d, _acme);
      expect(r, isA<StatementOverlaps>());
      expect(await device.stage(d, _acme, anyway: true), isA<StatementStaged>());
      await runJob();
      await device.refresh();
      expect([for (final i in device.imports) i.coverage], [0, 0]);
      expect((await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today)).coverage, 0);
      // A late SMS for the first row: both imports now have it.
      await sms('sms:late', DateTime(2026, 12, 13, 9), 10000);
      await device.refresh();
      expect([for (final i in device.imports) i.coverage], [0.25, 0.25]);
      expect((await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today)).coverage, 0.25);
    });

    test('M3: a card bill payment is neither money in nor out since the statement', () async {
      await stage(bankCsv(n: 2, startDay: 13));
      await runJob();
      await ledger.record(
        SourceMessage(id: 'sms:bill', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: DateTime(2026, 12, 20, 9), receivedAt: DateTime(2026, 12, 20, 9), body: ''),
        const Observation(
          status: ObservationStatus.parsed,
          parser: 'ai:g',
          amountMinor: 250000,
          direction: Direction.debit,
          accountLast4: '2222',
          cardPayment: CardPayment(card: '2391'),
        ),
      );
      await device.refresh();
      expect((device.balances.single.inSinceMinor, device.balances.single.outSinceMinor), (0, 0));
    });

    test('the Overview\'s coverage: of the latest statement\'s rows, the share the messages had', () async {
      expect((await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today)).coverage, isNull);
      // The first row (13 Dec, 100.13 out) has its SMS.
      await sms('sms:1', DateTime(2026, 12, 13, 9), 10000);
      await stage(bankCsv(n: 4, startDay: 13));
      await runJob();
      final s = await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today);
      expect(s.coverage, 0.25);
    });
  });

  group('I3: Review with a large match-only import', () {
    Future<(int, int)> snapshotReads(int rows) async {
      // No balance column: it cannot be checked, so it imports match-only.
      await stage(bankCsv(n: rows, startDay: 1, balance: false), unchecked: true);
      await runJob(batch: 1000);
      counter.statementReads = 0;
      final sw = Stopwatch()..start();
      final s = await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today);
      final review = s.review.where((r) => r.statementImportId != null).length;
      expect(review, rows);
      expect(s.review.every((r) => r.statementImportId == null || r.statementUnchecked), isTrue);
      debugPrint = print0;
      debugPrint('snapshot with $rows statement rows in Review: ${sw.elapsedMilliseconds} ms');
      return (counter.statementReads, sw.elapsedMilliseconds);
    }

    test('the snapshot reads statement rows in a fixed number of queries', () async {
      final (small, _) = await snapshotReads(20);
      await ledger.close();
      counter = _Counter();
      ledger = LedgerStore.open(NativeDatabase.memory().interceptWith(counter), clock: () => today);
      device = DeviceStatements(
        api,
        service: StatementImportService(api, jobs: jobs, ledger: ledger, clock: () => today, perf: PerfLog(enabled: false)),
        clock: () => today,
      );
      final (large, _) = await snapshotReads(500);
      expect(large, small, reason: 'not one or two per row');
    });
  });
}

