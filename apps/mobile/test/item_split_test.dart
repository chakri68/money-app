// Every receipt, payment and model answer in this file is synthetic.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/item_split.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/receipts.dart';
import 'package:money_app/app/snapshot.dart' show SplitShare, TxnSplit;
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/receipt_read_job.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, reading;

const _answer =
    '{"items":[{"name":"Veg thali","qty":"2","unit_price":"150.00","amount":"300.00"},'
    '{"name":"Sweet lassi","amount":"80"}],"tax_lines":[{"name":"GST 5%","amount":"19.00"}],"total":"399.00","currency":"INR"}';

const _receipt = ReceiptRef(hash: 'aa11', mime: 'image/jpeg', size: 1000);

/// The job's lane, as the screens see it.
class _Job implements ReceiptReadJob {
  var starts = 0;
  var cancels = 0;
  var busy = false;
  var isRunning = false;
  Object? error;

  @override
  Future<bool> start() async {
    if (error case final e?) throw e;
    starts++;
    if (!busy) isRunning = true;
    return !busy;
  }

  @override
  Future<bool> running() async => isRunning;

  @override
  Future<void> cancel() async {
    cancels++;
    isRunning = false;
  }
}

class _Api extends CaptureApi {
  _Api(this.dir);
  final Directory dir;
  final kv = MemoryKeyValueStore();
  var cancelled = false;
  final progress = <(int, int)>[];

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
  Future<bool> jobCancelled() async => cancelled;
  @override
  Future<void> jobProgress(int done, int total) async => progress.add((done, total));
}

