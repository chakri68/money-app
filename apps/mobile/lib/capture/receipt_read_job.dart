/// Reading receipts into items on the phone (F2): the `receipt` kind in
/// Kotlin's model lane (one model engine at a time, like Ask's question: an
/// SMS read holding the model makes the sheet's start return busy, and the
/// receipt is read when that ends). It reads each waiting receipt from the
/// blob store, hands it to Kotlin (the model looking at it, or text
/// recognition), reads the answer strictly and saves it per receipt. Device
/// only. Logs no byte, line, name or amount of a receipt: error types only.
library;

import 'package:flutter/foundation.dart';
import 'package:money_storage/money_storage.dart';

import '../app/item_split.dart';
import 'ai_jobs.dart';
import 'capture_api.dart';
import 'capture_kv.dart';
import 'ledger.dart';
import 'receipt_jobs.dart' show deviceBlobDirectory;

/// The job kind (Kotlin `AiJobWorker.LANES`: the model lane).
const receiptReadJob = 'receipt';

/// The reading job as the screens start and stop it.
class DeviceReceiptReadJob implements ReceiptReadJob {
  DeviceReceiptReadJob(this.jobs);
  final AiJobs jobs;

  @override
  Future<bool> start() => jobs.start(receiptReadJob);

  @override
  Future<void> cancel() => jobs.cancel(receiptReadJob);

  @override
  Future<bool> running() async {
    await jobs.reload();
    return jobs.runningKind(receiptReadJob);
  }
}

/// The job's body: each waiting receipt, oldest first, read and saved as
/// it goes (resumable: a run cut before saving leaves it waiting, and the
/// next run reads it again; a receipt the owner stopped meanwhile keeps
/// "stopped"). [look], [text] and [propose] stand in for Kotlin and the
/// model in tests.
Future<void> runReceiptReadJob(
  CaptureApi api, {
  LedgerStore? ledger,
  DateTime Function() clock = DateTime.now,
  Future<ReceiptLook> Function(Uint8List bytes, String mime, String mode)? look,
  Future<String> Function(String system, String message)? propose,
}) async {
  final log = ReceiptReadLog(CaptureKeyValueStore(api));
  final waiting = await log.waiting();
  if (waiting.isEmpty) return;
  final see =
      look ??
      (bytes, mime, mode) async {
        final r = await api.receiptRead(
          bytes,
          mime,
          mode: mode,
          system: receiptVisionPrompt,
          message: receiptVisionMessage,
        );
        return ReceiptLook(raw: r.raw, text: r.text, model: r.model);
      };
  final ask = propose ?? (system, message) async => (await api.llmPropose(system, message)).raw;
  for (final (i, w) in waiting.indexed) {
    if (await _stopped(api)) return;
    await _quietly(() => api.jobProgress(i, waiting.length));
    final content = await _content(api, ledger, w.hash);
    final ReceiptRead next;
    if (content == null) {
      next = w.failed(ReceiptReadProblem.unreadable, clock());
    } else {
      next = await readReceiptWith(
        w,
        look: () => see(content.bytes, content.mime, 'auto'),
        text: () => see(content.bytes, content.mime, 'text'),
        propose: ask,
        clock: clock,
      );
    }
    // Stopped while the model read: nothing saved (read again next time,
    // unless the owner's stop already says so).
    if (await _stopped(api)) return;
    if (!await log.replace(w, next)) debugPrint('Receipt read: changed meanwhile; this reading is dropped');
  }
  await _quietly(() => api.jobProgress(waiting.length, waiting.length));
}

/// A receipt's bytes and type from the blob store; null when it cannot be
/// read (its file is missing or damaged, or the ledger cannot be opened).
Future<({Uint8List bytes, String mime})?> _content(CaptureApi api, LedgerStore? ledger, String hash) async {
  try {
    return await withLedger(api, ledger, (store) async {
      if (store == null) return null;
      final b = await store.blob(hash);
      if (b == null) return null;
      final bytes = await BlobStore(store, await deviceBlobDirectory(api)).read(hash);
      return (bytes: bytes, mime: b.mime);
    });
  } on Object catch (e) {
    debugPrint('Receipt read: not read from the store: ${e.runtimeType}');
    return null;
  }
}

Future<bool> _stopped(CaptureApi api) async {
  try {
    return await api.jobCancelled();
  } on Object {
    return false;
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object catch (e) {
    debugPrint('Receipt read step failed: ${e.runtimeType}');
  }
}
