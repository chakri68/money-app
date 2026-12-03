/// Auto-settle (T13): money a friend sends the owner settles their part of a
/// split, with Undo. A thin layer over the foundations: who sent a credit is
/// F7's people (`PeopleActions.personOfVpa` over the UPI ids in its
/// counterparty), what it settles is insights' `matchPaybacks` (exact
/// amounts only; anything else is a suggestion), the share is settled
/// through `SplitActions.settleShare` (balances only: spend and income never
/// change, decisions.md "Spend counts the full payment"), the notice is a
/// `NudgeKind.settled` nudge through `NudgeCenter` whose Undo button comes
/// back through the Nudge actions path ([PaybackUndoAnswers]), and the
/// switch is a setting (F5 `Prefs.autoSettle`). It runs in the insights
/// light job (F6), after new ledger rows.
///
/// What was decided per credit is kept in [PaybackLog] (the shared encrypted
/// store, `payback:<credit id>`; no migration): a credit with a record is
/// never matched again, so a re-run neither proposes nor settles twice, and
/// one undone stays open.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:money_domain/money_domain.dart' show vpasIn;

import 'insights.dart';
import 'kv.dart';
import 'nudges/nudge.dart';
import 'nudges/nudge_actions.dart';
import 'nudges/nudge_center.dart';
import 'people.dart';
import 'reminders.dart' show SplitReminder;
import 'routes.dart';
import 'snapshot.dart';
import 'split_actions.dart';

/// Only credits this recent are matched: a split made or a UPI id learned
/// today never settles with money from months ago.
const paybackWindow = Duration(days: 30);

/// Where a credit's record stands.
enum PaybackState {
  /// Settling its shares (a run cut here finishes it next time).
  settling,

  /// Its shares are settled (automatically, or by the user from a
  /// suggestion); Undo reopens them.
  settled,

  /// It matched nothing exactly: the person's sheet asks.
  suggested,

  /// The user said it was not for splits.
  dismissed,

  /// The user undid its settle: never settled by it again.
  undone,
}

/// What was decided about one credit from a friend.
@immutable
class PaybackRecord {
  const PaybackRecord({
    required this.creditId,
    required this.state,
    required this.personId,
    required this.person,
    required this.amountMinor,
    required this.creditAt,
    this.txnIds = const [],
    this.about = '',
    this.whole = false,
    this.sameAmount = 1,
    this.auto = false,
    required this.at,
  });

  /// The credit's transaction id.
  final String creditId;
  final PaybackState state;

  /// Who sent it (F7), and their name then (shown when they are no longer
  /// remembered).
  final int personId;
  final String person;
  final int amountMinor;
  final DateTime creditAt;

  /// The split payments whose part of [personId] it settles (oldest first).
  final List<String> txnIds;

  /// What it settles, as the user knows it: "Dinner", "Dinner and Cab".
  final String about;

  /// The whole balance (not one part).
  final bool whole;

  /// Open parts of theirs with exactly this amount when it was matched (the
  /// oldest was settled).
  final int sameAmount;

  /// Settled by the job (not by the user from a suggestion).
  final bool auto;

  /// When [state] was reached.
  final DateTime at;

  bool get settles => state == PaybackState.settled || state == PaybackState.settling;

  PaybackRecord copyWith({
    PaybackState? state,
    List<String>? txnIds,
    String? about,
    bool? whole,
    required DateTime at,
  }) => PaybackRecord(
    creditId: creditId,
    state: state ?? this.state,
    personId: personId,
    person: person,
    amountMinor: amountMinor,
    creditAt: creditAt,
    txnIds: txnIds ?? this.txnIds,
    about: about ?? this.about,
    whole: whole ?? this.whole,
    sameAmount: sameAmount,
    auto: auto,
    at: at,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'state': state.name,
    'person': personId,
    'name': person,
    'amount': amountMinor,
    'creditAt': creditAt.millisecondsSinceEpoch,
    'txns': txnIds,
    'about': about,
    'whole': whole,
    'same': sameAmount,
    'auto': auto,
    'at': at.millisecondsSinceEpoch,
  };

