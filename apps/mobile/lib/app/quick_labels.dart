/// Quick labels (T20, owner's request): rides, tips and small shops are
/// often paid to a driver's or owner's *personal* UPI id, so the payment
/// shows a person's name (or "UPI ••1234") and ask once (T7) never asks
/// about it. One tap on the payment's notification, or on its sheet, says
/// what it was: "Rapido" (Transport). Since T21 (owner, 2026-12-06) also
/// any spend, from any source, still "Other" after the model and payee
/// memory ([leftAsOther]); the notification's last button, "Other…", opens
/// the payment's category picker. A thin layer over the foundations
/// (ADR-005):
///
/// - which payments: [labelOffered] (pure, beside `askCandidates`), over
///   the payments the screens list, payee memory's choices (F2) and the
///   people the owner knows (F7);
/// - the labels: Prefs (F5, `Prefs.quickLabels`), ordered by use
///   ([orderLabels], counted from the labelled payments);
/// - the notification: `NudgeCenter` (F3, kind `quickLabel`), its buttons
///   through nudge actions ([QuickLabelAnswers], the `nudgeAction` job), its
///   tap a route (F4, `TxnRoute`); decided by jobs only (ADR-002): the
///   insights job asks once a payment's reading settled ([QuickLabelAsk]);
/// - the label itself: **this payment only** ([applyLabel]): its name in
///   a small record ([PaymentLabels], `label:<txn id>`, the shared encrypted
///   store, carried by backups) and its category through the existing
///   per-payment category choice (`txn:<id>`). With the label's "Remember
///   this UPI ID", payee memory also keeps the name and category for the
///   UPI id paid (every later payment to it shows the label). A labelled
///   payment is titled and keyed by the label (`Txn.labelledAs`), so
///   insights, budgets and Ask ("Rapido last month") see "Rapido".
library;

import 'dart:convert';

import 'package:money_domain/money_domain.dart' show PersonHandles, normaliseVpa, personForVpa, vpasIn;
import 'package:money_ingestion/money_ingestion.dart' show PayRail;

import 'kv.dart';
import 'nudges/nudge.dart';
import 'nudges/nudge_actions.dart';
import 'nudges/nudge_center.dart';
import 'payee.dart';
import 'payee_memory.dart';
import 'prefs.dart';
import 'routes.dart';
import 'snapshot.dart';
import 'unusual_charges.dart' show amountText, unusualSettleWait;

/// Only payments captured live (an SMS queued at most this long ago) and
/// made at most this long ago are asked about: never a history import, a
/// backfill or an old message read late; a question about yesterday's ride
/// is mostly noise (the sheet still offers labels).
const quickLabelWindow = Duration(hours: 3);

/// Labels are ordered by how often they were used over this long.
const quickLabelUseWindow = Duration(days: 30);

/// The notification shows this many labels: Android's buttons, less the
/// last one, "Other…" (T21).
const quickLabelButtons = NudgeAction.maxActions - 1;

/// The notification's last button: opens the payment's category picker
/// (`TxnRoute` at `TxnSection.category`), never reaches a handler.
const quickLabelOtherAction = 'other';

final _upiWord = RegExp(r'\bupi\b', caseSensitive: false);
final _upiRef = RegExp(r'^\d{12}$');

/// A payment reference that is a UPI one: the 12-digit retrieval reference
/// number banks print as "Ref 123456789012" (spaces aside).
bool isUpiReference(String? reference) => _upiRef.hasMatch(reference?.replaceAll(' ', '') ?? '');

/// Whether a payment was paid by UPI, as its message's wording ([rail],
/// `railIn`) and reading say: the message says UPI or names a UPI id; or it
/// names a bank account and no other rail (no ATM, card, POS, IMPS, NEFT or
/// RTGS), has a payee's name ([counterparty]) and a 12-digit [reference]
/// ("Sent Rs… From … A/C … To NAME … Ref <12 digits>"). A 12-digit
/// reference alone is not enough: ATMs, cards and IMPS print them too.
bool upiByReading({PayRail? rail, String? reference, String? counterparty}) =>
    rail == PayRail.upi ||
    (rail == PayRail.account && isUpiReference(reference) && (counterparty?.trim().isNotEmpty ?? false));

