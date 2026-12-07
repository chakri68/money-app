/// Groups and trips (T14): people splitting payments together, a thin
/// layer over the foundations. The figures (who paid, each share, nets, the
/// settle-up plan) are insights' `groupSummary` (F1); members are F7's
/// people; the owner's payments in a group are splits (`SplitActions`), and
/// what members paid or settled outside the ledger are group entries, never
/// the owner's spend, income or budget. A friend is paid through a UPI pay
/// link opened in a UPI app (F7 `UpiLink`, [PayLinkOpener]); a friend who
/// owes is reminded through T12's [Reminders]; the app never pays or sends
/// anything itself. Screens open a group by `money://splits/group/<id>`
/// (F4).
///
/// Written to the ledger on the phone (`LedgerMoneySource`) and kept in
/// memory in the web preview (`SampleMoneySource`); shared code knows only
/// [GroupActions], so it never imports storage.
library;

import 'package:money_domain/money_domain.dart' show UpiLink;

import 'insights.dart';
import 'people.dart';
import 'reminders.dart';
import 'share.dart';
import 'snapshot.dart';
import 'split_actions.dart';

/// A settle-up a friend's payment made (T14 review I1/N4): its id is this
/// and the credit's id; it is that payment's, undone through `Paybacks`.
const paybackEntryPrefix = 'entry:payback:';

/// The owner's id in a group's figures: never a person's key (names are
/// never blank).
const youKey = '';

/// A person in a group (besides the owner).
final class GroupMember {
  const GroupMember(this.personId, this.name);
  final int personId;
  final String name;

  /// Their id in insights (the name's key, as for every split).
  String get key => personKey(name);

  @override
  bool operator ==(Object other) => other is GroupMember && other.personId == personId && other.name == name;
  @override
  int get hashCode => Object.hash(personId, name);
}

/// What a group entry is.
enum GroupEntryKind {
  /// One of the owner's payments, split in the group (in the ledger).
  payment,

  /// Something a member paid for the group: not in the ledger, never the
  /// owner's spend.
  expense,

  /// One person paid another back (settling up); not spending.
  settlement,
}

/// One payment or entry in a group, newest first in [GroupView.entries].
final class GroupEntry {
  const GroupEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.at,
    required this.split,
    this.paidBy,
    this.credit = false,
    this.orphaned = false,
  });

  /// The payment's transaction id, or the entry's id (`entry:<n>`).
  final String id;
  final GroupEntryKind kind;
  final String title;
  final DateTime at;

  /// The parts: the owner's ([TxnSplit.yourMinor]) and everyone else's,
  /// the payer's own included; adding up to [TxnSplit.totalMinor].
  final TxnSplit split;

  /// Who paid, when not the owner.
  final GroupMember? paidBy;

  /// Money the owner received, split (a refund shared in the group).
  final bool credit;

  /// The payment is no longer recorded: listed, never counted.
  final bool orphaned;

  int get totalMinor => split.totalMinor;

  /// A settle-up's receiver (null: the owner).
  GroupMember? get paidTo => switch (split.shares) {
    [final s, ...] when s.personId != null => GroupMember(s.personId!, s.name),
    _ => null,
  };
}

/// A group as the screens show it.
final class GroupView {
  const GroupView({
    required this.id,
    required this.name,
    this.startsOn,
    this.endsOn,
    this.archived = false,
    this.members = const [],
    this.entries = const [],
  });
  final int id;
  final String name;

  /// Its first and last day, when it has dates (a trip).
  final DateTime? startsOn;
  final DateTime? endsOn;
  final bool archived;

  /// Everyone in it besides the owner, in the order they were added.
  final List<GroupMember> members;

  /// Newest first.
  final List<GroupEntry> entries;

  /// The figures (insights), computed once per view.
  GroupFigures get figures => _figures[this] ??= _figuresOf(this);

  /// The route that opens it.
  String get link => 'money://splits/group/$id';
}

final _figures = Expando<GroupFigures>('groupFigures');

