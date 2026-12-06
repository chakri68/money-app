/// Splitting a payment by its receipt's items (F2), as the screens and the
/// reading job share it: a receipt's reading, kept per receipt
/// (`receiptRead:<hash>`, device-only) so reopening never reads it again;
/// the job that reads it (the model lane on the phone: the local model
/// looking at the photo, or text recognition with the model or the line
/// parser, ADR-001/002/003); and the items as the owner last assigned them
/// (`itemSplit:<txn id>`, carried by backups), so a split by items can be
/// reopened. The money itself is always a plain split saved through
/// `SplitActions.saveSplit`, from a reading that balances
/// (`checkReceipt`/`splitByItems` in `packages/domain`): the model never
/// decides an amount.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:money_domain/money_domain.dart';

import 'kv.dart';
import 'receipts.dart';

/// The model's instructions for a receipt it sees (the photo, or a PDF's
/// pages; long receipts in overlapping parts).
const receiptVisionPrompt = '''
You read one shop receipt or bill from the images: they are parts of one receipt, top to bottom, and parts may overlap, so list each printed line once.
Answer with one JSON object only, no other text:
{"items":[{"name":"...","qty":"...","unit_price":"...","amount":"..."}],"subtotal":"...","tax_lines":[{"name":"...","amount":"..."}],"service_charge":"...","tip":"...","discount":"...","total":"...","currency":"..."}
Rules:
- Copy every amount exactly as printed, as a string ("1,180.00"). Use null for anything not printed.
- items: each thing bought, with the line amount printed for it; qty and unit_price only when printed.
- tax_lines: CGST, SGST, GST, VAT, cess, and other printed charges such as delivery, packing or round off.
- discount: the amount taken off, if printed.
- Never add, guess or work out a line or an amount. Leave out payment lines (cash, card, UPI, change, balance).''';

/// The message that goes with the receipt's images.
const receiptVisionMessage = 'Read this receipt.';

/// The model's instructions for a receipt's recognised text (no vision).
const receiptTextPrompt = '''
You read the text recognised on one shop receipt or bill (rows top to bottom; columns joined by spaces; some characters may be misread).
Answer with one JSON object only, no other text:
{"items":[{"name":"...","qty":"...","unit_price":"...","amount":"..."}],"subtotal":"...","tax_lines":[{"name":"...","amount":"..."}],"service_charge":"...","tip":"...","discount":"...","total":"...","currency":"..."}
Rules:
- Copy every amount exactly as written, as a string ("1,180.00"). Use null for anything not there.
- items: each thing bought, with its line amount; qty and unit_price only when written.
- tax_lines: CGST, SGST, GST, VAT, cess, and other charges such as delivery, packing or round off.
- discount: the amount taken off, if written.
- Never add, guess or work out a line or an amount. Leave out payment lines (cash, card, UPI, change, balance).''';

/// The longest text given to the model (Kotlin's `llmPropose` limit, less
/// room).
const receiptTextLimit = 3900;

/// How a receipt was read.
enum ReceiptReadVia {
  /// The local model looking at the receipt.
  vision('Read by AI from the photo'),

  /// Text recognition, then the local model.
  textModel('Read by AI from the receipt\'s text'),

  /// Text recognition, then line by line (no model).
  textLines('Read line by line from the receipt\'s text');

  const ReceiptReadVia(this.label);
  final String label;
}

enum ReceiptReadStatus { waiting, done, failed, stopped }

/// Why a receipt was not read.
enum ReceiptReadProblem {
  noText('No text could be found on the receipt. Enter the items yourself.'),
  unusable("The receipt couldn't be read into items. Enter them yourself."),
  unreadable("The receipt's file couldn't be read."),
  failed("Reading the receipt didn't work. Try again, or enter the items yourself.");

  const ReceiptReadProblem(this.message);
  final String message;
}

/// One receipt's reading: waiting for the job, done (with what was read
/// and how), failed (why), or stopped by the owner. Nothing here is logged.
@immutable
final class ReceiptRead {
  const ReceiptRead({
    required this.hash,
    required this.txnId,
    required this.status,
    required this.at,
    this.reading,
    this.via,
    this.problem,
  });

  factory ReceiptRead.waiting(String txnId, ReceiptRef receipt, DateTime at) =>
      ReceiptRead(hash: receipt.hash, txnId: txnId, status: ReceiptReadStatus.waiting, at: at);

  /// The receipt (its blob's hash).
  final String hash;

