// All payments, receipts and messages in this file are synthetic test data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/receipts.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/receipt_jobs.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, reading;

/// Synthetic receipt bytes ([n] tells them apart).
Uint8List _bytes(int n) =>
    Uint8List.fromList([...utf8.encode('SYNTHETIC-RECEIPT-$n '), for (var i = 0; i < 4000; i++) (i * 7 + n) % 251]);

/// The capture channel for receipts, in memory: the encrypted store, the
/// ledger directory, and Kotlin's receipt calls (what each uri prepares
/// into, or the refusal it meets).
class _Api extends CaptureApi {
  _Api(this.dir);
  final Directory dir;
  final kv = MemoryKeyValueStore();
  final prepared = <String, ({Uint8List bytes, String mime, int? pages})>{};
  final refused = <String, PlatformException>{};
  final released = <String>[];
  final calls = <String>[];
  List<String>? swept;
  ({String uri, String mime})? picked;
  PlatformException? pickError;
  ({Uint8List bytes, String mime})? shared;

  @override
  Future<String> ledgerDirectory() async => dir.path;
  @override
  Future<Map<String, String>> aiGet(String prefix) => kv.read(prefix);
  @override
  Future<void> aiPut(String key, String json) => kv.write(key, json);
  @override
  Future<void> aiDelete(String key) => kv.delete(key);
  @override
  Future<bool> aiUpdate(String key, String? expected, String json) => kv.update(key, expected, json);

  @override
  Future<({String uri, String mime})?> receiptPick(String source) async {
    calls.add('pick:$source');
    if (pickError case final e?) throw e;
    return picked;
  }

  @override
  Future<({Uint8List bytes, String mime, int? pages})> receiptPrepare(String uri, String mime) async {
    calls.add('prepare');
    if (refused[uri] case final e?) throw e;
    return prepared[uri] ?? (throw PlatformException(code: 'BAD_ARGS', message: 'gone'));
  }

  @override
  Future<void> receiptRelease(String uri) async => released.add(uri);
  @override
  Future<void> receiptSweep(List<String> keep) async => swept = keep;
  var _nextPdf = 7;
  @override
  Future<({int id, int pages})> receiptPdfOpen(Uint8List bytes) async {
    final id = _nextPdf++;
    calls.add('pdf-open:$id');
    return (id: id, pages: 2);
  }

  @override
  Future<Uint8List> receiptPdfPage(int id, int page, int width) async {
    calls.add('pdf-page:$id:$page');
    return Uint8List(0);
  }

  @override
  Future<void> receiptPdfClose(int id) async => calls.add('pdf-close:$id');

  @override
  Future<void> receiptShare(Uint8List bytes, String mime) async => shared = (bytes: bytes, mime: mime);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late _Api api;
  late LedgerStore ledger;
  late String txn;
  late MemoryJobScheduler jobs;
  var now = DateTime(2026, 12, 4, 10);
  DateTime clock() => now;

  setUp(() async {
    now = DateTime(2026, 12, 4, 10);
    dir = Directory.systemTemp.createTempSync('receipt_jobs_test');
    api = _Api(dir);
    jobs = MemoryJobScheduler();
    ledger = LedgerStore.open(NativeDatabase.memory(), clock: clock);
    final o = reading(amount: 64800, at: DateTime(2026, 12, 3, 19), payee: 'Sample Kitchen');
    await ledger.record(message('sms:1', o), o);
    txn = (await ledger.observation('sms:1'))!.txnId!;
  });
  tearDown(() async {
    await ledger.close();
    dir.deleteSync(recursive: true);
  });

  ReceiptImports imports() => ReceiptImports(api.kv, clock: clock);
  String blobs() => blobDirectory(dir.path);

