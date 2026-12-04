/// Unusual charge alerts (T17): a recent payment that is unlike the owner's
/// usual ones (a new payee over a limit, far above what that payee usually
/// costs, a subscription's price going up, a possible duplicate, an odd
/// hour) gets one notification with "This is fine" and "Open", and a small
/// mark on its sheet. A thin layer over the foundations (ADR-005): the
/// reasons are insights' (`scoreUnusual`, F1); what the owner accepted is
/// payee memory's (F2, "this is fine" flags with the amount accepted); the
/// thresholds are Prefs (F5); the alert goes through `NudgeCenter` (F3, kind
/// `unusual`) with its tap as a route (F4) and its button through nudge
/// actions; the scoring runs in the insights light job (F6) only.
///
/// Each payment is scored **once**, recorded in the shared encrypted store
/// ([UnusualLog], `alert:<txn id>`), so a later change (more history, a
/// setting) never alerts about an old payment, a cut run resumes, and a
/// restored backup (which carries the records) never alerts again. Only
/// payments from the last [unusualWindow] are scored: a history import or a
/// restore never floods.
library;

import 'dart:convert';

import 'package:money_domain/money_domain.dart' show formatInr;

import 'insights.dart';
import 'jobs/saved_insights.dart';
import 'kv.dart';
import 'nudges/nudge.dart';
import 'nudges/nudge_actions.dart';
import 'nudges/nudge_center.dart';
import 'payee_memory.dart';
import 'prefs.dart';
import 'routes.dart';
import 'snapshot.dart';

/// Only payments made this recently are scored (by their time, as listed).
const unusualWindow = Duration(hours: 48);

/// A record is kept this long after it was made, then pruned: by then its
/// payment is long out of [unusualWindow] and its notification's dedupe.
const unusualKeptFor = Duration(days: 35);

/// The id of the "This is fine" button.
const unusualFineAction = 'fine';

/// A nudge's tag and dedupe key: one per payment.
const unusualTagPrefix = 'unusual:';
String unusualTagOf(String txnId) => '$unusualTagPrefix$txnId';
String? txnOfUnusualTag(String tag) => tag.startsWith(unusualTagPrefix) ? tag.substring(unusualTagPrefix.length) : null;

/// The thresholds in [values] (Settings → Notifications → Unusual charges).
UnusualRules unusualRulesOf(PrefValues values) => UnusualRules(
  newPayeeMinMinor: values.get(Prefs.alertNewPayeeMin),
  multiple: values.get(Prefs.alertMultiple),
  oddHour: values.get(Prefs.alertOddHour),
);

/// Whether [t] is a payment that may be scored at [now]: money the owner
/// paid (never received, never a transfer such as a card bill), with an id,
/// made in the last [unusualWindow] (a little ahead of [now] is a clock
/// skew), and not entered or changed by hand (the owner knows about it:
/// cash, an entry merged with a message).
bool unusualCandidate(Txn t, DateTime now) {
  if (t.id == null || t.credit || t.transfer || t.entry != null) return false;
  final age = now.difference(t.at);
  return age < unusualWindow && age > const Duration(minutes: -10);
}

/// How far a record got.
enum UnusualState {
  /// Scored; nothing to tell (or told, see [sent]).
  scored,

  /// Unusual: its notification is being posted (a cut run posts again;
  /// `NudgeCenter` dedupes by payment).
  sending,

  /// Unusual, and its notification was handed to `NudgeCenter` (shown, or
  /// not because the kind is off, rate limited, no permission).
  sent,
}

/// What scoring one payment found, as stored (`alert:<txn id>`; the value is
/// encrypted, the key holds only the id). Enough to word the alert and the
/// sheet's mark, and to apply "This is fine" from the notification without
/// the payment at hand.
final class UnusualRecord {
  const UnusualRecord({
    required this.txnId,
    required this.state,
    required this.at,
    required this.paidAt,
    required this.amountMinor,
    this.reasons = const [],
    this.title,
    this.payeeKey,
    this.payeeRaw,
    this.usualMinor,
    this.previousMinor,
    this.newPayeeMinMinor,
  });

  final String txnId;
  final UnusualState state;

  /// When it was scored.
  final DateTime at;

  /// When the payment was made.
  final DateTime paidAt;
  final int amountMinor;

  /// Strongest first; empty: nothing unusual.
  final List<AnomalyReason> reasons;

