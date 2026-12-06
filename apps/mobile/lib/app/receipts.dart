/// Receipt photos and PDFs on payments (T19), as the screens see them: a
/// payment's receipts, adding one (a short pick on the screen, then the
/// `receipts` job imports it, ADR-002), removing one with Undo, viewing and
/// sharing. The bytes live in the blob store (F8, encrypted); the screens
/// only ever hold them in memory. Device: `DeviceReceipts`
/// (`lib/capture/receipt_jobs.dart`); preview: `SampleReceipts`.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'item_split.dart';
import 'kv.dart';

/// The longest side a stored photo has (Kotlin's `ReceiptImage.MAX_SIDE`),
/// and the widest a PDF page is drawn (`MAX_PAGE_WIDTH`).
const receiptMaxPixels = 2048;

/// The narrowest a PDF page is asked to be drawn, in pixels.
const receiptMinPagePixels = 320;

/// The full-screen viewer decodes a photo at this many times the screen's
/// width (zoom stays sharp enough without the full photo in memory).
const receiptViewerDecodeFactor = 2;

/// Where a receipt is picked from. No permission is needed for any:
/// the camera app writes into the app's own cache, the system photo picker
/// and the document picker hand over one item.
enum ReceiptSource {
  camera('Take a photo', 'Camera'),
  photos('Choose a photo', 'Photos'),
  file('Choose a file', 'PDF or image');

  const ReceiptSource(this.label, this.detail);
  final String label;
  final String detail;
}

/// A receipt on a payment: its content address in the blob store and what
/// it is. [missing]: its file is not on this phone (restored from a backup
/// made without receipts).
@immutable
class ReceiptRef {
  const ReceiptRef({required this.hash, required this.mime, required this.size, this.missing = false});

  /// SHA-256 of its content (the blob store's address).
  final String hash;
  final String mime;
  final int size;
  final bool missing;

  bool get isPdf => mime == 'application/pdf';

  @override
  bool operator ==(Object other) => other is ReceiptRef && other.hash == hash;
  @override
  int get hashCode => hash.hashCode;
}

/// Why a receipt could not be added (saved on its import, shown on the
/// payment's sheet until dismissed).
enum ReceiptProblem {
  gone("The photo or file is no longer there. Pick it again."),
  tooLarge('That file is too large. PDFs can be up to 20 MB.'),
  unsupported("That file can't be read as a photo or a PDF."),
  paymentGone("That payment is no longer there, so the receipt wasn't added."),
  failed("Couldn't add the receipt. Try again.");

  const ReceiptProblem(this.message);
  final String message;

  /// The problem a refusal from Kotlin names (`gone`, `too large`,
  /// `unsupported`); anything else is [failed].
  static ReceiptProblem of(String? refusal) => switch (refusal) {
    'gone' => gone,
    'too large' => tooLarge,
    'unsupported' => unsupported,
    _ => failed,
  };
}

/// A receipt picked and waiting for the `receipts` job (or failed).
@immutable
class ReceiptImport {
  const ReceiptImport({
    required this.id,
    required this.txnId,
    required this.uri,
    required this.mime,
    required this.source,
    required this.at,
    this.problem,
  });

  final String id;
  final String txnId;

  /// What Kotlin reads (a content uri, or `camera:<name>`). Never logged.
  final String uri;
  final String mime;
  final ReceiptSource source;
  final DateTime at;

  /// Null: waiting for the job.
  final ReceiptProblem? problem;

  bool get waiting => problem == null;

  Map<String, Object?> toJson() => {
    'txn': txnId,
    'uri': uri,
    'mime': mime,
    'source': source.name,
    'at': at.millisecondsSinceEpoch,
    'problem': ?problem?.name,
  };