  group('the import queue', () {
    test('saved in order, failed ones marked, junk ignored, a cap on waiting', () async {
      final q = imports();
      final a = await q.add(txnId: txn, uri: 'content://picker/1', mime: 'image/jpeg', source: ReceiptSource.photos);
      now = now.add(const Duration(seconds: 1));
      final b = await q.add(txnId: 'other', uri: 'camera:cam-1.jpg', mime: 'image/jpeg', source: ReceiptSource.camera);
      await api.kv.write('${ReceiptImports.prefix}junk', 'not json');
      await api.kv.write('${ReceiptImports.prefix}half', '{"txn":"x"}');
      expect([for (final i in await q.all()) i.id], [a.id, b.id]);
      expect([for (final i in await q.of(txn)) i.uri], ['content://picker/1']);
      await q.fail(a, ReceiptProblem.tooLarge);
      final again = (await q.of(txn)).single;
      expect(again.waiting, isFalse);
      expect(again.problem, ReceiptProblem.tooLarge);
      expect(again.source, ReceiptSource.photos);
      for (var i = 0; i < ReceiptImports.maxWaiting - 1; i++) {
        await q.add(txnId: txn, uri: 'u$i', mime: 'image/jpeg', source: ReceiptSource.file);
      }
      await expectLater(
        q.add(txnId: txn, uri: 'one more', mime: 'image/jpeg', source: ReceiptSource.file),
        throwsStateError,
      );
    });

    test("Kotlin's refusals name the problem", () {
      expect(ReceiptProblem.of('gone'), ReceiptProblem.gone);
      expect(ReceiptProblem.of('too large'), ReceiptProblem.tooLarge);
      expect(ReceiptProblem.of('unsupported'), ReceiptProblem.unsupported);
      expect(ReceiptProblem.of('anything'), ReceiptProblem.failed);
      expect(ReceiptProblem.of(null), ReceiptProblem.failed);
    });

    test('kept on this phone only: never in a backup', () {
      expect(BackupScope.includes('${ReceiptImports.prefix}123-ab'), isFalse);
    });
  });

  group('the receipts job', () {
    test('adds each picked receipt encrypted, attaches it, then lets the pick go', () async {
      api.prepared['content://picker/1'] = (bytes: _bytes(1), mime: 'image/jpeg', pages: null);
      api.prepared['camera:cam-2.jpg'] = (bytes: _bytes(2), mime: 'application/pdf', pages: 2);
      await imports().add(txnId: txn, uri: 'content://picker/1', mime: 'image/jpeg', source: ReceiptSource.photos);
      now = now.add(const Duration(seconds: 1));
      await imports().add(txnId: txn, uri: 'camera:cam-2.jpg', mime: 'image/jpeg', source: ReceiptSource.camera);
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);

      final on = await ledger.attachmentsOf(txn);
      expect([for (final a in on) a.hash], [blobHashOf(_bytes(1)), blobHashOf(_bytes(2))]);
      expect([for (final a in on) a.mime], ['image/jpeg', 'application/pdf']);
      expect(await imports().all(), isEmpty);
      expect(api.released, ['content://picker/1', 'camera:cam-2.jpg']);
      expect(blobFileCount(blobs()), 2);
      // Encrypted on disk: the synthetic marker shows nowhere.
      for (final f in Directory(blobs()).listSync().whereType<File>()) {
        expect(latin1.decode(f.readAsBytesSync()).contains('SYNTHETIC-RECEIPT'), isFalse);
      }
      expect(await BlobStore(ledger, blobs()).read(blobHashOf(_bytes(1))), _bytes(1));
      expect(jobs.scheduled, isEmpty);
    });

    test("a refusal is saved for the sheet and the pick let go; the rest still added", () async {
      api.refused['content://big'] = PlatformException(code: 'BAD_ARGS', message: 'too large');
      api.refused['content://odd'] = PlatformException(code: 'FAILED', message: 'IOException');
      api.prepared['content://ok'] = (bytes: _bytes(3), mime: 'image/jpeg', pages: null);
      await imports().add(txnId: txn, uri: 'content://big', mime: 'application/pdf', source: ReceiptSource.file);
      now = now.add(const Duration(seconds: 1));
      await imports().add(txnId: txn, uri: 'content://odd', mime: 'image/png', source: ReceiptSource.file);
      now = now.add(const Duration(seconds: 1));
      await imports().add(txnId: txn, uri: 'content://ok', mime: 'image/jpeg', source: ReceiptSource.photos);
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);

      expect([for (final i in await imports().all()) i.problem], [ReceiptProblem.tooLarge, ReceiptProblem.failed]);
      expect((await ledger.attachmentsOf(txn)).single.hash, blobHashOf(_bytes(3)));
      expect(api.released, ['content://big', 'content://odd', 'content://ok']);
      // A failed one is not tried again.
      api.calls.clear();
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect(api.calls, isEmpty);
    });

