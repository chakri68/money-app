// F4e statement import pipeline. Every statement, narration, account and
// amount here is synthetic test data.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/perf/perf_log.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/statement_import.dart';
import 'package:money_app/capture/statement_prepare.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction, MessageSource, Observation, ObservationStatus, SourceMessage;
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType;
import 'package:money_statements/money_statements.dart' show BalanceConvention;
import 'package:money_reconciliation/money_reconciliation.dart' show reviewNotOnAnyMessage;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

const _password = 'SYNTHETIC-PASSWORD-7d1e';

/// The capture channel in memory: its key-value store (settings live there
/// too) and the job calls.
class _Api extends CaptureApi {
  final kv = MemoryKeyValueStore();
  final progress = <(int, int)>[];
  final stopped = <String>[];

  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);
  @override
  Future<void> jobProgress(int done, int total) async => progress.add((done, total));
  @override
  Future<void> jobStop(String kind) async => stopped.add(kind);
}

/// [_Api] with a real ledger file in [dir]: what `openLedger` asks the
/// platform for (the target, the directory), as on the phone's worker.
class _DeviceApi extends _Api {
  _DeviceApi(this.dir);
  final String dir;
  @override
  Future<String> ledgerDirectory() async => dir;
  @override
  Future<LedgerTarget> ledgerTarget() async => LedgerTarget(key: 'c3' * 32, name: 'ledger.db');
}

/// A synthetic savings statement: a preamble, the header, [n] rows from
/// [startDay] of December 2026 (one a day, alternately money out and in),
/// balances that follow. [narration] changes the text of every row.
Uint8List statementCsv({int n = 6, int startDay = 1, int opening = 1000000, String narration = 'UPI-ACME STORE'}) {
  final out = StringBuffer()
    ..writeln('Acme Bank Ltd')
    ..writeln('Account No :,XXXXXXXX2222')
    ..writeln()
    ..writeln('Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance');
  var bal = opening;
  for (var i = 0; i < n; i++) {
    final day = startDay + i;
    final d = '${day.toString().padLeft(2, '0')}/12/26';
    final amount = 10000 + 137 * (day % 7) + day;
    final out_ = i.isEven;
    bal += out_ ? -amount : amount;
    String money(int p) => '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';
    out.writeln(
      '$d,$narration $day,,$d,${out_ ? money(amount) : ''},${out_ ? '' : money(amount)},${money(bal)}',
    );
  }
  return Uint8List.fromList(utf8.encode(out.toString()));
}