  /// Null when [j] is not a record this build reads.
  static PaybackRecord? fromJson(String creditId, Object? j) => switch (j) {
    {
      'state': final String state,
      'person': final int personId,
      'name': final String person,
      'amount': final int amount,
      'creditAt': final int creditAt,
      'txns': final List txns,
      'at': final int at,
    } =>
      switch (PaybackState.values.asNameMap()[state]) {
        final s? => PaybackRecord(
          creditId: creditId,
          state: s,
          personId: personId,
          person: person,
          amountMinor: amount,
          creditAt: DateTime.fromMillisecondsSinceEpoch(creditAt),
          txnIds: [for (final t in txns) ?(t is String ? t : null)],
          about: j['about'] is String ? j['about'] as String : '',
          whole: j['whole'] == true,
          sameAmount: j['same'] is int ? j['same'] as int : 1,
          auto: j['auto'] == true,
          at: DateTime.fromMillisecondsSinceEpoch(at),
        ),
        null => null,
      },
    _ => null,
  };
}

/// The records, one entry per credit in the shared store:
/// `payback:<credit id>` (a ledger id such as `txn:12`; never a payee or an
/// amount in the key). Changes are compare-and-set, so the job and the app
/// (Undo from the sheet) never overwrite each other's.
class PaybackLog {
  const PaybackLog(this._store);
  final KeyValueStore _store;

  static const prefix = 'payback:';

  /// Every readable record, by credit id.
  Future<Map<String, PaybackRecord>> all() async => {
    for (final r in [
      for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries)
        ?_decode(key.substring(prefix.length), value),
    ])
      r.creditId: r,
  };

  /// The record of credit [creditId], if any.
  Future<PaybackRecord?> read(String creditId) async {
    final key = '$prefix$creditId';
    return _decode(creditId, (await _store.read(key))[key]);
  }

  /// Saves [next] if the stored record is still exactly [before] (null:
  /// none yet). False when someone else changed it first.
  Future<bool> replace(PaybackRecord? before, PaybackRecord next) => _store.update(
    '$prefix${next.creditId}',
    before == null ? null : jsonEncode(before.toJson()),
    jsonEncode(next.toJson()),
  );

  static PaybackRecord? _decode(String creditId, String? value) {
    if (value == null) return null;
    try {
      return PaybackRecord.fromJson(creditId, jsonDecode(value));
    } on FormatException {
      return null;
    }
  }
}

/// [records] as the screens show them: which shares a payment settled, the
/// suggestions by person, and each settling credit's "Paid back" label.
/// [names] (by person id) names people as they are now.
PaybackMarks paybackMarks(Iterable<PaybackRecord> records, {Map<int, String> names = const {}}) {
  final settledBy = <String, SettledBy>{};
  final suggestions = <int, List<PaybackSuggestion>>{};
  final paidBack = <String, TxnPayback>{};
  for (final r in records) {
    if (r.settles) {
      for (final id in r.txnIds) {
        settledBy[PaybackMarks.settledKey(id, r.personId)] = SettledBy(
          creditId: r.creditId,
          at: r.creditAt,
          amountMinor: r.amountMinor,
        );
      }
      paidBack[r.creditId] = TxnPayback(person: names[r.personId] ?? r.person, about: r.about);
    } else if (r.state == PaybackState.suggested) {
      (suggestions[r.personId] ??= []).add(
        PaybackSuggestion(creditId: r.creditId, amountMinor: r.amountMinor, at: r.creditAt),
      );
    }
  }
  for (final list in suggestions.values) {
    list.sort((a, b) => b.at.compareTo(a.at));
  }
  return PaybackMarks(settledBy: settledBy, suggestions: suggestions, paidBack: paidBack);
}

/// "Dinner", "Dinner and Cab", "Dinner, Cab and 2 more".
String titlesAbout(List<String> titles) => switch (titles) {
  [] => 'splits',
  [final a] => a,
  [final a, final b] => '$a and $b',
  [final a, final b, ...final rest] => '$a, $b and ${rest.length} more',
};

/// The tag (and dedupe key) of the nudge for credit [creditId].
String settledTag(String creditId) => 'settled:$creditId';

/// The credit a settled nudge's tag is about, or null.
String? creditOfTag(String tag) => tag.startsWith('settled:') ? tag.substring('settled:'.length) : null;

/// The Undo button's id.
const undoAction = 'undo';

