/// Ask once (T7): a new business landing in Other gets one question, "Acme
/// Cafe → Food?", with category buttons on the notification. A thin layer
/// over the foundations (ADR-005): candidates from the payments the screens
/// list and payee memory (F2), the question through `NudgeCenter` (F3, kind
/// `askCategory`: one an hour, quiet hours, lock-screen redaction), its tap
/// through a route (F4) and its buttons through nudge actions
/// (`nudge_actions.dart`); the likely categories from insights (F1). Decided
/// by jobs only: the insights job asks after a ledger change, the `ask` job
/// asks the next one when the hour is up; screens only cancel a question
/// the user answered in the app ([askAnswered]).
library;

import 'package:money_domain/money_domain.dart' show formatInr;

import 'insights.dart';
import 'jobs/job_kind.dart';
import 'nudges/nudge.dart';
import 'nudges/nudge_actions.dart';
import 'nudges/nudge_center.dart';
import 'payee.dart';
import 'payee_memory.dart';
import 'prefs.dart';
import 'routes.dart';
import 'snapshot.dart';

/// The payment asked about is at most this old (a question about last
/// month's coffee is noise; the kind's held copies go stale as fast).
const askRecentFor = Duration(days: 7);

/// The payee's first listed payment is at most this old: a payee paid for
/// months without a choice is not new.
const askNewFor = Duration(days: 30);

/// Categories never offered or guessed: not what a shop is (income, other)
/// or never a shop's (transfers, investments: their payees are excluded).
const _notAsked = {Category.other, Category.income, Category.transfers, Category.investments};

/// The buttons offered when the ledger says little: everyday spending first.
const _fallbackOrder = [
  Category.food,
  Category.groceries,
  Category.shopping,
  Category.transport,
  Category.bills,
  Category.subscriptions,
];

/// A payee to ask about: its newest payment ([txnId], the tap opens its
/// category picker), the [guess] shown in the title (null: none) and the
/// [options] on the buttons (guess first).
final class AskCandidate {
  const AskCandidate({
    required this.payee,
    required this.name,
    required this.txnId,
    required this.at,
    required this.amountMinor,
    required this.guess,
    required this.options,
  });
  final PayeeRef payee;
  final String name;
  final String txnId;
  final DateTime at;
  final int amountMinor;
  final Category? guess;
  final List<Category> options;

  @override
  String toString() => 'AskCandidate(${payee.key})';
}

/// The nudge's tag and dedupe key for [payee] (only spends are asked).
String askTag(PayeeRef payee) => 'ask:${payee.key}';

/// The payee an ask nudge's [tag] is about, or null.
PayeeRef? payeeOfAskTag(String tag) => tag.startsWith('ask:') ? PayeeRef.named(tag.substring(4), credit: false) : null;

/// A category button's action id (`cat:food`).
String categoryAction(Category c) => 'cat:${c.name}';

/// The category a button's action id names, or null (not one; income).
Category? categoryOfAction(String id) => id.startsWith('cat:')
    ? Category.values.where((c) => c.name == id.substring(4) && c != Category.income).firstOrNull
    : null;

/// The spending categories the user uses most: insights' count of spends by
/// category over the last 90 days (most first, ties by key), then
/// [_fallbackOrder]; never [_notAsked].
List<Category> likelyCategories(List<Payment> payments, {required DateTime now}) {
  final counted = evaluate(
    SpendQuery(
      period: Period.custom(DateTime(now.year, now.month, now.day - 90), now.add(const Duration(seconds: 1))),
      measure: Measure.count,
      groupBy: GroupBy.category,
      excludeCategories: {for (final c in _notAsked) c.name},
    ),
    payments,
  ).groups;
  return {
    for (final g in counted) ?Category.values.where((c) => c.name == g.key).firstOrNull,
    ..._fallbackOrder,
  }.where((c) => !_notAsked.contains(c)).toList();
}