/// One person's figures in a group ([member] null: the owner).
final class MemberFigures {
  const MemberFigures({this.member, required this.paidMinor, required this.shareMinor, required this.netMinor});
  final GroupMember? member;

  /// What they paid for the group.
  final int paidMinor;

  /// Their part of what the group spent.
  final int shareMinor;

  /// Positive: they are owed this much; negative: they owe it.
  final int netMinor;
}

/// One transfer of the settle-up plan: [from] pays [to] ([null]: the owner).
final class SettleLine {
  const SettleLine({this.from, this.to, required this.amountMinor});
  final GroupMember? from;
  final GroupMember? to;
  final int amountMinor;

  /// The owner pays.
  bool get youPay => from == null;

  /// The owner is paid.
  bool get youGet => to == null;

  @override
  bool operator ==(Object other) =>
      other is SettleLine && other.from == from && other.to == to && other.amountMinor == amountMinor;
  @override
  int get hashCode => Object.hash(from, to, amountMinor);
}

/// A group in figures (insights' `groupSummary` over its entries).
final class GroupFigures {
  const GroupFigures({required this.totalMinor, required this.people, required this.lines, required this.yourNetMinor});

  /// What the group spent (settle-ups are not spending).
  final int totalMinor;

  /// The owner first, then the members in order, then anyone else in its
  /// payments.
  final List<MemberFigures> people;

  /// The fewest transfers that settle everyone (insights' plan, in its
  /// order).
  final List<SettleLine> lines;

  /// What the owner is owed (positive) or owes (negative) in the group.
  final int yourNetMinor;

  /// Nobody owes anybody.
  bool get settled => lines.isEmpty;
}

/// [g]'s entries as insights counts them: its payments and members'
/// expenses (orphaned ones never), and its settle-ups as transfers already
/// made.
GroupPayments groupPaymentsOf(GroupView g) => GroupPayments(
  [
    for (final e in g.entries)
      if (!e.orphaned && e.kind != GroupEntryKind.settlement)
        Payment(
          id: e.id,
          at: e.at,
          amountMinor: e.totalMinor,
          flow: e.credit ? MoneyFlow.income : MoneyFlow.spend,
          category: Category.other.name,
          paidBy: e.paidBy?.key,
          shares: [
            for (final x in e.split.shares)
              Share(personId: personKey(x.name), amountMinor: x.amountMinor, paidMinor: x.paidMinor),
          ],
        ),
  ],
  settled: [
    for (final e in g.entries)
      if (e.kind == GroupEntryKind.settlement && e.totalMinor > 0)
        Transfer(e.paidBy?.key ?? youKey, e.paidTo?.key ?? youKey, e.totalMinor),
  ],
);

GroupFigures _figuresOf(GroupView g) {
  final s = groupSummary(groupPaymentsOf(g), me: youKey);
  // Everyone by key: members first, then whoever else is in its entries.
  final who = <String, GroupMember>{for (final m in g.members) m.key: m};
  for (final e in g.entries) {
    if (e.paidBy case final p?) who.putIfAbsent(p.key, () => p);
    for (final x in e.split.shares) {
      if (x.personId case final id?) who.putIfAbsent(personKey(x.name), () => GroupMember(id, x.name));
    }
  }
  MemberFigures of(String key) => MemberFigures(
    member: key == youKey ? null : who[key],
    paidMinor: s.paidMinor[key] ?? 0,
    shareMinor: s.shareMinor[key] ?? 0,
    netMinor: s.net[key] ?? 0,
  );
  return GroupFigures(
    totalMinor: s.totalMinor,
    people: [of(youKey), for (final k in who.keys) of(k)],
    lines: [
      for (final t in s.transfers)
        SettleLine(
          from: t.from == youKey ? null : who[t.from],
          to: t.to == youKey ? null : who[t.to],
          amountMinor: t.amountMinor,
        ),
    ],
    yourNetMinor: s.net[youKey] ?? 0,
  );
}