/// "Ravi paid you back ₹1,000" with what it settled, Undo, and a tap that
/// opens their sheet (`money://splits/<id>`). [paidOn] is the settled
/// payment's date, said when two parts had the amount.
Nudge settledNudge(PaybackRecord r, {required DateTime now, DateTime? paidOn}) {
  final first = r.person.trim().split(RegExp(r'\s+')).first;
  final amount = SplitReminder.rupees(r.amountMinor);
  final body = r.whole
      ? 'Settled everything they owed: ${r.about}.'
      : r.sameAmount > 1
      ? 'Settled ${r.about}${paidOn == null ? '' : ' (${_day(paidOn)})'}, the oldest of ${r.sameAmount} '
            'splits of $amount.'
      : 'Settled ${r.about}.';
  return Nudge(
    kind: NudgeKind.settled,
    title: '$first paid you back $amount',
    body: '$body Not right? Undo.',
    dedupeKey: settledTag(r.creditId),
    route: SplitsRoute(personId: '${r.personId}'),
    actions: [NudgeAction(undoAction, 'Undo')],
    createdAt: now,
  );
}

String _day(DateTime d) =>
    '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

/// What a run did.
@immutable
class PaybackRun {
  const PaybackRun({this.settled = 0, this.suggested = 0});
  final int settled;
  final int suggested;
}

/// The auto-settle feature: the job's [run], and the user's answers (Undo,
/// a suggestion settled or dismissed). Every share change goes through
/// [splits]; who sent a credit, through [people].
final class Paybacks {
  Paybacks({
    required this.splits,
    required this.people,
    required this.log,
    this.nudges,
    this.taps,
    DateTime Function()? now,
    this.onChanged,
  }) : now = now ?? DateTime.now;
  final SplitActions splits;
  final PeopleActions people;
  final PaybackLog log;

  /// Posts the settled nudge (the job) and takes it back on Undo.
  final NudgeCenter? nudges;

  /// Undo taps not yet applied, dropped when the user undoes in the app (the
  /// app's only: the job applying taps must not drop them).
  final NudgeActionInbox? taps;
  final DateTime Function() now;

  /// After an answer changed a record (the screens reload).
  final void Function()? onChanged;

  /// The insights job's step, over the screens' snapshot [s]: finishes a
  /// settle a cut run left, then matches each recent credit (within
  /// [paybackWindow]) not decided before. With [auto] an exact match is
  /// settled (and a nudge posted); otherwise, and for anything inexact, it
  /// is a suggestion. Idempotent: a credit with a record is never matched
  /// again. Logs no payee, amount or UPI id.
  Future<PaybackRun> run(MoneySnapshot s, {required bool auto}) async {
    final at = now();
    final records = await log.all();
    var settled = 0;
    var suggested = 0;
    for (final r in records.values) {
      if (r.state == PaybackState.settling && await _finish(r, s)) settled++;
    }
    final since = at.subtract(paybackWindow);
    final credits = [
      for (final t in s.txns)
        if (t.id != null &&
            t.credit &&
            !t.transfer &&
            t.split == null &&
            t.payee != null &&
            !t.at.isBefore(since) &&
            !records.containsKey(t.id))
          t,
    ];
    if (credits.isEmpty) return PaybackRun(settled: settled);
    final senders = <String, String>{};
    final byKey = <String, KnownPerson>{};
    // One lookup per UPI id (a friend pays from the same one).
    final seen = <String, KnownPerson?>{};
    for (final t in credits) {
      for (final vpa in vpasIn(t.payee!)) {
        final p = seen.containsKey(vpa) ? seen[vpa] : seen[vpa] = await people.personOfVpa(vpa);
        if (p == null) continue;
        senders[t.id!] = personKey(p.name);
        byKey[personKey(p.name)] = p;
        break;
      }
    }
    if (senders.isEmpty) return PaybackRun(settled: settled);
    final splitPayments = {
      for (final b in s.people)
        for (final x in b.payments)
          if (!x.payment.orphaned) x.payment.txnId: x.payment,
    };
    final payments = [
      for (final p in splitPayments.values) splitPaymentOf(p),
      for (final t in credits)
        if (senders.containsKey(t.id)) paymentOf(t),
    ];
    for (final m in matchPaybacks(payments, senders: senders, since: since)) {
      final person = byKey[m.personId]!;
      final exact = m is ExactPayback ? m : null;
      final record = PaybackRecord(
        creditId: m.creditId,
        state: exact != null && auto ? PaybackState.settling : PaybackState.suggested,
        personId: person.id,
        person: person.name,
        amountMinor: m.amountMinor,
        creditAt: m.at,
        txnIds: exact?.paymentIds ?? const [],
        about: titlesAbout([for (final id in exact?.paymentIds ?? const <String>[]) splitPayments[id]!.title]),
        whole: exact?.whole ?? false,
        sameAmount: exact?.sameAmount ?? 1,
        auto: exact != null && auto,
        at: at,
      );
      // Someone else decided it first (another run): theirs stands.
      if (!await log.replace(null, record)) continue;
      if (record.state == PaybackState.settling) {
        if (await _finish(record, s)) settled++;
      } else {
        suggested++;
      }
    }
    return PaybackRun(settled: settled, suggested: suggested);
  }

