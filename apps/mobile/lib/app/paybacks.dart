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

import 'groups.dart' show GroupActions, GroupPart, PersonGroupLine, partsPaidBy, paybackEntryPrefix;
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
  /// Paying its parts (a run cut here finishes it next time).
  settling,

  /// Its parts are paid (automatically, or by the user from a suggestion);
  /// Undo takes back what it paid.
  settled,

  /// It matched nothing exactly, or auto-settle is off: the person's sheet
  /// asks. Matched again on each run (a split saved later may match it).
  suggested,

  /// The user said it was not for splits.
  dismissed,

  /// The user undid it: never applied by itself again.
  undone,
}

/// What a credit pays of one split part: [appliedMinor] added to what was
/// paid of [txnId]'s share of its sender, which was [paidBefore] then.
@immutable
class PaybackPart {
  const PaybackPart(this.txnId, {required this.appliedMinor, this.paidBefore = 0});
  final String txnId;

  /// Null: the whole share (a record from before part payments).
  final int? appliedMinor;
  final int paidBefore;

  PaybackPart withApplied(int applied) => PaybackPart(txnId, appliedMinor: applied, paidBefore: paidBefore);

  List<Object?> toJson() => [txnId, paidBefore, appliedMinor];

  @override
  bool operator ==(Object other) =>
      other is PaybackPart &&
      other.txnId == txnId &&
      other.appliedMinor == appliedMinor &&
      other.paidBefore == paidBefore;
  @override
  int get hashCode => Object.hash(txnId, appliedMinor, paidBefore);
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
    this.parts = const [],
    this.about = '',
    this.whole = false,
    this.sameAmount = 1,
    this.auto = false,
    this.leftMinor = 0,
    this.appliedAt,
    this.groupId,
    this.groupMinor = 0,
    this.entryId,
    this.entryMinor = 0,
    this.also,
    required this.at,
  });

  /// A group whose line it also matched exactly (it settled a part): the
  /// nudge says so, so the owner can Undo and apply it to the line.
  final String? also;

  /// The credit's transaction id.
  final String creditId;
  final PaybackState state;

  /// Who sent it (F7), and their name then (shown when they are no longer
  /// remembered).
  final int personId;
  final String person;
  final int amountMinor;
  final DateTime creditAt;

  /// What it pays of each split part of [personId] (oldest first). On a
  /// [PaybackState.suggested] record: the exact match found (auto-settle
  /// off), which the sheet offers in one tap; else none.
  final List<PaybackPart> parts;

  /// What it pays, as the user knows it: "Dinner", "Dinner and Cab".
  final String about;

  /// The whole balance (not one part).
  final bool whole;

  /// Open parts of theirs with exactly this amount when it was matched (the
  /// oldest was settled).
  final int sameAmount;

  /// Settled by the job (not by the user from a suggestion).
  final bool auto;

  /// More than they owed on [parts]: kept as money received, never applied
  /// (no balance goes below 0); the sheet notes it.
  final int leftMinor;

  /// When [parts] were applied: of two credits paying one share, the later
  /// owns what was paid last.
  final DateTime? appliedAt;

  /// The group whose line it pays (T14): [groupMinor] of it goes there,
  /// to [parts] (their parts of the owner's payments in the group) first,
  /// and the rest is a settle-up entry ([entryId], [entryMinor]).
  final int? groupId;
  final int groupMinor;
  final String? entryId;
  final int entryMinor;

  /// The settle-up entry's id for this credit: one per credit, so a run
  /// cut after writing it never writes a second.
  String get groupEntryId => '$paybackEntryPrefix$creditId';

  /// When [state] was reached.
  final DateTime at;

  bool get settles => state == PaybackState.settled || state == PaybackState.settling;

  /// The split payments it pays (or would).
  List<String> get txnIds => [for (final p in parts) p.txnId];

  /// What it paid of its parts in all ([leftMinor] aside).
  int get appliedMinor => parts.fold(0, (a, p) => a + (p.appliedMinor ?? 0));

  PaybackRecord copyWith({
    PaybackState? state,
    int? personId,
    String? person,
    List<PaybackPart>? parts,
    String? about,
    bool? whole,
    int? leftMinor,
    DateTime? appliedAt,
    int? groupId,
    int? groupMinor,
    String? entryId,
    int? entryMinor,
    bool clearGroup = false,
    required DateTime at,
  }) => PaybackRecord(
    creditId: creditId,
    state: state ?? this.state,
    personId: personId ?? this.personId,
    person: person ?? this.person,
    amountMinor: amountMinor,
    creditAt: creditAt,
    parts: parts ?? this.parts,
    about: about ?? this.about,
    whole: whole ?? this.whole,
    sameAmount: sameAmount,
    auto: auto,
    leftMinor: leftMinor ?? this.leftMinor,
    appliedAt: appliedAt ?? this.appliedAt,
    groupId: clearGroup ? null : groupId ?? this.groupId,
    groupMinor: clearGroup ? 0 : groupMinor ?? this.groupMinor,
    entryId: clearGroup ? null : entryId ?? this.entryId,
    entryMinor: clearGroup ? 0 : entryMinor ?? this.entryMinor,
    also: also,
    at: at,
  );

  Map<String, Object?> toJson() => {
    'v': 2,
    'state': state.name,
    'person': personId,
    'name': person,
    'amount': amountMinor,
    'creditAt': creditAt.millisecondsSinceEpoch,
    'parts': [for (final p in parts) p.toJson()],
    'about': about,
    'whole': whole,
    'same': sameAmount,
    'auto': auto,
    'left': leftMinor,
    'appliedAt': appliedAt?.millisecondsSinceEpoch,
    if (groupId != null) 'group': groupId,
    if (groupId != null) 'groupMinor': groupMinor,
    if (entryId != null) 'entry': entryId,
    if (entryId != null) 'entryMinor': entryMinor,
    if (also != null) 'also': also,
    'at': at.millisecondsSinceEpoch,
  };

  /// Null when [j] is not a record this build reads. A first-build record
  /// (`txns`, no amounts) paid its shares whole.
  static PaybackRecord? fromJson(String creditId, Object? j) => switch (j) {
    {
      'state': final String state,
      'person': final int personId,
      'name': final String person,
      'amount': final int amount,
      'creditAt': final int creditAt,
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
          parts: switch (j) {
            {'parts': final List parts} => [
              for (final p in parts)
                if (p case [final String txn, final int before, final int? applied])
                  PaybackPart(txn, appliedMinor: applied, paidBefore: before),
            ],
            {'txns': final List txns} => [
              for (final t in txns)
                if (t is String) PaybackPart(t, appliedMinor: null),
            ],
            _ => const [],
          },
          about: j['about'] is String ? j['about'] as String : '',
          whole: j['whole'] == true,
          sameAmount: j['same'] is int ? j['same'] as int : 1,
          auto: j['auto'] == true,
          leftMinor: j['left'] is int ? j['left'] as int : 0,
          appliedAt: j['appliedAt'] is int ? DateTime.fromMillisecondsSinceEpoch(j['appliedAt'] as int) : null,
          groupId: j['group'] is int ? j['group'] as int : null,
          groupMinor: j['groupMinor'] is int ? j['groupMinor'] as int : 0,
          entryId: j['entry'] is String ? j['entry'] as String : null,
          entryMinor: j['entryMinor'] is int ? j['entryMinor'] as int : 0,
          also: j['also'] is String ? j['also'] as String : null,
          at: DateTime.fromMillisecondsSinceEpoch(at),
        ),
        null => null,
      },
    _ => null,
  };
}

