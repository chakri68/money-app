/// Receipts on the phone (T19): the screens' [DeviceReceipts] (a pick, a
/// small ledger write, reading a receipt into memory) and the two light
/// jobs, `receipts` (adds what was picked) and `receiptsCleanup` (the blob
/// store's clean-up, F8). Device only. Nothing here logs a uri, a key or a
/// byte of a receipt: error types only.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_storage/money_storage.dart';

import '../app/backup/backup_state.dart' show BackupLog;
import '../app/item_split.dart';
import '../app/jobs/job_kind.dart';
import '../app/receipts.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart';

/// How long the `receipts` job waits to try again when the ledger cannot
/// be written now (a restore runs, it cannot be opened).
const receiptsRetry = Duration(minutes: 10);

/// [api]'s blob directory (beside the ledger file, the app's own storage).
Future<String> deviceBlobDirectory(CaptureApi api) async => blobDirectory(await api.ledgerDirectory());

/// The phone's receipts for the screens. Notifies when [source] does (a
/// job finished, the app came back) and after its own writes.
class DeviceReceipts extends ChangeNotifier implements ReceiptActions {
  DeviceReceipts(
    this.api, {
    required this.source,
    JobScheduler? jobs,
    this.onScheduled,
    DateTime Function()? clock,
    this.ledger,
    this.items,
  }) : jobs = jobs ?? CaptureJobScheduler(api),
       _clock = clock ?? DateTime.now {
    source.addListener(notifyListeners);
  }

  final CaptureApi api;

  /// The money source (it notifies when a job ends or the app returns).
  final Listenable source;
  final JobScheduler jobs;
  final DateTime Function() _clock;

  /// A ledger to use instead of opening one (tests); kept open.
  final LedgerStore? ledger;

  @override
  final ItemSplits? items;

  /// A job was scheduled (the session reloads the job status, so its poll
  /// sees the run end and the screens reload).
  final VoidCallback? onScheduled;

  late final _imports = ReceiptImports(CaptureKeyValueStore(api), clock: _clock);

  @override
  void dispose() {
    source.removeListener(notifyListeners);
    super.dispose();
  }

  Future<T> _with<T>(Future<T> Function(LedgerStore store, BlobStore blobs) body) async {
    final dir = await deviceBlobDirectory(api);
    final given = ledger;
    if (given != null) return body(given, BlobStore(given, dir, clock: _clock));
    final store = await openLedger(api);
    try {
      return await body(store, BlobStore(store, dir, clock: _clock));
    } finally {
      try {
        await store.close();
      } on Object catch (e) {
        debugPrint('MoneyLedger close failed: ${e.runtimeType}');
      }
    }
  }

  @override
  Future<PaymentReceipts> receipts(String txnId) async {
    final attached = await _with((store, blobs) async {
      final out = <ReceiptRef>[];
      for (final a in await store.attachmentsOf(txnId)) {
        // Kept for [bytes]: a sheet's thumbnails then read their files
        // without opening the ledger once each.
        if (await store.blob(a.hash) case final b?) _known[a.hash] = (b, blobs.directory);
        out.add(ReceiptRef(hash: a.hash, mime: a.mime, size: a.size, missing: !await blobs.has(a.hash)));
      }
      return out;
    });
    return PaymentReceipts(attached: attached, importing: await _imports.of(txnId));
  }

  /// The rows (with their keys, in memory only) of the receipts the sheets
  /// listed, and where their files are.
  final _known = <String, (BlobRecord, String)>{};

  @override
  Future<List<ReceiptImport>> importing(String txnId) => _imports.of(txnId);

  @override
  Future<bool> add(String txnId, ReceiptSource source) async {
    final ({String uri, String mime})? picked;
    try {
      picked = await api.receiptPick(source.name);
    } on PlatformException catch (e) {
      if (e.code == 'NO_APP') throw ReceiptPickFailed(source);
      rethrow;
    }
    if (picked == null) return false;
    await _imports.add(txnId: txnId, uri: picked.uri, mime: picked.mime, source: source);
    notifyListeners();
    try {
      await jobs.schedule(JobKind.receipts, _clock());
      onScheduled?.call();
    } on Object catch (e) {
      // Picked and saved: the next app start runs the job.
      debugPrint('Receipts job not scheduled: ${e.runtimeType}');
    }
    return true;
  }