/// [t] was paid by UPI, as its reading says: its message (`Txn.upi`, from
/// the loader: [upiByReading]), a UPI id in its counterparty, the word "UPI" (a bank's
/// narration), or the masked "UPI ••1234" name.
bool isUpiPayment(Txn t) {
  final raw = t.payee ?? '';
  return t.upi || vpasIn(raw).isNotEmpty || _upiWord.hasMatch(raw) || isMaskedPayee(t.title);
}

/// The UPI id [t] was paid to (the first its counterparty names), as payee
/// memory keys "Remember this UPI ID": by the UPI id itself (`upi:<id>`),
/// never by the name shown (two drivers may share a name, and phone-number
/// ids mask alike); null when it names none.
PayeeRef? upiPayeeOf(Txn t) => upiPayeeFor(t.payee, credit: t.credit);

/// [upiPayeeOf] for a [counterparty] as the message wrote it.
PayeeRef? upiPayeeFor(String? counterparty, {required bool credit}) {
  final vpa = vpasIn(counterparty ?? '').firstOrNull;
  return vpa == null ? null : PayeeRef.named('upi:$vpa', credit: credit);
}

/// Whether a payee named [name] (a message's "To RAMESH K") is someone the
/// owner knows, by one of their [names]: the same name (case and spaces
/// aside), or a one-word name that is their first name.
bool namesKnownPerson(String? name, Iterable<String> names) {
  String norm(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  final n = norm(name ?? '');
  if (n.isEmpty) return false;
  for (final p in names) {
    final k = norm(p);
    if (k.isEmpty) continue;
    if (k == n || (!n.contains(' ') && k.split(' ').first == n)) return true;
  }
  return false;
}

/// Whether [t] is a payment a quick label is for: a UPI payment the owner
/// made (money out, not a transfer such as a card bill, not an investment,
/// not a mandate: AutoPay is a business's subscription), read from a
/// message (never entered by hand: the owner typed its payee), not labelled
/// yet and with no category chosen for it, to a counterparty that is **not
/// a business** (`looksLikeBusiness`: the model gave no merchant name, and
/// its shape says nothing of a shop; a plain person's name counts as
/// none), whose payee has no stored category in payee memory ([stored]:
/// the derived payee's choices), who is not the owner ([ownUpiId]) and not
/// someone the owner knows ([people]: by a UPI id of theirs, or one named
/// after their phone number, F7; with no UPI id, by name: [names]).
/// Credits never.
bool quickLabelable(
  Txn t,
  PayeeChoices? stored,
  Iterable<PersonHandles> people, {
  Iterable<String> names = const [],
  String? ownUpiId,
}) {
  if (t.id == null || t.credit || t.transfer || t.mandate || t.entry != null || t.label != null) return false;
  // Added by a statement only: no quick-label nudge (owner answer 4, D12).
  // A cash withdrawal is Cash already (owner 2026-12-07).
  if (t.statementOnly || t.cash) return false;
  if (t.categoryChosen || t.category == Category.investments || !isUpiPayment(t)) return false;
  if (looksLikeBusiness(t.payee, merchant: t.merchant)) return false;
  if (stored?.category != null) return false;
  return !_toOwnOrKnown(t, people, names, ownUpiId);
}

/// Whether [t] was paid to the owner's own UPI id ([ownUpiId]: a self
/// transfer) or to someone they know ([people] by UPI id, F7; with no UPI
/// id, by name: [names]).
bool _toOwnOrKnown(Txn t, Iterable<PersonHandles> people, Iterable<String> names, String? ownUpiId) {
  final vpas = vpasIn(t.payee ?? '');
  final own = ownUpiId == null ? null : normaliseVpa(ownUpiId);
  if (own != null && vpas.contains(own)) return true;
  final all = people.toList();
  if (vpas.isEmpty) return namesKnownPerson(t.title, names) || namesKnownPerson(t.payee, names);
  return vpas.any((v) => personForVpa(v, all) != null);
}

/// Whether [t] is a spend left as "Other" (T21, owner's decision
/// 2026-12-06): from any source (card, UPI, wallet, account), money out,
/// not a transfer (an own card's bill, `paysCard`), read from a message
/// (never by hand) by a **validated** reading (`Txn.verified`: a confirmed
/// format or a model reading that passed the checks; never the basic
/// parser's provisional one, ADR-003), not labelled yet, with no category
/// chosen (for it, or its payee in payee memory) and Other as the category
/// after the model and the keyword table; not paid to the owner's own UPI
/// id nor to someone they know (as [quickLabelable]). Credits never.
bool leftAsOther(Txn t, Iterable<PersonHandles> people, {Iterable<String> names = const [], String? ownUpiId}) {
  if (t.id == null || t.credit || t.transfer || t.paysCard != null || t.entry != null || t.label != null) {
    return false;
  }
  if (t.statementOnly || t.cash) return false;
  if (t.categoryChosen || t.category != Category.other) return false;
  if (!t.verified || t.source == TxnSource.parser || t.source == TxnSource.manual) return false;
  return !_toOwnOrKnown(t, people, names, ownUpiId);
}

/// Whether [t] is offered quick labels (its sheet, and once settled and
/// live its notification): a person-like UPI payment ([quickLabelable],
/// T20) or a spend left as Other ([leftAsOther], T21). One rule, so a
/// payment that is both gets one notification.
bool labelOffered(
  Txn t,
  PayeeChoices? stored,
  Iterable<PersonHandles> people, {
  Iterable<String> names = const [],
  String? ownUpiId,
}) =>
    quickLabelable(t, stored, people, names: names, ownUpiId: ownUpiId) ||
    leftAsOther(t, people, names: names, ownUpiId: ownUpiId);

/// Whether [t]'s reading may still change its payee's name: a model is
/// installed ([modelInstalled]) and has not read it yet (`Txn.modelRead`;
/// a confirmed format never gives a merchant name), within
/// `unusualSettleWait` (T17's hour) of the payment.
bool quickLabelSettling(Txn t, DateTime now, {required bool modelInstalled}) =>
    modelInstalled && !t.modelRead && now.difference(t.at) < unusualSettleWait;

/// [labels] most used first: how many listed payments ([txns]) made in the
/// [quickLabelUseWindow] before [now] carry each (case aside); ties keep
/// the owner's order.
List<QuickLabel> orderLabels(List<QuickLabel> labels, Iterable<Txn> txns, {required DateTime now}) {
  final uses = <String, int>{};
  for (final t in txns) {
    final l = t.label;
    if (l == null || now.difference(t.at) > quickLabelUseWindow || t.at.isAfter(now)) continue;
    final k = l.name.toLowerCase();
    uses[k] = (uses[k] ?? 0) + 1;
  }
  final indexed = [...labels.indexed];
  indexed.sort((a, b) {
    final c = (uses[b.$2.key] ?? 0).compareTo(uses[a.$2.key] ?? 0);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final (_, l) in indexed) l];
}

/// [txns] with the quick labels each one's sheet offers
/// (`Txn.labelOptions`, most used first) when [labelOffered] by
/// [stored] (payee memory's choices, by each payment's derived payee),
/// [people] and their [names], and the owner's [ownUpiId]; the others
/// offer none.
List<Txn> withLabelOptions(
  List<Txn> txns,
  List<QuickLabel> labels, {
  required Map<PayeeRef, PayeeChoices> stored,
  required Iterable<PersonHandles> people,
  Iterable<String> names = const [],
  String? ownUpiId,
  required DateTime now,
}) {
  if (labels.isEmpty) return txns;
  final ordered = orderLabels(labels, txns, now: now);
  final all = people.toList();
  final allNames = names.toList();
  return [
    for (final t in txns)
      labelOffered(t, t.payeeRef == null ? null : stored[t.payeeRef], all, names: allNames, ownUpiId: ownUpiId)
          ? t.copyWith(labelOptions: ordered)
          : t,
  ];
}

/// The payments to ask about now, newest first: offered labels
/// (`Txn.labelOptions`), made within [quickLabelWindow] of [now] (a little
/// ahead is a clock skew), and settled ([quickLabelSettling]): the model
/// has read it, or no model is installed, or an hour passed (the model may
/// still name a business). Whether each was captured live is the job's
/// check ([QuickLabelAsk]).
List<Txn> quickLabelCandidates(List<Txn> txns, {required DateTime now, required bool modelInstalled}) {
  final out = [
    for (final t in txns)
      if (t.labelOptions.isNotEmpty &&
          now.difference(t.at) < quickLabelWindow &&
          now.difference(t.at) > const Duration(minutes: -10) &&
          !quickLabelSettling(t, now, modelInstalled: modelInstalled))
        t,
  ];
  out.sort((a, b) => a.at != b.at ? b.at.compareTo(a.at) : a.id!.compareTo(b.id!));
  return out;
}

// --- The record of a labelled payment ------------------------------------

/// What labelling one payment did, as stored (`label:<txn id>`; the value
/// is encrypted, the key holds only the id): the label's [name] and
/// [category], when, the payment it was for ([paidAt], [amountMinor]: a txn
/// id reused after restoring an older backup is another payment), and what
/// it changed, so Undo puts it back: the payment's own category before
/// ([categoryBefore]) and, when the label was remembered for the UPI id,
/// that payee and its stored name and category before.
final class PaymentLabel {
  const PaymentLabel({
    required this.txnId,
    required this.name,
    required this.category,
    required this.at,
    required this.paidAt,
    required this.amountMinor,
    this.categoryBefore,
    this.remembered,
    this.payeeNameBefore,
    this.payeeCategoryBefore,
    this.nameOnly = false,
  });

  final String txnId;
  final String name;
  final Category category;
  final DateTime at;
  final DateTime paidAt;
  final int amountMinor;
  final Category? categoryBefore;

  /// The payee (its UPI id's) the label was remembered for, if it was.
  final PayeeRef? remembered;
  final String? payeeNameBefore;
  final Category? payeeCategoryBefore;

  /// A name the owner gave this payment alone ("Name" on its sheet, a
  /// payment with no payee to name): its category was never touched.
  final bool nameOnly;

  /// The record is about the payment listed with [amountMinor] at [paidAt].
  bool matches({required int amountMinor, required DateTime paidAt}) =>
      amountMinor == this.amountMinor && paidAt.millisecondsSinceEpoch == this.paidAt.millisecondsSinceEpoch;

  Map<String, Object?> toJson() => {
    'name': name,
    'cat': category.name,
    'at': at.millisecondsSinceEpoch,
    'paid': paidAt.millisecondsSinceEpoch,
    'amount': amountMinor,
    'before': ?categoryBefore?.name,
    if (nameOnly) 'only': 'name',
    if (remembered case final p?)
      'remember': {'payee': p.key, 'raw': ?p.raw, 'name': ?payeeNameBefore, 'cat': ?payeeCategoryBefore?.name},
  };

  /// Null when [j] is not a record this build reads.
  static PaymentLabel? fromJson(String txnId, Object? j) {
    if (j case {
      'name': final String name,
      'cat': final String cat,
      'at': final int at,
      'paid': final int paid,
      'amount': final int amount,
    }) {
      final m = j as Map;
      final nameOnly = m['only'] == 'name';
      // A name given to one payment keeps it whatever its category: a
      // category deleted since (or not known yet) never loses the name.
      final category = Category.byName(cat) ?? (nameOnly ? Category.other : null);
      if (category == null || name.trim().isEmpty) return null;
      final r = m['remember'];
      final payee = r is Map && r['payee'] is String
          ? PayeeRef.named(r['payee'] as String, credit: false, raw: r['raw'] is String ? r['raw'] as String : null)
          : null;
      return PaymentLabel(
        txnId: txnId,
        name: name,
        category: category,
        at: DateTime.fromMillisecondsSinceEpoch(at),
        paidAt: DateTime.fromMillisecondsSinceEpoch(paid),
        amountMinor: amount,
        categoryBefore: Category.byName(j['before']),
        remembered: payee,
        payeeNameBefore: payee != null && r['name'] is String ? r['name'] as String : null,
        payeeCategoryBefore: payee == null ? null : Category.byName(r['cat']),
        nameOnly: nameOnly,
      );
    }
    return null;
  }

  @override
  String toString() => 'PaymentLabel($txnId)';
}

/// The labelled payments, one record each (`label:<txn id>`), in the shared
/// encrypted store: written by the app (the sheet) and the `nudgeAction`
/// job (a button), read by the screens' loader and the jobs' snapshots. A
/// choice the owner made: never pruned; carried by a backup (`BackupScope`).
class PaymentLabels {
  const PaymentLabels(this._store);
  final KeyValueStore _store;

  static const prefix = 'label:';

  Future<Map<String, PaymentLabel>> all() async => {
    for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries)
      key.substring(prefix.length): ?_decode(key.substring(prefix.length), value),
  };

  Future<PaymentLabel?> of(String txnId) async {
    final key = '$prefix$txnId';
    final v = (await _store.read(key))[key];
    return v == null ? null : _decode(txnId, v);
  }

  Future<void> save(PaymentLabel r) => _store.write('$prefix${r.txnId}', jsonEncode(r.toJson()));

  Future<void> delete(String txnId) => _store.delete('$prefix$txnId');

  static PaymentLabel? _decode(String txnId, String value) {
    try {
      return PaymentLabel.fromJson(txnId, jsonDecode(value));
    } on FormatException {
      return null;
    }
  }
}