    test('a run cut off after storing adds it once on the rerun', () async {
      api.prepared['content://1'] = (bytes: _bytes(4), mime: 'image/jpeg', pages: null);
      await imports().add(txnId: txn, uri: 'content://1', mime: 'image/jpeg', source: ReceiptSource.photos);
      // The cut-off run: stored, not attached, the record still there.
      await BlobStore(ledger, blobs(), clock: clock).put(_bytes(4), mime: 'image/jpeg');
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect((await ledger.attachmentsOf(txn)).length, 1);
      expect(blobFileCount(blobs()), 1);
      expect(await imports().all(), isEmpty);
    });

    test('nothing waiting: nothing opened, nothing asked of Kotlin', () async {
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect(api.calls, isEmpty);
    });
  });

  group('the clean-up job', () {
    test('drops receipts unused past the grace, then comes back for the next', () async {
      final store = BlobStore(ledger, blobs(), clock: clock);
      final a = await store.put(_bytes(5), mime: 'image/jpeg');
      final b = await store.put(_bytes(6), mime: 'image/jpeg');
      await ledger.attach(txn, a.hash);
      await ledger.attach(txn, b.hash);
      await ledger.detach(txn, a.hash);
      now = now.add(const Duration(days: 3));
      await ledger.detach(txn, b.hash);

      now = now.add(const Duration(days: 5));
      await runReceiptsCleanupJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect(await ledger.blob(a.hash), isNull);
      expect(await ledger.blob(b.hash), isNotNull);
      expect(blobFileCount(blobs()), 1);
      // b's week ends 2 days on: the job is booked just after.
      expect(jobs.scheduled[JobKind.receiptsCleanup], now.add(const Duration(days: 2, minutes: 1)));
    });

    test('never while a restore runs: it tries again in an hour', () async {
      final store = BlobStore(ledger, blobs(), clock: clock);
      final a = await store.put(_bytes(7), mime: 'image/jpeg');
      await BackupLog(api.kv).saveRestore(RestoreRun(phase: RestorePhase.writing, file: 'f', updatedAt: now));
      now = now.add(const Duration(days: 30));
      await runReceiptsCleanupJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect(await ledger.blob(a.hash), isNotNull);
      expect(jobs.scheduled[JobKind.receiptsCleanup], now.add(const Duration(hours: 1)));
    });
  });

  group('at app start', () {
    test('cached files no import waits for go; waiting ones are resumed; clean-up chained', () async {
      final waiting = await imports().add(txnId: txn, uri: 'camera:cam-9.jpg', mime: 'image/jpeg', source: ReceiptSource.camera);
      final failed = await imports().add(txnId: txn, uri: 'camera:cam-8.jpg', mime: 'image/jpeg', source: ReceiptSource.camera);
      await imports().fail(failed, ReceiptProblem.gone);
      await resumeReceipts(api, scheduler: jobs);
      expect(api.swept, [waiting.uri]);
      expect(jobs.scheduled.keys, unorderedEquals([JobKind.receipts, JobKind.receiptsCleanup]));
      // Booked now, not chained: a chain would leave a pending run days out.
      expect(jobs.scheduled[JobKind.receiptsCleanup]!.isAfter(DateTime.now().subtract(const Duration(minutes: 1))), isTrue);
      expect(jobs.chained, isEmpty);
    });
  });

  group('the screens (DeviceReceipts)', () {
    late DeviceReceipts receipts;
    late ChangeNotifier source;
    setUp(() {
      source = ChangeNotifier();
      receipts = DeviceReceipts(api, source: source, jobs: jobs, clock: clock, ledger: ledger);
    });
    tearDown(() => receipts.dispose());

    test('a pick is saved for the job, which is booked now; a cancel saves nothing', () async {
      var notified = 0;
      receipts.addListener(() => notified++);
      expect(await receipts.add(txn, ReceiptSource.camera), isFalse);
      expect(await imports().all(), isEmpty);
      api.picked = (uri: 'camera:cam-1.jpg', mime: 'image/jpeg');
      expect(await receipts.add(txn, ReceiptSource.camera), isTrue);
      expect(api.calls, ['pick:camera', 'pick:camera']);
      expect((await receipts.receipts(txn)).waiting.single.uri, 'camera:cam-1.jpg');
      expect(jobs.scheduled[JobKind.receipts], now);
      expect(notified, 1);
      source.notifyListeners();
      expect(notified, 2);
    });

    test('no app to pick with', () async {
      api.pickError = PlatformException(code: 'NO_APP');
      await expectLater(receipts.add(txn, ReceiptSource.file), throwsA(isA<ReceiptPickFailed>()));
    });

    test('read, remove (the clean-up run now, booking itself for the week), Undo, share', () async {
      final b = await BlobStore(ledger, blobs(), clock: clock).put(_bytes(8), mime: 'image/jpeg');
      await ledger.attach(txn, b.hash);
      final ref = (await receipts.receipts(txn)).attached.single;
      expect(ref.missing, isFalse);
      expect(await receipts.bytes(ref), _bytes(8));

      final removed = await receipts.remove(txn, ref);
      expect(removed, isNotNull);
      expect((await receipts.receipts(txn)).attached, isEmpty);
      expect(jobs.scheduled[JobKind.receiptsCleanup], now, reason: 'never later than work already due');
      await runReceiptsCleanupJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect(jobs.scheduled[JobKind.receiptsCleanup], now.add(blobGrace + const Duration(minutes: 1)));
      expect(await receipts.undoRemove(removed!), isTrue);
      expect((await receipts.receipts(txn)).attached.single.hash, b.hash);

      await receipts.share(ref);
      expect(api.shared?.bytes, _bytes(8));
      expect(api.shared?.mime, 'image/jpeg');
    });

    test('two PDFs open at once: each page and close goes to its own document', () async {
      final store = BlobStore(ledger, blobs(), clock: clock);
      final a = await store.put(_bytes(20), mime: 'application/pdf');
      final b = await store.put(_bytes(21), mime: 'application/pdf');
      await ledger.attach(txn, a.hash);
      await ledger.attach(txn, b.hash);
      final refs = (await receipts.receipts(txn)).attached;
      final first = await receipts.openPdf(refs[0]);
      final second = await receipts.openPdf(refs[1]);
      api.calls.clear();
      await first.page(1, 800);
      await second.page(0, 800);
      await first.close();
      await second.page(1, 800);
      await second.close();
      expect(api.calls, ['pdf-page:7:1', 'pdf-page:8:0', 'pdf-close:7', 'pdf-page:8:1', 'pdf-close:8']);
    });

    test('a receipt picked for a payment that went away is marked, not attached', () async {
      api.prepared['content://late'] = (bytes: _bytes(22), mime: 'image/jpeg', pages: null);
      await imports().add(txnId: 'txn:999', uri: 'content://late', mime: 'image/jpeg', source: ReceiptSource.photos);
      await runReceiptsJob(api, ledger: ledger, clock: clock, scheduler: jobs);
      expect([for (final i in await imports().all()) i.problem], [ReceiptProblem.paymentGone]);
      expect(api.released, ['content://late']);
      expect(await ledger.attachmentCounts(), isEmpty);
      // Its blob is unused: the clean-up drops it after the grace.
      expect((await ledger.unusedBlobs()).single.hash, blobHashOf(_bytes(22)));
    });

    test('a receipt whose file is not on this phone shows as missing and cannot be read', () async {
      final b = await BlobStore(ledger, blobs(), clock: clock).put(_bytes(9), mime: 'image/jpeg');
      await ledger.attach(txn, b.hash);
      for (final f in Directory(blobs()).listSync()) {
        f.deleteSync();
      }
      final ref = (await receipts.receipts(txn)).attached.single;
      expect(ref.missing, isTrue);
      await expectLater(receipts.bytes(ref), throwsA(isA<ReceiptUnreadable>()));
    });

    test('a failed import is dismissed', () async {
      final i = await imports().add(txnId: txn, uri: 'content://x', mime: 'image/jpeg', source: ReceiptSource.photos);
      await imports().fail(i, ReceiptProblem.gone);
      await receipts.dismiss((await receipts.receipts(txn)).failed.single);
      expect((await receipts.receipts(txn)).isEmpty, isTrue);
    });
  });
}