/// The order credits paid a share in: of two paying one share, the later
/// owns what was paid last.
int _byApplied(PaybackRecord a, PaybackRecord b) {
  final c = (a.appliedAt ?? a.creditAt).compareTo(b.appliedAt ?? b.creditAt);
  return c != 0 ? c : a.creditId.compareTo(b.creditId);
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

  /// Person [from] was merged into [into] (named [name]): their records
  /// follow, so Undo finds the shares and the sheet shows them. Each record
  /// compare-and-set, tried again when changed meanwhile.
  Future<void> movePerson(int from, {required int into, required String name, required DateTime now}) async {
    for (final r in (await all()).values) {
      if (r.personId != from) continue;
      var current = r;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (await replace(current, current.copyWith(personId: into, person: name, at: now))) break;
        final again = await read(r.creditId);
        if (again == null || again.personId != from) break;
        current = again;
      }
    }
  }

  static PaybackRecord? _decode(String creditId, String? value) {
    if (value == null) return null;
    try {
      return PaybackRecord.fromJson(creditId, jsonDecode(value));
    } on FormatException {
      return null;
    }
  }
}

/// [records] as the screens show them: which credit paid each share (the
/// latest when several did), the suggestions by person, and each paying
/// credit's "Paid back" label. [names] (by person id) names people as they
/// are now.
PaybackMarks paybackMarks(Iterable<PaybackRecord> records, {Map<int, String> names = const {}}) {
  final settledBy = <String, SettledBy>{};
  final suggestions = <int, List<PaybackSuggestion>>{};
  final paidBack = <String, TxnPayback>{};
  final inGroups = <int, List<GroupPaidBack>>{};
  for (final r in [...records]..sort(_byApplied)) {
    if (r.settles) {
      for (final part in r.parts) {
        if (part.appliedMinor == 0) continue;
        settledBy[PaybackMarks.settledKey(part.txnId, r.personId)] = SettledBy(
          creditId: r.creditId,
          at: r.creditAt,
          amountMinor: r.amountMinor,
          paidAfterMinor: part.appliedMinor == null ? null : part.paidBefore + part.appliedMinor!,
        );
      }
      paidBack[r.creditId] = TxnPayback(person: names[r.personId] ?? r.person, about: r.about, leftMinor: r.leftMinor);
      if (r.groupId case final g?) {
        (inGroups[r.personId] ??= []).add(
          GroupPaidBack(creditId: r.creditId, groupId: g, about: r.about, amountMinor: r.groupMinor, at: r.creditAt),
        );
      }
    } else if (r.state == PaybackState.suggested) {
      (suggestions[r.personId] ??= []).add(
        PaybackSuggestion(
          creditId: r.creditId,
          amountMinor: r.amountMinor,
          at: r.creditAt,
          matches: r.groupId == null ? r.txnIds : const [],
          about: r.about,
          groupId: r.groupId,
        ),
      );
    }
  }
  for (final list in suggestions.values) {
    list.sort((a, b) => b.at.compareTo(a.at));
  }
  return PaybackMarks(settledBy: settledBy, suggestions: suggestions, paidBack: paidBack, inGroups: inGroups);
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
  final body = r.groupId != null
      ? 'Settled what they owed in ${r.about}.'
      : r.whole
      ? 'Settled everything they owed: ${r.about}.'
      : r.sameAmount > 1
      ? 'Settled ${r.about}${paidOn == null ? '' : ' (${_day(paidOn)})'}, the oldest of ${r.sameAmount} '
            'splits of $amount.'
      : 'Settled ${r.about}.';
  final also = r.also == null ? '' : ' (Also matches ${r.also}.)';
  return Nudge(
    kind: NudgeKind.settled,
    title: '$first paid you back $amount',
    body: '$body$also Not right? Undo.',
    dedupeKey: settledTag(r.creditId),
    route: SplitsRoute(personId: '${r.personId}'),
    actions: [NudgeAction(undoAction, 'Undo')],
    createdAt: now,
  );
}