/// The label a payment shows (the loader's rule, ledger and preview): its
/// own [record] when it is about this payment ([amountMinor], [paidAt]),
/// else the name payee memory keeps for the UPI id it was paid to ([payee]:
/// `upiPayeeOf`, its choices [stored]; "Remember this UPI ID"); null for
/// one entered by hand ([byHand]: the owner typed its payee) or with
/// neither.
TxnLabel? labelFor({
  PaymentLabel? record,
  required int amountMinor,
  required DateTime paidAt,
  PayeeRef? payee,
  PayeeChoices? stored,
  bool byHand = false,
}) {
  if (byHand) return null;
  if (record != null && record.matches(amountMinor: amountMinor, paidAt: paidAt)) {
    return TxnLabel(record.name, payee: payee, nameOnly: record.nameOnly);
  }
  final name = stored?.displayName?.trim();
  if (payee == null || name == null || name.isEmpty) return null;
  return TxnLabel(name, payee: payee, remembered: true);
}

// --- Labelling and Undo (shared by the ledger and the preview) -----------

/// The writes labelling needs, each one small saved-state write: a
/// source's own (the ledger's, the preview's memory), so [applyLabel]
/// and [removeLabel] hold the rule once.
abstract interface class LabelWrites {
  /// The category chosen for payment [txnId] alone (`txn:<id>`), if any.
  Future<Category?> paymentCategory(String txnId);
  Future<void> setPaymentCategory(String txnId, Category? category);