/// The owner's balance with each person in [g] (positive: they pay the
/// owner) from its plan, by person key.
Map<String, int> yourLinesIn(GroupView g) => {
  for (final l in g.figures.lines)
    if (l.youPay && l.to != null)
      l.to!.key: -l.amountMinor
    else if (l.youGet && l.from != null)
      l.from!.key: l.amountMinor,
};

/// One group's line in a person's balance on the Splits tab.
final class PersonGroupLine {
  const PersonGroupLine({
    required this.groupId,
    required this.name,
    required this.amountMinor,
    this.member,
    this.parts = const [],
    this.latestAt,
  });
  final int groupId;

  /// When the latest entry in the group with them in it was made (T13's
  /// rule: money from before it never settles the line by itself).
  final DateTime? latestAt;

  /// The group's name.
  final String name;

  /// Positive: they pay the owner this in the group; negative: the owner
  /// pays them.
  final int amountMinor;

  /// Who they are in the group.
  final GroupMember? member;

  /// Their open parts of the owner's payments in the group, oldest first
  /// ([openPartsIn]): what money they pay the owner there pays first.
  final List<GroupPart> parts;
}

/// "12–16 Dec", "28 Nov – 2 Dec", "From 12 Dec", "Until 16 Dec", "" (no
/// dates); the year when it is not [now]'s.
String groupDates(GroupView g, {DateTime? now}) {
  final (a, b) = (g.startsOn, g.endsOn);
  String day(DateTime d, {bool month = true}) =>
      '${d.day}${month ? ' ${_months[d.month - 1]}' : ''}${now != null && d.year != now.year && month ? ' ${d.year}' : ''}';
  return switch ((a, b)) {
    (null, null) => '',
    (final a?, null) => 'From ${day(a)}',
    (null, final b?) => 'Until ${day(b)}',
    (final a?, final b?) when a.year == b.year && a.month == b.month && a.day == b.day => day(a),
    (final a?, final b?) when a.year == b.year && a.month == b.month => '${day(a, month: false)}–${day(b)}',
    (final a?, final b?) => '${day(a)} – ${day(b)}',
  };
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A group's summary to share as text (no server): "Goa trip · 4 people ·
/// ₹48,200 total", each person's paid and share, then the settle-up lines.
/// The owner is [you] (their name, else "Me": the text is read by friends);
/// dates carry their year when it is not [now]'s.
String groupShareText(GroupView g, {String? you, DateTime? now}) {
  final f = g.figures;
  final me = (you?.trim().isNotEmpty ?? false) ? you!.trim() : 'Me';
  String name(GroupMember? m) => m?.name ?? me;
  final people = 1 + g.members.length;
  final dates = groupDates(g, now: now);
  final lines = <String>[
    [
      g.name,
      if (dates.isNotEmpty) dates,
      '$people ${people == 1 ? 'person' : 'people'}',
      '${_rupees(f.totalMinor)} total',
    ].join(' · '),
    '',
    for (final p in f.people)
      if (p.paidMinor != 0 || p.shareMinor != 0)
        '${name(p.member)}: paid ${_rupees(p.paidMinor)} · share ${_rupees(p.shareMinor)}',
    '',
    if (f.settled)
      'All settled up.'
    else ...[
      'To settle up:',
      for (final l in f.lines) '${name(l.from)} pays ${name(l.to)} ${_rupees(l.amountMinor)}',
    ],
  ];
  return lines.join('\n').replaceAll('\n\n\n', '\n\n').trim();
}

String _rupees(int minor) => (minor < 0 ? '−' : '') + SplitReminder.rupees(minor.abs());

/// The owner's payments that can be added to [g] between [from] and [to]
/// (local days, inclusive): money they paid (never a transfer), newest
/// first, investments, bills and subscriptions last. Each says whether it is in [g] already, in another group, or
/// split already (it keeps its split).
List<GroupCandidate> paymentsToAdd(List<Txn> txns, GroupView g, {required DateTime from, required DateTime to}) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day + 1);
  return [
    for (final t in txns)
      if (t.id != null && !t.credit && !t.transfer && !t.at.isBefore(start) && t.at.isBefore(end))
        GroupCandidate(
          t,
          inThis: t.split?.groupId == g.id,
          inOther: t.split?.groupId != null && t.split?.groupId != g.id,
        ),
  ]..sort((a, b) {
    // Investments, bills and subscriptions are rarely shared: last.
    final c = (_rarelyShared(a.txn) ? 1 : 0) - (_rarelyShared(b.txn) ? 1 : 0);
    return c != 0 ? c : b.txn.at.compareTo(a.txn.at);
  });
}