void main() {
  group('records', () {
    test('a reading survives the store; junk is ignored', () async {
      final kv = MemoryKeyValueStore();
      final log = ReceiptReadLog(kv);
      final w = ReceiptRead.waiting('t1', _receipt, DateTime(2026, 12, 7, 10));
      await log.save(w);
      expect(await log.of('aa11'), w);
      expect(await log.waiting(), [w]);
      final done = w.done(readReceiptAnswer(_answer)!, ReceiptReadVia.vision, DateTime(2026, 12, 7, 10, 1));
      expect(await log.replace(w, done), isTrue);
      expect(await log.of('aa11'), done);
      expect(await log.waiting(), isEmpty);
      expect(await log.replace(w, w.stopped(DateTime(2026, 12, 7))), isFalse, reason: 'no longer the saved one');
      await kv.write('${ReceiptReadLog.prefix}bad', 'not json');
      await kv.write('${ReceiptReadLog.prefix}half', '{"txn":"t"}');
      expect(await log.waiting(), isEmpty);
      expect(await log.of('bad'), isNull);
    });

    test('an item split survives the store, people and who had what', () async {
      final log = ItemSplitLog(MemoryKeyValueStore());
      final r = ItemSplitRecord(
        receiptHash: 'aa11',
        paymentMinor: 39900,
        reading: readReceiptAnswer(_answer)!,
        people: const [ItemPerson('Asha', personId: 4), ItemPerson('Kabir')],
        assigned: [
          {'you', 'p4'},
          {'n:kabir'},
        ],
        at: DateTime(2026, 12, 7),
      );
      await log.save('t1', r);
      final back = (await log.of('t1'))!;
      expect(back.reading, r.reading);
      expect(back.people, r.people);
      expect(back.assigned, r.assigned);
      expect(back.paymentMinor, 39900);
      expect(ItemPerson.you.key, 'you');
      expect(const ItemPerson('Asha', personId: 4).key, 'p4');
      expect(const ItemPerson(' Kabir ').key, 'n:kabir');
    });

    test('backups carry the owner\'s items, not the model\'s readings', () {
      expect(BackupScope.includes('${ItemSplitLog.prefix}txn-1'), isTrue);
      expect(BackupScope.includes('${ReceiptReadLog.prefix}aa11'), isFalse);
    });

    test('logs never name a line', () {
      final r = readReceiptAnswer(_answer)!;
      expect('$r ${r.items.first} ${ReceiptRead.waiting('t', _receipt, DateTime(2026))}', isNot(contains('thali')));
    });
  });

  group('readReceiptWith (the job body)', () {
    final w = ReceiptRead.waiting('t1', _receipt, DateTime(2026, 12, 7));
    DateTime clock() => DateTime(2026, 12, 7, 10);

    test('the model looks and answers: read by vision, checked against the payment', () async {
      final r = await readReceiptWith(
        w,
        look: () async => const ReceiptLook(raw: _answer, model: true),
        text: () async => throw StateError('not asked'),
        clock: clock,
      );
      expect((r.status, r.via), (ReceiptReadStatus.done, ReceiptReadVia.vision));
      expect(checkReceipt(r.reading!, 39900).balanced, isTrue);
    });

    test('an unusable look: the text, structured by the model', () async {
      String? asked;
      final r = await readReceiptWith(
        w,
        look: () async => const ReceiptLook(raw: 'I see a receipt!', model: true),
        text: () async => const ReceiptLook(text: 'VEG THALI 2 x 150 300.00\nTotal 300.00', model: true),
        propose: (system, message) async {
          asked = message;
          return _answer;
        },
        clock: clock,
      );
      expect(r.via, ReceiptReadVia.textModel);
      expect(asked, contains('VEG THALI'));
    });

    test('no model: text recognition, then line by line', () async {
      final r = await readReceiptWith(
        w,
        look: () async => const ReceiptLook(text: 'Veg thali 300.00\nLassi 80.00\nGST 19.00\nTotal 399.00'),
        text: () async => throw StateError('not asked'),
        propose: (_, _) async => throw StateError('no model'),
        clock: clock,
      );
      expect(r.via, ReceiptReadVia.textLines);
      expect(r.reading!.items, hasLength(2));
      expect(checkReceipt(r.reading!, 39900).balanced, isTrue);
    });

    test('the model gives nothing usable from the text: line by line', () async {
      final r = await readReceiptWith(
        w,
        look: () async => const ReceiptLook(text: 'Veg thali 300.00', model: true),
        text: () async => throw StateError('not asked'),
        propose: (_, _) async => 'sorry',
        clock: clock,
      );
      expect(r.via, ReceiptReadVia.textLines);
    });

    test('a long text is cut to the model\'s limit', () async {
      int? length;
      await readReceiptWith(
        w,
        look: () async => ReceiptLook(text: 'Item 10.00\n' * 1000, model: true),
        text: () async => throw StateError('not asked'),
        propose: (_, m) async {
          length = m.length;
          return _answer;
        },
        clock: clock,
      );
      expect(length, receiptTextLimit);
    });

    test('no text, nothing readable, or the look failing: failed, saying why', () async {
      Future<ReceiptRead> run(Future<ReceiptLook> Function() look) =>
          readReceiptWith(w, look: look, text: () async => const ReceiptLook(), clock: clock);
      expect((await run(() async => const ReceiptLook(text: '  '))).problem, ReceiptReadProblem.noText);
      expect((await run(() async => const ReceiptLook(text: 'Thank you'))).problem, ReceiptReadProblem.unusable);
      expect((await run(() async => throw StateError('x'))).problem, ReceiptReadProblem.failed);
    });
  });

  group('ItemSplits (the screens)', () {
    late MemoryKeyValueStore kv;
    late _Job job;
    late ItemSplits items;
    setUp(() {
      kv = MemoryKeyValueStore();
      job = _Job();
      items = ItemSplits(store: kv, job: job, clock: () => DateTime(2026, 12, 7, 10));
    });

    test('asking saves a waiting reading and starts the job', () async {
      expect(await items.read('t1', _receipt), ReadStart.started);
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.waiting);
      expect(job.starts, 1);
    });

    test('a cached reading is not read again unless asked', () async {
      await items.readings.save(
        ReceiptRead.waiting('t1', _receipt, DateTime(2026)).done(readReceiptAnswer(_answer)!, ReceiptReadVia.vision, DateTime(2026)),
      );
      expect(await items.read('t1', _receipt), ReadStart.started);
      expect(job.starts, 0, reason: 'cached: the model does not run again');
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.done);
      await items.read('t1', _receipt, again: true);
      expect(job.starts, 1);
    });

    test('the model busy reading messages: waits, and resumes when it is free', () async {
      job.busy = true;
      expect(await items.read('t1', _receipt), ReadStart.busy);
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.waiting);
      job.busy = false;
      expect(await items.resume(), ReadStart.started);
      expect(job.starts, 2);
      expect(await items.resume(), ReadStart.started, reason: 'running: not started again');
      expect(job.starts, 2);
    });

    test('no job here: unavailable; a job that throws: unavailable', () async {
      final none = ItemSplits(store: kv);
      expect(await none.read('t1', _receipt), ReadStart.unavailable);
      job.error = StateError('no platform');
      expect(await items.read('t1', _receipt), ReadStart.unavailable);
    });

    test('stop while the receipt job runs it: saved as stopped and the job cancelled', () async {
      await items.read('t1', _receipt);
      await items.stop('aa11');
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.stopped);
      expect(job.cancels, 1);
    });

    test('fix wave I1: stop while waiting behind an SMS read never cancels the lane', () async {
      job.busy = true;
      expect(await items.read('t1', _receipt), ReadStart.busy);
      await items.stop('aa11');
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.stopped);
      expect(job.cancels, 0, reason: 'the running job is the SMS read');
    });

    test('fix wave I1: stopping one receipt while another waits for the run leaves the run alone', () async {
      await items.read('t1', _receipt);
      await items.read('t2', const ReceiptRef(hash: 'bb22', mime: 'image/jpeg', size: 1));
      await items.stop('bb22');
      expect(job.cancels, 0);
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.waiting);
    });

    test('fix wave I2: a job ending stops what its run saw, and reads what was asked for after it began', () async {
      var now = DateTime(2026, 12, 7, 10);
      items = ItemSplits(store: kv, job: job, clock: () => now);
      await items.read('t1', _receipt);
      // The run begins, then a second receipt is asked for while it reads.
      await items.readings.markRun(DateTime(2026, 12, 7, 10, 0, 1));
      now = DateTime(2026, 12, 7, 10, 0, 5);
      const second = ReceiptRef(hash: 'bb22', mime: 'image/jpeg', size: 1);
      job.busy = true;
      expect(await items.read('t2', second), ReadStart.busy);
      job.busy = false;
      job.isRunning = false;
      final starts = job.starts;
      await items.jobEnded();
      expect((await items.reading('aa11'))!.status, ReceiptReadStatus.stopped, reason: 'seen by the run, left waiting');
      expect((await items.reading('bb22'))!.status, ReceiptReadStatus.waiting, reason: 'asked for after the run began');
      expect(job.starts, starts + 1, reason: 'a new run reads it');
      // Its run ends too without reading it (the engine failed): not restarted forever.
      job.isRunning = false;
      await items.jobEnded();
      expect((await items.reading('bb22'))!.status, ReceiptReadStatus.stopped);
    });

    test('a deleted split forgets its items', () async {
      await items.keep(
        't1',
        ItemSplitRecord(
          receiptHash: 'aa11',
          paymentMinor: 1,
          reading: readReceiptAnswer(_answer)!,
          people: const [],
          assigned: const [{'you'}, {'you'}],
          at: DateTime(2026),
        ),
      );
      await items.forget('t1');
      expect(await items.assignment('t1'), isNull);
    });

    test('fix wave I3/R1: the split fingerprint is your part and each person\'s by name, in any order, ids or not', () {
      const a = TxnSplit(
        totalMinor: 1000,
        method: SplitMethod.amounts,
        yourMinor: 400,
        shares: [SplitShare('Asha', 300, personId: 3), SplitShare('Ravi', 300)],
      );
      const b = TxnSplit(
        totalMinor: 1000,
        method: SplitMethod.amounts,
        yourMinor: 400,
        shares: [SplitShare('ravi ', 300, personId: 9), SplitShare('Asha', 300)],
      );
      expect(splitFingerprint(a), 'you=400|asha=300|ravi=300');
      expect(splitFingerprint(b), splitFingerprint(a));
      expect(splitFingerprint(null), isNull);
    });
  });

  group('the job on the phone', () {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    late Directory dir;
    late _Api api;
    late LedgerStore ledger;
    late String txn;
    late String hash;
    DateTime clock() => DateTime(2026, 12, 7, 10);

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('receipt_read_test');
      api = _Api(dir);
      ledger = LedgerStore.open(NativeDatabase.memory(), clock: clock);
      final o = reading(amount: 39900, at: DateTime(2026, 12, 6, 13), payee: 'Sample Thali House');
      await ledger.record(message('sms:1', o), o);
      txn = (await ledger.observation('sms:1'))!.txnId!;
      final bytes = Uint8List.fromList(utf8.encode('SYNTHETIC-RECEIPT-IMAGE ${'x' * 200}'));
      final blob = await BlobStore(ledger, blobDirectory(dir.path), clock: clock).put(bytes, mime: 'image/jpeg');
      await ledger.attach(txn, blob.hash);
      hash = blob.hash;
    });
    tearDown(() async {
      await ledger.close();
      dir.deleteSync(recursive: true);
    });

    ReceiptReadLog log() => ReceiptReadLog(api.kv);
    Future<void> wait() => log().save(ReceiptRead.waiting(txn, ReceiptRef(hash: hash, mime: 'image/jpeg', size: 1), clock()));

    test('reads the waiting receipt from the blob store and saves it', () async {
      await wait();
      Uint8List? seen;
      await runReceiptReadJob(
        api,
        ledger: ledger,
        clock: clock,
        look: (bytes, mime, mode) async {
          seen = bytes;
          expect((mime, mode), ('image/jpeg', 'auto'));
          return const ReceiptLook(raw: _answer, model: true);
        },
      );
      expect(utf8.decode(seen!).startsWith('SYNTHETIC-RECEIPT-IMAGE'), isTrue, reason: 'decrypted in memory');
      final r = (await log().of(hash))!;
      expect((r.status, r.via), (ReceiptReadStatus.done, ReceiptReadVia.vision));
      expect(api.progress.last, (1, 1));
    });

    test('cut while the model reads: nothing saved; the next run reads it (resumable)', () async {
      await wait();
      var looks = 0;
      Future<ReceiptLook> look(Uint8List b, String m, String mode) async {
        looks++;
        api.cancelled = looks == 1;
        return const ReceiptLook(raw: _answer, model: true);
      }

      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: look);
      expect((await log().of(hash))!.status, ReceiptReadStatus.waiting);
      api.cancelled = false;
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: look);
      expect((await log().of(hash))!.status, ReceiptReadStatus.done);
      expect(looks, 2);
    });

    test('stopped before it starts: nothing read', () async {
      await wait();
      api.cancelled = true;
      var looks = 0;
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: (_, _, _) async {
        looks++;
        return const ReceiptLook();
      });
      expect(looks, 0);
    });

    test('the owner stopped it meanwhile: the stop stands', () async {
      await wait();
      await runReceiptReadJob(
        api,
        ledger: ledger,
        clock: clock,
        look: (_, _, _) async {
          final w = (await log().of(hash))!;
          await log().replace(w, w.stopped(clock()));
          return const ReceiptLook(raw: _answer, model: true);
        },
      );
      expect((await log().of(hash))!.status, ReceiptReadStatus.stopped);
    });

    test('a receipt whose file is gone: failed, unreadable', () async {
      await log().save(ReceiptRead.waiting(txn, const ReceiptRef(hash: 'missing', mime: 'image/jpeg', size: 1), clock()));
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: (_, _, _) async => throw StateError('not asked'));
      expect((await log().of('missing'))!.problem, ReceiptReadProblem.unreadable);
    });

    test('fix wave I2: a receipt asked for during the run is read by it', () async {
      await wait();
      final other = Uint8List.fromList(utf8.encode('SYNTHETIC-RECEIPT-TWO ${'y' * 200}'));
      final blob = await BlobStore(ledger, blobDirectory(dir.path), clock: clock).put(other, mime: 'image/jpeg');
      await ledger.attach(txn, blob.hash);
      var looks = 0;
      await runReceiptReadJob(
        api,
        ledger: ledger,
        clock: clock,
        look: (_, _, _) async {
          if (looks++ == 0) {
            await log().save(
              ReceiptRead.waiting(txn, ReceiptRef(hash: blob.hash, mime: 'image/jpeg', size: 1), clock().add(const Duration(seconds: 3))),
            );
          }
          return const ReceiptLook(raw: _answer, model: true);
        },
      );
      expect(looks, 2);
      expect((await log().of(blob.hash))!.status, ReceiptReadStatus.done);
      expect((await log().of(hash))!.status, ReceiptReadStatus.done);
      expect(await log().lastRun(), clock());
    });

    test('fix wave I5: a run cut twice goes to text recognition, then fails clearly; the lane is let go', () async {
      await wait();
      final modes = <String>[];
      Future<ReceiptLook> look(Uint8List b, String m, String mode) async {
        modes.add(mode);
        // The process dies mid-read (seen by the job as stopped).
        api.cancelled = true;
        return const ReceiptLook(raw: _answer, model: true);
      }

      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: look);
      api.cancelled = false;
      expect((await log().of(hash))!.attempts, 1);
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: look);
      api.cancelled = false;
      expect(modes, ['auto', 'text'], reason: 'the second attempt skips the model looking');
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: look);
      expect(modes, hasLength(2), reason: 'no third attempt');
      final r = (await log().of(hash))!;
      expect((r.status, r.problem), (ReceiptReadStatus.failed, ReceiptReadProblem.tooHard));
    });

    test('nothing waiting: nothing done', () async {
      await runReceiptReadJob(api, ledger: ledger, clock: clock, look: (_, _, _) async => throw StateError('not asked'));
      expect(api.progress, isEmpty);
    });
  });
}