  static ReceiptImport? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    final (txn, uri, mime, source, at) = (j['txn'], j['uri'], j['mime'], j['source'], j['at']);
    if (txn is! String || uri is! String || mime is! String || source is! String || at is! int) return null;
    final s = ReceiptSource.values.asNameMap()[source];
    if (s == null) return null;
    return ReceiptImport(
      id: id,
      txnId: txn,
      uri: uri,
      mime: mime,
      source: s,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      problem: switch (j['problem']) {
        final String p => ReceiptProblem.values.asNameMap()[p] ?? ReceiptProblem.failed,
        _ => null,
      },
    );
  }
}

/// The receipts picked and not yet added, kept in the encrypted key-value
/// store under `receiptImport:<id>` (device-only: never in a backup). The
/// screen saves one on a pick; the `receipts` job adds it and removes the
/// record, or marks it failed; the owner dismisses a failed one.
class ReceiptImports {
  ReceiptImports(this._store, {DateTime Function()? clock, Random? random})
    : _clock = clock ?? DateTime.now,
      _random = random ?? Random.secure();

  static const prefix = 'receiptImport:';

  /// Receipts waiting at once (a pick beyond it is refused: the job is stuck).
  static const maxWaiting = 50;

  final KeyValueStore _store;
  final DateTime Function() _clock;
  final Random _random;