  /// The payee as shown, for the words.
  final String? title;

  /// The payee (money out) in payee memory: `PayeeRef.key` and `raw`.
  final String? payeeKey;
  final String? payeeRaw;

  /// The payee's usual (median) before it, if any.
  final int? usualMinor;

  /// A subscription's price before ([AnomalyReason.priceChange]).
  final int? previousMinor;

  /// The new-payee minimum it was judged by.
  final int? newPayeeMinMinor;

  bool get high => reasons.isNotEmpty;

  PayeeRef? get payee =>
      payeeKey == null ? null : PayeeRef.named(payeeKey, credit: false, raw: payeeRaw);

  UnusualRecord withState(UnusualState s) => UnusualRecord(
    txnId: txnId,
    state: s,
    at: at,
    paidAt: paidAt,
    amountMinor: amountMinor,
    reasons: reasons,
    title: title,
    payeeKey: payeeKey,
    payeeRaw: payeeRaw,
    usualMinor: usualMinor,
    previousMinor: previousMinor,
    newPayeeMinMinor: newPayeeMinMinor,
  );

  Map<String, Object?> toJson() => {
    's': state.name,
    'at': at.millisecondsSinceEpoch,
    'paid': paidAt.millisecondsSinceEpoch,
    'amount': amountMinor,
    if (reasons.isNotEmpty) 'r': [for (final r in reasons) r.name],
    'title': ?title,
    'payee': ?payeeKey,
    'raw': ?payeeRaw,
    'usual': ?usualMinor,
    'prev': ?previousMinor,
    'min': ?newPayeeMinMinor,
  };

  /// Null when [j] is not a record this build reads.
  static UnusualRecord? fromJson(String txnId, Object? j) {
    if (j is! Map<String, Object?>) return null;
    final state = UnusualState.values.asNameMap()[j['s']];
    final (at, paid, amount) = (j['at'], j['paid'], j['amount']);
    if (state == null || at is! int || paid is! int || amount is! int) return null;
    String? text(String k) => j[k] is String ? j[k] as String : null;
    int? number(String k) => j[k] is int ? j[k] as int : null;
    return UnusualRecord(
      txnId: txnId,
      state: state,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      paidAt: DateTime.fromMillisecondsSinceEpoch(paid),
      amountMinor: amount,
      reasons: [
        if (j['r'] case final List rs)
          for (final r in rs) ?AnomalyReason.values.asNameMap()[r],
      ],
      title: text('title'),
      payeeKey: text('payee'),
      payeeRaw: text('raw'),
      usualMinor: number('usual'),
      previousMinor: number('prev'),
      newPayeeMinMinor: number('min'),
    );
  }
}

/// The scoring records in the shared encrypted store, one per payment
/// (`alert:<txn id>`). Written only by the insights job (one lane: plain
/// writes); read by the screens' loader for the sheet's mark. Carried by a
/// backup, so a restore does not alert again.
class UnusualLog {
  const UnusualLog(this._store);
  final KeyValueStore _store;

  static const prefix = 'alert:';

  Future<Map<String, UnusualRecord>> all() async => {
    for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries)
      key.substring(prefix.length): ?_decode(key.substring(prefix.length), value),
  };

  Future<void> save(UnusualRecord r) => _store.write('$prefix${r.txnId}', jsonEncode(r.toJson()));

  /// Deletes records made more than [unusualKeptFor] before [now], and
  /// unreadable ones.
  Future<void> prune(DateTime now) async {
    for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries) {
      final r = _decode(key.substring(prefix.length), value);
      if (r == null || now.difference(r.at) > unusualKeptFor) await _store.delete(key);
    }
  }

  static UnusualRecord? _decode(String txnId, String value) {
    try {
      return UnusualRecord.fromJson(txnId, jsonDecode(value));
    } on FormatException {
      return null;
    }
  }
}

/// A subscription's newest payment at a higher price, by payment id, with
/// the price before: from the recurrences the insights job saved (T10's
/// detection, `SavedRecurrence.priceChanged`).
Map<String, int> priceStepsOf(Iterable<SavedRecurrence> recurrences) => {
  for (final r in recurrences)
    if (r.subscription && r.priceChanged && r.lastId != null && r.previousMinor != null) r.lastId!: r.previousMinor!,
};