/// Who to ask about, most recent first: payees of spends ([txns], as the
/// screens list them) whose newest payment shows [Category.other] (the
/// user's choice, the model's and the keyword table's all gave nothing),
/// and who are
/// - new: no stored profile in [stored] (payee memory's choices, found by
///   name or by a raw counterparty, so a renamed payee is not new), never
///   asked (asking stores a profile with `askedCategoryAt`), no category
///   chosen on any of their payments, first paid within [askNewFor], and
///   the newest payment within [askRecentFor];
/// - a business ([looksLikeBusiness]: the model named them; never a person,
///   never a masked "UPI ••0101");
/// - never transfers or investments (none of their payments shows one).
/// Hand entries without a payee have no [Txn.payeeRef]: never asked.
List<AskCandidate> askCandidates(List<Txn> txns, Map<PayeeRef, PayeeChoices> stored, {required DateTime now}) {
  final byPayee = <PayeeRef, List<Txn>>{};
  for (final t in txns) {
    final p = t.payeeRef;
    if (t.credit || p == null || t.id == null || t.at.isAfter(now)) continue;
    (byPayee[p] ??= []).add(t);
  }
  List<Category>? likely;
  final out = <AskCandidate>[];
  for (final MapEntry(key: payee, value: list) in byPayee.entries) {
    if (stored.containsKey(payee)) continue;
    list.sort((a, b) => b.at.compareTo(a.at));
    final newest = list.first;
    if (newest.category != Category.other || now.difference(newest.at) > askRecentFor) continue;
    if (now.difference(list.last.at) > askNewFor) continue;
    if (list.any((t) => t.categoryChosen || t.category == Category.transfers || t.category == Category.investments)) {
      continue;
    }
    if (isMaskedPayee(newest.title) || !looksLikeBusiness(newest.payee, merchant: newest.merchant)) continue;
    // Another of their payments the model (or the keyword table) placed.
    final guess = list.map((t) => t.category).where((c) => !_notAsked.contains(c)).firstOrNull;
    likely ??= likelyCategories(paymentsOf(txns), now: now);
    out.add(
      AskCandidate(
        payee: payee,
        name: newest.title,
        txnId: newest.id!,
        at: newest.at,
        amountMinor: newest.amountMinor,
        guess: guess,
        options: [?guess, ...likely.where((c) => c != guess)].take(NudgeAction.maxActions).toList(),
      ),
    );
  }
  out.sort((a, b) => a.at != b.at ? b.at.compareTo(a.at) : a.payee.key.compareTo(b.payee.key));
  return out;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The question about [c]: "Acme Cafe → Food?" (or "Acme Cafe: which
/// category?"), the payment in the body (the lock screen shows the kind's
/// redacted line instead), a tap opening the payment's category picker,
/// and a button per option.
Nudge askNudge(AskCandidate c, {required DateTime now}) {
  final amount = formatInr(c.amountMinor).replaceFirst(RegExp(r'\.00$'), '');
  final at = c.at.toLocal();
  return Nudge(
    kind: NudgeKind.askCategory,
    title: c.guess == null ? '${c.name}: which category?' : '${c.name} → ${c.guess!.label}?',
    body: '$amount on ${at.day} ${_months[at.month - 1]}. Your pick sorts every payment to them.',
    dedupeKey: askTag(c.payee),
    route: TxnRoute(c.txnId, section: TxnSection.category),
    createdAt: now,
    actions: [for (final o in c.options) NudgeAction(categoryAction(o), o.label)],
  );
}

/// Asks about the most recent candidate, at most one an hour (the kind's
/// rate limit), and schedules the `ask` job for the rest. Run by the
/// insights job after a ledger change and by the `ask` job.
class AskOnce {
  AskOnce({required this.center, required this.payees, required this.jobs});
  final NudgeCenter center;

  /// Payee memory's writes: `markAsked` once a question is shown or held.
  final PayeeActions payees;
  final JobScheduler jobs;

  static const kind = NudgeKind.askCategory;

  /// The outcome of the one question posted, or null when none was (the
  /// kind is off, nobody to ask, or one is still held for quiet hours).
  Future<NudgeOutcome?> run(List<Txn> txns, Map<PayeeRef, PayeeChoices> stored, {required DateTime now}) async {
    if (!await center.prefs.read(Prefs.nudgeOn(kind))) return null;
    final candidates = askCandidates(txns, stored, now: now);
    if (candidates.isEmpty) return null;
    // One held for quiet hours shows when they end; the next after its hour.
    if (await center.heldUntil(kind) case final held?) {
      await jobs.schedule(JobKind.ask, held.add(kind.rateWindow));
      return null;
    }
    final first = candidates.first;
    final outcome = await center.post(askNudge(first, now: now));
    final asked = switch (outcome) {
      // Shown, held, or shown before (a run cut before its mark).
      NudgeOutcome.shown || NudgeOutcome.deferred || NudgeOutcome.duplicate => true,
      _ => false,
    };
    if (asked) await payees.markAsked(first.payee);
    final waiting = candidates.length - (asked ? 1 : 0);
    if (waiting > 0 && (asked || outcome == NudgeOutcome.rateLimited)) {
      final from = outcome == NudgeOutcome.deferred ? await center.heldUntil(kind) ?? now : now;
      await jobs.schedule(JobKind.ask, from.add(kind.rateWindow));
    }
    return outcome;
  }
}

/// The user answered (or changed) [payee]'s category in the app: their
/// question, shown or held, goes. Never throws (a notification left up is
/// not worth failing the user's change).
Future<void> askAnswered(NudgeCenter center, PayeeRef payee) async {
  if (payee.credit) return;
  try {
    await center.cancel(NudgeKind.askCategory, askTag(payee));
  } on Object {
    // Nothing shown, or no notifications in this build.
  }
}

/// A category button tapped on a question ([NudgeActionHandler] for
/// `askCategory`): the category for every payment to the payee, through
/// payee memory. Idempotent (the same choice written again). A tap that
/// names no payee or category is ignored (then deleted).
final class AskCategoryAnswers implements NudgeActionHandler {
  const AskCategoryAnswers(this.payees);
  final PayeeActions payees;

  @override
  Future<void> apply(TappedAction tap) async {
    final payee = payeeOfAskTag(tap.tag);
    final category = categoryOfAction(tap.action);
    if (payee == null || category == null) return;
    await payees.chooseCategory(payee, category);
  }
}
