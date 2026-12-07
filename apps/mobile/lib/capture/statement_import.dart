/// Statement import on the phone (F4e, plan §3, §8): the service F4f's
/// screens use (pick, read, preview, stage, undo, "Add all", links), and the
/// resumable `statementImport` light job that decides and undoes rows in
/// batches. Device only; the preview never imports this.
///
/// Where things run (ADR-002, PERF-1): the picker on the UI; the file's
/// bytes are read by Kotlin on a background task queue (20 MB cap, never
/// copied to storage); reading, checking, keying and staging run on a
/// worker isolate (`runOffUi`), with its own ledger connection; deciding
/// and undoing are the job's (WorkManager input: the job kind only). A
/// workbook's password lives in one request object in memory: never in KV,
/// prefs, a route, WorkManager input or a log.
///
/// Nothing here logs a cell, a narration, a file name, account digits or a
/// password: error classes and counts only.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_reconciliation/money_reconciliation.dart'
    show AccountLink, AccountType, MemoryLedger, UserDecision, proposedAccountLink;
import 'package:money_statements/money_statements.dart' show BalanceConvention;
import 'package:money_storage/money_storage.dart';

import '../app/jobs/job_kind.dart';
import '../app/perf/perf_log.dart';
import 'app_jobs.dart' show ledgerChanged;
import 'capture_api.dart';
import 'capture_kv.dart';
import 'formats.dart' show activeModelName;
import 'ledger.dart';
import 'off_ui.dart';
import 'statement_prepare.dart';

export 'statement_prepare.dart'
    show PreviewedFile, StatementCheck, StatementChecksFailed, StatementImportRequest, StatementPreview, StatementReadFailed;

/// The largest statement file read (Kotlin refuses more, too).
const statementMaxBytes = 20 * 1024 * 1024;

/// Rows the job decides or undoes between saving its progress and looking
/// for a cancel.
const statementBatch = 100;

/// How long the job waits to try again when the ledger cannot be written
/// now (a restore runs) or another engine holds the import lane; after a
/// failure, this times the failures so far.
const statementRetry = Duration(minutes: 2);

/// A run the system stopped (WorkManager's limit, not the owner) books the
/// next one this soon (plan §8: "the next run is chained").
const statementCutRetry = Duration(minutes: 1);

/// Set by [StatementImportService.cancel] (the owner's pause): the run it
/// stops does not book itself again. Device-only KV (`statement:`); the
/// next run clears it.
const statementPauseKey = 'statement:pause';

/// A picked statement file: its uri (read once, at once), and for the
/// screen only its name and size.
typedef StatementPick = ({String uri, String? name, int? size});

/// What staging gave.
final class StatementStaged {
  const StatementStaged({
    required this.rows,
    required this.mode,
    required this.formatId,
    this.importId,
    this.overlap,
  });

  /// The import, or null when [overlap] stopped it (the owner decides).
  final int? importId;
  final int formatId;
  final int rows;
  final StatementImportMode mode;

  /// How the file differs from earlier imports of its account, when it
  /// does: shown to the owner, who imports anyway or cancels (plan §3.6.4).
  final StatementOverlap? overlap;

  bool get staged => importId != null;

  @override
  String toString() => 'StatementStaged($importId, $rows rows, ${mode.name})';
}

/// The import pipeline for F4f's screens.
class StatementImportService {
  StatementImportService(
    this.api, {
    JobScheduler? jobs,
    this.ledger,
    DateTime Function()? clock,
    PerfLog? perf,
  }) : jobs = jobs ?? CaptureJobScheduler(api),
       _clock = clock ?? DateTime.now,
       _perf = perf ?? PerfLog.instance;

  final CaptureApi api;
  final JobScheduler jobs;

  /// A ledger to use instead of opening one (tests); kept open. With it,
  /// staging runs on the calling isolate.
  final LedgerStore? ledger;
  final DateTime Function() _clock;
  final PerfLog _perf;

  /// UI only: the document picker (no permission). Null when cancelled.
  Future<StatementPick?> pick() => api.statementPick();

  /// [pick]'s bytes, read by Kotlin off the main thread: at most
  /// [statementMaxBytes] (`PlatformException` `BAD_ARGS` `too large`), none
  /// is `gone`.
  Future<Uint8List> read(String uri, {int? size}) => api.statementRead(uri, size: size);

