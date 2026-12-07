// All payments and file contents in this file are synthetic test data.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart' show Direction;
import 'package:money_reconciliation/money_reconciliation.dart' show NotPayment, SameAs, TxnState;
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'drift/ledger/generated/schema.dart';
import 'drift/ledger/generated/schema_v9.dart' show DatabaseAtV9;
import 'groups_test.dart' show undoSchema10, undoSchema9;
import 'ledger_store_test.dart' show fixedClock, message, reading, t0;
import 'splits_test.dart' show post;

const _marker = 'SYNTHETIC-RECEIPT-MARKER-T19';

/// Synthetic "receipt" bytes: [n] carries the content apart; long enough to
/// span several pages.
Uint8List receiptBytes(int n, {int size = 20000}) {
  final head = utf8.encode('$_marker #$n ');
  return Uint8List.fromList([...head, for (var i = 0; i < size; i++) (i * 31 + n) % 251]);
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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late String blobs;
  late LedgerStore ledger;
  late BlobStore store;
  var now = fixedClock;
  setUp(() async {
    now = fixedClock;
    dir = Directory.systemTemp.createTempSync('blobs_test');
    blobs = blobDirectory(dir.path);
    ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
    store = BlobStore(ledger, blobs, clock: () => now, random: Random(7));
  });
  tearDown(() async {
    await ledger.close();
    dir.deleteSync(recursive: true);
  });

  List<String> files() => [
    for (final f in Directory(blobs).listSync().whereType<File>()) f.uri.pathSegments.last,
  ]..sort();

  /// Sets [name]'s time back by [age] (files left by a crash long ago).
  void age(String name, Duration age) => File('$blobs/$name').setLastModifiedSync(now.subtract(age));

  group('the blob store', () {
    test('round trip: stored encrypted under its own key, read back exactly', () async {
      final bytes = receiptBytes(1);
      final b = await store.put(bytes, mime: 'image/jpeg');
      expect(b.hash, blobHashOf(bytes));
      expect(b.size, bytes.length);
      expect(b.mime, 'image/jpeg');
      expect(b.key, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(await store.read(b.hash), bytes);
      expect(files(), [blobFileName(b.hash, b.key)]);
      expect(files().single, startsWith('${b.hash}-'));
      // On disk nothing of the content shows, and it opens with no other key.
      final raw = File('$blobs/${files().single}').readAsBytesSync();
      expect(_contains(raw, utf8.encode(_marker)), isFalse);
      expect(() => readBlobFile('$blobs/${files().single}', 'ab' * 32), throwsA(isA<BlobUnreadable>()));
      final plain = sqlite3.open('$blobs/${files().single}');
      expect(() => plain.select('SELECT * FROM blob'), throwsA(anything), reason: 'not plaintext SQLite');
      plain.close();
    });

    test('content addressed: the same bytes twice are one row and one file', () async {
      final a = await store.put(receiptBytes(2), mime: 'image/jpeg');
      final b = await store.put(receiptBytes(2), mime: 'image/jpeg');
      expect(b.hash, a.hash);
      expect(b.key, a.key);
      expect(await ledger.blobs(), hasLength(1));
      expect(files(), hasLength(1));
      final c = await store.put(receiptBytes(3), mime: 'application/pdf');
      expect(c.hash, isNot(a.hash));
      expect(files(), hasLength(2));
    });

    test('the blob directory is synced after a rename (Linux and Android)', () {
      Directory(blobs).createSync(recursive: true);
      expect(syncDirectory(blobs), Platform.isLinux || Platform.isAndroid);
      expect(syncDirectory('${dir.path}/no-such-directory'), isFalse);
    });

    test('a file name stands for one content and one key', () {
      final h = 'a1' * 32;
      expect(blobFileName(h, 'b2' * 32), isNot(blobFileName(h, 'c3' * 32)));
      expect(blobFileName(h, 'b2' * 32), blobFileName(h, 'b2' * 32));
      expect(isBlobFileName(blobFileName(h, 'b2' * 32)), isTrue);
      expect(() => blobFileName('x', 'b2' * 32), throwsArgumentError);
    });

    test('a file damaged or swapped does not read: BlobUnreadable', () async {
      final a = await store.put(receiptBytes(4), mime: 'image/jpeg');
      final b = await store.put(receiptBytes(5), mime: 'image/jpeg');
      final pa = '$blobs/${blobFileName(a.hash, a.key)}';
      final pb = '$blobs/${blobFileName(b.hash, b.key)}';
      // b's file under a's name: it does not decrypt with a's key.
      File(pa).writeAsBytesSync(File(pb).readAsBytesSync());
      await expectLater(store.read(a.hash), throwsA(isA<BlobUnreadable>()));
      File(pb).deleteSync();
      await expectLater(store.read(b.hash), throwsA(isA<BlobUnreadable>()));
      expect(await store.has(b.hash), isFalse);
      // Stored again, the missing file is written with its row's key.
      await store.put(receiptBytes(5), mime: 'image/jpeg');
      expect(await store.read(b.hash), receiptBytes(5));
    });

    test('refuses an empty or oversized blob and an odd type', () async {
      await expectLater(store.put(Uint8List(0), mime: 'image/jpeg'), throwsArgumentError);
      await expectLater(store.put(receiptBytes(1), mime: 'JPEG'), throwsArgumentError);
      await expectLater(store.put(Uint8List(blobMaxBytes + 1), mime: 'image/jpeg'), throwsArgumentError);
    });
  });

  group('a crash at each write step leaves nothing or garbage the clean-up removes', () {
    test('cut before the rename: only a .part file, swept after its grace; never read', () async {
      final bytes = receiptBytes(6);
      final hash = blobHashOf(bytes);
      final key = 'd4' * 32;
      writeBlobFile('$blobs-tmp', key, bytes); // a whole file to copy as the cut one
      Directory(blobs).createSync(recursive: true);
      final part = '$blobs/${blobFileName(hash, key)}.part';
      File('$blobs-tmp').renameSync(part);
      expect(await ledger.blob(hash), isNull);
      expect(await store.has(hash), isFalse);
      var sweep = await store.collect();
      expect(sweep.files, 0, reason: 'fresh: another engine may be writing it');
      final modified = File(part).lastModifiedSync();
      expect(sweep.next, modified.add(blobOrphanGrace), reason: 'the clean-up comes back for it');
      age(part.split('/').last, const Duration(days: 2));
      sweep = await store.collect();
      expect(sweep.files, 1);
      expect(files(), isEmpty);
    });

    test('cut after the file, before its row: an orphan file, swept after a day; stored again fine', () async {
      final bytes = receiptBytes(7);
      final hash = blobHashOf(bytes);
      Directory(blobs).createSync(recursive: true);
      final orphan = blobFileName(hash, 'e5' * 32);
      writeBlobFile('$blobs/$orphan', 'e5' * 32, bytes);
      // The run again: a new key, a new file, then the row.
      final b = await store.put(bytes, mime: 'image/jpeg');
      expect(files(), hasLength(2));
      expect((await store.collect()).files, 0);
      age(orphan, const Duration(hours: 25));
      expect((await store.collect()).files, 1);
      expect(files(), [blobFileName(b.hash, b.key)]);
      expect(await store.read(hash), bytes);
    });

    test('cut after the row, before the attachment: an unused blob, dropped after the grace period', () async {
      final b = await store.put(receiptBytes(8), mime: 'image/jpeg');
      now = now.add(const Duration(days: 6));
      expect((await store.collect()).blobs, 0);
      now = now.add(const Duration(days: 1, minutes: 1));
      final sweep = await store.collect();
      expect(sweep.blobs, 1);
      expect(await ledger.blob(b.hash), isNull);
      expect(files(), isEmpty);
    });
  });

  group('attachments and the clean-up', () {
    late String txn;
    setUp(() async => txn = await post(ledger, 'sms:1', reading(amount: 1000)));

    test('attached in order; removed with Undo; never collected while attached', () async {
      final a = await store.put(receiptBytes(10), mime: 'image/jpeg');
      final b = await store.put(receiptBytes(11), mime: 'application/pdf');
      expect(await ledger.attach(txn, a.hash), isTrue);
      expect(await ledger.attach(txn, b.hash), isTrue);
      expect(await ledger.attach(txn, a.hash), isTrue, reason: 'attached already: nothing changes');
      final listed = await ledger.attachmentsOf(txn);
      expect([for (final x in listed) (x.hash, x.mime, x.position)], [
        (a.hash, 'image/jpeg', 0),
        (b.hash, 'application/pdf', 1),
      ]);
      expect(await ledger.attachmentCounts(), {txn: 2});
      expect(await ledger.usedBlobs(), (count: 2, bytes: a.size + b.size));

      // A year on, still attached: never collected.
      now = now.add(const Duration(days: 365));
      expect((await store.collect()).blobs, 0);

      final removed = (await ledger.detach(txn, a.hash))!;
      expect(await ledger.detach(txn, a.hash), isNull, reason: 'taken off already');
      expect([for (final x in await ledger.attachmentsOf(txn)) x.hash], [b.hash]);
      expect(await ledger.undoDetach(removed), isTrue);
      expect([for (final x in await ledger.attachmentsOf(txn)) x.hash], [a.hash, b.hash], reason: 'back where it was');
      expect(await ledger.undoDetach(removed), isFalse, reason: 'already back');

      final again = (await ledger.detach(txn, a.hash))!;
      now = now.add(const Duration(days: 3));
      final sweep = await store.collect();
      expect(sweep.blobs, 0, reason: 'the grace period runs');
      expect(sweep.next!.isAtSameMomentAs(again.removedAt.add(blobGrace)), isTrue);
      now = now.add(const Duration(days: 4, minutes: 1));
      expect((await store.collect()).blobs, 1);
      expect(await ledger.undoDetach(again), isFalse, reason: 'its blob is gone');
      expect(await ledger.attach(txn, a.hash), isFalse, reason: 'store it again first');
      expect(files(), [blobFileName(b.hash, b.key)]);
      expect(await store.read(b.hash), receiptBytes(11));
    });

    test('a blob on two payments stays while either uses it', () async {
      final other = await post(ledger, 'sms:2', reading(amount: 2000, reference: 'R2', at: t0.add(const Duration(days: 1))));
      final a = await store.put(receiptBytes(12), mime: 'image/jpeg');
      await ledger.attach(txn, a.hash);
      await ledger.attach(other, a.hash);
      await ledger.detach(txn, a.hash);
      now = now.add(const Duration(days: 30));
      expect((await store.collect()).blobs, 0);
      expect(await store.read(a.hash), receiptBytes(12));
    });

    test('a re-read of the payment keeps its receipts (the transaction id stays)', () async {
      final a = await store.put(receiptBytes(13), mime: 'image/jpeg');
      await ledger.attach(txn, a.hash);
      // The model's reading replaces the rule's: same amount, same payment.
      final again = reading(amount: 1000, parser: 'ai:model');
      await ledger.record(message('sms:1', again), again);
      expect((await ledger.observation('sms:1'))!.txnId, txn);
      expect([for (final x in await ledger.attachmentsOf(txn)) x.hash], [a.hash]);
    });

    test('"Not a payment" then Undo: the receipts follow the message to its new payment', () async {
      final a = await store.put(receiptBytes(16), mime: 'image/jpeg');
      await ledger.attach(txn, a.hash);
      await ledger.settle('sms:1', const NotPayment());
      expect((await ledger.txn(txn))!.state, TxnState.void_);
      await ledger.settle('sms:1', null);
      final live = (await ledger.observation('sms:1'))!.txnId!;
      expect(live, isNot(txn), reason: 'Undo posts a new payment');
      expect([for (final x in await ledger.attachmentsOf(live)) x.hash], [a.hash]);
      expect(await ledger.attachmentsOf(txn), isEmpty, reason: 'nothing left on the void one');
      expect(await ledger.attachmentCounts(), {live: 1});
    });

    test('a re-read that changes the amount: the receipts follow to the new payment', () async {
      final a = await store.put(receiptBytes(17), mime: 'image/jpeg');
      await ledger.attach(txn, a.hash);
      final changed = reading(amount: 1500, parser: 'ai:model');
      await ledger.record(message('sms:1', changed), changed);
      final live = (await ledger.observation('sms:1'))!.txnId!;
      expect(live, isNot(txn), reason: 'a different amount is a new payment');
      expect((await ledger.txn(txn))!.state, TxnState.void_);
      expect([for (final x in await ledger.attachmentsOf(live)) x.hash], [a.hash]);
      expect(await ledger.attachmentsOf(txn), isEmpty);
    });

    test('a payment still backed by another message keeps its own receipts', () async {
      final both = reading(amount: 2500, reference: 'R7', at: t0.add(const Duration(days: 3)));
      final paid = await post(ledger, 'sms:5', both);
      final a = await store.put(receiptBytes(18), mime: 'image/jpeg');
      await ledger.attach(paid, a.hash);
      // A second message about the same payment (same reference and amount).
      await ledger.record(message('sms:6', both), both);
      expect((await ledger.observation('sms:6'))!.txnId, paid);
      // One of them is re-read with another amount: it leaves; the payment stays.
      final changed = reading(amount: 2700, parser: 'ai:model', reference: 'R8', at: t0.add(const Duration(days: 3)));
      await ledger.record(message('sms:6', changed), changed);
      expect((await ledger.observation('sms:6'))!.txnId, isNot(paid));
      expect((await ledger.txn(paid))!.state, TxnState.posted);
      expect([for (final x in await ledger.attachmentsOf(paid)) x.hash], [a.hash]);
    });

    test('a message that left a payment long before does not take its receipts; the last to leave does', () async {
      final both = reading(amount: 2500, reference: 'R7', at: t0.add(const Duration(days: 3)));
      final first = await post(ledger, 'sms:5', both);
      await ledger.record(message('sms:6', both), both);
      expect((await ledger.observation('sms:6'))!.txnId, first);
      // sms:6 is re-read with another amount: it moves to a payment of its own.
      now = now.add(const Duration(minutes: 1));
      final changed = reading(amount: 2700, parser: 'ai:model', reference: 'R8', at: t0.add(const Duration(days: 3)));
      await ledger.record(message('sms:6', changed), changed);
      final second = (await ledger.observation('sms:6'))!.txnId!;
      expect(second, isNot(first));
      // A receipt is added to the first payment (sms:5's).
      now = now.add(const Duration(minutes: 1));
      final a = await store.put(receiptBytes(20), mime: 'image/jpeg');
      await ledger.attach(first, a.hash);
      // sms:5 is "Not a payment": the first payment is void.
      now = now.add(const Duration(minutes: 1));
      await ledger.settle('sms:5', const NotPayment());
      expect((await ledger.txn(first))!.state, TxnState.void_);
      // Another decision about sms:6 must not take the receipt to its payment.
      now = now.add(const Duration(minutes: 1));
      await ledger.record(message('sms:6', changed), changed);
      expect(await ledger.attachmentsOf(second), isEmpty);
      expect(await ledger.attachmentCounts(), {first: 1});
      // Undo on sms:5: the receipt follows it to its new payment.
      now = now.add(const Duration(minutes: 1));
      await ledger.settle('sms:5', null);
      final third = (await ledger.observation('sms:5'))!.txnId!;
      expect(third, isNot(first));
      expect(third, isNot(second));
      expect([for (final x in await ledger.attachmentsOf(third)) x.hash], [a.hash]);
      expect(await ledger.attachmentCounts(), {third: 1});
    });

    test('a receipt from before both messages left goes with the last to leave only', () async {
      final both = reading(amount: 2500, reference: 'R9', at: t0.add(const Duration(days: 4)));
      final first = await post(ledger, 'sms:7', both);
      await ledger.record(message('sms:8', both), both);
      final a = await store.put(receiptBytes(21), mime: 'image/jpeg');
      await ledger.attach(first, a.hash);
      now = now.add(const Duration(minutes: 1));
      final changed = reading(amount: 2900, parser: 'ai:model', reference: 'R10', at: t0.add(const Duration(days: 4)));
      await ledger.record(message('sms:8', changed), changed);
      final second = (await ledger.observation('sms:8'))!.txnId!;
      now = now.add(const Duration(minutes: 1));
      await ledger.settle('sms:7', const NotPayment());
      now = now.add(const Duration(minutes: 1));
      await ledger.record(message('sms:8', changed), changed);
      expect(await ledger.attachmentsOf(second), isEmpty, reason: 'sms:8 was not the last to leave');
      now = now.add(const Duration(minutes: 1));
      await ledger.settle('sms:7', null);
      final third = (await ledger.observation('sms:7'))!.txnId!;
      expect([for (final x in await ledger.attachmentsOf(third)) x.hash], [a.hash]);
    });

    test('attaching to a void or unknown payment is refused (PaymentGone)', () async {
      final a = await store.put(receiptBytes(19), mime: 'image/jpeg');
      await ledger.settle('sms:1', const NotPayment());
      expect(() => ledger.attach(txn, a.hash), throwsA(isA<PaymentGone>()));
      expect(() => ledger.attach('txn:999', a.hash), throwsA(isA<PaymentGone>()));
      expect(await ledger.attachmentCounts(), isEmpty);
    });

    test('deleting a payment entered by hand takes its receipts off; Undo brings them to its new id', () async {
      final saved = await ledger.addManual(
        ManualInput(amountMinor: 4200, direction: Direction.debit, occurredAt: t0, payee: 'Tea stall'),
      );
      final first = saved.txnId!;
      final a = await store.put(receiptBytes(14), mime: 'image/jpeg');
      await ledger.attach(first, a.hash);
      now = now.add(const Duration(minutes: 1));
      await ledger.deleteManual(saved.entry.id);
      expect(await ledger.attachmentsOf(first), isEmpty);
      expect(await ledger.attachmentCounts(), isEmpty);
      now = now.add(const Duration(minutes: 1));
      final back = await ledger.restoreManual(saved.entry.id);
      final id = back.txnId!;
      expect([for (final x in await ledger.attachmentsOf(id)) x.hash], [a.hash]);
      now = now.add(const Duration(days: 30));
      expect((await store.collect()).blobs, 0);

      // Deleted for good (no Undo): dropped after the grace period.
      await ledger.deleteManual(saved.entry.id);
      now = now.add(const Duration(days: 8));
      expect((await store.collect()).blobs, 1);
      expect(files(), isEmpty);
    });

    test('a payment entered by hand that a message then backs keeps its receipts (merged)', () async {
      final saved = await ledger.addManual(
        ManualInput(amountMinor: 5000, direction: Direction.debit, occurredAt: t0, payee: 'Shop'),
      );
      final id = saved.txnId!;
      final a = await store.put(receiptBytes(15), mime: 'image/jpeg');
      await ledger.attach(id, a.hash);
      final sms = reading(amount: 5000, reference: 'R9', at: t0.add(const Duration(minutes: 3)));
      await ledger.record(message('sms:9', sms), sms);
      await ledger.settle('sms:9', SameAs(id));
      expect((await ledger.observation('sms:9'))!.txnId, id, reason: 'merged into the entry\'s payment');
      expect([for (final x in await ledger.attachmentsOf(id)) x.hash], [a.hash]);
      // Deleting the entry while the message backs the payment keeps them.
      await ledger.deleteManual(saved.entry.id);
      expect((await ledger.txn(id))!.state, isNot(TxnState.void_));
      expect([for (final x in await ledger.attachmentsOf(id)) x.hash], [a.hash]);
    });
  });

  group('backup with receipts', () {
    const pass = 'correct horse battery';
    final key = 'a7' * 32;
    late String ledgerPath;
    late LedgerStore file;
    late BlobStore fileBlobs;
    setUp(() {
      ledgerPath = '${dir.path}/ledger.db';
      file = LedgerStore.open(
        NativeDatabase(File(ledgerPath), setup: (db) => prepareLedgerConnection(db, hexKey: key)),
        clock: () => now,
      );
      fileBlobs = BlobStore(file, blobs, clock: () => now, random: Random(11));
    });
    tearDown(() => file.close());

    BackupMeta write(String out, {bool receipts = true}) => writeBackup(
      ledgerPath: ledgerPath,
      ledgerHexKey: key,
      outPath: out,
      passphrase: pass,
      kv: const {},
      appVersion: '1.0.0',
      now: now,
      blobDirectory: receipts ? blobs : null,
    );

    test('round trip: the receipts payments use go in and come back onto a new phone', () async {
      final txn = await post(file, 'sms:1', reading(amount: 1000));
      final a = await fileBlobs.put(receiptBytes(20), mime: 'image/jpeg');
      final b = await fileBlobs.put(receiptBytes(21), mime: 'application/pdf');
      final gone = await fileBlobs.put(receiptBytes(22), mime: 'image/jpeg');
      await file.attach(txn, a.hash);
      await file.attach(txn, b.hash);
      await file.attach(txn, gone.hash);
      await file.detach(txn, gone.hash);
      final meta = write('${dir.path}/out.moneybackup');
      expect(meta.count('blobs'), 2, reason: 'only receipts a payment uses');
      expect(meta.hashes['blobs'], isNotNull, reason: 'the meta hashes cover them');

      final reader = BackupReader.open('${dir.path}/out.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      reader.verify();
      final phone = '${dir.path}/phone';
      final newKey = 'b8' * 32;
      Directory(phone).createSync();
      final got = reader.restoreBlobs(blobDirectory(phone), now: now);
      expect(got, (written: 2, kept: 0, damaged: 0));
      expect(reader.restoreBlobs(blobDirectory(phone), now: now), (written: 0, kept: 2, damaged: 0), reason: 'idempotent');
      reader.restoreLedger('$phone/ledger.db', hexKey: newKey);
      reader.close();
      final restored = LedgerStore.open(
        NativeDatabase(File('$phone/ledger.db'), setup: (db) => prepareLedgerConnection(db, hexKey: newKey)),
        clock: () => now,
      );
      final there = BlobStore(restored, blobDirectory(phone), clock: () => now);
      expect([for (final x in await restored.attachmentsOf(txn)) x.hash], [a.hash, b.hash]);
      expect(await there.read(a.hash), receiptBytes(20));
      expect(await there.read(b.hash), receiptBytes(21));
      // The removed one's row came along (its grace runs on); no file: dropped later.
      now = now.add(const Duration(days: 8));
      expect((await there.collect()).blobs, 1);
      await restored.close();
    });

    test('a changed blob no longer matches its hash: BackupDamaged', () async {
      final txn = await post(file, 'sms:1', reading(amount: 1000));
      final a = await fileBlobs.put(receiptBytes(23), mime: 'image/jpeg');
      await file.attach(txn, a.hash);
      write('${dir.path}/out.moneybackup');
      final db = sqlite3.open('${dir.path}/out.moneybackup');
      db.execute("PRAGMA cipher = 'sqlcipher'");
      db.execute('PRAGMA legacy = 4');
      db.execute("PRAGMA key = '$pass'");
      db.execute('UPDATE blobs SET bytes = zeroblob(10)');
      db.close();
      final reader = BackupReader.open('${dir.path}/out.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      expect(reader.verify, throwsA(isA<BackupDamaged>()));
      reader.close();
    });

    test('made without receipts: no blobs; restored onto the same phone they are still there', () async {
      final txn = await post(file, 'sms:1', reading(amount: 1000));
      final a = await fileBlobs.put(receiptBytes(24), mime: 'image/jpeg');
      await file.attach(txn, a.hash);
      final meta = write('${dir.path}/out.moneybackup', receipts: false);
      expect(meta.count('blobs'), 0);
      final reader = BackupReader.open('${dir.path}/out.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      reader.verify();
      expect(reader.restoreBlobs(blobs, now: now), (written: 0, kept: 0, damaged: 0));
      reader.restoreLedger('${dir.path}/restored.db', hexKey: 'c9' * 32);
      reader.close();
      final restored = LedgerStore.open(
        NativeDatabase(File('${dir.path}/restored.db'), setup: (db) => prepareLedgerConnection(db, hexKey: 'c9' * 32)),
        clock: () => now,
      );
      // Same phone: the file under its row's key is still here.
      expect(await BlobStore(restored, blobs).read(a.hash), receiptBytes(24));
      // Another phone: the row is there, its file is not (shown as missing).
      final elsewhere = BlobStore(restored, '${dir.path}/other/blobs');
      expect(await elsewhere.has(a.hash), isFalse);
      await expectLater(elsewhere.read(a.hash), throwsA(isA<BlobUnreadable>()));
      await restored.close();
    });

    test('restore onto a phone with its own receipts: both kept apart; the leftovers swept', () async {
      // The backup's phone.
      final txn = await post(file, 'sms:1', reading(amount: 1000));
      final a = await fileBlobs.put(receiptBytes(25), mime: 'image/jpeg');
      await file.attach(txn, a.hash);
      write('${dir.path}/out.moneybackup');
      // This phone: the same photo under its own key, and another one.
      final phone = '${dir.path}/phone';
      final here = LedgerStore.open(NativeDatabase.memory(), clock: () => now);
      final hereBlobs = BlobStore(here, blobDirectory(phone), clock: () => now, random: Random(99));
      final mine = await hereBlobs.put(receiptBytes(25), mime: 'image/jpeg');
      final other = await hereBlobs.put(receiptBytes(26), mime: 'image/jpeg');
      expect(mine.key, isNot(a.key));
      final reader = BackupReader.open('${dir.path}/out.moneybackup', pass, currentSchema: ledgerSchemaVersion);
      reader.verify();
      expect(reader.restoreBlobs(blobDirectory(phone), now: now).written, 1);
      reader.restoreLedger('$phone/ledger.db', hexKey: 'd1' * 32);
      reader.close();
      await here.close();
      // Switched: the restored ledger reads its receipt; this phone's own
      // files are no row's now, swept a day later.
      final restored = LedgerStore.open(
        NativeDatabase(File('$phone/ledger.db'), setup: (db) => prepareLedgerConnection(db, hexKey: 'd1' * 32)),
        clock: () => now,
      );
      final there = BlobStore(restored, blobDirectory(phone), clock: () => now);
      expect(await there.read(a.hash), receiptBytes(25));
      expect((await there.collect()).files, 0);
      for (final f in Directory(blobDirectory(phone)).listSync().whereType<File>()) {
        if (!f.path.endsWith(blobFileName(a.hash, a.key))) f.setLastModifiedSync(now.subtract(const Duration(days: 2)));
      }
      expect((await there.collect()).files, 2);
      expect(await there.read(a.hash), receiptBytes(25));
      expect(other.hash, isNot(a.hash));
      await restored.close();
    });
  });

  group('schema version 10 (blobs and attachments) on a file', () {
    late String path;
    setUp(() => path = '${dir.path}/ledger.db');

    /// A ledger at schema 9 (a payment, a group with a split): exactly a v9
    /// file (checked against one made from the v9 schema). Encrypted with
    /// [key] when given.
    Future<String> v9File({String? at, String? key}) async {
      void setup(Database db) => key == null ? null : prepareLedgerConnection(db, hexKey: key);
      final s = LedgerStore.open(NativeDatabase(File(at ?? path), setup: setup), clock: () => fixedClock);
      final txn = await post(s, 'sms:1', reading(amount: 1000));
      final asha = await s.personNamed('Asha');
      final g = await s.createGroup('Goa', members: [asha.id]);
      await s.saveSplit(txn, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
      await s.moveSplitToGroup(txn, g.id);
      await s.close();
      final raw = sqlite3.open(at ?? path);
      setup(raw);
      undoSchema10(raw);
      raw.execute('PRAGMA user_version = 9');
      raw.close();
      return txn;
    }

    Database openRaw({String? at, String? key}) {
      final db = sqlite3.open(at ?? path);
      if (key != null) prepareLedgerConnection(db, hexKey: key);
      return db;
    }

    Set<String> schemaOf(String file, {String? key}) {
      final db = sqlite3.open(file);
      if (key != null) prepareLedgerConnection(db, hexKey: key);
      try {
        return {
          for (final r in db.select("SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'"))
            if (r['type'] == 'table')
              'table ${r['name']} ${db.select('PRAGMA table_info("${r['name']}")').map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']} ${c['dflt_value']}').join(', ')}'
            else
              '${r['type']} ${r['name']} on ${r['tbl_name']}',
        };
      } finally {
        db.close();
      }
    }

    String fresh({String? key}) {
      final f = '${dir.path}/fresh.db';
      if (!File(f).existsSync()) {
        final db = sqlite3.open(f);
        if (key != null) prepareLedgerConnection(db, hexKey: key);
        db.close();
      }
      return f;
    }

    Future<Set<String>> freshSchema({String? key}) async {
      final f = fresh(key: key);
      final s = LedgerStore.open(
        NativeDatabase(File(f), setup: key == null ? null : (db) => prepareLedgerConnection(db, hexKey: key)),
        clock: () => fixedClock,
      );
      await s.blobs();
      await s.close();
      return schemaOf(f, key: key);
    }

    /// Every row of every v9 table, to show nothing changed.
    List<String> dump({String? at, String? key}) {
      final db = openRaw(at: at, key: key);
      try {
        return [
          for (final t in [
            'txns',
            'evidence',
            'observations',
            'people',
            'splits',
            'split_shares',
            'split_groups',
            'group_members',
          ])
            for (final r in db.select('SELECT * FROM $t ORDER BY 1')) '$t ${r.values}',
        ];
      } finally {
        db.close();
      }
    }

    int version({String? at, String? key}) {
      final db = openRaw(at: at, key: key);
      try {
        return db.select('PRAGMA user_version').single.values.single as int;
      } finally {
        db.close();
      }
    }

    Future<void> expectWorks(LedgerStore s, String txn) async {
      final b = BlobStore(s, blobs, clock: () => fixedClock);
      final x = await b.put(receiptBytes(30), mime: 'image/jpeg');
      expect(await s.attach(txn, x.hash), isTrue);
      expect([for (final a in await s.attachmentsOf(txn)) a.hash], [x.hash]);
      expect((await s.split(txn))!.groupId, isNotNull);
    }

    test('the test file is a real v9 file', () async {
      await v9File();
      final reference = '${dir.path}/v9.db';
      final v9 = DatabaseAtV9(NativeDatabase(File(reference)));
      await v9.customSelect('SELECT 1').get();
      await v9.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 9);
    });

    test('a v9 ledger upgrades in place: every row kept, the schema a fresh one\'s', () async {
      final txn = await v9File();
      final before = dump();
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectWorks(s, txn);
      await s.close();
      expect(version(), ledgerSchemaVersion);
      expect(dump(), before);
      expect(schemaOf(path), await freshSchema());
    });

    test('an encrypted 9 → 10 upgrade cut short (blob_files made, version 9) completes', () async {
      const key = 'a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0';
      final txn = await v9File(key: key);
      final raw = openRaw(key: key);
      raw.execute(
        'CREATE TABLE blob_files (hash TEXT NOT NULL, key TEXT NOT NULL, size INTEGER NOT NULL, '
        'mime TEXT NOT NULL, created_at INTEGER NOT NULL, PRIMARY KEY (hash))',
      );
      raw.close();
      final s = LedgerStore.open(
        NativeDatabase(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: key)),
        clock: () => fixedClock,
      );
      await expectWorks(s, txn);
      await s.close();
      expect(version(key: key), ledgerSchemaVersion);
      final check = openRaw(key: key);
      expect(check.select('PRAGMA integrity_check').single.values.single, 'ok');
      check.close();
      expect(schemaOf(path, key: key), await freshSchema(key: key));
      final plain = sqlite3.open(path);
      expect(() => plain.select('SELECT count(*) FROM attachments'), throwsA(anything), reason: 'still encrypted');
      plain.close();
    });

    test('a 9 → 10 upgrade run again (version set back to 9) changes nothing, attachments kept', () async {
      final txn = await v9File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectWorks(s, txn);
      await s.close();
      List<String> all() {
        final db = openRaw();
        try {
          return [
            for (final t in ['blob_files', 'attachments'])
              for (final r in db.select('SELECT * FROM $t ORDER BY 1')) '$t ${r.values}',
          ];
        } finally {
          db.close();
        }
      }

      final before = all();
      final raw = openRaw();
      raw.execute('PRAGMA user_version = 9');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect(await s.attachmentsOf(txn), hasLength(1));
      await s.close();
      expect(all(), before);
      expect(version(), ledgerSchemaVersion);
    });

    for (final encrypted in [false, true]) {
      test('two engines opening a${encrypted ? 'n encrypted' : ''} v9 ledger at once both upgrade it', () async {
        final file = path; // this test's file, whatever setUp does after a timeout
        final folder = File(file).parent;
        const key = 'b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0';
        void setup(Database db) {
          if (encrypted) {
            prepareLedgerConnection(db, hexKey: key);
          } else {
            db.execute('PRAGMA busy_timeout = 5000');
            db.execute('PRAGMA journal_mode = WAL');
          }
        }

        for (var round = 0; round < 5; round++) {
          if (path != file) return;
          final txn = await v9File(at: file, key: encrypted ? key : null);
          final before = dump(at: file, key: encrypted ? key : null);
          QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: setup);
          final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
          final b0 = BlobStore(stores[0], blobs, clock: () => fixedClock);
          final b1 = BlobStore(stores[1], blobs, clock: () => fixedClock);
          final put = await Future.wait([
            b0.put(receiptBytes(40 + round), mime: 'image/jpeg'),
            b1.put(receiptBytes(40 + round), mime: 'image/jpeg'),
          ]);
          expect(put[0].key, put[1].key, reason: 'one row wins: round $round');
          await Future.wait([stores[0].attach(txn, put[0].hash), stores[1].attach(txn, put[1].hash)]);
          expect(await stores[1].attachmentsOf(txn), hasLength(1));
          expect(await b0.read(put[0].hash), receiptBytes(40 + round));
          for (final x in stores) {
            await x.close();
          }
          expect(version(at: file, key: encrypted ? key : null), ledgerSchemaVersion);
          expect(dump(at: file, key: encrypted ? key : null), before, reason: 'round $round');
          for (final f in folder.listSync()) {
            f.deleteSync(recursive: true);
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }

    test('a v5 ledger upgrades to 10 in one go, every row kept', () async {
      final txn = await v9File();
      final raw = openRaw();
      undoSchema9(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('DROP TABLE person_vpas');
      raw.execute('DROP INDEX people_phone');
      raw.execute('ALTER TABLE people DROP COLUMN phone');
      raw.execute('PRAGMA user_version = 5');
      final before = [for (final r in raw.select('SELECT * FROM txns ORDER BY 1')) '${r.values}'];
      raw.close();
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final x = await BlobStore(s, blobs, clock: () => fixedClock).put(receiptBytes(50), mime: 'image/jpeg');
      expect(await s.attach(txn, x.hash), isTrue);
      expect((await s.split(txn))!.shares.single.person.name, 'Asha');
      await s.close();
      expect(version(), ledgerSchemaVersion);
      final after = openRaw();
      expect([for (final r in after.select('SELECT * FROM txns ORDER BY 1')) '${r.values}'], before);
      after.close();
      expect(schemaOf(path), await freshSchema());
    });
  });

  test('migrations from every version (1 to 9) give exactly the version-10 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2, 3, 4, 5, 6, 7, 8, 9]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 10);
      await db.close();
    }
  });

  test('blob keys never leave the ledger in plain sight: the ledger row is the only copy', () async {
    final b = await store.put(receiptBytes(60), mime: 'image/jpeg');
    final row = await ledger.blob(b.hash);
    expect(row!.key, b.key);
    expect(row.toString(), isNot(contains(b.key)), reason: 'not in logs by accident');
    final raw = File('$blobs/${blobFileName(b.hash, b.key)}').readAsBytesSync();
    expect(_contains(raw, utf8.encode(b.key)), isFalse);
  });
}
