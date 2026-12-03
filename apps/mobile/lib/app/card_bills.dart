/// Card bills (T11): what each credit card's bill is, whether it is paid,
/// and the reminders, as a thin layer over the foundations (ADR-005).
///
/// - The bill (card, total, minimum, due date) is read by code from the
///   card's statement or bill-due message and agreed by the model
///   (`cardBillReading`, ADR-003); the ledger keeps it on the message's
///   reading (`LedgerStore.cardBills`).
/// - How much was paid is insights' [billStatus] over the same payments the
///   screens list: a payment that pays the card (`Txn.paysCard`), the bank's
///   debit and the card's "payment received" counted once.
/// - "Paid" by hand (the notification's button, the bill's sheet) is payee
///   memory's flag on the card ([cardBillPayee], `billPaid:<due date>`).
/// - Reminders are [Nudge]s the reminders job posts through `NudgeCenter`
///   (kind [NudgeKind.billDue]); they open [BillRoute].
///
/// Pure Dart over the app's types: the preview uses it too.
library;

import 'insights.dart';
import 'jobs/job_plan.dart' show dayKey;
import 'nudges/nudge.dart';
import 'nudges/nudge_actions.dart';
import 'nudges/nudge_center.dart';
import 'payee_memory.dart';
import 'routes.dart';
import 'subscriptions.dart' show dayMonth, inr, relativeDay;

/// A bill as one message gave it (the loader's input; the ledger's
/// `CardBillRecord`, or the preview's sample).
final class BillSeen {
  const BillSeen({
    required this.messageId,
    required this.card,
    required this.totalMinor,
    this.minimumMinor,
    required this.dueOn,
    required this.at,
    this.issuer,
    this.checked = true,
  });
  final String messageId;

  /// The model agreed it is a bill; false: read by code alone, provisional
  /// (`CardBill.checked`).
  final bool checked;

  /// The card's last four digits.
  final String card;
  final int totalMinor;
  final int? minimumMinor;
  final DateTime dueOn;

  /// When the message came.
  final DateTime at;

  /// The card issuer's short name ("HDFC"), when the sender is known.
  final String? issuer;
}

/// A card bill as the screens and the reminders show it.
final class CardBillView {
  const CardBillView({
    required this.card,
    this.issuer,
    required this.totalMinor,
    this.minimumMinor,
    required this.dueOn,
    required this.from,
    this.status = const BillStatus(paidMinor: 0, paymentIds: [], state: BillState.due),
    this.markedPaidAt,
    this.messageIds = const [],
    this.latest = true,
    this.checked = true,
  });

  final String card;
  final String? issuer;
  final int totalMinor;
  final int? minimumMinor;

  /// The due date (a local calendar day).
  final DateTime dueOn;

  /// When the bill came (its first message): payments from then on pay it.
  final DateTime from;

  /// What the payments paid (insights' [billStatus]).
  final BillStatus status;

  /// When the user said it is paid (by hand), if they did.
  final DateTime? markedPaidAt;

  /// The messages that gave it (statement, reminders).
  final List<String> messageIds;

  /// The card's newest bill (an older one is superseded).
  final bool latest;

  /// The model agreed with its newest message; false: read by code alone
  /// (its answer was unusable or not there yet), shown as "Not checked".
  final bool checked;

  /// `2391:2026-12-15`: one bill.
  String get key => '$card:${dayKey(dueOn)}';

  /// Its reminders' tag (both reminders share it: the second replaces the
  /// first) and what a "Paid" tap names.
  String get tag => billTagOf(card, dueOn);

  /// "HDFC card ••2391", or "Card ••2391".
  String get title => issuer == null ? 'Card ••$card' : '$issuer card ••$card';

  bool get markedPaid => markedPaidAt != null;

  /// Paid (by the payments, at least the minimum; or the user said so): no
  /// reminder. Under Upcoming only when marked by hand, until its due date
  /// ([upcomingBills]).
  bool get settled => markedPaid || status.settled;

  /// Left to pay: the total less what the payments paid (never below 0).
  int get leftMinor => status.paidMinor >= totalMinor ? 0 : totalMinor - status.paidMinor;

  /// The route that opens its sheet.
  BillRoute get route => BillRoute(card, dueOn);

  CardBillView withMark(DateTime? at) => CardBillView(
    card: card,
    issuer: issuer,
    totalMinor: totalMinor,
    minimumMinor: minimumMinor,
    dueOn: dueOn,
    from: from,
    status: status,
    markedPaidAt: at,
    messageIds: messageIds,
    latest: latest,
    checked: checked,
  );
}

const billTagPrefix = 'bill:';

/// `bill:2391:2026-12-15`: the reminders' tag of the bill of [card] due
/// [dueOn].
String billTagOf(String card, DateTime dueOn) => '$billTagPrefix$card:${dayKey(dueOn)}';