  /// The file for the mapping screen, read on a worker isolate.
  Future<StatementPreview> preview(
    Uint8List bytes, {
    String? password,
    int? sheet,
    required BalanceConvention convention,
  }) async {
    _checkSize(bytes);
    final sw = Stopwatch()..start();
    final p = await runOffUi(_previewOn(bytes, password, sheet, convention), debugName: 'money-statement');
    _perf.statement('parse', rows: p.lines.length, ms: sw.elapsedMilliseconds);
    return p;
  }

  /// What the checks say about [r]'s file with its confirmed mapping, before
  /// anything is staged (F4e review I1): read on a worker isolate (from the
  /// preview's grid when the request has it: no second parse).
  Future<StatementCheck> check(StatementImportRequest r) async {
    if (r.bytes case final b?) _checkSize(b);
    return runOffUi(_checkOn(r, _clock()), debugName: 'money-statement');
  }

  /// Reads, checks and keys [r]'s file, saves its format, compares it with
  /// earlier imports of the account, and stages it: all on a worker isolate
  /// with its own ledger connection, in one owner action. When the file
  /// differs from an earlier import's rows ([StatementStaged.overlap]) and
  /// [StatementImportRequest.importAnyway] is false, nothing is staged. A
  /// file whose checks failed is refused ([StatementChecksFailed]) unless
  /// the owner chose [StatementImportRequest.asMatchOnly].
  /// Once staged, the `statementImport` job decides the rows.
  Future<StatementStaged> stage(StatementImportRequest r) async {
    if (r.bytes case final b?) _checkSize(b);
    final today = _clock();
    final sw = Stopwatch()..start();
    final given = ledger;
    final out = given != null
        ? await stageStatement(given, r, today: today)
        : await runOffUi(_stageOn(api, r, today), debugName: 'money-statement');
    _perf.statement('stage', rows: out.rows, ms: sw.elapsedMilliseconds);
    if (out.staged) await jobs.schedule(JobKind.statementImport, _clock());
    return out;
  }

  /// Stops the running decide or undo after its batch; the import stays
  /// unfinished (its progress saved) and goes on at the next app start, or
  /// when another import or undo starts the job. Undo is how an import is
  /// dropped.
  Future<void> cancel() async {
    await CaptureKeyValueStore(api).write(statementPauseKey, '{"at":${_clock().millisecondsSinceEpoch}}');
    await api.jobStop(JobKind.statementImport.name);
  }

  /// Imports not finished (staged, deciding, undoing), oldest first.
  Future<List<StatementImportRecord>> unfinished() => _with((s) => s.unfinishedImports());

  /// Every import, newest first.
  Future<List<StatementImportRecord>> imports() => _with((s) => s.statementImports());

  /// Starts undoing [importId] (a revision: plan D11) and the job that does
  /// it. [StatementLaneBusy] while another import is decided or undone.
  Future<void> undo(int importId) async {
    await _with((s) => s.beginUndo(importId));
    await jobs.schedule(JobKind.statementImport, _clock());
  }

  /// "Add all as payments" for a match-only import: rows still waiting
  /// "not on any message" after being decided again. Returns how many.
  Future<int> addAll(int importId) => _with((s) => s.addAllStatementRows(importId));

  /// What [addAll] would post, by direction (counts only).
  Future<({int moneyOut, int moneyIn})> addAllSummary(int importId) => _with((s) => s.addAllSummary(importId));

  /// The owner's "It's a payment" or "Same as" on a statement row from
  /// Review: refused ([StatementRowNotWaiting]) when the row no longer
  /// waits. [separate]: the payment sheet's "Not the same payment".
  Future<void> settle(String messageId, UserDecision decision, {bool separate = false}) =>
      _with((s) => s.settle(messageId, decision, separate: separate));

  /// The account link to offer after **Same as** on row [messageId], if any.
  Future<AccountLink?> proposedLink(String messageId, String txnId) => _with((s) async {
    final o = (await s.observation(messageId))?.observation;
    if (o == null) return null;
    // The view the proposal needs: the payment and the accounts (their types).
    final view = MemoryLedger()..load(txns: [?await s.txn(txnId)], accounts: await s.accounts());
    return proposedAccountLink(messageId, o, view, txnId);
  });