bool _rarelyShared(Txn t) => const {Category.investments, Category.bills, Category.subscriptions}.contains(t.category);

/// A payment offered by "Add payments".
final class GroupCandidate {
  const GroupCandidate(this.txn, {this.inThis = false, this.inOther = false});
  final Txn txn;

  /// In this group already (listed, checked, not changeable).
  final bool inThis;

  /// In another group (listed, not offered).
  final bool inOther;

  /// Split already, in no group: it keeps its split when added.
  bool get keepsSplit => txn.split != null && txn.split!.groupId == null;
}

/// A group to make or change: its name, dates and (when made) members.
final class GroupInput {
  const GroupInput({required this.name, this.startsOn, this.endsOn, this.memberIds = const []});
  final String name;
  final DateTime? startsOn;
  final DateTime? endsOn;

  /// When made: its members (person ids).
  final List<int> memberIds;
}

/// An expense a member paid for a group, to save: [paidBy] (a person id)
/// paid [totalMinor] for [title] at [at]; [yourMinor] is the owner's part
/// and [shares] everyone else's (the payer's own included), adding up
/// exactly.
final class ExpenseDraft {
  const ExpenseDraft({
    required this.title,
    required this.at,
    required this.totalMinor,
    required this.paidBy,
    required this.yourMinor,
    required this.shares,
  });
  final String title;
  final DateTime at;
  final int totalMinor;
  final int paidBy;
  final int yourMinor;
  final List<SplitShare> shares;
}

/// A group write refused ([kind]); nothing was changed.
class GroupProblem implements Exception {
  const GroupProblem(this.kind);
  final GroupProblemKind kind;

  /// What the screens say.
  String get message => switch (kind) {
    GroupProblemKind.inAnotherGroup => 'That payment is in another group.',
    GroupProblemKind.memberHasEntries => 'They have parts in this group. Remove those first.',
    GroupProblemKind.notEmpty => 'Only a group with no payments can be deleted. Archive it instead.',
    GroupProblemKind.archived => 'This group is archived. Bring it back to add to it.',
    GroupProblemKind.noMembers => 'Add people to the group first.',
    GroupProblemKind.notMember => 'Only people in the group can pay or share in it.',
  };

  @override
  String toString() => 'GroupProblem(${kind.name})';
}

enum GroupProblemKind { inAnotherGroup, memberHasEntries, notEmpty, archived, noMembers, notMember }

/// The groups write side: one small saved-state write per call, on a tap
/// (ADR-002); the source tells the screens to reload afterwards. Throws
/// [GroupProblem] when a write would break what the ledger keeps true.
abstract interface class GroupActions {
  /// The groups a payment can be put in (not archived), with their members
  /// (no entries): the split editor's choices.
  Future<List<GroupView>> openGroups();

  /// Makes a group; its id.
  Future<int> createGroup(GroupInput input);

  /// Renames group [id] and sets its dates.
  Future<void> updateGroup(int id, GroupInput input);
  Future<void> addMember(int groupId, int personId);
  Future<void> removeMember(int groupId, int personId);

  /// Archives a group (settled and put away) or brings it back.
  Future<void> setArchived(int groupId, {required bool archived});

  /// Deletes a group with no payments or entries.
  Future<void> deleteGroup(int groupId);

  /// Adds the owner's payments [txnIds]: one not split is split equally
  /// between the owner and the members; one split already keeps its split.
  /// How many were added.
  Future<int> addPayments(int groupId, List<String> txnIds);

  /// Puts payment [txnId]'s split in group [groupId] (null: out of its
  /// group; it stays split).
  Future<void> moveSplit(String txnId, int? groupId);