  /// The payment the read was asked for.
  final String txnId;
  final ReceiptReadStatus status;
  final DateTime at;
  final ReceiptReading? reading;
  final ReceiptReadVia? via;
  final ReceiptReadProblem? problem;

  ReceiptRead done(ReceiptReading reading, ReceiptReadVia via, DateTime at) =>
      ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.done, at: at, reading: reading, via: via);
  ReceiptRead failed(ReceiptReadProblem problem, DateTime at) =>
      ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.failed, at: at, problem: problem);
  ReceiptRead stopped(DateTime at) => ReceiptRead(hash: hash, txnId: txnId, status: ReceiptReadStatus.stopped, at: at);

  Map<String, Object?> toJson() => {
    'txn': txnId,
    'status': status.name,
    'at': at.millisecondsSinceEpoch,
    'reading': ?reading?.toJson(),
    'via': ?via?.name,
    'problem': ?problem?.name,
  };

  static ReceiptRead? fromJson(String hash, Object? j) {
    if (j is! Map) return null;
    final (txn, status, at) = (j['txn'], j['status'], j['at']);
    final s = status is String ? ReceiptReadStatus.values.asNameMap()[status] : null;
    if (txn is! String || s == null || at is! int) return null;
    ReceiptReading? reading;
    try {
      reading = ReceiptReading.fromJson(j['reading']);
    } on FormatException {
      return null;
    }
    if (s == ReceiptReadStatus.done && reading == null) return null;
    final via = j['via'];
    final problem = j['problem'];
    return ReceiptRead(
      hash: hash,
      txnId: txn,
      status: s,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      reading: reading,
      via: via is String ? ReceiptReadVia.values.asNameMap()[via] : null,
      problem: problem is String ? ReceiptReadProblem.values.asNameMap()[problem] ?? ReceiptReadProblem.failed : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReceiptRead &&
      other.hash == hash &&
      other.txnId == txnId &&
      other.status == status &&
      other.at == at &&
      other.reading == reading &&
      other.via == via &&
      other.problem == problem;
  @override
  int get hashCode => Object.hash(hash, txnId, status, at, reading, via, problem);
  @override
  String toString() => 'ReceiptRead(${status.name})';
}

/// Receipts' readings in the shared encrypted store, one per receipt
/// (`receiptRead:<hash>`). Device-only in a backup (a reading is the
/// model's, like `read:`); the owner's edited items travel in
/// [ItemSplitLog].
class ReceiptReadLog {
  ReceiptReadLog(this.store);
  final KeyValueStore store;

  static const prefix = 'receiptRead:';

  Future<String?> _raw(String hash) async => (await store.read('$prefix$hash'))['$prefix$hash'];

  Future<ReceiptRead?> of(String hash) async {
    final raw = await _raw(hash);
    if (raw == null) return null;
    try {
      return ReceiptRead.fromJson(hash, jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Readings waiting for the job, oldest first.
  Future<List<ReceiptRead>> waiting() async {
    final out = <ReceiptRead>[];
    for (final e in (await store.read(prefix)).entries) {
      try {
        final r = ReceiptRead.fromJson(e.key.substring(prefix.length), jsonDecode(e.value));
        if (r != null && r.status == ReceiptReadStatus.waiting) out.add(r);
      } on FormatException {
        // Not a reading.
      }
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }

  Future<void> save(ReceiptRead r) => store.write('$prefix${r.hash}', jsonEncode(r.toJson()));

  /// Saves [next] only while [r] is still what is saved (the owner stopping
  /// it, or asking again, wins). False when it was not.
  Future<bool> replace(ReceiptRead r, ReceiptRead next) async {
    final raw = await _raw(r.hash);
    if (raw == null) return false;
    try {
      if (ReceiptRead.fromJson(r.hash, jsonDecode(raw)) != r) return false;
    } on FormatException {
      return false;
    }
    return store.update('$prefix${r.hash}', raw, jsonEncode(next.toJson()));
  }
}

/// Reads one receipt (the job's body, pure over its steps): the model
/// looking at it ([look] answers `vision` with the model's raw answer), or
/// its recognised text structured by the model ([propose], when a model is
/// installed) or line by line. Every answer is read strictly
/// ([readReceiptAnswer]); an unusable vision answer falls back to the
/// text. Never logs a byte of the receipt.
Future<ReceiptRead> readReceiptWith(
  ReceiptRead waiting, {
  required Future<ReceiptLook> Function() look,
  required Future<ReceiptLook> Function() text,
  Future<String> Function(String system, String message)? propose,
  required DateTime Function() clock,
}) async {
  ReceiptLook seen;
  try {
    seen = await look();
  } on Object catch (e) {
    debugPrint('Receipt read: look failed: ${e.runtimeType}');
    return waiting.failed(ReceiptReadProblem.failed, clock());
  }
  if (seen case ReceiptLook(raw: final raw?)) {
    if (readReceiptAnswer(raw) case final r?) return waiting.done(r, ReceiptReadVia.vision, clock());
    // The model saw it but its answer is unusable: the text, once.
    try {
      seen = await text();
    } on Object catch (e) {
      debugPrint('Receipt read: text failed: ${e.runtimeType}');
      return waiting.failed(ReceiptReadProblem.unusable, clock());
    }
  }
  final recognised = seen.text?.trim() ?? '';
  if (recognised.isEmpty) return waiting.failed(ReceiptReadProblem.noText, clock());
  if (propose != null && seen.model) {
    try {
      final cut = recognised.length > receiptTextLimit ? recognised.substring(0, receiptTextLimit) : recognised;
      if (readReceiptAnswer(await propose(receiptTextPrompt, cut)) case final r?) {
        return waiting.done(r, ReceiptReadVia.textModel, clock());
      }
    } on Object catch (e) {
      debugPrint('Receipt read: model failed: ${e.runtimeType}');
    }
  }
  if (parseReceiptText(recognised) case final r?) return waiting.done(r, ReceiptReadVia.textLines, clock());
  return waiting.failed(ReceiptReadProblem.unusable, clock());
}

/// What Kotlin made of a receipt: the model's [raw] answer when it looked
/// at the images, else the recognised [text]; [model]: a model is
/// installed (to structure the text).
@immutable
final class ReceiptLook {
  const ReceiptLook({this.raw, this.text, this.model = false});
  final String? raw;
  final String? text;
  final bool model;
}

/// A person in an item split: the owner ([you]), a remembered person (by
/// id), or a new name.
@immutable
final class ItemPerson {
  const ItemPerson(this.name, {this.personId}) : isYou = false;
  const ItemPerson._you() : name = 'You', personId = null, isYou = true;
  static const you = ItemPerson._you();

  final String name;
  final int? personId;
  final bool isYou;

  /// The key items are assigned by.
  String get key => isYou ? 'you' : (personId != null ? 'p$personId' : 'n:${name.trim().toLowerCase()}');

  Map<String, Object?> toJson() => {'name': name, 'id': ?personId};
  static ItemPerson? fromJson(Object? j) {
    if (j is! Map || j['name'] is! String) return null;
    final id = j['id'];
    return ItemPerson(j['name'] as String, personId: id is int ? id : null);
  }

  @override
  bool operator ==(Object other) =>
      other is ItemPerson && other.name == name && other.personId == personId && other.isYou == isYou;
  @override
  int get hashCode => Object.hash(name, personId, isYou);
  @override
  String toString() => 'ItemPerson(${isYou ? 'you' : personId ?? '…'})';
}

/// The items as the owner last assigned them, for reopening a split by
/// items: the receipt, the payment's amount then, the reading as edited,
/// the people (not the owner) and each item's people by [ItemPerson.key].
@immutable
final class ItemSplitRecord {
  const ItemSplitRecord({
    required this.receiptHash,
    required this.paymentMinor,
    required this.reading,
    required this.people,
    required this.assigned,
    required this.at,
  });

  final String receiptHash;
  final int paymentMinor;
  final ReceiptReading reading;
  final List<ItemPerson> people;
  final List<Set<String>> assigned;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'receipt': receiptHash,
    'payment': paymentMinor,
    'reading': reading.toJson(),
    'people': [for (final p in people) p.toJson()],
    'assigned': [
      for (final a in assigned) [...a],
    ],
    'at': at.millisecondsSinceEpoch,
  };

  static ItemSplitRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final (receipt, payment, people, assigned, at) = (j['receipt'], j['payment'], j['people'], j['assigned'], j['at']);
    if (receipt is! String || payment is! int || people is! List || assigned is! List || at is! int) return null;
    final ReceiptReading? reading;
    try {
      reading = ReceiptReading.fromJson(j['reading']);
    } on FormatException {
      return null;
    }
    if (reading == null || assigned.length != reading.items.length) return null;
    final ps = [for (final p in people) ItemPerson.fromJson(p)];
    if (ps.contains(null)) return null;
    return ItemSplitRecord(
      receiptHash: receipt,
      paymentMinor: payment,
      reading: reading,
      people: [for (final p in ps) p!],
      assigned: [
        for (final a in assigned) {if (a is List) ...a.whereType<String>()},
      ],
      at: DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}

/// The items split per payment (`itemSplit:<txn id>`), in the shared
/// encrypted store and in backups (`BackupScope`): the owner's own work.
class ItemSplitLog {
  ItemSplitLog(this.store);
  final KeyValueStore store;
  static const prefix = 'itemSplit:';

  Future<ItemSplitRecord?> of(String txnId) async {
    final raw = (await store.read('$prefix$txnId'))['$prefix$txnId'];
    if (raw == null) return null;
    try {
      return ItemSplitRecord.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> save(String txnId, ItemSplitRecord r) => store.write('$prefix$txnId', jsonEncode(r.toJson()));
  Future<void> remove(String txnId) => store.delete('$prefix$txnId');
}

/// The reading job, as the screens start and stop it (device: the model
/// lane's `receipt` job; preview and tests: fakes).
abstract interface class ReceiptReadJob {
  /// Starts reading the waiting receipts in the background; false when the
  /// model lane is busy (reading messages).
  Future<bool> start();
  Future<bool> running();
  Future<void> cancel();
}

/// How asking for a reading went.
enum ReadStart {
  /// The job reads it now.
  started,

  /// The model is busy reading messages: the receipt waits and is read when
  /// that ends.
  busy,

  /// No job here (no capture): enter the items by hand.
  unavailable,
}

/// Splitting by items, for the screens: readings (saved state only), asking
/// for one (saved, then the job), stopping it, and the saved assignment.
/// Notifies when a reading may have changed (the job ended).
class ItemSplits extends ChangeNotifier {
  ItemSplits({required KeyValueStore store, this.job, DateTime Function()? clock})
    : readings = ReceiptReadLog(store),
      saved = ItemSplitLog(store),
      clock = clock ?? DateTime.now;

  final ReceiptReadLog readings;
  final ItemSplitLog saved;
  final ReceiptReadJob? job;
  final DateTime Function() clock;

  Future<ReceiptRead?> reading(String hash) => readings.of(hash);

  /// Asks for [receipt] of [txnId] to be read: saved as waiting, then the
  /// job. A done reading is kept unless [again].
  Future<ReadStart> read(String txnId, ReceiptRef receipt, {bool again = false}) async {
    final j = job;
    if (j == null) return ReadStart.unavailable;
    final had = await readings.of(receipt.hash);
    if (had != null && had.status == ReceiptReadStatus.done && !again) return ReadStart.started;
    await readings.save(ReceiptRead.waiting(txnId, receipt, clock()));
    notifyListeners();
    return _start(j);
  }

  /// A reading left waiting (the job was busy, or cut): the job again,
  /// unless it runs. Called when the sheet opens and when a model job ends.
  Future<ReadStart?> resume() async {
    final j = job;
    if (j == null || (await readings.waiting()).isEmpty) return null;
    try {
      if (await j.running()) return ReadStart.started;
    } on Object catch (e) {
      debugPrint('Receipt read: job state not read: ${e.runtimeType}');
    }
    return _start(j);
  }

  Future<ReadStart> _start(ReceiptReadJob j) async {
    try {
      return await j.start() ? ReadStart.started : ReadStart.busy;
    } on Object catch (e) {
      debugPrint('Receipt read: job not started: ${e.runtimeType}');
      return ReadStart.unavailable;
    }
  }

  /// The owner stopped reading [hash]: saved as stopped, the job stopped.
  Future<void> stop(String hash) async {
    final r = await readings.of(hash);
    if (r != null && r.status == ReceiptReadStatus.waiting) await readings.replace(r, r.stopped(clock()));
    try {
      await job?.cancel();
    } on Object catch (e) {
      debugPrint('Receipt read: job not stopped: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// The reading job ended (finished, stopped from its notification, or
  /// its engine failed): what is still waiting and not running is stopped,
  /// so the sheet leaves "Reading…".
  Future<void> jobEnded() async {
    try {
      if (!await (job?.running() ?? Future.value(false))) {
        for (final r in await readings.waiting()) {
          await readings.replace(r, r.stopped(clock()));
        }
      }
    } on Object catch (e) {
      debugPrint('Receipt read: job end not saved: ${e.runtimeType}');
    }
    notifyListeners();
  }

  Future<ItemSplitRecord?> assignment(String txnId) => saved.of(txnId);
  Future<void> keep(String txnId, ItemSplitRecord r) async {
    await saved.save(txnId, r);
    notifyListeners();
  }

  /// Something changed outside (a job, the app came back).
  void changed() => notifyListeners();
}