  @override
  Future<Uint8List> bytes(ReceiptRef receipt) async {
    try {
      if (_known[receipt.hash] case (final b, final dir)) {
        // Decrypted on another isolate (PERF-1), checked against its hash.
        final path = '$dir/${blobFileName(b.hash, b.key)}';
        final key = b.key;
        final hash = b.hash;
        return await Isolate.run(() => readBlobFile(path, key, hash: hash), debugName: 'money-receipt');
      }
      return await _with((_, blobs) => blobs.read(receipt.hash));
    } on BlobUnreadable {
      throw const ReceiptUnreadable();
    }
  }

  @override
  Future<ReceiptPdf> openPdf(ReceiptRef receipt) async {
    final content = await bytes(receipt);
    try {
      final open = await api.receiptPdfOpen(content);
      return DevicePdf(api, open.id, open.pages);
    } on PlatformException {
      throw const ReceiptUnreadable();
    }
  }

  @override
  Future<RemovedReceipt?> remove(String txnId, ReceiptRef receipt) async {
    final removed = await _with((store, _) => store.detach(txnId, receipt.hash));
    if (removed == null) return null;
    notifyListeners();
    try {
      // The clean-up after the grace period (Undo works until then).
      // A run now (not at this one's grace end: that would replace an
      // earlier pending run); it books itself for the earliest due work.
      await jobs.schedule(JobKind.receiptsCleanup, _clock());
    } on Object catch (e) {
      debugPrint('Receipt clean-up not scheduled: ${e.runtimeType}');
    }
    return RemovedReceipt(txnId: txnId, receipt: receipt, at: removed.removedAt);
  }

  @override
  Future<bool> undoRemove(RemovedReceipt removed) async {
    final ok = await _with(
      (store, _) => store.undoDetach(
        RemovedAttachment(txnId: removed.txnId, hash: removed.receipt.hash, removedAt: removed.at),
      ),
    );
    notifyListeners();
    return ok;
  }

  @override
  Future<void> dismiss(ReceiptImport import) async {
    await _imports.remove(import.id);
    notifyListeners();
  }

  @override
  Future<void> share(ReceiptRef receipt) async {
    final content = await bytes(receipt);
    await api.receiptShare(content, receipt.mime);
  }
}

/// One PDF open in Kotlin, addressed by its own handle: two viewers never
/// draw or close each other's.
@visibleForTesting
class DevicePdf implements ReceiptPdf {
  DevicePdf(this.api, this.id, this.pages);
  final CaptureApi api;
  final int id;
  @override
  final int pages;

  @override
  Future<Uint8List> page(int index, int width) => api.receiptPdfPage(id, index, width);

  @override
  Future<void> close() async {
    try {
      await api.receiptPdfClose(id);
    } on Object catch (e) {
      debugPrint('PDF viewer not closed: ${e.runtimeType}');
    }
  }
}