/// What payee memory's "this is fine" flags say for [choices] (insights'
/// form).
FineReasons fineReasonsOf(PayeeChoices? choices) =>
    choices == null ? FineReasons.none : FineReasons(reasons: choices.fine, acceptedMinor: choices.fineUpTo);

/// Scores the new payments and alerts about unusual ones: the insights
/// job's step after its run. Each candidate ([unusualCandidate]) without a
/// record is scored by insights against every listed payment, the owner's
/// accepted reasons and the thresholds; the record is saved first, then an
/// unusual one is posted and marked sent. A record left `sending` (a cut
/// run) is posted again: `NudgeCenter` shows it once. Oldest first, so of
/// two equal charges the second is the duplicate.
class UnusualAlerts {
  const UnusualAlerts({required this.log, required this.center});
  final UnusualLog log;
  final NudgeCenter center;

  /// Returns how many alerts were handed to `NudgeCenter`.
  Future<int> run(
    List<Txn> txns,
    Map<PayeeRef, PayeeChoices> choices, {
    required UnusualRules rules,
    Map<String, int> priceSteps = const {},
    required DateTime now,
  }) async {
    final records = await log.all();
    final payments = paymentsOf(txns);
    final byId = {for (final p in payments) p.id: p};
    final candidates = [
      for (final t in txns)
        if (unusualCandidate(t, now)) t,
    ]..sort((a, b) => byTime(byId[a.id]!, byId[b.id]!));
    var posted = 0;
    for (final t in candidates) {
      final id = t.id!;
      var record = records[id];
      if (record == null) {
        final payee = t.payeeRef;
        final score = scoreUnusual(
          byId[id]!,
          payments,
          rules: rules,
          knownPayee: payee != null && choices.containsKey(payee),
          fine: fineReasonsOf(payee == null ? null : choices[payee]),
          priceBeforeMinor: priceSteps[id],
        );
        record = UnusualRecord(
          txnId: id,
          state: score.high ? UnusualState.sending : UnusualState.scored,
          at: now,
          paidAt: t.at,
          amountMinor: t.amountMinor,
          reasons: score.reasons,
          title: t.named ? t.title : null,
          payeeKey: payee?.key,
          payeeRaw: payee?.raw,
          usualMinor: score.usualMinor,
          previousMinor: score.previousMinor,
          newPayeeMinMinor: score.reasons.contains(AnomalyReason.newPayee) ? rules.newPayeeMinMinor : null,
        );
        await log.save(record);
      }
      if (record.state != UnusualState.sending) continue;
      await center.post(unusualNudge(record, now: now));
      posted++;
      await log.save(record.withState(UnusualState.sent));
    }
    await log.prune(now);
    return posted;
  }
}

/// "₹18,400 at Acme Store" / "New payee, more than ₹2,000.": the alert for
/// [r]; the lock screen shows the kind's line instead (F3). A tap opens the
/// payment; "This is fine" teaches payee memory; "Open" opens it too.
Nudge unusualNudge(UnusualRecord r, {required DateTime now}) => Nudge(
  kind: NudgeKind.unusual,
  title: '${amountText(r.amountMinor)} ${r.title == null ? 'paid' : 'at ${r.title}'}',
  body: '${unusualLines(r).join('. ')}.',
  dedupeKey: unusualTagOf(r.txnId),
  route: TxnRoute(r.txnId),
  createdAt: now,
  priority: NudgePriority.high,
  actions: [NudgeAction(unusualFineAction, 'This is fine'), NudgeAction.open('Open')],
);