  /// Saves an expense a member paid ([entryId]: edits it); its id.
  Future<String> saveExpense(int groupId, ExpenseDraft draft, {String? entryId});

  /// Records that [from] paid [to] back [amountMinor] (null: the owner);
  /// its entry id. With [entryId] (`entry:…`) a second call records nothing
  /// more (a retried write).
  Future<String> recordSettlement(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    String? entryId,
  });

  /// Settles a line of the plan in one go (all or nothing): pays [parts]
  /// (each only while what was paid of it is still what was read), and
  /// what they did not take is a settle-up from [from] to [to].
  Future<SettledLine> settleLine(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    List<PartPay> parts = const [],
  });

  /// Takes back what [settleLine] did, in one go: each part only while it
  /// is still what the settle left it at, and the settle-up. What was taken
  /// back, in all (0: nothing).
  Future<int> undoSettle(SettledLine settled);

  /// Deletes an expense or a settle-up; false when it was gone.
  Future<bool> deleteGroupEntry(String entryId);
}

/// What a settle-up pays of one part: [deltaMinor] on [personId]'s share
/// of [txnId], only while what was paid of it is still [expectedPaid].
typedef PartPay = ({String txnId, int personId, int deltaMinor, int expectedPaid});

/// [personId]'s open part of the owner's payment [txnId] in a group:
/// [openMinor] of it is owed, [paidMinor] paid.
final class GroupPart {
  const GroupPart({
    required this.txnId,
    required this.personId,
    required this.name,
    required this.openMinor,
    required this.paidMinor,
    this.title = '',
  });
  final String txnId;
  final int personId;
  final String name;
  final int openMinor;
  final int paidMinor;

  /// The payment's title (what a payback says it paid).
  final String title;
}

/// [member]'s open parts of the owner's payments in [g] (not money
/// received, not orphaned), oldest first: what money they pay the owner in
/// the group pays first.
List<GroupPart> openPartsIn(GroupView g, GroupMember member) => [
  for (final e in [...g.entries]..sort((a, b) => a.at.compareTo(b.at)))
    if (e.kind == GroupEntryKind.payment && !e.orphaned && !e.credit)
      for (final x in e.split.shares)
        if ((x.personId == member.personId || (x.personId == null && personKey(x.name) == member.key)) &&
            x.openMinor > 0)
          GroupPart(
            txnId: e.id,
            personId: member.personId,
            name: x.name,
            openMinor: x.openMinor,
            paidMinor: x.paidMinor,
            title: e.title,
          ),
];

/// What [amountMinor] from a member pays of their [parts] (oldest first,
/// each up to what is open; T13's `applyPayment`): the parts with what each
/// takes. The rest is the caller's (a settle-up).
List<(GroupPart, int)> partsPaidBy(List<GroupPart> parts, int amountMinor) {
  final applied = applyPayment([for (final (i, x) in parts.indexed) ('$i', x.openMinor)], amountMinor).applied;
  return [
    for (final (i, x) in parts.indexed)
      if (applied['$i'] case final take? when take > 0) (x, take),
  ];
}

/// What [Groups.settle] did, so it can be undone.
final class SettledLine {
  const SettledLine({this.parts = const [], this.entryId, this.entryMinor = 0, required this.amountMinor});

  /// Shares it paid (the payment, the person, what it applied, and what
  /// was paid of the share after).
  final List<({String txnId, int personId, int appliedMinor, int paidAfter})> parts;

  /// The settle-up entry for the rest, if any, and its amount.
  final String? entryId;
  final int entryMinor;
  final int amountMinor;
}