  /// Settles [r]'s shares, posts its nudge, then marks it settled. Each
  /// step may run again after a cut (a settled share stays settled, the
  /// nudge is deduped by its key). True when it is marked settled now.
  Future<bool> _finish(PaybackRecord r, MoneySnapshot s) async {
    await _settle(r, settled: true);
    final nudges = this.nudges;
    if (nudges != null) {
      final paidOn = s.people
          .expand((b) => b.payments)
          .where((x) => r.txnIds.isNotEmpty && x.payment.txnId == r.txnIds.first)
          .firstOrNull
          ?.payment
          .at;
      try {
        await nudges.post(settledNudge(r, now: now(), paidOn: paidOn));
      } on Object catch (e) {
        debugPrint('Settled nudge not posted: ${e.runtimeType}');
      }
    }
    return log.replace(r, r.copyWith(state: PaybackState.settled, at: now()));
  }

  /// Marks [r]'s shares settled, or open again; a share gone since (the
  /// split deleted or changed, the person merged) is skipped.
  Future<void> _settle(PaybackRecord r, {required bool settled}) async {
    for (final id in r.txnIds) {
      try {
        await splits.settleShare(id, r.person, settled: settled, personId: r.personId);
      } on StateError {
        // No such share any more: nothing to change.
      }
    }
  }

  /// Undo (the nudge's button, the person sheet, the Splits row): reopens
  /// exactly the shares credit [creditId] settled, and it never settles
  /// anything again. A no-op when it settled nothing (idempotent).
  Future<void> undo(String creditId) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final r = await log.read(creditId);
      if (r == null || !r.settles) return;
      await _settle(r, settled: false);
      if (await log.replace(r, r.copyWith(state: PaybackState.undone, at: now()))) break;
    }
    await _takeBack(creditId);
    onChanged?.call();
  }

  /// A suggestion answered: [txnIds]' parts of its sender are settled by
  /// credit [creditId] (undo as for an automatic one). [about] names them.
  Future<void> settleWith(String creditId, {required List<String> txnIds, required String about}) async {
    if (txnIds.isEmpty) throw ArgumentError.value(txnIds, 'txnIds', 'empty');
    final r = await log.read(creditId);
    if (r == null || r.state != PaybackState.suggested) throw StateError('not a suggestion');
    final next = r.copyWith(state: PaybackState.settled, txnIds: txnIds, about: about, at: now());
    await _settle(next, settled: true);
    if (!await log.replace(r, next)) throw StateError('changed meanwhile');
    onChanged?.call();
  }

  /// A suggestion answered "not for splits": it is not asked again.
  Future<void> dismiss(String creditId) async {
    final r = await log.read(creditId);
    if (r == null || r.state != PaybackState.suggested) return;
    await log.replace(r, r.copyWith(state: PaybackState.dismissed, at: now()));
    onChanged?.call();
  }

  /// The settled nudge of [creditId] leaves the screen (and any waiting
  /// copy); a tap on its Undo not yet applied is dropped (done here).
  Future<void> _takeBack(String creditId) async {
    try {
      await nudges?.cancel(NudgeKind.settled, settledTag(creditId));
      await taps?.dropFor(NudgeKind.settled, settledTag(creditId));
    } on Object catch (e) {
      debugPrint('Settled nudge not taken back: ${e.runtimeType}');
    }
  }
}

/// Undo on a settled nudge (decisions.md "Nudge actions"): applied by the
/// `nudgeAction` job, from the lock screen too (owner's decision: reopening
/// a share is harmless and can be settled again). Idempotent.
final class PaybackUndoAnswers implements NudgeActionHandler {
  const PaybackUndoAnswers(this.paybacks);
  final Paybacks paybacks;

  @override
  Future<void> apply(TappedAction tap) async {
    final credit = creditOfTag(tap.tag);
    if (credit == null || tap.action != undoAction) return;
    await paybacks.undo(credit);
  }
}

/// A store in memory holding [records] (the preview's sample, tests).
MemoryKeyValueStore paybackStoreOf(Iterable<PaybackRecord> records) =>
    MemoryKeyValueStore({for (final r in records) '${PaybackLog.prefix}${r.creditId}': jsonEncode(r.toJson())});