  /// Payee memory's stored choices for [payee] (found as the loader finds
  /// them), if any.
  Future<PayeeChoices?> payeeChoices(PayeeRef payee);
  Future<void> setPayeeName(PayeeRef payee, String? name);
  Future<void> setPayeeCategory(PayeeRef payee, Category? category);
}

/// Labels payment [txn] [label] (idempotent: labelling it again keeps what
/// the first label changed, so Undo still goes back to before it): saves
/// its record first, then its category (the per-payment choice) and, with
/// `QuickLabel.remember`, the name and category for its UPI id's payee
/// (payee memory). Returns the record. Throws [ArgumentError] for a payment
/// without an id or payee.
Future<PaymentLabel> applyLabel(
  LabelWrites writes,
  PaymentLabels log,
  Txn txn,
  QuickLabel label, {
  required DateTime now,
}) async {
  final id = txn.id ?? (throw ArgumentError.value(txn, 'txn', 'no id'));
  // Remember keys the UPI id paid (none named: this payment only).
  final payee = upiPayeeOf(txn);
  final had = await log.of(id);
  final mine = had != null && had.matches(amountMinor: txn.amountMinor, paidAt: txn.at) ? had : null;
  final categoryBefore = mine != null ? mine.categoryBefore : await writes.paymentCategory(id);
  PayeeRef? remembered;
  String? nameBefore;
  Category? payeeCategoryBefore;
  if (mine?.remembered case final p?) {
    (remembered, nameBefore, payeeCategoryBefore) = (p, mine!.payeeNameBefore, mine.payeeCategoryBefore);
  } else if (label.remember && payee != null) {
    final before = await writes.payeeChoices(payee);
    (remembered, nameBefore, payeeCategoryBefore) = (payee, before?.displayName, before?.category);
  }
  final record = PaymentLabel(
    txnId: id,
    name: label.name,
    category: label.category,
    at: now,
    paidAt: txn.at,
    amountMinor: txn.amountMinor,
    categoryBefore: categoryBefore,
    remembered: remembered,
    payeeNameBefore: nameBefore,
    payeeCategoryBefore: payeeCategoryBefore,
  );
  await log.save(record);
  await writes.setPaymentCategory(id, label.category);
  if (label.remember && remembered != null) {
    await writes.setPayeeName(remembered, label.name);
    await writes.setPayeeCategory(remembered, label.category);
  }
  return record;
}