/// What the owner confirms for [bytes], from its preview.
StatementImportRequest requestFor(Uint8List bytes, StatementPreview p, {bool anyway = false, String? password}) =>
    StatementImportRequest(
      bytes: bytes,
      password: password,
      headerRow: p.headerRow!,
      mappingJson: p.mappingJson!,
      institutionId: 'acme',
      accountMask: '2222',
      accountType: 'bank',
      formatName: 'Acme savings, CSV',
      importAnyway: anyway,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final today = DateTime(2026, 12, 31, 10);
  late _Api api;
  late MemoryJobScheduler jobs;
  late LedgerStore ledger;
  late List<String> perf;
  late StatementImportService service;

  setUp(() {
    api = _Api();
    jobs = MemoryJobScheduler();
    ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => today);
    perf = [];
    service = StatementImportService(
      api,
      jobs: jobs,
      ledger: ledger,
      clock: () => today,
      perf: PerfLog(enabled: true, sink: perf.add),
    );
  });
  tearDown(() => ledger.close());

  Future<void> runJob({Future<bool> Function()? cancelled, int batch = 100, LedgerStore? store}) => runStatementImportJob(
    api,
    ledger: store ?? ledger,
    clock: () => today,
    scheduler: jobs,
    cancelled: cancelled ?? () async => false,
    perf: PerfLog(enabled: true, sink: perf.add),
    batch: batch,
  );

  Future<StatementStaged> stageFile(Uint8List bytes, {bool anyway = false, String? password}) async {
    final p = await service.preview(bytes, password: password, convention: BalanceConvention.held);
    return service.stage(requestFor(bytes, p, anyway: anyway, password: password));
  }

  test('preview, stage, the job decides: a checked import, counted, an SMS matched', () async {
    final sms = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      amountMinor: 10000 + 137 * 1 + 1,
      direction: Direction.debit,
      accountLast4: '2222',
    );
    final at = DateTime(2026, 12, 1, 9);
    await ledger.record(
      SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: ''),
      sms,
    );
    final bytes = statementCsv();
    final p = await service.preview(bytes, convention: BalanceConvention.held);
    expect(p.headerRow, 3);
    expect(p.kind, 'csv');
    expect(p.suggestedLast4, '2222');
    expect(p.lines, hasLength(10));
    final staged = await service.stage(requestFor(bytes, p));
    expect(staged.staged, isTrue);
    expect((staged.rows, staged.mode), (6, StatementImportMode.checked));
    expect(jobs.scheduled.keys, [JobKind.statementImport]);
    await runJob(batch: 4);
    final imp = (await service.imports()).single;
    expect(imp.state, StatementImportState.done);
    expect(imp.counts, const StatementCounts(rows: 6, matched: 1, added: 5, review: 0, other: 0));
    expect(await ledger.posted(), hasLength(6));
    expect(api.progress.last, (6, 6));
    expect((await ledger.accounts()).singleWhere((a) => a.mask == '2222').type, AccountType.bank);
    // Timing lines only.
    expect(perf, isNotEmpty);
    for (final l in perf) {
      expect(l, matches(RegExp(r'^statement phase=(parse|stage|decide|undo) rows=\d+ ms=\d+$')));
    }
  });

  test('the job resumes after a kill mid-batch, and after the owner\'s pause', () async {
    await stageFile(statementCsv(n: 9));
    // The owner pauses during the first batch: progress saved, not booked again.
    await runJob(
      batch: 3,
      cancelled: () async {
        await service.cancel();
        return true;
      },
    );
    var imp = (await service.unfinished()).single;
    expect((imp.state, imp.cursor), (StatementImportState.deciding, 3));
    expect(jobs.scheduled[JobKind.statementImport], today, reason: 'only the stage booked it');
    expect(api.stopped, ['statementImport']);
    // A kill between a row's record and its cursor: the row is recorded again (a Skip).
    final (m, o) = (await ledger.importRows(imp.id, from: 3, limit: 1)).single;
    await ledger.record(m, o);
    await runJob(batch: 3);
    imp = (await service.imports()).single;
    expect(imp.state, StatementImportState.done);
    expect(imp.counts!.added, 9);
    expect(await ledger.posted(), hasLength(9));
    expect(await service.unfinished(), isEmpty);
    expect(api.kv.entries.containsKey(statementPauseKey), isFalse, reason: 'the next run cleared the pause');
  });

  group('F4e fix wave', () {
    test('C1: an older staged import and a newer one being undone: both finish', () async {
      final a = (await stageFile(statementCsv(n: 3))).importId!;
      final b = (await stageFile(statementCsv(n: 3, startDay: 10))).importId!;
      await service.undo(b);
      await runJob();
      final states = {for (final i in await service.imports()) i.id: i.state};
      expect(states, {a: StatementImportState.done, b: StatementImportState.undone});
      expect(await ledger.posted(), hasLength(3));
      expect(jobs.scheduled[JobKind.statementImport], today, reason: 'never rebooked for a lane it holds itself');
    });

    test('C1 property: any order of stage, undo and cut or whole runs never locks the lane', () async {
      final r = Random(3);
      for (var round = 0; round < 40; round++) {
        final store = LedgerStore.open(NativeDatabase.memory(), clock: () => today);
        final s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
        final files = <int, int>{}; // import id -> rows
        var nextDay = 1;
        for (var op = 0; op < 8; op++) {
          switch (r.nextInt(3)) {
            case 0 when nextDay < 26:
              // Two rows or more: a checked file (one row cannot be).
              final n = 2 + r.nextInt(2);
              final bytes = statementCsv(n: n, startDay: nextDay);
              nextDay += n + 1;
              final p = await s.preview(bytes, convention: BalanceConvention.held);
              final st = await s.stage(requestFor(bytes, p));
              files[st.importId!] = n;
            case 1 when files.isNotEmpty:
              final id = files.keys.elementAt(r.nextInt(files.length));
              try {
                await s.undo(id);
              } on StatementLaneBusy {
                // Another import holds the lane: the owner tries later.
              }
            default:
              var budget = r.nextInt(3);
              await runStatementImportJob(api, ledger: store, clock: () => today, scheduler: jobs, batch: 1, cancelled: () async => budget-- <= 0);
          }
        }
        // Whatever was done: the job finishes everything, in a few runs.
        for (var run = 0; run < 5 && (await store.unfinishedImports()).isNotEmpty; run++) {
          await runStatementImportJob(api, ledger: store, clock: () => today, scheduler: jobs, cancelled: () async => false);
        }
        final imports = await store.statementImports();
        expect(await store.unfinishedImports(), isEmpty, reason: 'round $round');
        final done = [for (final i in imports) if (i.state == StatementImportState.done) i.id];
        expect(imports.every((i) => i.state == StatementImportState.done || i.state == StatementImportState.undone), isTrue);
        expect(await store.posted(), hasLength(done.fold<int>(0, (n, id) => n + files[id]!)), reason: 'round $round');
        await store.close();
      }
    });

    test('I1: a broken balance is checked before staging, refused, then staged match-only by choice', () async {
      // The third row's balance does not follow.
      final good = utf8.decode(statementCsv(n: 4));
      final lines = good.split('\n');
      final cells = lines[6].split(',');
      cells[6] = '1.00';
      lines[6] = cells.join(',');
      final bytes = Uint8List.fromList(utf8.encode(lines.join('\n')));
      final p = await service.preview(bytes, convention: BalanceConvention.held);
      final r = requestFor(bytes, p);
      final check = await service.check(r);
      expect(check.failed, isTrue);
      expect(check.continuity, -1);
      expect(check.firstBadLine, isNotNull);
      await expectLater(service.stage(r), throwsA(isA<StatementChecksFailed>()));
      expect(await service.imports(), isEmpty);
      final staged = await service.stage(
        StatementImportRequest(
          file: p.file,
          headerRow: r.headerRow,
          mappingJson: r.mappingJson,
          institutionId: 'acme',
          accountMask: '2222',
          accountType: 'bank',
          formatName: 'f',
          asMatchOnly: true,
        ),
      );
      expect(staged.mode, StatementImportMode.matchOnly);
      final imp = (await service.imports()).single;
      expect(imp.checksFailed, isTrue, reason: '"Add all" says the directions are unchecked');
      // A good file's import is not.
      final ok = await stageFile(statementCsv(n: 3, startDay: 20));
      expect((await service.imports()).firstWhere((i) => i.id == ok.importId).checksFailed, isFalse);
    });

    test('I2: a run the system stopped books itself again; the owner\'s pause does not', () async {
      await stageFile(statementCsv(n: 6));
      await runJob(batch: 2, cancelled: () async => true);
      expect(jobs.scheduled[JobKind.statementImport], today.add(statementCutRetry));
      jobs.scheduled.clear();
      await runJob(
        batch: 2,
        cancelled: () async {
          await service.cancel();
          return true;
        },
      );
      expect(jobs.scheduled, isEmpty);
    });

    test('I2: an import whose decide keeps failing ends failed, frees the lane and can be undone', () async {
      final dir = Directory.systemTemp.createTempSync('statement_failing');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/ledger.db');
      var store = LedgerStore.open(NativeDatabase(file), clock: () => today);
      var s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
      final p = await s.preview(statementCsv(n: 4), convention: BalanceConvention.held);
      final bad = (await s.stage(requestFor(statementCsv(n: 4), p))).importId!;
      await runJob(store: store, batch: 1, cancelled: () async => true);
      final q = await s.preview(statementCsv(n: 2, startDay: 20), convention: BalanceConvention.held);
      final good = (await s.stage(requestFor(statementCsv(n: 2, startDay: 20), q))).importId!;
      final second = (await store.importRows(bad, from: 1, limit: 1)).single.$1.id;
      await store.close();
      final raw = sqlite3.open(file.path);
      raw.execute('UPDATE statement_row_imports SET reading = ? WHERE message_id = ?', ['not json', second]);
      raw.close();
      store = LedgerStore.open(NativeDatabase(file), clock: () => today);
      s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
      for (var i = 1; i < maxImportFailures; i++) {
        jobs.scheduled.clear();
        await runJob(store: store);
        expect((await store.statementImport(bad))!.failures, i);
        expect(jobs.scheduled[JobKind.statementImport], today.add(statementRetry * i), reason: 'backs off');
      }
      await runJob(store: store);
      final states = {for (final i in await s.imports()) i.id: i.state};
      expect(states, {bad: StatementImportState.failed, good: StatementImportState.done});
      await s.undo(bad);
      await runJob(store: store);
      expect((await store.statementImport(bad))!.state, StatementImportState.undone);
      expect(await store.posted(), hasLength(2));
      await store.close();
    });

    test('M1: staging from the preview\'s grid needs neither the bytes nor the password again', () async {
      final bytes = statementCsv();
      final p = await service.preview(bytes, password: _password, convention: BalanceConvention.held);
      expect(p.file, isNotNull);
      final staged = await service.stage(
        StatementImportRequest(
          file: p.file,
          headerRow: p.headerRow!,
          mappingJson: p.mappingJson!,
          institutionId: 'acme',
          accountMask: '2222',
          accountType: 'bank',
          formatName: 'f',
        ),
      );
      expect((staged.staged, staged.rows), (true, 6));
    });

    test('re-review: a previewed file is tied to its sheet and bytes; bytes or file, never both', () async {
      final x = statementCsv(n: 3);
      final y = statementCsv(n: 3, startDay: 20);
      final px = await service.preview(x, convention: BalanceConvention.held);
      final py = await service.preview(y, convention: BalanceConvention.held);
      expect(px.file!.fileHash, isNot(py.file!.fileHash));
      expect(previewedFileHash(x, 0), px.file!.fileHash);
      expect(previewedFileHash(x, 1), isNot(px.file!.fileHash));
      // The sheet asked for is not the previewed one: refused.
      final wrongSheet = StatementImportRequest(
        file: px.file,
        sheet: 1,
        headerRow: px.headerRow!,
        mappingJson: px.mappingJson!,
        institutionId: 'acme',
        accountMask: '2222',
        accountType: 'bank',
        formatName: 'f',
      );
      await expectLater(
        service.stage(wrongSheet),
        throwsA(isA<StatementReadFailed>().having((e) => e.error, 'error', 'badRequest')),
      );
      // Both at once is a programming error (asserted in debug, refused in release).
      expect(
        () => StatementImportRequest(
          bytes: y,
          file: px.file,
          headerRow: 3,
          mappingJson: '{}',
          institutionId: 'acme',
          accountMask: '2222',
          accountType: 'bank',
          formatName: 'f',
        ),
        throwsA(isA<AssertionError>()),
      );
      expect(await service.imports(), isEmpty);
    });

    test('M4: a file dated by its value date saves a value-date format (R4, from the mapping)', () async {
      final csv = StringBuffer()
        ..writeln('Value Date,Narration,Withdrawal Amt.,Deposit Amt.,Closing Balance')
        ..writeln('01/12/26,UPI-ACME ONE,500.00,,9500.00')
        ..writeln('02/12/26,UPI-ACME TWO,700.00,,8800.00');
      final bytes = Uint8List.fromList(utf8.encode(csv.toString()));
      // The owner maps the only date there is, the value date, as the date
      // (the suggestion has no date role to offer).
      final twin = Uint8List.fromList(utf8.encode(csv.toString().replaceFirst('Value Date', 'Date')));
      final m = (await service.preview(twin, convention: BalanceConvention.held)).mappingJson!;
      final p = await service.preview(bytes, convention: BalanceConvention.held);
      final staged = await service.stage(
        StatementImportRequest(
          file: p.file,
          headerRow: 0,
          mappingJson: m,
          institutionId: 'acme',
          accountMask: '2222',
          accountType: 'bank',
          formatName: 'value-dated',
        ),
      );
      expect((await ledger.statementFormat(staged.formatId))!.dateColumn, StatementDateColumn.value);
      final t = await stageFile(statementCsv(n: 2, startDay: 20));
      expect((await ledger.statementFormat(t.formatId))!.dateColumn, StatementDateColumn.transaction);
    });

    test('M2: the real staging path (the ledger opened from the platform, as on the worker) and the job', () async {
      final dir = Directory.systemTemp.createTempSync('statement_real');
      addTearDown(() => dir.deleteSync(recursive: true));
      final a = _DeviceApi(dir.path);
      final s = StatementImportService(a, jobs: jobs, clock: () => today, perf: PerfLog(enabled: false));
      final bytes = statementCsv(n: 4);
      final p = await s.preview(bytes, convention: BalanceConvention.held);
      final staged = await s.stage(requestFor(bytes, p));
      expect(staged.staged, isTrue);
      await runStatementImportJob(a, clock: () => today, scheduler: jobs, cancelled: () async => false);
      expect((await s.imports()).single.state, StatementImportState.done);
    });
  });

  test('overlap: the same file again stages quietly; a differing one is stopped until imported anyway', () async {
    await stageFile(statementCsv(n: 6));
    await runJob();
    final again = await stageFile(statementCsv(n: 6));
    expect(again.staged, isTrue);
    expect(again.overlap, isNull);
    await runJob();
    expect(await ledger.posted(), hasLength(6), reason: 'a re-import changes nothing');
    // Days 4–9 with other narrations: the overlap differs.
    final other = statementCsv(n: 6, startDay: 4, narration: 'OTHER TEXT');
    final stopped = await stageFile(other);
    expect(stopped.staged, isFalse);
    expect(stopped.overlap!.changed + stopped.overlap!.added + stopped.overlap!.missing, greaterThan(0));
    expect((await service.imports()), hasLength(2), reason: 'nothing staged');
    final anyway = await stageFile(other, anyway: true);
    expect(anyway.staged, isTrue);
  });

  test('lane busy: an undo waits while another import is decided', () async {
    await stageFile(statementCsv(n: 3));
    await runJob();
    final done = (await service.imports()).single.id;
    await stageFile(statementCsv(n: 4, startDay: 10));
    await runJob(batch: 2, cancelled: () async => true);
    await expectLater(service.undo(done), throwsA(isA<StatementLaneBusy>()));
    await runJob();
    await service.undo(done);
    await runJob();
    expect((await service.imports()).firstWhere((i) => i.id == done).state, StatementImportState.undone);
    expect(await ledger.posted(), hasLength(4));
  });

  test('the password is never persisted: not in KV, prefs, the job system or the ledger file', () async {
    final dir = Directory.systemTemp.createTempSync('statement_password');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/ledger.db');
    final store = LedgerStore.open(NativeDatabase(file), clock: () => today);
    final s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: true, sink: perf.add));
    final bytes = statementCsv();
    final p = await s.preview(bytes, password: _password, convention: BalanceConvention.held);
    final r = requestFor(bytes, p, password: _password);
    expect(r.toString(), isNot(contains(_password)));
    await s.stage(r);
    await runJob(store: store);
    await store.close();
    final kv = jsonEncode(api.kv.entries);
    expect(kv, isNot(contains(_password)));
    expect(jobs.scheduled.keys, [JobKind.statementImport], reason: 'the job is booked by kind only');
    expect(perf.join('\n'), isNot(contains(_password)));
    final raw = file.readAsBytesSync();
    expect(_contains(raw, utf8.encode(_password)), isFalse);
    for (final l in perf) {
      expect(l, isNot(contains('ACME')));
    }
  });

  test('the 20 MB cap: a larger file is refused before reading', () async {
    final big = Uint8List(statementMaxBytes + 1);
    await expectLater(
      service.preview(big, convention: BalanceConvention.held),
      throwsA(isA<StatementReadFailed>().having((e) => e.error, 'error', 'tooLarge')),
    );
    expect(statementMaxBytes, 20 * 1024 * 1024);
    await expectLater(
      service.preview(Uint8List(0), convention: BalanceConvention.held),
      throwsA(isA<StatementReadFailed>()),
    );
  });

  test('staging on a worker isolate: the request and the rows cross and come back equal', () async {
    final bytes = statementCsv();
    final p = await Isolate.run(() => previewStatement(bytes, convention: BalanceConvention.held));
    final local = previewStatement(bytes, convention: BalanceConvention.held);
    expect((p.headerRow, p.mappingJson), (local.headerRow, local.mappingJson));
    expect(p.lines, local.lines);
    final r = requestFor(bytes, p, password: _password);
    List<(String, int, String)> rows(StatementImportRequest r) => [
      for (final x in rowsFor(readForImport(r, today: today), formatId: 7, formatName: 'f', institutionId: 'acme', accountMask: '2222'))
        (x.message.id, x.reading.amountMinor!, x.reading.parser),
    ];
    final there = await Isolate.run(() => rows(r));
    expect(there, rows(r));
    expect(there.first.$3, 'statement:7');
  });

  test('a mapping that does not fit, an institution missing, a key not made here: refused', () async {
    final bytes = statementCsv();
    final p = await service.preview(bytes, convention: BalanceConvention.held);
    final base = requestFor(bytes, p);
    StatementImportRequest copy({String? mapping, String? inst, int? header}) => StatementImportRequest(
      bytes: bytes,
      headerRow: header ?? base.headerRow,
      mappingJson: mapping ?? base.mappingJson,
      institutionId: inst ?? base.institutionId,
      accountMask: '2222',
      accountType: 'bank',
      formatName: 'f',
    );
    for (final (r, error) in [
      (copy(inst: ' '), 'institutionRequired'),
      (copy(mapping: '{"v":1}'), 'badMapping'),
      (copy(header: 99), 'badHeaderRow'),
    ]) {
      await expectLater(service.stage(r), throwsA(isA<StatementReadFailed>().having((e) => e.error, 'error', error)));
    }
    expect(await service.imports(), isEmpty);
  });

  test('restore, then resume: the ledger\'s unfinished import is found and finished without any KV', () async {
    final dir = Directory.systemTemp.createTempSync('statement_restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/ledger.db');
    var store = LedgerStore.open(NativeDatabase(file), clock: () => today);
    final s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
    final p = await s.preview(statementCsv(n: 8), convention: BalanceConvention.held);
    await s.stage(requestFor(statementCsv(n: 8), p));
    // Cut after one batch.
    await runJob(store: store, batch: 3, cancelled: () async => true);
    await store.close();
    // "Restored" onto another phone: the ledger file, and an empty KV.
    final restored = File('${dir.path}/restored.db');
    file.copySync(restored.path);
    api = _Api();
    final fresh = MemoryJobScheduler();
    store = LedgerStore.open(NativeDatabase(restored), clock: () => today);
    await resumeStatementImports(api, scheduler: fresh, ledger: store);
    expect(fresh.scheduled.keys, [JobKind.statementImport]);
    await runStatementImportJob(api, ledger: store, clock: () => today, scheduler: fresh, cancelled: () async => false);
    expect((await store.statementImports()).single.state, StatementImportState.done);
    expect(await store.posted(), hasLength(8));
    await store.close();
  });

  test('resuming a cut import first decides stale statement reviews again (F4d re-review 2)', () async {
    final dir = Directory.systemTemp.createTempSync('statement_stale');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/ledger.db');
    var store = LedgerStore.open(NativeDatabase(file), clock: () => today);
    final s = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
    // A match-only row, and a later SMS of its payment.
    final mo = StringBuffer()
      ..writeln('Date,Narration,Withdrawal Amt.,Deposit Amt.')
      ..writeln('01/12/26,UPI-ACME ONE,500.00,')
      ..writeln('02/12/26,UPI-ACME TWO,700.00,');
    final moBytes = Uint8List.fromList(utf8.encode(mo.toString()));
    final p = await s.preview(moBytes, convention: BalanceConvention.held);
    final first = (await s.stage(requestFor(moBytes, p))).importId!;
    await runJob(store: store);
    final at = DateTime(2026, 12, 1, 9);
    await store.record(
      SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: ''),
      const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 50000, direction: Direction.debit, accountLast4: '2222'),
    );
    final row = (await store.importRows(first)).first.$1.id;
    await store.close();
    // The SMS's re-decide was lost (a kill): the row waits, stale.
    final raw = sqlite3.open(file.path);
    raw.execute('DELETE FROM evidence WHERE message_id = ?', [row]);
    raw.execute(
      "UPDATE observations SET decision = 'review', txn_id = NULL, reason = ?, candidates = '[]' WHERE message_id = ?",
      [reviewNotOnAnyMessage, row],
    );
    raw.close();
    store = LedgerStore.open(NativeDatabase(file), clock: () => today);
    // Another import, cut mid-way.
    final s2 = StatementImportService(api, jobs: jobs, ledger: store, clock: () => today, perf: PerfLog(enabled: false));
    final q = await s2.preview(statementCsv(n: 6, startDay: 10), convention: BalanceConvention.held);
    await s2.stage(requestFor(statementCsv(n: 6, startDay: 10), q));
    await runJob(store: store, batch: 2, cancelled: () async => true);
    expect((await store.observation(row))!.decision, 'review');
    // Resumed: the stale question is decided again first.
    await runJob(store: store);
    expect((await store.observation(row))!.txnId, (await store.observation('sms:1'))!.txnId);
    await store.close();
  });

  test('a match-only file: rows wait in Review; "Add all" adds them; undo is a revision', () async {
    // No balance column: nothing to check the amounts by.
    final csv = StringBuffer()
      ..writeln('Date,Narration,Withdrawal Amt.,Deposit Amt.')
      ..writeln('01/12/26,UPI-ACME ONE,500.00,')
      ..writeln('02/12/26,UPI-ACME TWO,700.00,');
    final bytes = Uint8List.fromList(utf8.encode(csv.toString()));
    final staged = await stageFile(bytes);
    expect(staged.mode, StatementImportMode.matchOnly);
    await runJob();
    expect(await ledger.posted(), isEmpty);
    expect((await ledger.reviews()), hasLength(2));
    expect(await service.addAll(staged.importId!), 2);
    expect(await ledger.posted(), hasLength(2));
    await service.undo(staged.importId!);
    await runJob();
    expect(await ledger.posted(), isEmpty);
    expect(await ledger.statementRow((await ledger.importRows(staged.importId!)).first.$1.id), isNotNull);
  });
}

bool _contains(List<int> hay, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= hay.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}