  Future<void> addLink(AccountLink link) => _with((s) => s.addAccountLink(link));
  Future<void> removeLink(AccountLink link) => _with((s) => s.removeAccountLink(link));
  Future<void> setAccountType(String accountId, AccountType type) => _with((s) => s.setAccountType(accountId, type));

  Future<T> _with<T>(Future<T> Function(LedgerStore) body) => withLedger(api, ledger, (s) async {
    if (s == null) throw const LedgerBusy();
    return body(s);
  });

  void _checkSize(Uint8List bytes) {
    if (bytes.isEmpty) throw const StatementReadFailed('empty');
    if (bytes.length > statementMaxBytes) throw const StatementReadFailed('tooLarge');
  }
}

// The workers' bodies, made by top-level functions: each closure carries
// only the plain values it is given (never the service, its scheduler or
// its timing sink; F4e review M2).

FutureOr<StatementPreview> Function() _previewOn(Uint8List bytes, String? password, int? sheet, BalanceConvention c) =>
    () => previewStatement(bytes, password: password, sheet: sheet, convention: c);

FutureOr<StatementCheck> Function() _checkOn(StatementImportRequest r, DateTime today) =>
    () => readForImport(r, today: today).check;

Future<StatementStaged> Function() _stageOn(CaptureApi api, StatementImportRequest r, DateTime today) =>
    () => _stageOnWorker(api, r, today);

/// On the worker: opens the ledger on this isolate and stages.
Future<StatementStaged> _stageOnWorker(CaptureApi api, StatementImportRequest r, DateTime today) async {
  final store = await openLedger(api, sameIsolate: true);
  try {
    return await stageStatement(store, r, today: today);
  } finally {
    await store.close();
  }
}

/// Stages [r] in [store] (see [StatementImportService.stage]).
@visibleForTesting
Future<StatementStaged> stageStatement(LedgerStore store, StatementImportRequest r, {required DateTime today}) async {
  final read = readForImport(r, today: today);
  final check = read.check;
  // A check that ran failed, or a direction not confirmed: never staged
  // unasked (F4e review I1, F4f review I1).
  if (check.directionsUnchecked && !r.asMatchOnly) throw StatementChecksFailed(check);
  final type = AccountType.values.asNameMap()[r.accountType];
  if (type == null || type == AccountType.unknown) throw const StatementReadFailed('badAccountType');
  final format = await store.saveStatementFormat(
    signature: read.signature,
    name: r.formatName,
    institutionId: r.institutionId,
    accountMask: r.accountMask,
    accountType: type,
    mappingJson: r.mappingJson,
    dateColumn: read.dateColumn,
  );
  final rows = rowsFor(
    read,
    formatId: format.id,
    formatName: format.name,
    institutionId: format.institutionId,
    accountMask: format.accountMask,
  );
  final overlap = await store.statementOverlap(format.id, rows);
  if (overlap != null && !r.importAnyway) {
    return StatementStaged(rows: rows.length, mode: read.importMode, formatId: format.id, overlap: overlap);
  }
  final id = await store.stageImport(
    formatId: format.id,
    mode: read.importMode,
    fileKind: read.kind.name,
    rows: rows,
    periodFrom: read.period?.$1.noon,
    periodTo: read.period?.$2.noon,
    checksJson: read.checksJson,
    openingMinor: read.table.printedOpening,
    closingMinor: read.table.printedClosing,
  );
  return StatementStaged(
    importId: id,
    rows: rows.length,
    mode: read.importMode,
    formatId: format.id,
    overlap: overlap,
  );
}