/// Names each payment its name, that payment alone ("Name" on its sheet,
/// or "From now on" keeping earlier payments' names): its own label's name
/// changes (its category and what it remembered stay); else a name-only
/// record, its payee and category untouched. A null name takes back a
/// name-only record (a quick label stays). Completes with the Undo: each
/// record as it was.
Future<Future<void> Function()> applyNames(
  PaymentLabels log,
  List<(Txn, String?)> names, {
  required DateTime now,
}) async {
  final before = <String, PaymentLabel?>{};
  for (final (txn, name) in names) {
    final id = txn.id ?? (throw ArgumentError.value(txn, 'txn', 'no id'));
    final had = await log.of(id);
    final mine = had != null && had.matches(amountMinor: txn.amountMinor, paidAt: txn.at) ? had : null;
    final clean = name?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean == null || clean.isEmpty) {
      if (mine == null || !mine.nameOnly) continue;
      before.putIfAbsent(id, () => mine);
      await log.delete(id);
      continue;
    }
    before.putIfAbsent(id, () => mine);
    await log.save(
      PaymentLabel(
        txnId: id,
        name: clean,
        category: mine?.category ?? txn.category,
        at: now,
        paidAt: txn.at,
        amountMinor: txn.amountMinor,
        categoryBefore: mine?.categoryBefore,
        remembered: mine?.remembered,
        payeeNameBefore: mine?.payeeNameBefore,
        payeeCategoryBefore: mine?.payeeCategoryBefore,
        nameOnly: mine?.nameOnly ?? true,
      ),
    );
  }
  return () async {
    for (final MapEntry(:key, :value) in before.entries) {
      if (value == null) {
        await log.delete(key);
      } else {
        await log.save(value);
      }
    }
  };
}