/// The user answered a bill in the app ([paid]: marked it paid, else took
/// that back): taps on its reminder not applied yet are dropped (the later
/// answer wins), and a paid one's reminder is taken back. Never throws.
Future<void> billAnswered(NudgeCenter center, String tag, {NudgeActionInbox? taps, required bool paid}) async {
  try {
    await taps?.dropFor(NudgeKind.billDue, tag);
  } on Object {
    // A tap applied later marks it paid again: harmless, undone the same way.
  }
  if (!paid) return;
  try {
    await center.cancel(NudgeKind.billDue, tag);
  } on Object {
    // Nothing shown, or no notifications in this build.
  }
}

/// The (card, due date) a reminder's tag names, or null.
(String, DateTime)? billOfTag(String tag) {
  final m = RegExp(r'^bill:(\d{4}):(\d{4})-(\d{2})-(\d{2})$').firstMatch(tag);
  if (m == null) return null;
  final (y, mo, d) = (int.parse(m.group(2)!), int.parse(m.group(3)!), int.parse(m.group(4)!));
  final day = DateTime(y, mo, d);
  return day.month == mo && day.day == d ? (m.group(1)!, day) : null;
}

/// "HDFC" for "HDFC Bank", "SBI" for "SBI Card".
String? shortIssuer(String? name) => name?.replaceFirst(RegExp(r'\s+(Bank|Card)$'), '');

/// Payee memory's payee for a card's bills: its "Paid" marks are flags on it.
PayeeRef cardBillPayee(String card) => PayeeRef.named('Card bill ••$card', credit: false)!;

/// The flag payee memory stores "the bill due [dueOn] is paid" under.
String billPaidFlag(DateTime dueOn) => '$billPaidPrefix${dayKey(dueOn)}';

const billPaidPrefix = 'billPaid:';

/// The bills [seen] gave, one per card and due date, each with what
/// [payments] paid ([billStatus]) and the user's mark ([marks], by
/// [CardBillView.key]). Newest due date first.
///
/// The figures are the newest message's (its minimum, else the newest one
/// given). Payments count from the newest statement: the newest message
/// whose total differs from the one before it (a reminder repeating the
/// total, with or without a minimum, does not restart the cycle; one after
/// a part payment that gives what is left does, so that payment is not
/// counted against the smaller total again; T11 review M10, R1), until the
/// card's next bill came.
List<CardBillView> cardBillsOf(
  List<BillSeen> seen,
  List<Payment> payments, {
  Map<String, DateTime> marks = const {},
}) {
  final byBill = <String, List<BillSeen>>{};
  for (final s in seen) {
    (byBill['${s.card}:${dayKey(s.dueOn)}'] ??= []).add(s);
  }
  final firsts = <(String, DateTime, List<BillSeen>)>[];
  for (final group in byBill.values) {
    group.sort((a, b) => a.at.compareTo(b.at));
    var from = group.first.at;
    for (final (i, s) in group.indexed.skip(1)) {
      final before = group[i - 1];
      if (s.totalMinor != before.totalMinor) from = s.at;
    }
    firsts.add((group.first.card, from, group));
  }
  // Oldest first per card, so each knows when the next one came.
  firsts.sort((a, b) => a.$2.compareTo(b.$2));
  final out = <CardBillView>[];
  for (final (i, (card, from, group)) in firsts.indexed) {
    final next = firsts.skip(i + 1).where((f) => f.$1 == card).firstOrNull;
    final newest = group.last;
    final min = newest.minimumMinor ?? group.map((s) => s.minimumMinor).nonNulls.lastOrNull;
    final due = CardBillDue(
      card: card,
      totalMinor: newest.totalMinor,
      minimumMinor: min != null && min <= newest.totalMinor ? min : null,
      dueOn: newest.dueOn,
      from: from,
      until: next?.$2,
    );
    final view = CardBillView(
      card: card,
      issuer: group.map((s) => s.issuer).nonNulls.lastOrNull,
      totalMinor: due.totalMinor,
      minimumMinor: due.minimumMinor,
      dueOn: newest.dueOn,
      from: from,
      status: billStatus(due, payments),
      messageIds: [for (final s in group) s.messageId],
      latest: next == null,
      checked: newest.checked,
    );
    out.add(view.withMark(marks[view.key]));
  }
  out.sort((a, b) => b.dueOn.compareTo(a.dueOn));
  return out;
}

/// An unpaid bill shows under Upcoming from when it comes until this long
/// after its due date ("Was due 15 Dec"), unless the card's next bill came.
const billOverdueShownFor = 30;