/// [t] to the millisecond (as the ledger stores times).
DateTime _ms(DateTime t) => DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch);

/// What Undo says: what was taken back, or that nothing was (the shares
/// changed since: reopened by hand, edited, or paid by another payment).
String paybackUndone(int revertedMinor) => revertedMinor > 0
    ? '${SplitReminder.rupees(revertedMinor)} is open again.'
    : 'Nothing to reopen: the split changed since.';

/// What applying a payment says: what it paid, and what was more than owed.
String paybackApplied(PaybackRecord r) => [
  'Applied ${SplitReminder.rupees(r.groupId != null ? r.groupMinor : r.appliedMinor)} to ${r.about}.',
  if (r.leftMinor > 0) '${SplitReminder.rupees(r.leftMinor)} more than owed, kept as money received.',
].join(' ');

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
/// a suggestion applied or dismissed). Every share change goes through
/// [splits] (`payShare`: part payments, exact paise); who sent a credit,
/// through [people].
///
/// One rule for who owns what was paid of a share: each credit owns at most
/// what it applied, the latest applied first ([PaybackRecord.appliedAt]).
/// Undo takes back only what its credit still owns, so a share reopened by
/// hand or paid again by another credit is never taken from that other
/// credit; and a share's paid amount is only written when it is still what
/// was read (compare-and-set), so two credits never pay one part twice.
final class Paybacks {
  Paybacks({
    required this.splits,
    required this.people,
    required this.log,
    this.nudges,
    this.taps,
    this.groups,
    DateTime Function()? now,
    this.onChanged,
  }) : now = now ?? DateTime.now;
  final SplitActions splits;
  final PeopleActions people;
  final PaybackLog log;

  /// Settle-up entries of groups (T14): a payment that settles a member's
  /// line records what their parts did not take; null: group lines are
  /// never matched.
  final GroupActions? groups;

  /// Posts the settled nudge (the job) and takes it back on Undo.
  final NudgeCenter? nudges;