/// Undo of a label on [txn], back to how it was: its own label's record
/// puts back the payment's category and, if it was remembered, the payee's
/// stored name and category, then goes; a label remembered for its UPI id
/// (no record) is forgotten for that payee. Idempotent.
///
/// Known edges, rare and left so: Forget clears the UPI id's category with
/// its name, even one changed since it was remembered; and Undo of an
/// older label that remembered puts back the UPI id's name and category
/// from before *that* label, over a newer label remembered for it since.
Future<void> removeLabel(LabelWrites writes, PaymentLabels log, Txn txn) async {
  final id = txn.id;
  if (id == null) return;
  final record = await log.of(id);
  if (record != null && record.matches(amountMinor: txn.amountMinor, paidAt: txn.at)) {
    // A name alone: its category was never the label's.
    if (record.nameOnly) return log.delete(id);
    await writes.setPaymentCategory(id, record.categoryBefore);
    if (record.remembered case final p?) {
      await writes.setPayeeName(p, record.payeeNameBefore);
      await writes.setPayeeCategory(p, record.payeeCategoryBefore);
    }
    await log.delete(id);
    return;
  }
  if (txn.label case TxnLabel(remembered: true, :final payee?)) {
    await writes.setPayeeName(payee, null);
    await writes.setPayeeCategory(payee, null);
  }
}

// --- The notification -----------------------------------------------------

/// A quick label nudge's tag (one per payment) and its payment.
const quickLabelTagPrefix = 'label:';
String quickLabelTagOf(String txnId) => '$quickLabelTagPrefix$txnId';
String? txnOfQuickLabelTag(String tag) =>
    tag.startsWith(quickLabelTagPrefix) ? tag.substring(quickLabelTagPrefix.length) : null;

/// A label button's action id: `ql:` and a hash of its name (case aside),
/// so a button still names its label after the list is reordered.
String quickLabelAction(QuickLabel l) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(l.key)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return 'ql:${h.toRadixString(16).padLeft(8, '0')}';
}