/// The bills Upcoming shows at [now]: each card's newest bill, not paid by
/// the payments, due at most [billOverdueShownFor] days ago; one marked
/// paid by hand stays until its due date ("Marked paid"), so a mistaken
/// "Paid" tap can be undone from its sheet (T11 review I2). Soonest first.
List<CardBillView> upcomingBills(List<CardBillView> bills, DateTime now) => [
  for (final b in bills)
    if (b.latest && !b.status.settled)
      if (daysBetween(now, b.dueOn) case final d when b.markedPaid ? d >= 0 : d >= -billOverdueShownFor) b,
]..sort((a, b) => a.dueOn.compareTo(b.dueOn));

// --- reminders (the reminders job) ------------------------------------------------

/// The first reminder comes this many days before the due date (and, if a
/// morning was missed, on a later morning before it).
const billNoticeDays = 3;

/// The reminders job's card bill nudges for the morning of [morning], at
/// [now]: for each card's newest bill not settled,
///
/// - one from [billNoticeDays] to 1 day before it is due ("Card bill
///   ₹12,340 due in 3 days"), keyed `bill:<card>:<due date>`;
/// - one on the due day if it is still unpaid ("… due today"), keyed
///   `bill:<card>:<due date>:day`;
///
/// both tagged [CardBillView.tag] (the second replaces the first on screen),
/// with a "Paid" button ([billPaidAction]) and opening the bill's sheet.
/// Stateless: NudgeCenter's dedupe shows each once.
List<Nudge> billNudges(List<CardBillView> bills, {required DateTime morning, required DateTime now}) => [
  for (final b in bills)
    if (b.latest && !b.settled)
      if (daysBetween(morning, b.dueOn) case final d when d >= 0 && d <= billNoticeDays)
        Nudge(
          kind: NudgeKind.billDue,
          title: 'Card bill ${inr(b.leftMinor)} due ${relativeDay(b.dueOn, morning)}',
          body: [
            b.title,
            'due ${dayMonth(b.dueOn)}',
            if (b.status.paidMinor > 0) '${inr(b.status.paidMinor)} paid',
            if (b.minimumMinor case final min? when b.status.paidMinor == 0) 'minimum ${inr(min)}',
          ].join(' · '),
          dedupeKey: d == 0 ? '${b.tag}:day' : b.tag,
          tag: b.tag,
          priority: d == 0 ? NudgePriority.high : NudgePriority.normal,
          route: b.route,
          actions: [NudgeAction(billPaidAction, 'Paid')],
          createdAt: now,
        ),
];

/// The "Paid" button's id.
const billPaidAction = 'paid';

/// Tags of the reminders to take back at [now]: bills settled (a payment
/// posted, or the user said paid) whose reminders may still be on screen
/// (due from a week ago to [billNoticeDays] ahead). Called after each
/// insights run, so a payment that posts clears its reminder.
List<String> settledBillTags(List<CardBillView> bills, DateTime now) => [
  for (final b in bills)
    if (b.settled)
      if (daysBetween(now, b.dueOn) case final d when d >= -7 && d <= billNoticeDays) b.tag,
];

/// Tags of reminders shown for bills no longer in [bills] (the model later
/// disagreed, or the message was marked "not a payment"), from the
/// reminders' dedupe keys [sentKeys] (`bill:<card>:<due>`, `…:day`); due
/// from a week ago on, like [settledBillTags].
List<String> vanishedBillTags(Iterable<String> sentKeys, List<CardBillView> bills, DateTime now) {
  final live = {for (final b in bills) b.tag};
  final out = <String>{};
  for (final k in sentKeys) {
    final tag = k.endsWith(':day') ? k.substring(0, k.length - 4) : k;
    final bill = billOfTag(tag);
    if (bill == null || live.contains(tag)) continue;
    if (daysBetween(now, bill.$2) >= -7) out.add(tag);
  }
  return [...out];
}

/// The write side: the user says a bill is paid (or takes it back), one
/// small saved-state write (ADR-002); its reminder is taken back.
abstract interface class CardBillActions {
  /// Marks the bill of [card] due [dueOn] paid by hand; [paid] false is
  /// the Undo.
  Future<void> setBillPaid(String card, DateTime dueOn, {required bool paid});
}

/// "Paid" on a bill's reminder (decisions.md "Nudge actions"): marks the
/// bill its tag names paid. Idempotent. Acts from the lock screen too (the
/// owner's choice; it is undone from the bill's sheet).
final class BillPaidAnswers implements NudgeActionHandler {
  const BillPaidAnswers(this.actions);
  final CardBillActions actions;

  @override
  Future<void> apply(TappedAction tap) async {
    final bill = billOfTag(tap.tag);
    if (bill == null || tap.action != billPaidAction) return;
    await actions.setBillPaid(bill.$1, bill.$2, paid: true);
  }
}