/// The groups feature as a screen gets it.
final class Groups {
  Groups({
    required this.actions,
    required this.splits,
    this.reminders,
    this.payLinks,
    this.sharer,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final GroupActions actions;

  /// Shares a group's summary as text (T12's share path); null: no Share.
  final TextSharer? sharer;

  /// Part payments on shares (T13's API) and the people foundation.
  final SplitActions splits;

  /// Reminding a member who owes the owner (T12); null: no Remind.
  final Reminders? reminders;

  /// Opens a UPI app to pay a friend; null: no Pay.
  final PayLinkOpener? payLinks;
  final DateTime Function() now;

  People? get people => splits.people;

  /// Records [line] of [g] as paid, in one go (all or nothing). Money a
  /// member paid the owner goes to their open parts of the owner's
  /// payments in the group first, oldest first (as a friend's payment does,
  /// T13: what is paid of each part, exact, compare-and-set); the rest, and
  /// every other line, is a settle-up entry the plan counts.
  Future<SettledLine> settle(GroupView g, SettleLine line) {
    final from = line.from;
    final parts = from != null && line.to == null ? partsPaidBy(openPartsIn(g, from), line.amountMinor) : const [];
    return actions.settleLine(
      g.id,
      from: line.from?.personId,
      to: line.to?.personId,
      amountMinor: line.amountMinor,
      at: now(),
      parts: [
        for (final (x, take) in parts)
          (txnId: x.txnId, personId: x.personId, deltaMinor: take, expectedPaid: x.paidMinor),
      ],
    );
  }

  /// Takes back what [s] recorded (each part only while it is still what
  /// [settle] left it at); what was taken back, in all (0: nothing, it
  /// changed since).
  Future<int> undo(SettledLine s) => actions.undoSettle(s);

  /// Deletes entry [id]. A settle-up a friend's payment made
  /// ([paybackEntryPrefix]) is that payment's: deleting it is the payment's
  /// Undo, which takes back the parts it paid too and keeps its record
  /// right (T14 review N4). Else the entry alone.
  Future<bool> deleteEntry(String id) async {
    final paybacks = splits.paybacks;
    if (id.startsWith(paybackEntryPrefix) && paybacks != null) {
      final creditId = id.substring(paybackEntryPrefix.length);
      if (await paybacks.log.read(creditId) != null) return await paybacks.undo(creditId) > 0;
    }
    return actions.deleteGroupEntry(id);
  }

  /// The pay link for [line] (the owner pays [to]) to [to]'s UPI id: the
  /// exact amount, the group's name as the note. Null when they have no
  /// UPI id remembered.
  static UpiLink? payLink(GroupView g, SettleLine line, KnownPerson to) {
    if (!line.youPay || to.vpas.isEmpty) return null;
    final vpa = ([...to.vpas]..sort()).first;
    return UpiLink(
      payee: vpa,
      payeeName: to.name,
      amountMinor: line.amountMinor,
      note: SplitReminder.shortNote(g.name),
    );
  }

  /// What a reminder asks for in [g]: the line's amount, for the group;
  /// when what they owe overall ([overallMinor], their balance with the
  /// owner) is less (the owner owes them elsewhere), that net, said so
  /// (T12: never ask for more than is owed). Null when they owe nothing
  /// overall.
  static ReminderFor? reminderFor(GroupView g, SettleLine line, {int? overallMinor}) {
    if (overallMinor != null && overallMinor <= 0) return null;
    if (overallMinor != null && overallMinor < line.amountMinor) {
      return ReminderFor(amountMinor: overallMinor, about: netAbout, whole: true);
    }
    return ReminderFor(amountMinor: line.amountMinor, about: g.name, whole: true);
  }

  /// Everyone [g]'s reminder to the group asks (F6, [GroupReminder]): each
  /// member whose line pays the owner, for what [reminderFor] asks of them
  /// one by one (their balance with the owner from [people], insights'
  /// net: never more than they owe overall), in the plan's order. A member
  /// who owes nothing overall is left out.
  static List<GroupAsk> asks(GroupView g, List<PersonBalance> people) => [
    for (final line in g.figures.lines)
      if ((line.from, line.youGet) case (final from?, true))
        if (reminderFor(
              g,
              line,
              overallMinor: people.where((b) => b.personId == from.personId).firstOrNull?.amountMinor ?? line.amountMinor,
            )
            case final what?)
          GroupAsk(personId: from.personId, name: from.name, what: what),
  ];
}