/// The label of [labels] a button's [actionId] names, or null (deleted or
/// renamed since).
QuickLabel? labelOfAction(String actionId, List<QuickLabel> labels) =>
    labels.where((l) => quickLabelAction(l) == actionId).firstOrNull;

/// "₹120 to Ramesh K" (a payee that is not a business, on any rail) or
/// "₹460 at Acme: what was it?" (a business's spend left as Other; "₹460
/// paid" with no payee's name):
/// the payment in the title (the lock screen shows the kind's line
/// instead), a tap opening its sheet (all labels there), a button for each
/// of the first [quickLabelButtons] of its labels (most used first), and
/// "Other…" last, opening its category picker (T21).
Nudge quickLabelNudge(Txn t, {required DateTime now}) {
  final id = t.id!;
  final amount = amountText(t.amountMinor);
  // A person's name (UPI, IMPS, NEFT…) is paid "to", never "at" (review M2).
  final toPerson = t.named && !looksLikeBusiness(t.payee, merchant: t.merchant);
  final title = toPerson
      ? '$amount to ${t.title}'
      : t.named
      ? '$amount at ${t.title}: what was it?'
      : '$amount paid: what was it?';
  return Nudge(
    kind: NudgeKind.quickLabel,
    title: title,
    body: toPerson
        ? 'What was it? Tap a label, or Other… for any category.'
        : 'Tap a label, or Other… for any category.',
    dedupeKey: '${quickLabelTagOf(id)}:${t.at.millisecondsSinceEpoch}',
    tag: quickLabelTagOf(id),
    route: TxnRoute(id),
    createdAt: now,
    actions: [
      for (final l in t.labelOptions.take(quickLabelButtons)) NudgeAction(quickLabelAction(l), l.name),
      NudgeAction(quickLabelOtherAction, 'Other…', route: TxnRoute(id, section: TxnSection.category)),
    ],
  );
}

/// The new-payment notification's tag for capture queue event [eventId]
/// (`process_queue.dart` posts it so): a quick label takes its place.
String newPaymentTag(int eventId) => 'sms:$eventId';

/// Asks about the payments to label: the insights job's step (and the
/// `unusual` follow-up job's, which runs when a held reading's hour is up).
/// Each candidate ([quickLabelCandidates]) captured live ([liveEvents]: its
/// SMS events queued within [quickLabelWindow]; none: not live) gets one
/// nudge (deduped per payment, so a later run never repeats it), which
/// replaces that payment's new-payment notification(s): one per payment.
/// Only while one of them is still on screen (when the platform can tell
/// and new-payment notifications are on): never for a payment the owner
/// swiped away, nor one a summary of several announced (no storm of
/// questions; their sheets still offer labels). A question asked before
/// that no longer applies (the model named a business, a person was added
/// with that UPI id) is taken back.
class QuickLabelAsk {
  QuickLabelAsk({required this.center, required this.liveEvents, this.skip});
  final NudgeCenter center;

  /// Payments another question has (T21: ask once's about a new business
  /// in Other), so one payment never gets two; null: none.
  final bool Function(Txn t)? skip;

  /// The capture queue events (ids) of payment [txnId] that came live
  /// within [quickLabelWindow]; empty when none did.
  final Future<List<int>> Function(String txnId) liveEvents;

  static const kind = NudgeKind.quickLabel;

  /// How many were shown.
  Future<int> run(List<Txn> txns, {required DateTime now, required bool modelInstalled}) async {
    await _takeBack(txns, now);
    if (!await center.prefs.read(Prefs.nudgeOn(kind))) return 0;
    // Which new-payment notifications are on screen (null: unknown, or the
    // owner turned them off, so there is none to replace).
    final onScreen = await center.prefs.read(Prefs.nudgeOn(NudgeKind.newPayment)) ? await center.activeIds() : null;
    var shown = 0;
    for (final t in quickLabelCandidates(txns, now: now, modelInstalled: modelInstalled)) {
      if (skip?.call(t) ?? false) continue;
      final events = await liveEvents(t.id!);
      if (events.isEmpty) continue;
      if (onScreen != null &&
          !events.any((e) => onScreen.contains(NudgeCenter.notificationId(NudgeKind.newPayment, newPaymentTag(e))))) {
        continue;
      }
      final outcome = await center.post(quickLabelNudge(t, now: now));
      if (outcome != NudgeOutcome.shown) continue;
      shown++;
      for (final e in events) {
        try {
          await center.cancel(NudgeKind.newPayment, newPaymentTag(e));
        } on Object {
          // The new-payment notification stays: two for one payment, rare.
        }
      }
    }
    return shown;
  }