  /// Undo taps not yet applied, dropped when the user undoes in the app (the
  /// app's only: the job applying taps must not drop them).
  final NudgeActionInbox? taps;
  final DateTime Function() now;

  /// After an answer changed a record (the screens reload).
  final void Function()? onChanged;

  /// The insights job's step, over the screens' snapshot [s]: finishes what
  /// a cut run left, then matches each recent credit (within
  /// [paybackWindow]) not decided before, and each suggestion again (a
  /// split saved since may match it exactly). With [auto] an exact match
  /// is applied (and a nudge posted); otherwise, and for anything inexact,
  /// it is a suggestion. Idempotent: a credit applied, dismissed or undone
  /// is never matched again. Logs no payee, amount or UPI id.
  Future<PaybackRun> run(MoneySnapshot s, {required bool auto}) async {
    final at = now();
    final records = await log.all();
    var settled = 0;
    var suggested = 0;
    // What a run cut short left: its parts were (or are now) paid after
    // [s] was read, so [s] is brought up to date with them before matching.
    final paidSince = <(String, int), (int, int)>{};
    // People a cut run paid for: their group lines in [s] are out of date.
    final finished = <int>{};
    for (final r in records.values) {
      if (r.state != PaybackState.settling) continue;
      finished.add(r.personId);
      final done = await _finish(r, s: s, post: true);
      if (done == null) continue;
      if (done.state == PaybackState.settled) settled++;
      for (final p in done.parts) {
        paidSince[(p.txnId, r.personId)] = (p.paidBefore, p.appliedMinor ?? 0);
      }
    }
    final since = at.subtract(paybackWindow);
    final credits = [
      for (final t in s.txns)
        if (t.id != null &&
            t.credit &&
            !t.transfer &&
            // Added by a statement only: never auto-settled (owner answer 4).
            !t.statementOnly &&
            t.split == null &&
            t.payee != null &&
            !t.at.isBefore(since) &&
            (records[t.id]?.state ?? PaybackState.suggested) == PaybackState.suggested)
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
    // Parts of payments in a group are the group's: its plan nets them, so
    // only its lines (what each member pays the owner there) are matched.
    final splitPayments = {
      for (final b in s.people)
        for (final x in b.payments)
          if (!x.payment.orphaned && x.payment.split.groupId == null) x.payment.txnId: _paidSince(x.payment, paidSince),
    };
    final lines = {
      if (groups != null)
        for (final b in s.people)
          if (b.personId == null || !finished.contains(b.personId))
            for (final l in b.groups)
              if (l.amountMinor > 0) (personKey(b.name), l.groupId): l,
    };
    final payments = [
      for (final p in splitPayments.values) splitPaymentOf(p),
      for (final t in credits)
        if (senders.containsKey(t.id)) paymentOf(t),
    ];
    final matches = matchPaybacks(
      payments,
      senders: senders,
      since: since,
      groupLines: [
        for (final MapEntry(key: (who, id), value: l) in lines.entries)
          GroupLine(groupId: '$id', personId: who, amountMinor: l.amountMinor, latestAt: l.latestAt),
      ],
    );
    for (final m in matches) {
      final person = byKey[m.personId]!;
      final before = records[m.creditId];
      final exact = m is ExactPayback ? m : null;
      final line = m is GroupPayback ? lines[(m.personId, int.parse(m.groupId))] : null;
      // A suggestion stays one until it matches exactly.
      if (before != null && exact == null && line == null) continue;
      if (line != null) {
        // Settled by itself only when it leaves them owing nothing
        // negative overall (T12/T13: money from someone who owes you
        // nothing is just money received); else the owner decides.
        final overall = s.people.where((b) => personKey(b.name) == m.personId).firstOrNull?.amountMinor ?? 0;
        final auto0 = auto && overall >= m.amountMinor;
        final record = _groupRecord(
          PaybackRecord(
            creditId: m.creditId,
            state: auto0 ? PaybackState.settling : PaybackState.suggested,
            personId: person.id,
            person: person.name,
            amountMinor: m.amountMinor,
            creditAt: m.at,
            auto: auto0,
            appliedAt: auto0 ? _ms(at) : null,
            at: at,
          ),
          line,
          plan: auto0,
        );
        if (before != null && before.groupId == record.groupId && before.state == record.state) continue;
        if (!await log.replace(before, record)) continue;
        if (record.state == PaybackState.settling) {
          if ((await _finish(record, s: s, post: true))?.state == PaybackState.settled) settled++;
        } else if (before == null) {
          suggested++;
        }
        continue;
      }
      final share = {
        for (final id in exact?.paymentIds ?? const <String>[])
          id: splitPayments[id]!.split.shares.firstWhere((x) => personKey(x.name) == m.personId),
      };
      final record = PaybackRecord(
        creditId: m.creditId,
        state: exact != null && auto ? PaybackState.settling : PaybackState.suggested,
        personId: person.id,
        person: person.name,
        amountMinor: m.amountMinor,
        creditAt: m.at,
        parts: [
          for (final MapEntry(key: id, value: applied) in exact?.parts.entries ?? const <MapEntry<String, int>>[])
            PaybackPart(id, appliedMinor: applied, paidBefore: share[id]!.paidMinor),
        ],
        about: titlesAbout([for (final id in exact?.paymentIds ?? const <String>[]) splitPayments[id]!.title]),
        whole: exact?.whole ?? false,
        sameAmount: exact?.sameAmount ?? 1,
        also: exact == null
            ? null
            : [
                for (final MapEntry(key: (who, _), value: l) in lines.entries)
                  if (who == m.personId && l.amountMinor == m.amountMinor) l.name,
              ].firstOrNull,
        auto: exact != null && auto,
        appliedAt: exact != null && auto ? _ms(at) : null,
        at: at,
      );
      if (before != null &&
          before.groupId == null &&
          before.txnIds.join() == record.txnIds.join() &&
          record.state == before.state) {
        continue;
      }
      // Someone else decided it first (another run, the user): theirs stands.
      if (!await log.replace(before, record)) continue;
      if (record.state == PaybackState.settling) {
        if ((await _finish(record, s: s, post: true))?.state == PaybackState.settled) settled++;
      } else if (before == null) {
        suggested++;
      }
    }
    return PaybackRun(settled: settled, suggested: suggested);
  }

  /// [r] paying [line] (what its sender pays the owner in a group): up to
  /// the line's amount goes to the group, the rest is more than owed. With
  /// [plan], the parts it pays now (their open parts there, oldest first);
  /// a suggestion plans them when it is applied.
  static PaybackRecord _groupRecord(PaybackRecord r, PersonGroupLine line, {required bool plan}) {
    final toGroup = r.amountMinor < line.amountMinor ? r.amountMinor : line.amountMinor;
    return r.copyWith(
      groupId: line.groupId,
      groupMinor: toGroup,
      about: line.name,
      whole: false,
      leftMinor: r.amountMinor - toGroup,
      parts: plan ? _plan(line.parts, toGroup) : const [],
      at: r.at,
    );
  }

  static List<PaybackPart> _plan(List<GroupPart> parts, int amountMinor) => [
    for (final (x, take) in partsPaidBy(parts, amountMinor))
      PaybackPart(x.txnId, appliedMinor: take, paidBefore: x.paidMinor),
  ];

  /// [p] with what credits paid of it after the snapshot was read: by
  /// (txn, person id), what was paid before and what they added.
  static SplitPayment _paidSince(SplitPayment p, Map<(String, int), (int, int)> paid) {
    if (!p.split.shares.any((x) => x.personId != null && paid.containsKey((p.txnId, x.personId!)))) return p;
    return SplitPayment(
      txnId: p.txnId,
      title: p.title,
      at: p.at,
      credit: p.credit,
      orphaned: p.orphaned,
      amountMinor: p.amountMinor,
      split: TxnSplit(
        totalMinor: p.split.totalMinor,
        method: p.split.method,
        yourMinor: p.split.yourMinor,
        yourWeight: p.split.yourWeight,
        groupId: p.split.groupId,
        shares: [
          for (final x in p.split.shares)
            switch (paid[(p.txnId, x.personId ?? -1)]) {
              // Read before it was paid: add what was paid.
              (final before, final applied) when x.paidMinor == before => SplitShare(
                x.name,
                x.amountMinor,
                weight: x.weight,
                paidMinor: (before + applied).clamp(0, x.amountMinor),
                personId: x.personId,
              ),
              _ => x,
            },
        ],
      ),
    );
  }

  /// Applies [r]'s parts (each only while what was paid of it is still
  /// [PaybackPart.paidBefore]; a part paid by a cut run of this is kept),
  /// posts its nudge ([post], the job's), then marks it settled with what
  /// was really applied. Nothing applied (each part changed meanwhile): it
  /// is a suggestion again. Each step may run again after a cut (the nudge
  /// is deduped by its key). The record as saved, or null when it was
  /// changed meanwhile (Undo: what this applied is taken back).
  Future<PaybackRecord?> _finish(PaybackRecord r, {MoneySnapshot? s, required bool post}) async {
    final parts = [for (final p in r.parts) await _apply(r, p)];
    final applied = parts.fold(0, (a, p) => a + (p.appliedMinor ?? 0));
    final current = await log.read(r.creditId);
    if (current == null || current.state != PaybackState.settling) {
      // Undone (or answered) while this ran: take back what this applied.
      await _takeBackParts(r.copyWith(parts: parts, at: r.at));
      await _dropEntry(r);
      return null;
    }
    var next = r.copyWith(state: PaybackState.settled, parts: parts, at: now());
    // A group line: what its parts did not take is a settle-up in the group
    // (one per credit, so a retry records it once).
    final rest = r.groupMinor - applied;
    final groups = this.groups;
    if (r.groupId case final groupId? when rest > 0 && groups != null) {
      try {
        final id = await groups.recordSettlement(
          groupId,
          from: r.personId,
          amountMinor: rest,
          at: r.creditAt,
          entryId: r.groupEntryId,
        );
        next = next.copyWith(entryId: id, entryMinor: rest, at: next.at);
      } on Object catch (e) {
        // Archived, or they left the group: the rest is money received.
        debugPrint('Group settle-up not recorded: ${e.runtimeType}');
        next = next.copyWith(groupMinor: applied, leftMinor: r.leftMinor + rest, at: next.at);
      }
    }
    if (applied == 0 && next.entryId == null) {
      final back = r.copyWith(
        state: PaybackState.suggested,
        parts: const [],
        about: '',
        whole: false,
        leftMinor: 0,
        clearGroup: true,
        at: now(),
      );
      return await log.replace(current, back) ? back : null;
    }
    final nudges = this.nudges;
    if (post && nudges != null) {
      final paidOn = s?.people
          .expand((b) => b.payments)
          .where((x) => r.txnIds.isNotEmpty && x.payment.txnId == r.txnIds.first)
          .firstOrNull
          ?.payment
          .at;
      try {
        await nudges.post(settledNudge(next, now: now(), paidOn: paidOn));
      } on Object catch (e) {
        debugPrint('Settled nudge not posted: ${e.runtimeType}');
      }
    }
    if (await log.replace(current, next)) return next;
    // Changed meanwhile (an Undo): its nudge and settle-up go.
    await _dropEntry(r);
    await _takeBack(r.creditId);
    return null;
  }

  /// Deletes [r]'s settle-up in its group, if it made one; whether it did.
  Future<bool> _dropEntry(PaybackRecord r) async {
    final groups = this.groups;
    if (r.groupId == null || groups == null) return false;
    try {
      return await groups.deleteGroupEntry(r.entryId ?? r.groupEntryId);
    } on Object catch (e) {
      debugPrint('Group settle-up not taken back: ${e.runtimeType}');
      return false;
    }
  }

  /// Pays [part] of [r]'s sender's share; what was really applied.
  /// A write that settles the share stamps it with [PaybackRecord.appliedAt],
  /// so a retry after a cut tells its own settle from the owner's hand
  /// settle made meanwhile (which has the same paid amount).
  Future<PaybackPart> _apply(PaybackRecord r, PaybackPart part) async {
    final want = part.appliedMinor ?? 0;
    try {
      final c = await splits.payShare(
        part.txnId,
        r.person,
        want,
        personId: r.personId,
        expectedPaid: part.paidBefore,
        at: r.appliedAt,
      );
      if (c.changed) return part.withApplied(c.appliedMinor);
      // Applied by a cut run of this record; else paid by someone else since.
      if (c.paidMinor != part.paidBefore + want) return part.withApplied(0);
      final settles = c.paidMinor >= c.amountMinor;
      final stamp = r.appliedAt?.millisecondsSinceEpoch;
      final ours = !settles || stamp == null || c.settledAt?.millisecondsSinceEpoch == stamp;
      return part.withApplied(ours ? want : 0);
    } on StateError {
      // No such share any more: nothing applied.
      return part.withApplied(0);
    }
  }

  /// Takes back what [r] still owns of each share (see [Paybacks]); what
  /// was taken back in all.
  Future<int> _takeBackParts(PaybackRecord r) async {
    final others = [
      for (final o in (await log.all()).values)
        if (o.creditId != r.creditId && o.settles && o.personId == r.personId && _byApplied(o, r) > 0) o,
    ];
    var total = 0;
    for (final part in r.parts) {
      final later = [
        for (final o in others)
          for (final p in o.parts)
            if (p.txnId == part.txnId) p.appliedMinor,
      ];
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          final share = await splits.payShare(part.txnId, r.person, 0, personId: r.personId);
          // What later credits paid is theirs; a whole share (null) is theirs too.
          final theirs = later.contains(null) ? share.amountMinor : later.fold(0, (a, b) => a + b!);
          final mine = (share.paidMinor - theirs).clamp(0, part.appliedMinor ?? share.paidMinor);
          if (mine == 0) break;
          final c = await splits.payShare(
            part.txnId,
            r.person,
            -mine,
            personId: r.personId,
            expectedPaid: share.paidMinor,
          );
          if (!c.changed) continue;
          total -= c.appliedMinor;
          break;
        } on StateError {
          break; // No such share any more: nothing to take back.
        }
      }
    }
    return total;
  }

  /// After a split of [txnId] was saved (made, edited or made again; the
  /// ledger keeps what was paid of a share, capped at its new amount):
  /// [paidBefore] is what was paid of each person's share before, by person
  /// id (absent: they had none). Friends' payments keep what they paid: a
  /// share made again gets back what its credits still claim (up to its
  /// amount), and what no longer fits a smaller share is noted on those
  /// credits as more than owed (the latest applied first), never lost and
  /// never a negative balance. A person left out of the split keeps the
  /// claims, given back if they are added again.
  Future<void> splitSaved(String txnId, {required Map<int, int> paidBefore}) async {
    final byPerson = <int, List<PaybackRecord>>{};
    for (final r in (await log.all()).values) {
      if (r.settles && r.parts.any((p) => p.txnId == txnId)) (byPerson[r.personId] ??= []).add(r);
    }
    for (final MapEntry(key: personId, value: records) in byPerson.entries) {
      final parts = [for (final r in records) r.parts.firstWhere((p) => p.txnId == txnId)];
      // A first-build record (no amounts): nothing exact to keep.
      if (parts.any((p) => p.appliedMinor == null)) continue;
      final claimed = parts.fold(0, (a, p) => a + p.appliedMinor!);
      if (claimed == 0) continue;
      final ShareChange share;
      try {
        share = await splits.payShare(txnId, records.first.person, 0, personId: personId);
      } on StateError {
        continue; // Left out of the split: the claims wait.
      }
      var paid = share.paidMinor;
      final before = paidBefore[personId];
      final int excess;
      if (before == null) {
        // Made again: what its credits paid is paid again.
        final want = claimed < share.amountMinor ? claimed : share.amountMinor;
        if (paid < want) {
          final c = await splits.payShare(
            txnId,
            records.first.person,
            want - paid,
            personId: personId,
            expectedPaid: paid,
          );
          paid = c.paidMinor;
        }
        excess = claimed - want;
      } else {
        final was = claimed < before ? claimed : before;
        final kept = claimed < paid ? claimed : paid;
        excess = was - kept;
      }
      if (excess > 0) await _noteExcess([...records]..sort(_byApplied), txnId, excess);
    }
  }

  /// [excess] of what [records] (oldest applied first) paid of [txnId] no
  /// longer fits the share: taken off their parts, the latest first, and
  /// noted as more than owed.
  Future<void> _noteExcess(List<PaybackRecord> records, String txnId, int excess) async {
    var left = excess;
    for (final r in records.reversed) {
      if (left == 0) break;
      var current = r;
      for (var attempt = 0; attempt < 3; attempt++) {
        final i = current.parts.indexWhere((p) => p.txnId == txnId);
        if (i < 0 || !current.settles) break;
        final take = (current.parts[i].appliedMinor ?? 0).clamp(0, left);
        if (take == 0) break;
        final next = current.copyWith(
          parts: [for (final (j, p) in current.parts.indexed) j == i ? p.withApplied(p.appliedMinor! - take) : p],
          leftMinor: current.leftMinor + take,
          at: now(),
        );
        if (await log.replace(current, next)) {
          left -= take;
          break;
        }
        final again = await log.read(r.creditId);
        if (again == null) break;
        current = again;
      }
    }
  }

  /// Undo (the nudge's button, the person sheet, the Splits row): takes back
  /// what credit [creditId] paid of each share and it still owns (see
  /// [Paybacks]), and it is never applied again. What was taken back (0:
  /// nothing to reopen, the shares changed since; the caller says so).
  /// Idempotent.
  Future<int> undo(String creditId) async {
    var reverted = 0;
    for (var attempt = 0; attempt < 3; attempt++) {
      final r = await log.read(creditId);
      if (r == null || !r.settles) break;
      reverted += await _takeBackParts(r);
      if (await _dropEntry(r)) reverted += r.entryMinor;
      if (await log.replace(r, r.copyWith(state: PaybackState.undone, at: now()))) break;
    }
    await _takeBack(creditId);
    onChanged?.call();
    return reverted;
  }

  /// A suggestion answered: credit [creditId] pays its sender's open parts
  /// of [txnIds], in that order (the caller gives oldest first), each up to
  /// what is open of it, never more than the credit; what is left over is
  /// noted, never applied. [titles] names the payments (by id). Undo as for
  /// an automatic one. Throws [ArgumentError] when a payment is not an open
  /// part of the sender's, [StateError] when the credit is no longer a
  /// suggestion. The record as saved.
  Future<PaybackRecord> settleWith(
    String creditId, {
    required List<String> txnIds,
    Map<String, String> titles = const {},
  }) async {
    if (txnIds.isEmpty || txnIds.toSet().length != txnIds.length) {
      throw ArgumentError.value(txnIds, 'txnIds', 'empty or repeated');
    }
    final r = await log.read(creditId);
    if (r == null || r.state != PaybackState.suggested) throw StateError('not a suggestion');
    final open = <String, ShareChange>{};
    for (final id in txnIds) {
      final ShareChange c;
      try {
        c = await splits.payShare(id, r.person, 0, personId: r.personId);
      } on StateError {
        throw ArgumentError.value(id, 'txnIds', 'not a part of theirs');
      }
      if (c.openMinor <= 0) throw ArgumentError.value(id, 'txnIds', 'paid already');
      open[id] = c;
    }
    final applied = applyPayment([for (final id in txnIds) (id, open[id]!.openMinor)], r.amountMinor);
    assert(applied.appliedMinor <= r.amountMinor);
    final ids = [...applied.applied.keys];
    final next = r.copyWith(
      state: PaybackState.settling,
      parts: [
        for (final id in ids) PaybackPart(id, appliedMinor: applied.applied[id], paidBefore: open[id]!.paidMinor),
      ],
      about: titlesAbout([for (final id in ids) titles[id] ?? 'a split']),
      whole: false,
      leftMinor: applied.leftMinor,
      appliedAt: _ms(now()),
      at: now(),
    );
    // The record first: a share is never paid without one (and its Undo).
    if (!await log.replace(r, next)) throw StateError('changed meanwhile');
    final done = await _finish(next, post: false);
    onChanged?.call();
    if (done == null || done.state != PaybackState.settled) throw StateError('changed meanwhile');
    return done;
  }

  /// A suggestion answered with a group line (T14): credit [creditId] pays
  /// what its sender pays the owner in [line]'s group, up to the line's
  /// amount: their open parts of the owner's payments there first (oldest
  /// first, each only while what was paid of it is unchanged), the rest a
  /// settle-up; anything over the line is noted as more than owed. Undo as
  /// for any payback (it takes back both). Throws [StateError] when it is
  /// no longer a suggestion or groups are not offered; the record as saved.
  Future<PaybackRecord> settleInGroup(String creditId, {required PersonGroupLine line}) async {
    if (groups == null) throw StateError('no groups');
    if (line.amountMinor <= 0) throw ArgumentError.value(line.amountMinor, 'line', 'they owe nothing there');
    final r = await log.read(creditId);
    if (r == null || r.state != PaybackState.suggested) throw StateError('not a suggestion');
    // What is paid of each part now (the snapshot may be older).
    final fresh = <GroupPart>[];
    for (final x in line.parts) {
      try {
        final c = await splits.payShare(x.txnId, x.name, 0, personId: x.personId);
        if (c.openMinor > 0) {
          fresh.add(
            GroupPart(
              txnId: x.txnId,
              personId: x.personId,
              name: x.name,
              openMinor: c.openMinor,
              paidMinor: c.paidMinor,
              title: x.title,
            ),
          );
        }
      } on StateError {
        continue; // Gone since: nothing to pay there.
      }
    }
    final next = _groupRecord(
      r.copyWith(state: PaybackState.settling, appliedAt: _ms(now()), at: now()),
      PersonGroupLine(groupId: line.groupId, name: line.name, amountMinor: line.amountMinor, parts: fresh),
      plan: true,
    );
    if (!await log.replace(r, next)) throw StateError('changed meanwhile');
    final done = await _finish(next, post: false);
    onChanged?.call();
    if (done == null || done.state != PaybackState.settled) throw StateError('changed meanwhile');
    return done;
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