/// The `statementImport` job (plan §8): decides and undoes the ledger's
/// unfinished imports (also after a restore: they are found in the ledger,
/// not in KV), [statementBatch] rows at a time, saving the cursor as it goes.
/// - The import holding the lane (deciding or undoing) goes first, then the
///   staged ones, oldest first within each (F4e review C1: an older staged
///   import never waits on a newer one being undone).
/// - A run that finds an import cut mid-way first decides statement reviews
///   again (a chunk's deferred re-decides were lost with it).
/// - Stopped between batches: by the owner (`cancel`, a pause) it ends; by
///   the system (WorkManager's limit) it books itself again in
///   [statementCutRetry] (F4e review I2).
/// - An unexpected error: the type is logged, the import's failures counted
///   ([LedgerStore.noteImportFailure]); it tries again after [statementRetry]
///   times the failures, and at the limit the import is `failed`, releasing
///   the lane for the others (Undo still works on it).
/// - Another engine holding the lane, or a ledger that cannot be written
///   now: it tries again in [statementRetry].
/// Insights are chained after.
Future<void> runStatementImportJob(
  CaptureApi api, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  JobScheduler? scheduler,
  Future<bool> Function()? cancelled,
  PerfLog? perf,
  int batch = statementBatch,
}) async {
  final jobs = scheduler ?? CaptureJobScheduler(api);
  final stop = cancelled ?? api.jobCancelled;
  final log = perf ?? PerfLog.instance;
  final kv = CaptureKeyValueStore(api);
  // A new run: a pause asked for earlier is over.
  await _quietly(() => kv.delete(statementPauseKey));
  Duration? retry;
  var stopped = false;
  var changed = false;
  await withLedger(api, ledger, (store) async {
    if (store == null) {
      retry = statementRetry;
      return;
    }
    var healed = false;
    // Each pass finishes, fails or stops one import; bounded all the same.
    for (var pass = 0; pass < 10000; pass++) {
      final unfinished = await store.unfinishedImports();
      if (unfinished.isEmpty) return;
      final active = [
        for (final i in unfinished)
          if (i.state != StatementImportState.staged) i,
      ];
      if (active.isNotEmpty && !healed) {
        await store.redecideStatementReviews();
        healed = true;
      }
      final imp = active.isNotEmpty ? active.first : unfinished.first;
      final undoing = imp.state == StatementImportState.undoing;
      final sw = Stopwatch()..start();
      try {
        while (true) {
          final p = undoing ? await store.undoImportRows(imp.id, max: batch) : await store.decideImportRows(imp.id, max: batch);
          changed = true;
          await _quietly(() => api.jobProgress(p.done, p.total));
          if (p.done >= p.total) break;
          if (await stop()) {
            stopped = true;
            return;
          }
        }
        log.statement(undoing ? 'undo' : 'decide', rows: imp.rows, ms: sw.elapsedMilliseconds);
        if (await stop()) {
          stopped = (await store.unfinishedImports()).isNotEmpty;
          return;
        }
      } on StatementLaneBusy catch (e) {
        // This ledger's own holder goes first on the next pass; another
        // engine's: later.
        if (unfinished.any((i) => i.id == e.importId) && e.importId != imp.id) continue;
        retry = statementRetry;
        return;
      } on LedgerBusy {
        retry = statementRetry;
        return;
      } on Object catch (e) {
        debugPrint('Statement import step failed: ${e.runtimeType}');
        final now = await store.noteImportFailure(imp.id);
        if (now.state == StatementImportState.failed) continue;
        retry = statementRetry * now.failures;
        return;
      }
    }
  });
  if (changed) {
    await ledgerChanged(api);
    // New statement-only payments get names from the read job's names
    // pass (F4g), when a model is installed; a read already running names
    // them when its messages are read.
    await _quietly(() async {
      if (await activeModelName(api) != null) await api.aiJobStart('read');
    });
  }
  if (stopped) {
    // The owner's pause ends here; the system's stop chains the next run.
    final paused = (await _quietlyRead(() => kv.read(statementPauseKey)))?.isNotEmpty ?? false;
    if (!paused) retry ??= statementCutRetry;
  }
  if (retry case final wait?) await _quietly(() => jobs.schedule(JobKind.statementImport, clock().add(wait)));
}

/// At app start: unfinished imports in the ledger (a run cut short, or a
/// restored ledger) are decided or undone by the job. Never throws.
Future<void> resumeStatementImports(CaptureApi api, {JobScheduler? scheduler, LedgerStore? ledger}) async {
  final jobs = scheduler ?? CaptureJobScheduler(api);
  try {
    final any = await withLedger(api, ledger, (s) async => s != null && (await s.unfinishedImports()).isNotEmpty);
    if (any) await jobs.schedule(JobKind.statementImport, DateTime.now());
  } on MissingPluginException {
    // No platform side (tests).
  } on Object catch (e) {
    debugPrint('Statement imports not resumed: ${e.runtimeType}');
  }
}

Future<T?> _quietlyRead<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on Object catch (e) {
    debugPrint('Statement step failed: ${e.runtimeType}');
    return null;
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e) {
    debugPrint('Statement step failed: ${e.runtimeType}');
  }
}