  /// Cancels the questions asked (by the log's dedupe keys) about payments
  /// listed in [txns] that are no longer offered labels, or that another
  /// question has now ([skip]), and not labelled (labelling cancels its
  /// own). Never throws.
  Future<void> _takeBack(List<Txn> txns, DateTime now) async {
    try {
      final asked = {
        for (final k in await center.sentKeys(kind))
          if (txnOfQuickLabelTag(k) case final rest? when rest.contains(':')) rest.substring(0, rest.lastIndexOf(':')),
      };
      if (asked.isEmpty) return;
      for (final t in txns) {
        final id = t.id;
        if (id == null || !asked.contains(id) || t.label != null) continue;
        // Still offered, and no other question has it (T21 review I1: ask
        // once took the payment over after its quick label was asked).
        if (t.labelOptions.isNotEmpty && !(skip?.call(t) ?? false)) continue;
        if (now.difference(t.at) > quickLabelWindow) continue;
        await center.cancel(kind, quickLabelTagOf(id));
      }
    } on Object {
      // A stale question stays; its button labels a payment as asked.
    }
  }
}

/// The owner labelled payment [txnId] in the app (or took the label back):
/// its question goes, and so do button taps on it not yet applied ([taps]:
/// the app's own answer is newer). Never throws.
Future<void> quickLabelAnswered(NudgeCenter center, String txnId, {NudgeActionInbox? taps}) async {
  try {
    await taps?.dropFor(NudgeKind.quickLabel, quickLabelTagOf(txnId));
  } on Object {
    // The handler's own check (a label given after the tap wins) remains.
  }
  try {
    await center.cancel(NudgeKind.quickLabel, quickLabelTagOf(txnId));
  } on Object {
    // Nothing shown, or no notifications in this build.
  }
}

/// A label button tapped ([NudgeActionHandler] for `quickLabel`, the
/// `nudgeAction` job): the label for that payment, through the source's
/// [label] (the same path as the sheet's chips). Idempotent. A tap whose
/// payment or label is gone (deleted, renamed since) is ignored; so is one
/// on a payment labelled after the tap and before this run ([startedAt]:
/// in the app, or a newer tap applied by an earlier run), while within one
/// run the later of two taps wins.
final class QuickLabelAnswers implements NudgeActionHandler {
  const QuickLabelAnswers({
    required this.labels,
    required this.txnOf,
    required this.recordOf,
    required this.label,
    required this.startedAt,
  });

  /// The quick labels now (Prefs).
  final Future<List<QuickLabel>> Function() labels;

  /// The payment as listed now, if it is.
  final Future<Txn?> Function(String txnId) txnOf;

  /// Its label's record now, if any.
  final Future<PaymentLabel?> Function(String txnId) recordOf;

  /// Labels the payment (the source's `EntryActions.labelPayment`).
  final Future<void> Function(Txn txn, QuickLabel label) label;
  final DateTime startedAt;

  @override
  Future<void> apply(TappedAction tap) async {
    final id = txnOfQuickLabelTag(tap.tag);
    if (id == null) return;
    final l = labelOfAction(tap.action, await labels());
    if (l == null) return;
    final txn = await txnOf(id);
    if (txn == null || txn.id == null) return;
    final record = await recordOf(id);
    if (record != null && record.at.isAfter(tap.at) && record.at.isBefore(startedAt)) return;
    await label(txn, l);
  }
}

// --- Words ------------------------------------------------------------------

/// The sheet's line under a labelled payment: "You labelled this payment
/// Rapido." or, remembered for its UPI ID, "Every payment to this UPI ID
/// shows as Rapido."
String labelNote(TxnLabel l) =>
    l.remembered ? 'Every payment to this UPI ID shows as ${l.name}.' : 'You labelled this payment ${l.name}.';