  Future<List<ReceiptImport>> all() async {
    final out = <ReceiptImport>[];
    for (final e in (await _store.read(prefix)).entries) {
      try {
        if (ReceiptImport.fromJson(e.key.substring(prefix.length), jsonDecode(e.value)) case final i?) out.add(i);
      } on FormatException {
        // Unreadable: left for clean-up below.
      }
    }
    out.sort((a, b) {
      final t = a.at.compareTo(b.at);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
    return out;
  }

  /// Those for payment [txnId].
  Future<List<ReceiptImport>> of(String txnId) async => [
    for (final i in await all())
      if (i.txnId == txnId) i,
  ];

  Future<ReceiptImport> add({
    required String txnId,
    required String uri,
    required String mime,
    required ReceiptSource source,
  }) async {
    if ((await all()).where((i) => i.waiting).length >= maxWaiting) throw StateError('too many waiting');
    final now = _clock();
    final id = '${now.millisecondsSinceEpoch}-${_random.nextInt(1 << 30).toRadixString(16)}';
    final i = ReceiptImport(id: id, txnId: txnId, uri: uri, mime: mime, source: source, at: now);
    await _store.write('$prefix$id', jsonEncode(i.toJson()));
    return i;
  }

  Future<void> fail(ReceiptImport i, ReceiptProblem problem) => _store.write(
    '$prefix${i.id}',
    jsonEncode(
      ReceiptImport(
        id: i.id,
        txnId: i.txnId,
        uri: i.uri,
        mime: i.mime,
        source: i.source,
        at: i.at,
        problem: problem,
      ).toJson(),
    ),
  );

  Future<void> remove(String id) => _store.delete('$prefix$id');
}

/// A payment's receipts as its sheet shows them: those attached, and those
/// picked and still being added (or that failed).
@immutable
class PaymentReceipts {
  const PaymentReceipts({this.attached = const [], this.importing = const []});
  final List<ReceiptRef> attached;
  final List<ReceiptImport> importing;

  List<ReceiptImport> get waiting => [
    for (final i in importing)
      if (i.waiting) i,
  ];
  List<ReceiptImport> get failed => [
    for (final i in importing)
      if (!i.waiting) i,
  ];
  bool get isEmpty => attached.isEmpty && importing.isEmpty;
}

/// A receipt taken off a payment: what Undo puts back.
@immutable
class RemovedReceipt {
  const RemovedReceipt({required this.txnId, required this.receipt, required this.at});
  final String txnId;
  final ReceiptRef receipt;
  final DateTime at;
}

/// A receipt's content could not be read (its file is missing or damaged).
class ReceiptUnreadable implements Exception {
  const ReceiptUnreadable();
  @override
  String toString() => 'ReceiptUnreadable';
}

/// A PDF open for the in-app viewer: its pages drawn on demand. [close]
/// when the viewer goes.
abstract interface class ReceiptPdf {
  int get pages;

  /// Page [index] (from 0) drawn [width] pixels wide, as PNG.
  Future<Uint8List> page(int index, int width);
  Future<void> close();
}

/// What the screens can do with receipts. It notifies when they may have
/// changed (a receipt was added by the job, the screens reload).
abstract interface class ReceiptActions implements Listenable {
  /// Payment [txnId]'s receipts (saved state only).
  Future<PaymentReceipts> receipts(String txnId);

  /// Only those picked for payment [txnId] and not yet added or failed
  /// (the job's saved records: cheap, the sheet looks often while one is
  /// being added).
  Future<List<ReceiptImport>> importing(String txnId);

  /// Picks a receipt from [source] for payment [txnId] and hands it to the
  /// `receipts` job. False when the pick was cancelled. Throws
  /// [ReceiptPickFailed] when there is no app for it.
  Future<bool> add(String txnId, ReceiptSource source);

  /// The receipt's content, decrypted in memory. Throws [ReceiptUnreadable].
  Future<Uint8List> bytes(ReceiptRef receipt);

  /// A PDF receipt for the viewer. Throws [ReceiptUnreadable].
  Future<ReceiptPdf> openPdf(ReceiptRef receipt);

  /// Takes [receipt] off payment [txnId] (kept a week, so [undoRemove]
  /// puts it back). Null when it was not on it.
  Future<RemovedReceipt?> remove(String txnId, ReceiptRef receipt);
  Future<bool> undoRemove(RemovedReceipt removed);

  /// Forgets a failed import.
  Future<void> dismiss(ReceiptImport import);

  /// The share sheet for [receipt], on the owner's tap only.
  Future<void> share(ReceiptRef receipt);

  /// Splitting a payment by its receipt's items (F2); null: not here.
  ItemSplits? get items;
}

/// No app to take a photo or pick a file with.
class ReceiptPickFailed implements Exception {
  const ReceiptPickFailed(this.source);
  final ReceiptSource source;
  @override
  String toString() => 'ReceiptPickFailed(${source.name})';
}

/// A JPEG's pixel size from its frame header (SOF0–SOF15, not DHT/JPG/DAC),
/// read without decoding; null when [bytes] are not a JPEG it can read.
/// Stored photos are always JPEG (Kotlin re-encodes them).
(int, int)? jpegSize(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xff || bytes[1] != 0xd8) return null;
  var i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] != 0xff) return null;
    final m = bytes[i + 1];
    if (m == 0xff) {
      i++;
      continue;
    }
    if (m == 0xd8 || m == 0x01 || (m >= 0xd0 && m <= 0xd7)) {
      i += 2;
      continue;
    }
    if (m == 0xd9 || m == 0xda) return null;
    final len = (bytes[i + 2] << 8) | bytes[i + 3];
    if (len < 2 || i + 2 + len > bytes.length) return null;
    final frame = m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc;
    if (frame) {
      if (len < 7) return null;
      final h = (bytes[i + 5] << 8) | bytes[i + 6];
      final w = (bytes[i + 7] << 8) | bytes[i + 8];
      return w > 0 && h > 0 ? (w, h) : null;
    }
    i += 2 + len;
  }
  return null;
}

/// The width to decode a [width] x [height] photo at, to fill a [boxWidth]
/// x [boxHeight] box (`BoxFit.cover`) at [pixelRatio] without being drawn
/// larger than decoded: its shorter side (relative to the box) decides.
/// Never more than the photo's own width. Unknown size: the box's longer
/// side, so a portrait or landscape photo is still sharp enough.
int coverDecodeWidth((int, int)? size, double boxWidth, double boxHeight, double pixelRatio) {
  final bw = boxWidth * pixelRatio;
  final bh = boxHeight * pixelRatio;
  if (size == null) return max(bw, bh).ceil();
  final (w, h) = size;
  final scale = max(bw / w, bh / h);
  return min(w, (w * scale).ceil());
}