/// The `receipts` job: adds each receipt picked and waiting, oldest first:
/// Kotlin prepares the bytes (a photo downscaled, upright, without
/// metadata; a PDF as it is), the blob store encrypts and keeps them, the
/// ledger attaches them to the payment, then the record and the picker's
/// access (or the camera's cache file) go. A refusal (the file is gone,
/// too large, unreadable) is saved on the record for the sheet. Resumable:
/// a run cut off adds the same receipt again, which the blob store keeps
/// once (content-addressed) and the ledger attaches once. When the ledger
/// cannot be written now, it tries again later.
Future<void> runReceiptsJob(
  CaptureApi api, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  JobScheduler? scheduler,
}) async {
  final imports = ReceiptImports(CaptureKeyValueStore(api), clock: clock);
  final jobs = scheduler ?? CaptureJobScheduler(api);
  final waiting = [
    for (final i in await imports.all())
      if (i.waiting) i,
  ];
  if (waiting.isEmpty) return;
  var retry = false;
  await withLedger(api, ledger, (store) async {
    if (store == null) {
      retry = true;
      return;
    }
    final blobs = BlobStore(store, await deviceBlobDirectory(api), clock: clock);
    for (final i in waiting) {
      try {
        final prepared = await api.receiptPrepare(i.uri, i.mime);
        var blob = await blobs.put(prepared.bytes, mime: prepared.mime);
        if (!await store.attach(i.txnId, blob.hash)) {
          // The clean-up dropped that content between the two steps: again.
          blob = await blobs.put(prepared.bytes, mime: prepared.mime);
          if (!await store.attach(i.txnId, blob.hash)) throw StateError('not attached');
        }
        await imports.remove(i.id);
        await _quietly(() => api.receiptRelease(i.uri));
      } on PlatformException catch (e) {
        debugPrint('Receipt not added: ${e.code}');
        await imports.fail(i, e.code == 'BAD_ARGS' ? ReceiptProblem.of(e.message) : ReceiptProblem.failed);
        await _quietly(() => api.receiptRelease(i.uri));
      } on PaymentGone {
        // Deleted, or replaced by a new one, while the receipt waited: its
        // blob is unused and goes with the clean-up.
        await imports.fail(i, ReceiptProblem.paymentGone);
        await _quietly(() => api.receiptRelease(i.uri));
      } on LedgerBusy {
        retry = true;
        return;
      } on Object catch (e) {
        debugPrint('Receipt not added: ${e.runtimeType}');
        await imports.fail(i, ReceiptProblem.failed);
        await _quietly(() => api.receiptRelease(i.uri));
      }
    }
  });
  if (retry) await _quietly(() => jobs.schedule(JobKind.receipts, clock().add(receiptsRetry)));
}

/// The `receiptsCleanup` job: the blob store's clean-up (blobs no payment
/// has used for [blobGrace], files no row names), then itself again when
/// the next one's grace ends. Never while a restore runs (it is writing
/// files for a ledger not switched in yet): it tries again in an hour.
Future<void> runReceiptsCleanupJob(
  CaptureApi api, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  JobScheduler? scheduler,
}) async {
  final jobs = scheduler ?? CaptureJobScheduler(api);
  if ((await BackupLog(CaptureKeyValueStore(api)).restore())?.phase.running ?? false) {
    await _quietly(() => jobs.schedule(JobKind.receiptsCleanup, clock().add(const Duration(hours: 1))));
    return;
  }
  await withLedger(api, ledger, (store) async {
    if (store == null) return;
    final sweep = await BlobStore(store, await deviceBlobDirectory(api), clock: clock).collect();
    if (sweep.blobs + sweep.files > 0) debugPrint('Receipt clean-up: ${sweep.blobs} blobs, ${sweep.files} files');
    if (sweep.next case final next?) {
      await _quietly(() => jobs.schedule(JobKind.receiptsCleanup, next.add(const Duration(minutes: 1))));
    }
  });
}

/// At app start: cached receipt files no import waits for go (a camera
/// photo whose pick was abandoned, a shared copy), receipts still waiting
/// are added, and the clean-up runs soon. Never throws.
Future<void> resumeReceipts(CaptureApi api, {JobScheduler? scheduler}) async {
  final jobs = scheduler ?? CaptureJobScheduler(api);
  try {
    final waiting = [
      for (final i in await ReceiptImports(CaptureKeyValueStore(api)).all())
        if (i.waiting) i,
    ];
    await api.receiptSweep([for (final i in waiting) i.uri]);
    if (waiting.isNotEmpty) await jobs.schedule(JobKind.receipts, DateTime.now());
    // Really now: `chain` leaves a pending run where it is (possibly days
    // out); the run books itself again for the earliest due work.
    await jobs.schedule(JobKind.receiptsCleanup, DateTime.now());
  } on MissingPluginException {
    // No platform side (tests).
  } on Object catch (e) {
    debugPrint('Receipts not resumed: ${e.runtimeType}');
  }
}

/// The bytes payments' receipts take (what a backup with receipts adds).
Future<({int count, int bytes})?> receiptsInUse(CaptureApi api) async {
  try {
    return await withLedger(api, null, (store) async => store?.usedBlobs());
  } on Object catch (e) {
    debugPrint('Receipt sizes not read: ${e.runtimeType}');
    return null;
  }
}

/// Whether [path]'s directory holds blob files (tests).
@visibleForTesting
int blobFileCount(String dir) =>
    Directory(dir).existsSync() ? Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.blob')).length : 0;

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e) {
    debugPrint('Receipt step failed: ${e.runtimeType}');
  }
}