/// An amount as alerts word it: exact, without ".00".
String amountText(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.00$'), '');

/// The short name of [reason] ("Unusual: new payee").
String unusualLabel(AnomalyReason reason) => switch (reason) {
  AnomalyReason.newPayee => 'new payee',
  AnomalyReason.farAboveUsual => 'far above usual',
  AnomalyReason.priceChange => 'price went up',
  AnomalyReason.duplicate => 'possible duplicate',
  AnomalyReason.oddHour => 'odd hour',
};

/// One line per reason of [r], strongest first, as the alert and the sheet
/// say it.
List<String> unusualLines(UnusualRecord r, {List<AnomalyReason>? reasons}) => [
  for (final reason in reasons ?? r.reasons)
    switch (reason) {
      AnomalyReason.newPayee => r.newPayeeMinMinor == null
          ? 'New payee'
          : 'New payee, more than ${amountText(r.newPayeeMinMinor!)}',
      AnomalyReason.farAboveUsual => switch (r.usualMinor) {
        final usual? when usual > 0 =>
          '${r.amountMinor ~/ usual}× the usual ${amountText(usual)} there',
        _ => 'Far above the usual there',
      },
      AnomalyReason.priceChange => r.previousMinor == null
          ? 'A subscription costs more'
          : 'Subscription price up from ${amountText(r.previousMinor!)}',
      AnomalyReason.duplicate => 'Same amount to them minutes before',
      AnomalyReason.oddHour => 'Paid at ${_hhmm(r.paidAt)}',
    },
];

String _hhmm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// What a payment's sheet shows: the reasons of its record the owner has not
/// accepted since (payee memory), strongest first.
final class UnusualMark {
  const UnusualMark(this.record, this.reasons);
  final UnusualRecord record;
  final List<AnomalyReason> reasons;

  /// "Unusual: new payee".
  String get label => 'Unusual: ${unusualLabel(reasons.first)}';

  /// One line per reason.
  List<String> get lines => unusualLines(record, reasons: reasons);
}

/// What "This is fine" on [mark] (a payment to [payee]) means from now on.
String unusualFineNote(UnusualMark mark, String payee) {
  final r = mark.reasons;
  if (r.any((x) => x.coversAmount)) return 'Only a larger amount to $payee will alert again.';
  if (r.contains(AnomalyReason.newPayee)) return '$payee is a known payee now.';
  if (r.contains(AnomalyReason.oddHour)) return 'Paying $payee at night is fine from now on.';
  return 'Repeated payments to $payee are fine from now on.';
}

/// [r]'s mark given what the owner accepted for its payee ([choices]); null
/// when nothing unusual is left (never unusual, or every reason accepted).
UnusualMark? unusualMarkOf(UnusualRecord? r, PayeeChoices? choices) {
  if (r == null || !r.high) return null;
  final fine = fineReasonsOf(choices);
  final open = [
    for (final reason in r.reasons)
      if (!fine.covers(reason, r.amountMinor)) reason,
  ];
  return open.isEmpty ? null : UnusualMark(r, open);
}

/// "This is fine" for [reasons] of a payment of [amountMinor] to [payee]:
/// each becomes fine in payee memory; the amount reasons keep the amount
/// (only a larger one alerts again), a new payee becomes known, an odd hour
/// is allowed for them, a duplicate too.
Future<void> acceptUnusual(PayeeActions payees, PayeeRef payee, Iterable<AnomalyReason> reasons, int amountMinor) async {
  for (final r in reasons) {
    await payees.setFine(payee, r, fine: true, amountMinor: r.coversAmount ? amountMinor : null);
  }
}

/// Undo of [acceptUnusual]: [reasons] as [before] had them.
Future<void> restoreUnusual(PayeeActions payees, PayeeRef payee, Iterable<AnomalyReason> reasons, PayeeChoices before) async {
  for (final r in reasons) {
    await payees.setFine(payee, r, fine: before.fine.contains(r), amountMinor: before.fineUpTo[r]);
  }
}

/// The owner answered payment [txnId]'s alert in the app: its notification
/// and any tap not yet applied go.
Future<void> unusualAnswered(NudgeCenter center, String txnId, {NudgeActionInbox? taps}) async {
  try {
    await taps?.dropFor(NudgeKind.unusual, unusualTagOf(txnId));
  } on Object {
    // Applying a stale "This is fine" again is harmless.
  }
  try {
    await center.cancel(NudgeKind.unusual, unusualTagOf(txnId));
  } on Object {
    // Nothing shown, or no notifications in this build.
  }
}

/// "This is fine" on the notification (the `nudgeAction` job): the
/// payment's record says which payee, reasons and amount. Idempotent.
final class UnusualFineAnswers implements NudgeActionHandler {
  const UnusualFineAnswers(this.payees, this.log);
  final PayeeActions payees;
  final UnusualLog log;

  @override
  Future<void> apply(TappedAction tap) async {
    final id = txnOfUnusualTag(tap.tag);
    if (id == null || tap.action != unusualFineAction) return;
    final r = (await log.all())[id];
    final payee = r?.payee;
    if (r == null || payee == null || !r.high) return;
    await acceptUnusual(payees, payee, r.reasons, r.amountMinor);
  }
}
