import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:money_domain/money_domain.dart' show PersonHandles, isVpa;
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';

import '../app/ask_once.dart' show askAnswered;
import '../app/budgets.dart' show BudgetActions;
import '../app/card_bills.dart';
import '../app/entry_actions.dart';
import '../app/groups.dart';
import '../app/insights.dart'
    show AnomalyReason, MonthlyBudget, MoveDecision, MoveLeg, OwnMoves, coverageShare, monthToDate, pairOwnMoves, paymentsOf;
import '../app/insights.dart' as app show personKey;
import '../app/jobs/job_kind.dart';
import '../app/jobs/job_runner.dart' show JobLog;
import '../app/jobs/saved_insights.dart';
import '../app/money_source.dart';
import '../app/nudges/nudge_actions.dart';
import '../app/nudges/nudge_center.dart';
import '../app/own_moves.dart';
import '../app/paybacks.dart';
import '../app/perf/perf_log.dart';
import '../app/payee.dart';
import '../app/payee_memory.dart';
import '../app/people.dart';
import '../app/category_actions.dart' show CategoryForgetting;
import '../app/own_categories.dart' show useCategoryPrefs;
import '../app/prefs.dart';
import '../app/quick_labels.dart';
import '../app/reminders.dart';
import '../app/review_actions.dart';
import '../app/share.dart';
import '../app/snapshot.dart';
import '../app/statements.dart' show StatementAlreadyRecorded;
import '../app/split_actions.dart';
import '../app/subscriptions.dart' show SnapshotSubscriptions;
import '../app/txn_detail.dart';
import '../app/unusual_charges.dart';
import 'capture_api.dart';
import 'capture_kv.dart' show CaptureJobScheduler, CaptureKeyValueStore, prefsOf;
import 'ledger.dart';
import 'off_ui.dart';
import 'statement_figures.dart';
import 'track_from.dart';

/// How far back an upcoming item's message may be and still show under
/// Upcoming. The ledger knows when the reminder came, not when the charge is
/// due (dates in message text are not parsed), and an item stays after the
/// charge posts; a reminder usually comes a few days before.
const upcomingWindow = Duration(days: 7);

/// How far from a held message a payment may be and still be offered as
/// "Same" (statement dates are days; see `statementWindow`).
const heldCandidateWindow = Duration(days: 3);

/// The screens' snapshot from saved ledger state (reads only, ADR-002).
/// Only what happened at or after [trackFrom] counts (the Track-from date);
/// months and days are local to [now]. The figures are insights'
/// [monthToDate] over posted transactions only, each once: debits are spend,
/// credits income; "last month" is like for like and null unless it was
/// tracked from its 1st.
///
/// Review lists the ledger's review decisions, then held readings
/// (`needsReview`, skipped by the ledger). With [modelInstalled], a hold by
/// the basic parser that the model has not read yet is [ReviewKind.waiting]
/// (shown apart, not counted): the model's reading may settle it. The basic
/// parser's amount-less "not a completed transaction" holds are
/// [ReviewKind.held] (see [heldBack]).
Future<MoneySnapshot> snapshotFromLedger(
  LedgerStore ledger, {
  required DateTime trackFrom,
  required DateTime now,
  bool modelInstalled = false,
  Future<Map<String, String>> Function(List<String> messageIds)? textsOf,
  String? lastEntryAccount,
  List<MonthlyBudget> budgets = const [],
  List<SavedRecurrence> recurrences = const [],
  bool recurrencesSaved = true,
  Map<int, DateTime> remindedAt = const {},
  Iterable<PaybackRecord> paybacks = const [],
  Map<String, UnusualRecord> unusual = const {},
  Map<String, PaymentLabel> labels = const {},
  List<QuickLabel> quickLabels = const [],
  String? ownUpiId,
}) async {
  final today = DateTime(now.year, now.month, now.day);
  final posted = await ledger.postedBetween(since: trackFrom);
  final known = await ledger.accounts();
  // Card bills (T11): the bills messages gave, and the user's own cards (a
  // card the ledger has an account for, or one with a bill).
  final billRecords = await ledger.cardBills(since: trackFrom);
  final ownCards = {for (final a in known) ?a.mask, for (final b in billRecords) b.bill.card};
  final people = await ledger.people();
  final stored = {for (final x in await ledger.splits()) x.txnId: x};
  // Friends' payments that settled shares, and suggestions (T13).
  final paid = paybackMarks(paybacks, names: {for (final p in people) p.id: p.name});
  // Categories chosen for one payment (no payee), and payee memory for the
  // payees of the payments listed.
  final choices = await ledger.categoryChoices();
  // The owner's notes on payments (F5), one read.
  final notes = await ledger.paymentNotes();
  final payeeChoices = await payeeChoicesOf(ledger, [for (final p in posted) ?payeeRefOf(p)]);
  // Quick labels (T20): a payment's own label, else the name remembered for
  // the UPI id it was paid to (payee memory keyed by that id); a labelled
  // payment's payee is the label, whose stored choices are read too.
  final upiPayees = {
    for (final p in posted)
      if (p.manual == null) p.txn.id: ?_upiPayeeOf(p),
  };
  if (upiPayees.isNotEmpty) payeeChoices.addAll(await payeeChoicesOf(ledger, upiPayees.values.toSet()));
  final labelled = <String, TxnLabel>{
    for (final p in posted)
      p.txn.id: ?labelFor(
        record: labels[p.txn.id],
        amountMinor: p.txn.amountMinor,
        paidAt: p.txn.occurredAt.toLocal(),
        payee: upiPayees[p.txn.id],
        stored: upiPayees[p.txn.id] == null ? null : payeeChoices[upiPayees[p.txn.id]],
        byHand: p.manual != null,
      ),
  };
  final labelRefs = {
    for (final p in posted)
      if (labelled[p.txn.id] case final l?) ?PayeeRef.named(l.name, credit: p.txn.direction == Direction.credit),
  };
  if (labelRefs.isNotEmpty) {
    payeeChoices.addAll({
      for (final MapEntry(:key, :value) in (await payeeChoicesOf(ledger, labelRefs)).entries)
        if (!payeeChoices.containsKey(key)) key: value,
    });
  }

  var txns = <Txn>[];
  // "Not a payment" for a payee: its payments read from messages leave the
  // lists (all, or from when it was said); counted for Settings.
  final hiddenCounts = <PayeeRef, (String, int)>{};
  for (final p in posted) {
    final t = p.txn;
    final at = t.occurredAt.toLocal();
    final credit = t.direction == Direction.credit;
    final name = _nameOf(p);
    final payee = payeeRefOf(p);
    final entry = p.manual;
    if (payee != null && entry == null && (payeeChoices[payee]?.hides(at) ?? false)) {
      final (shown, n) = hiddenCounts[payee] ?? (payeeChoices[payee]?.displayName ?? name ?? payee.key, 0);
      hiddenCounts[payee] = (shown, n + 1);
      continue;
    }
    final paysCard = ownCardPaid(p, ownCards);
    final label = labelled[t.id];
    // A name given to it alone keeps its payee's choices.
    final labelRef = label == null || label.nameOnly ? null : PayeeRef.named(label.name, credit: credit);
    final derivedChoices = payee == null ? null : payeeChoices[payee];
    // A labelled payment's payee is the label: its choice first, then the
    // one remembered for the UPI id.
    final rememberedChoices = label?.payee == null ? null : payeeChoices[label!.payee];
    final payeeChoice = labelRef != null && payeeChoices[labelRef]?.category != null
        ? payeeChoices[labelRef]
        : rememberedChoices?.category != null
        ? rememberedChoices
        : derivedChoices;
    // The user's choice (for this payment, else for its payee) wins; then
    // the model's category; the keyword table is the fallback. An entry's
    // own choice (made without a payee) is keyed by the entry, so it
    // survives review and Undo.
    final (category, chosen) = shownCategory(
      forPayment: categoryNamed(choices[txnCategoryKey(t.id)] ?? (entry == null ? null : choices[entry.messageId])),
      payee: payeeChoice,
      // Code's own categories (owner 2026-12-07) come before the model's:
      // a cash withdrawal is Cash, a mandate's loan EMI or insurance
      // premium is Loans & EMIs. The owner's choices still win.
      suggested: p.cashWithdrawal
          ? Category.cash.name
          : p.loanPayment
          ? Category.loans.name
          : p.category,
      text: [?p.merchant, ?t.counterparty].join(' '),
      credit: credit,
    );
    // A name the owner gave the payee (Rename) over the message's; a
    // quick label still wins (labelledAs, below).
    final given = derivedChoices?.displayName?.trim();
    final shownName = given == null || given.isEmpty ? name : given;
    final txn = Txn(
      id: t.id,
      at: at,
      title: shownName ?? (credit ? 'Money received' : 'Payment'),
      named: shownName != null,
      payeeRef: payee,
      payee: t.counterparty,
      merchant: p.merchant,
      amountMinor: t.amountMinor,
      credit: credit,
      category: category,
      categoryChosen: chosen,
      account: accountLabel(p.account) ?? (entry?.accountId == cashAccountId ? 'Cash' : null),
      accountId: p.account?.id,
      statementOnly: p.statementOnly,
      source: sourceOf(p.readers),
      verified: t.verified,
      modelRead: p.readers.any((r) => r.startsWith('ai:')),
      upi: upiByReading(rail: p.rail, reference: t.reference, counterparty: t.counterparty),
      mandate: p.mandate || isMandateCounterparty(t.counterparty),
      paysCard: paysCard,
      // A card bill payment (T11) is a transfer: neither spend nor income.
      // A cash withdrawal is spend, in Cash (owner 2026-12-07).
      transfer: paysCard != null,
      cash: p.cashWithdrawal,
      split: txnSplitOf(stored[t.id]),
      payback: paid.paidBack[t.id],
      unusual: unusualMarkOf(
        unusual[t.id],
        labelRef == null ? derivedChoices : payeeChoices[labelRef] ?? rememberedChoices ?? derivedChoices,
        amountMinor: t.amountMinor,
        paidAt: at,
      ),
      entry: entry == null ? null : TxnEntry(id: entry.messageId, payee: entry.payee, accountId: entry.accountId),
      note: notes[t.id],
    );
    txns.add(label == null ? txn : txn.labelledAs(label));
  }
  // Moves between the owner's accounts (F4h): both legs are transfers;
  // ambiguous ones are questions on Review.
  final ownMoves = pairOwnMoves(
    [
      for (final p in posted)
        ?moveLegOf(
          p,
          ownCards,
          people: {for (final x in people) ...[x.name.trim().toLowerCase(), for (final v in x.vpas) v.toLowerCase()]},
          ownUpiId: ownUpiId,
        ),
    ],
    decisions: [
      for (final d in await ledger.ownMoveDecisions())
        MoveDecision(debitId: d.debitTxnId, creditId: d.creditTxnId, paired: d.paired),
    ],
  );
  txns = withMoves(txns, ownMoves, accounts: {for (final p in posted) p.txn.id: ?accountLabel(p.account)});
  // The quick labels each person-like payment's sheet offers (T20).
  txns = withLabelOptions(
    txns,
    quickLabels,
    stored: payeeChoices,
    people: [for (final x in people) PersonHandles(x.id, phone: x.phone, vpas: x.vpas)],
    names: [for (final x in people) x.name],
    ownUpiId: ownUpiId,
    now: now,
  );
  // The figures come from insights (ADR-005), over the same transactions
  // the screens list.
  final payments = paymentsOf(txns);
  final figures = monthToDate(payments, now: now, trackedFrom: trackFrom);

  // Each bill with what the payments paid (insights) and the user's marks
  // (payee memory's flags on the card).
  final cards = {for (final b in billRecords) b.bill.card};
  final cardProfiles = await ledger.payeeProfiles([for (final c in cards) payeeKeyOf(cardBillPayee(c))]);
  final marks = <String, DateTime>{
    for (final c in cards)
      if (cardProfiles[payeeKeyOf(cardBillPayee(c))] case final profile?)
        for (final f in profile.fine.entries)
          if (f.key.startsWith(billPaidPrefix)) '$c:${f.key.substring(billPaidPrefix.length)}': f.value.toLocal(),
  };
  final cardBills = cardBillsOf(
    [
      for (final b in billRecords)
        BillSeen(
          messageId: b.messageId,
          card: b.bill.card,
          totalMinor: b.bill.totalMinor,
          minimumMinor: b.bill.minimumMinor,
          dueOn: b.bill.dueOn,
          at: (b.occurredAt ?? now).toLocal(),
          issuer: shortIssuer(institutionName(b.institutionId)),
          checked: b.bill.checked,
        ),
    ],
    payments,
    marks: marks,
  );
  final billMessages = {for (final b in billRecords) b.messageId};

  final upcomingFrom = _later(trackFrom, today.subtract(upcomingWindow));
  // A bill's own messages show as the bill (with its due date), not again.
  final upcomingItems = [
    for (final u in await ledger.upcoming(since: upcomingFrom))
      if (!billMessages.contains(u.messageId)) u,
  ];
  final upcomingMerchants = await ledger.merchantSuggestions(upcomingItems.map((u) => u.messageId));
  String? named(UpcomingItem u) => displayPayee(u.counterparty, merchant: upcomingMerchants[u.messageId]);
  // The message text of the unnamed ones (a few at most), for "AutoPay".
  final unnamed = [
    for (final u in upcomingItems)
      if (named(u) == null) u.messageId,
  ];
  var texts = const <String, String>{};
  if (textsOf != null && unnamed.isNotEmpty) {
    try {
      texts = await textsOf(unnamed);
    } on Object catch (e) {
      debugPrint('Upcoming texts failed: ${e.runtimeType}');
    }
  }
  final upcoming = [
    for (final u in upcomingItems)
      UpcomingCharge(
        // A mandate reminder often names only its UMN: never shown as a name.
        title:
            named(u) ?? upcomingFallbackTitle(u.counterparty, institutionId: u.institutionId, text: texts[u.messageId]),
        amountMinor: u.amountMinor,
        noticed: u.occurredAt?.toLocal() ?? now,
        via: institutionName(u.institutionId) ?? 'Reminder',
        payeeKey: PayeeRef.named(named(u), credit: false)?.key,
      ),
  ];

  final inReview = await ledger.inReview(since: trackFrom);
  final accounts = {for (final a in known) a.id: a};
  final decided = await ledger.userDecisionsOf(inReview.map((r) => r.messageId));
  // Statement rows: the import each came in (its latest), and whether it
  // is unchecked (F4f).
  // Two queries however many rows wait (a match-only import can put
  // hundreds in Review: F4f review I3).
  final statementOf = <String, ({int id, bool unchecked})>{};
  if (inReview.any((r) => r.messageId.startsWith(statementMessagePrefix))) {
    final rowImports = await ledger.reviewRowImports();
    final imports = {for (final i in await ledger.statementImports()) i.id: i};
    for (final MapEntry(key: messageId, value: id) in rowImports.entries) {
      final imp = imports[id];
      if (imp == null) continue;
      statementOf[messageId] = (id: id, unchecked: imp.mode != StatementImportMode.checked || imp.checksFailed);
    }
  }
  final review = [
    for (final r in inReview)
      _reviewItem(r, decided: decided.containsKey(r.messageId), statement: statementOf[r.messageId], [
        for (final id in r.candidateTxnIds)
          // Only payments "Same as" can attach to (decide() refuses others).
          if (await ledger.txn(id) case final t?
              when t.state == TxnState.posted &&
                  t.amountMinor == r.observation.amountMinor &&
                  t.direction == r.observation.direction)
            _candidate(t, accounts),
      ]),
  ];
  final postedById = {for (final p in posted) p.txn.id: p};
  for (final q in ownMoves.questions) {
    final debit = postedById[q.debitId];
    if (debit == null) continue;
    review.add(
      moveQuestionItem(debit, [
        for (final id in q.creditIds)
          if (postedById[id] case final c?) _candidate(c.txn, accounts),
      ], accounts),
    );
  }
  for (final r in await ledger.heldForReview(since: trackFrom)) {
    final o = r.observation;
    final checked = o.amountChecked && o.amountMinor != null;
    final at = o.occurredAt;
    review.add(
      _heldItem(
        r,
        waiting: modelInstalled && r.reader == genericParserId,
        candidates: [
          if (checked && o.direction != null && at != null)
            for (final t in await ledger.postedMatching(
              amountMinor: o.amountMinor!,
              direction: o.direction!,
              from: at.subtract(heldCandidateWindow),
              to: at.add(heldCandidateWindow),
            ))
              _candidate(t, accounts),
        ],
      ),
    );
  }
  final settled = [
    for (final d in await ledger.decided(since: trackFrom))
      if (d.decision is NotPayment) _settledItem(d.record),
  ];

  // Splits: those of the payments listed, then the rest (a payment before
  // the Track-from date, or one no longer recorded: orphaned, never dropped).
  final splitPayments = [...txns.map((t) => t.splitPayment).nonNulls];
  final listed = {for (final p in splitPayments) p.txnId};
  for (final x in stored.values) {
    if (listed.contains(x.txnId)) continue;
    final t = await ledger.txn(x.txnId);
    final live = t != null && t.state == TxnState.posted;
    final credit = x.direction == Direction.credit;
    splitPayments.add(
      SplitPayment(
        txnId: x.txnId,
        title: displayPayee(t?.counterparty) ?? (credit ? 'Money received' : 'Payment'),
        at: t?.occurredAt.toLocal() ?? x.createdAt.toLocal(),
        credit: credit,
        split: txnSplitOf(x)!,
        orphaned: !live,
        amountMinor: live ? t.amountMinor : null,
      ),
    );
  }

  // Groups and trips (T14): their payments (splits in the group, from the
  // list above, so the figures and the rows agree) and members' entries.
  final groups = groupViewsOf(await ledger.groups(), await ledger.groupEntries(), splitPayments);

  return MoneySnapshot(
    hiddenPayees: [
      for (final MapEntry(key: ref, value: (name, n)) in hiddenCounts.entries)
        HiddenPayee(ref, name, all: payeeChoices[ref]!.hiddenAll, from: payeeChoices[ref]!.hiddenFrom, count: n),
    ],
    month: figures.month.start,
    spentMinor: figures.spentMinor,
    spentLastMonthMinor: figures.spentBeforeMinor,
    incomeMinor: figures.incomeMinor,
    dailySpendMinor: figures.daily,
    upcoming: upcoming,
    // Of each account's latest statement, the rows a message backs now
    // (F4g; never another import or a hand entry); null before any.
    coverage: coverageShare(latestStatementPeriods(await ledger.statementImports(), await ledger.statementCoverageCounts())),
    people: balancesOf(
      splitPayments,
      ids: {for (final p in people) app.personKey(p.name): p.id},
      remindedAt: remindedAt,
      paybacks: paid,
      groups: groups,
    ),
    groups: groups,
    knownPeople: [for (final p in people) p.name],
    txns: txns,
    review: review,
    settled: settled,
    trackedFrom: trackFrom,
    payeeChoices: payeeChoices,
    lastEntryAccount: lastEntryAccount,
    budgets: budgets,
    recurrences: recurrences,
    recurrencesSaved: recurrencesSaved,
    cardBills: cardBills,
    asOf: now,
    accounts: [
      const AccountChoice(cashAccountId, 'Cash'),
      for (final a in known)
        if (accountLabel(a) case final label?) AccountChoice(a.id, label),
    ],
  );
}

/// The user's own card whose bill [p] pays (T11), or null: its message says
/// it pays a card's bill (`PostedTxn.cardPayment`) and the card is one of
/// [ownCards] (a card the ledger knows: an account, or one with a bill).
/// The bank's debit names the card and comes from a known account that is
/// not the card; the card's "payment received" is on the card itself (its
/// account, or no account, when the text names the card). Such a payment
/// is a transfer, neither spend nor income: the card's purchases were
/// already counted (decisions.md, T11). Anything less certain stays spend
/// or income (T11 review I1, M5).
String? ownCardPaid(PostedTxn p, Set<String> ownCards) {
  final paid = p.cardPayment;
  if (paid == null) return null;
  final credit = p.txn.direction == Direction.credit;
  final mask = p.account?.mask;
  final card = paid.card ?? (credit ? mask : null);
  if (card == null || !ownCards.contains(card)) return null;
  if (credit) {
    // Money into a bank account that names a card is not the card's credit.
    return mask == null || mask == card ? card : null;
  }
  // A debit on the card itself, or from an account not known, may be a
  // purchase: never its bill.
  return mask == null || mask == card ? null : card;
}

/// The category stored as [name] (`Category.name`), if this build knows it.
Category? categoryNamed(String? name) => Category.byName(name);

/// Payee memory's stored choices for [payees] (one read): each found by its
/// name, else by one of its raw counterparties (the display name changed).
/// A name whose payments match different profiles by raw key gets the
/// newest, as the ledger's own rule.
Future<Map<PayeeRef, PayeeChoices>> payeeChoicesOf(LedgerStore ledger, Iterable<PayeeRef> payees) async {
  final keys = {for (final p in payees) payeeKeyOf(p): p};
  final found = await ledger.payeeProfiles(keys.keys);
  final best = <PayeeRef, PayeeRecord>{};
  for (final MapEntry(:key, value: profile) in found.entries) {
    final ref = keys[key]!;
    final had = best[ref];
    if (had == null ||
        had.key != ref.key &&
            (profile.key == ref.key ||
                profile.updatedAt.isAfter(had.updatedAt) ||
                (profile.updatedAt == had.updatedAt && profile.key.compareTo(had.key) < 0))) {
      best[ref] = profile;
    }
  }
  return {for (final MapEntry(:key, :value) in best.entries) key: payeeChoicesFrom(value)};
}

/// Quick labels' saved state for a snapshot (T20): the labelled payments'
/// records, the labels (Prefs) and the owner's own UPI id (never offered);
/// none when they cannot be read (payments then show unlabelled, and no
/// labels are offered).
Future<({Map<String, PaymentLabel> labels, List<QuickLabel> quickLabels, String? ownUpiId})> quickLabelState(
  CaptureApi api,
) async {
  try {
    final prefs = prefsOf(api);
    return (
      labels: await PaymentLabels(CaptureKeyValueStore(api)).all(),
      quickLabels: await prefs.read(Prefs.quickLabels),
      ownUpiId: await prefs.read(Prefs.ownerUpiId),
    );
  } on Object catch (e) {
    debugPrint('Quick labels not read: ${e.runtimeType}');
    return (labels: const <String, PaymentLabel>{}, quickLabels: const <QuickLabel>[], ownUpiId: null);
  }
}

/// Labelling's writes on the ledger (`quick_labels.dart`): the payment's
/// own category choice and payee memory, each its own transaction.
final class _LedgerLabelWrites implements LabelWrites {
  const _LedgerLabelWrites(this.store);
  final LedgerStore store;

  @override
  Future<Category?> paymentCategory(String txnId) async =>
      categoryNamed((await store.categoryChoices())[txnCategoryKey(txnId)]);

  @override
  Future<void> setPaymentCategory(String txnId, Category? category) =>
      store.chooseCategory(txnCategoryKey(txnId), category?.name);

  @override
  Future<PayeeChoices?> payeeChoices(PayeeRef payee) async => (await payeeChoicesOf(store, [payee]))[payee];

  @override
  Future<void> setPayeeName(PayeeRef payee, String? name) => store.setPayeeDisplayName(payeeKeyOf(payee), name);

  @override
  Future<void> setPayeeCategory(PayeeRef payee, Category? category) =>
      store.setPayeeCategory(payeeKeyOf(payee), category?.name);
}

/// [p] as the ledger keys it.
String? _nameOf(PostedTxn p) => displayPayee(p.txn.counterparty, merchant: p.merchant);

/// The payee memory key of a posted payment, as the screens list it (from
/// its derived name, never a display-name override), or null without a
/// payee.
PayeeRef? payeeRefOf(PostedTxn p) =>
    PayeeRef.named(_nameOf(p), credit: p.txn.direction == Direction.credit, raw: p.txn.counterparty);

/// The UPI id's own payee of a posted payment (`upiPayeeFor`), if it names one.
PayeeRef? _upiPayeeOf(PostedTxn p) => upiPayeeFor(p.txn.counterparty, credit: p.txn.direction == Direction.credit);

/// Payee memory upkeep: notes the raw counterparty of each posted payment
/// from [trackFrom] on on the profile stored under its name
/// (`notePayeeRawKeys`: writes only what is missing), so a later change of
/// display name still finds the user's choice. The app's load does it; a
/// job that may rename payees (a model re-read, the apply job) does it
/// first, so choices moved from schema 4 (no raw key) survive a re-read
/// that runs before the app is opened. Never throws; logs no content.
Future<void> notePostedPayees(LedgerStore ledger, {required DateTime trackFrom}) async {
  try {
    await ledger.notePayeeRawKeys([
      for (final p in await ledger.postedBetween(since: trackFrom))
        if (payeeRefOf(p) case final r?) payeeKeyOf(r),
    ]);
  } on Object catch (e) {
    debugPrint('Payee raw keys not noted: ${e.runtimeType}');
  }
}

PayeeKey payeeKeyOf(PayeeRef p) => PayeeKey(p.credit ? Direction.credit : Direction.debit, p.key, raw: p.raw);

/// A stored profile as payee memory reads it (a category or reason this
/// build does not know is left out).
PayeeChoices payeeChoicesFrom(PayeeRecord p) => PayeeChoices(
  category: categoryNamed(p.category),
  categoryAt: p.categoryAt?.toLocal(),
  usualMinor: p.usualMinor,
  displayName: p.displayName,
  askedCategoryAt: p.askedCategoryAt?.toLocal(),
  fine: {
    for (final r in AnomalyReason.values)
      if (p.fine.containsKey(r.name)) r,
  },
  fineUpTo: {
    for (final r in AnomalyReason.values)
      if (p.fine.containsKey(r.name) && p.fineAmounts[r.name] != null) r: p.fineAmounts[r.name]!,
  },
  notSubscriptionAt: p.fine[notSubscriptionFlag]?.toLocal(),
  hiddenAll: p.fine.containsKey(hiddenFlag) && p.fineAmounts[hiddenFlag] == hiddenAllAmount,
  hiddenFrom: p.fine.containsKey(hiddenFlag) && p.fineAmounts[hiddenFlag] != hiddenAllAmount
      ? p.fine[hiddenFlag]!.toLocal()
      : null,
);

/// Stored groups as the screens show them: each with its payments (the
/// [splitPayments] in it) and its [entries] (what members paid, settle-ups),
/// newest first.
List<GroupView> groupViewsOf(List<StoredGroup> groups, List<StoredSplit> entries, List<SplitPayment> splitPayments) => [
  for (final g in groups)
    GroupView(
      id: g.id,
      name: g.name,
      startsOn: g.startsOn,
      endsOn: g.endsOn,
      archived: g.archived,
      members: [for (final m in g.members) GroupMember(m.id, m.name)],
      entries: [
        for (final p in splitPayments)
          if (p.split.groupId == g.id)
            GroupEntry(
              id: p.txnId,
              kind: GroupEntryKind.payment,
              title: p.title,
              at: p.at ?? DateTime(0),
              split: p.split,
              credit: p.credit,
              orphaned: p.orphaned,
            ),
        for (final e in entries)
          if (e.groupId == g.id && e.kind != null)
            GroupEntry(
              id: e.txnId,
              kind: e.kind == EntryKind.settlement ? GroupEntryKind.settlement : GroupEntryKind.expense,
              title: e.title ?? (e.kind == EntryKind.settlement ? 'Settled up' : 'Expense'),
              at: (e.occurredAt ?? e.createdAt).toLocal(),
              split: txnSplitOf(e)!,
              paidBy: switch (e.paidBy) {
                final p? => GroupMember(p.id, p.name),
                null => null,
              },
            ),
      ]..sort((a, b) => b.at.compareTo(a.at)),
    ),
];

/// A stored split as the screens show it.
TxnSplit? txnSplitOf(StoredSplit? s) => s == null
    ? null
    : TxnSplit(
        totalMinor: s.totalMinor,
        method: s.method,
        yourMinor: s.yourMinor,
        yourWeight: s.yourWeight,
        groupId: s.groupId,
        shares: [
          for (final x in s.shares)
            SplitShare(x.person.name, x.amountMinor, weight: x.weight, paidMinor: x.paidMinor, personId: x.person.id),
        ],
      );

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

final _mandateWords = RegExp(
  r'\b(e-?mandate|mandate|autopay|auto pay|standing instruction|umrn|umn)\b',
  caseSensitive: false,
);

final _mandateShaped = RegExp(r'^\s*(umn|umrn)\b|mandate|autopay|auto pay|standing instruction', caseSensitive: false);

/// A payment's counterparty says it came through a mandate (a UMN/UMRN, or
/// mandate/AutoPay wording): insights' hint for subscriptions.
bool isMandateCounterparty(String? counterparty) => counterparty != null && _mandateShaped.hasMatch(counterparty);

/// An upcoming item's title when it names no payee: "AutoPay" for a mandate
/// counterparty (a UMN/UMRN, or mandate/AutoPay wording in it), "Card bill"
/// from a card issuer, "AutoPay" for mandate wording in the message [text],
/// else "Payment due". The issuer comes before the text: a card bill
/// reminder often mentions setting up AutoPay in its footer.
String upcomingFallbackTitle(String? counterparty, {String? institutionId, String? text}) {
  if (counterparty != null && _mandateShaped.hasMatch(counterparty)) return 'AutoPay';
  final type = institutions.where((i) => i.id == institutionId).firstOrNull?.type;
  if (type == InstitutionType.card) return 'Card bill';
  if (text != null && _mandateWords.hasMatch(text)) return 'AutoPay';
  return 'Payment due';
}

String? institutionName(String? id) => id == null ? null : institutions.where((i) => i.id == id).firstOrNull?.name;

/// "HDFC Bank ••1234", "••1234", or null without an account.
String? accountLabel(Account? a) {
  final mask = a?.mask;
  if (a == null || mask == null) return null;
  final name = institutionName(a.institutionId);
  return name == null ? '••$mask' : '$name ••$mask';
}

/// The most trusted reader of a transaction: a confirmed format, else the
/// model, else the basic parser; only the user ([manualReader]) for a payment
/// entered by hand that no message backs.
TxnSource sourceOf(List<String> readers) {
  if (readers.any((r) => r.startsWith('rule:'))) return TxnSource.rule;
  if (readers.any((r) => r.startsWith('ai:'))) return TxnSource.ai;
  if (readers.isNotEmpty && readers.every((r) => r == manualReader)) return TxnSource.manual;
  return TxnSource.parser;
}

ReviewItem _reviewItem(
  ObservationRecord r,
  List<ReviewCandidate> candidates, {
  bool decided = false,
  ({int id, bool unchecked})? statement,
}) {
  final o = r.observation;
  final n = candidates.length;
  // A checked amount with no direction: the amount is not the problem.
  final noDirection = o.amountChecked && o.amountMinor != null && o.direction == null;
  final (title, why) = switch (r.reason) {
    reviewNoCheckedAmount when noDirection => (
      'Direction unclear',
      'You settled it, but the message does not say whether it was paid or received. '
          'Nothing is recorded until a reading does.',
    ),
    reviewSameReferenceConflict => (
      'Same reference, different amount',
      'It names the reference of a recorded payment, but the amount or direction differs.',
    ),
    reviewSeveralByReference => ('Several payments share a reference', 'Which one is this message about?'),
    reviewSeveralCandidates => ('Possible duplicate', 'It matches $n recorded payments: which one is it?'),
    reviewNoCheckedAmount => (
      'Amount not confirmed',
      'You settled it, but its latest reading has no amount checked against the message. '
          'Nothing is recorded until one is.',
    ),
    reviewChosenPaymentDiffers => (
      'The payment you chose changed',
      'It no longer has this amount, or is gone. Which one is it now?',
    ),
    reviewLooksRecorded => (
      'Already recorded?',
      'You added this by hand; a payment read from a message looks the same. Is it that one?',
    ),
    reviewMaybeEnteredByHand => (
      'Is this the payment you added by hand?',
      'A message names a payment like one you entered, but they do not name the same account.',
    ),
    reviewNotOnAnyMessage => (
      'Only on your statement',
      'No message has this payment. Add it?',
    ),
    reviewOtherAccount => (
      'Recorded on another account?',
      'A payment like this is recorded on another account at this bank, such as its debit card. Is it the same one?',
    ),
    _ => ('Needs a look', 'The app could not decide what this message is.'),
  };
  return ReviewItem(
    id: r.messageId,
    kind: ReviewKind.check,
    title: title,
    detail: '${_who(o)}${_when(o)}. $why',
    // Only a reading with both, checked against the text, can be posted
    // ("It's a payment").
    amountMinor: o.amountChecked ? o.amountMinor : null,
    canPost: o.amountChecked && o.amountMinor != null && o.direction != null,
    candidates: candidates,
    decided: decided,
    byHand: manualEntryId(r.messageId) != null,
    maybeByHand: r.reason == reviewMaybeEnteredByHand,
    statementImportId: statement?.id,
    statementUnchecked: statement?.unchecked ?? false,
    otherAccount: r.reason == reviewOtherAccount,
  );
}

/// [p] as a possible leg of a move between the owner's accounts (F4h): a
/// posted payment on an account the ledger knows (every account in the
/// ledger is the owner's: messages, statements and entries are about their
/// own accounts). Never (F4h review I3): Cash and a withdrawal (spend in
/// Cash; cash spent by hand is its own spend), money to or from a known
/// person ([people]: names and UPI ids, lower case), and a purchase or
/// refund at a merchant the model named, unless it is worded as a
/// transfer or pays a card bill. A leg with a UPI id that is not
/// [ownUpiId] pairs only with a leg of the same UPI id (insights'
/// `MoveLeg.vpa`): the owner's id at another bank, moving money by UPI.
MoveLeg? moveLegOf(PostedTxn p, Set<String> ownCards, {Set<String> people = const {}, String? ownUpiId}) {
  final a = p.account;
  if (a == null || a.id == cashAccountId || p.cashWithdrawal) return null;
  final t = p.txn;
  final payee = t.counterparty?.trim().toLowerCase();
  final paysCard = ownCardPaid(p, ownCards);
  final own = ownUpiId?.trim().toLowerCase();
  final ownVpa = payee != null && payee.isNotEmpty && payee == own;
  // Paid to or received from the owner's own UPI id: a self-transfer.
  final transferLike = p.transferWording || paysCard != null || ownVpa;
  // Another UPI id: kept, but it pairs only with a leg of the same UPI id
  // (the owner's other bank's id: a UPI self-transfer; F4h re-review).
  final vpa = payee != null && !ownVpa && isVpa(payee) ? payee : null;
  if (payee != null && payee.isNotEmpty) {
    if (people.contains(payee) || (p.merchant != null && people.contains(p.merchant!.trim().toLowerCase()))) return null;
  }
  if (p.merchant != null && !transferLike && vpa == null) return null;
  return MoveLeg(
    id: t.id,
    at: t.occurredAt,
    amountMinor: t.amountMinor,
    out: t.direction == Direction.debit,
    account: a.id,
    accountMask: a.mask,
    reference: t.reference,
    text: [?t.counterparty, ?p.merchant].join(' '),
    paysCard: paysCard,
    transferLike: transferLike,
    hasPayee: (payee != null && payee.isNotEmpty) || p.merchant != null,
    vpa: vpa,
  );
}

/// [txns] with [moves]' legs marked: each a transfer, with its other leg
/// (named by [accounts], txn id → account label).
List<Txn> withMoves(List<Txn> txns, OwnMoves moves, {Map<String, String> accounts = const {}}) {
  if (moves.moves.isEmpty) return txns;
  final other = <String, TxnMove>{};
  for (final m in moves.moves) {
    other[m.debitId] = TxnMove(otherTxnId: m.creditId, out: true, confirmed: m.confirmed, otherAccount: accounts[m.creditId]);
    other[m.creditId] = TxnMove(otherTxnId: m.debitId, out: false, confirmed: m.confirmed, otherAccount: accounts[m.debitId]);
  }
  return [
    for (final t in txns)
      if (other[t.id] case final move?) t.copyWith(transfer: true, move: () => move) else t,
  ];
}

/// "Moved between your accounts?" (F4h): [debit] and the credits of the
/// same amount on the owner's other accounts it may have gone to.
ReviewItem moveQuestionItem(PostedTxn debit, List<ReviewCandidate> credits, Map<String, Account> accounts) {
  final t = debit.txn;
  final from = accountLabel(debit.account) ?? 'one of your accounts';
  return ReviewItem(
    id: 'move:${t.id}',
    kind: ReviewKind.check,
    title: 'Moved between your accounts?',
    detail:
        'Out of $from · ${dayLabel(t.occurredAt.toLocal())}, '
        '${credits.length == 1 ? 'and the same amount into another of your accounts' : 'and the same amount into ${credits.length} of your accounts'}. '
        'A move between your own accounts is neither spend nor income.',
    amountMinor: t.amountMinor,
    candidates: credits,
    canPost: false,
    moveDebitId: t.id,
  );
}

ReviewCandidate _candidate(LedgerTxn t, Map<String, Account> accounts) {
  final credit = t.direction == Direction.credit;
  return ReviewCandidate(
    txnId: t.id,
    title: displayPayee(t.counterparty) ?? (credit ? 'Money received' : 'Payment'),
    amountMinor: t.amountMinor,
    at: t.occurredAt.toLocal(),
    credit: credit,
    account: accountLabel(accounts[t.accountId]),
  );
}

/// Title and explanation of a held reading, from its reason.
(String, String) heldReason(String? reason) {
  final r = reason ?? '';
  if (r.startsWith('model amount')) {
    return ('Amount not confirmed', 'The amount the model read is not in the message.');
  }
  if (r.startsWith('model direction')) {
    return ('Direction unclear', 'Paid or received? The message does not say clearly.');
  }
  if (r.startsWith('model says')) {
    final said = switch (r.substring('model says '.length).split(',').first) {
      'failed' => 'it failed',
      'reversal' => 'it was reversed',
      'upcoming' => 'it is still to come',
      _ => 'it is not a payment',
    };
    return ('The model and the text disagree', 'The model says $said; the text reads as a payment.');
  }
  if (r.startsWith('AI and your confirmed format')) {
    return ('The model and your format disagree', 'They read this message differently.');
  }
  if (r.startsWith('not a completed transaction')) {
    return ('Maybe not completed', 'It reads like a reminder, a failed or a reversed payment.');
  }
  if (r == 'direction unclear') return ('Direction unclear', 'Paid or received? The message does not say clearly.');
  if (r == 'multiple amounts') return ('Several amounts', 'The message has more than one amount: which was paid?');
  if (r.contains('amount')) return ('Amount not confirmed', 'The amount could not be read from the message.');
  return ('Needs a look', 'The app could not decide what this message is.');
}

/// Held back, not counted: the basic parser's amount-less "not a completed
/// transaction" holds (reminders, failed or reversed notices with no amount).
/// They stay on Review, with Show message and Not a payment.
bool heldBack(ObservationRecord r) =>
    r.observation.amountMinor == null &&
    r.reader == genericParserId &&
    (r.observation.reason ?? '').startsWith('not a completed');

ReviewItem _heldItem(ObservationRecord r, {required bool waiting, required List<ReviewCandidate> candidates}) {
  final o = r.observation;
  final (title, why) = heldReason(o.reason);
  final checked = o.amountChecked ? o.amountMinor : null;
  return ReviewItem(
    id: r.messageId,
    kind: heldBack(r)
        ? ReviewKind.held
        : waiting
        ? ReviewKind.waiting
        : ReviewKind.check,
    title: title,
    detail: '${_who(o)}${_when(o)}. $why',
    amountMinor: checked,
    canPost: checked != null && o.direction != null,
    candidates: candidates,
  );
}

SettledItem _settledItem(ObservationRecord r) {
  final o = r.observation;
  return SettledItem(
    id: r.messageId,
    title: _who(o),
    detail: 'You said this is not a payment${_when(o)}.',
    amountMinor: o.amountMinor,
  );
}

String _who(Observation o) => displayPayee(o.counterparty, merchant: o.merchantSuggestion) ?? 'Unknown payee';

String _when(Observation o) {
  final at = o.occurredAt?.toLocal();
  return at == null ? '' : ' · ${dayLabel(at)}';
}

/// What the screens call a user decision.
UserDecision userDecisionOf(Settlement s) => switch (s.kind) {
  SettleKind.payment => const ItsPayment(),
  SettleKind.sameAs => SameAs(s.txnId!),
  SettleKind.notPayment => const NotPayment(),
};

SettleKind settleKindOf(UserDecision d) => switch (d) {
  ItsPayment() => SettleKind.payment,
  SameAs() => SettleKind.sameAs,
  NotPayment() => SettleKind.notPayment,
};

/// Computes [s]'s derived figures now (spend by category, payee memory and
/// its facts, subscriptions), kept on the snapshot (`MoneySnapshot.memo`):
/// on the worker isolate, so the Overview's first build after a load finds
/// them done (PERF-1). Returns [s].
MoneySnapshot warmSnapshot(MoneySnapshot s) {
  s.monthByCategory;
  s.payees.warm();
  s.subscriptions;
  return s;
}

/// The ledger behind the screens (device only). Each [load] opens the ledger,
/// reads it and closes it, so the headless jobs' writes are always seen.
/// [changed] tells the screens to load again.
class LedgerMoneySource extends ChangeNotifier
    implements
        MoneySource,
        TxnDetailSource,
        ReviewActions,
        MessageReader,
        SplitActions,
        PeopleActions,
        EntryActions,
        PayeeActions,
        BudgetActions,
        CardBillActions,
        GroupActions,
        MoveActions,
        CategoryForgetting {
  LedgerMoneySource(
    this.api, {
    this.now = DateTime.now,
    this.ledger,
    JobScheduler? jobs,
    this.nudges,
    this.taps,
    this.contacts = const PlatformContactPicker(),
    this.sharer = const PlatformTextSharer(),
    bool? offUi,
    @visibleForTesting Future<MoneySnapshot> Function(CaptureApi api, DateTime Function() now)? workerLoad,
  }) : jobs = jobs ?? CaptureJobScheduler(api),
       offUi = offUi ?? offUiAvailable,
       _workerLoad = workerLoad, // ignore: prefer_initializing_formals
       _inWorker = false;

  /// The source [load] makes on its worker isolate, with SQLite on that
  /// isolate: the screens' load (reads, plus the gated upkeep writes and the
  /// open's migration and clean-up of replaced ledger files, as on the UI
  /// isolate before).
  LedgerMoneySource._worker(this.api, this.now)
    : jobs = CaptureJobScheduler(api),
      nudges = null,
      taps = null,
      contacts = const PlatformContactPicker(),
      sharer = const PlatformTextSharer(),
      ledger = null,
      offUi = false,
      _workerLoad = null,
      _inWorker = true;

  final CaptureApi api;
  final DateTime Function() now;

  /// [load] builds the snapshot on a worker isolate (`runOffUi`; PERF-1):
  /// on the phone by default, never with a given [ledger] (tests). A worker
  /// that itself fails ([WorkerFailed]) turns workers off for the session
  /// (`offUiFailed`) and the load is tried here once.
  final bool offUi;
  final bool _inWorker;

  /// The phone's contact picker (people from contacts, F7).
  final ContactPicker contacts;

  /// The share sheet and WhatsApp (split reminders, T12).
  final TextSharer sharer;

  /// Takes back a question about a payee's category once the user chose
  /// one (ask once, T7); null: none to take back (tests).
  final NudgeCenter? nudges;

  /// Button taps on that question not yet applied, dropped when the user
  /// answers in the app (the UI's source only: the job that applies taps
  /// must not drop a later tap of the same question).
  final NudgeActionInbox? taps;

  /// Chains the insights job after a payment entered by hand or a Review
  /// decision changes the payments, so
  /// saved figures (the home-screen widget's today's spend) follow at once.
  final JobScheduler jobs;

  /// Called after a write chained the insights job (the session reloads the
  /// job status, so its poll sees the run end and the screens reload).
  VoidCallback? onChained;

  /// A ledger to use instead of opening one (tests); kept open.
  final LedgerStore? ledger;

  static const coreBuild = MoneyUnavailable(
    'No ledger in this build',
    'This build does not read SMS, so it has no payments to show.',
    canRetry: false,
  );
  static const cannotOpen = MoneyUnavailable(
    "Couldn't open your ledger",
    'Nothing is lost: messages stay saved and are recorded later.',
  );

  void changed() => notifyListeners();

  /// A hand-entry write, a Review decision or a split changed the payments: the screens reload and the
  /// insights job runs soon (as after an SMS pass). Never throws: no job
  /// system in tests and the core build; the next app start catches up.
  Future<void> _paymentsChanged() async {
    changed();
    try {
      await jobs.chain(JobKind.insights);
      onChained?.call();
    } on Object catch (e) {
      debugPrint('Insights not chained: ${e.runtimeType}');
    }
  }

  /// The screens' snapshot (saved state only). On the phone it is read and
  /// built on a worker isolate, so mapping the ledger's rows, decoding
  /// readings, the insights over every payment and the Overview's derived
  /// figures ([warmSnapshot]) never hold up a frame (PERF-1); only the
  /// finished snapshot comes back. [now] must then be sendable
  /// (`DateTime.now`, the default). The load's own errors ([MoneyUnavailable],
  /// a platform error, ...) come back as they are. If the worker itself fails
  /// ([WorkerFailed]), workers stay off for the session and this load runs
  /// here instead, once.
  @override
  Future<MoneySnapshot> load() async {
    final watch = Stopwatch()..start();
    var worker = offUi && !offUiFailed && (ledger == null || _workerLoad != null);
    MoneySnapshot s;
    if (worker) {
      try {
        s = await (_workerLoad ?? _loadOnWorker)(api, now);
      } on WorkerFailed catch (e) {
        // The type only: never content.
        debugPrint('Snapshot worker failed: ${e.cause}');
        offUiFailed = true;
        worker = false;
        PerfLog.instance.fallback();
        s = await _load();
      }
    } else {
      s = await _load();
    }
    PerfLog.instance.snapshot(watch.elapsedMilliseconds, txns: s.txns.length, worker: worker);
    return s;
  }

  /// Stands in for the worker's load (tests: a worker that fails).
  final Future<MoneySnapshot> Function(CaptureApi api, DateTime Function() now)? _workerLoad;

  static Future<MoneySnapshot> _loadOnWorker(CaptureApi api, DateTime Function() now) => runOffUi(
    () async => warmSnapshot(await LedgerMoneySource._worker(api, now)._load()),
    debugName: 'money-snapshot',
    enabled: true,
  );

  Future<MoneySnapshot> _load() async {
    final CaptureStatus status;
    try {
      status = await api.capabilities();
    } on MissingPluginException {
      throw coreBuild;
    }
    if (!status.supported) throw coreBuild;
    // The owner's categories, in this isolate (the worker's own), before
    // anything that names one is read (budgets, labels): a payment's name
    // saved with an own category was dropped when read before them
    // (2026-12-24).
    await useCategoryPrefs(prefsOf(api));
    final trackFrom = await loadTrackFrom(api, now: now);
    final model = await modelInstalled(api);
    final lastAccount = await _lastEntryAccount();
    final budgets = await _budgets();
    final recurrences = await _recurrences();
    final reminded = await _remindedAt();
    final paid = await _paybackRecords();
    final unusual = await _unusualRecords();
    final (:labels, :quickLabels, :ownUpiId) = await quickLabelState(api);
    return _read((store) async {
      final s = await snapshotFromLedger(
        store,
        trackFrom: trackFrom,
        now: now(),
        modelInstalled: model,
        textsOf: _texts,
        lastEntryAccount: lastAccount,
        budgets: budgets,
        recurrences: recurrences ?? const [],
        recurrencesSaved: recurrences != null,
        remindedAt: reminded,
        paybacks: paid,
        unusual: unusual,
        labels: labels,
        quickLabels: quickLabels,
        ownUpiId: ownUpiId,
      );
      // Upkeep, not long work: notes each listed payee's raw counterparty on
      // its profile, so a later change of display name still finds it
      // (profiles moved from schema 4 have none). Writes only what is
      // missing: once, then nothing.
      try {
        await store.notePayeeRawKeys([
          for (final t in s.txns)
            if (t.payeeRef case final p?) payeeKeyOf(p),
        ]);
      } on Object catch (e) {
        debugPrint('Payee raw keys not noted: ${e.runtimeType}');
      }
      // VPA memory (F7), upkeep likewise: a UPI id named after a person's
      // phone number (`<number>@<handle>`) in a payment listed is added to
      // them. Writes only what is missing.
      try {
        await store.rememberVpas([for (final t in s.txns) ?t.payee]);
      } on Object catch (e) {
        debugPrint('UPI ids not remembered: ${e.runtimeType}');
      }
      return s;
    });
  }

  /// The monthly budgets (Prefs); none when they cannot be read (the
  /// Overview then shows no budget rather than failing).
  Future<List<MonthlyBudget>> _budgets() async {
    try {
      return await prefsOf(api).read(Prefs.budgets);
    } on Object catch (e) {
      debugPrint('Budgets not read: ${e.runtimeType}');
      return const [];
    }
  }

  /// The recurrences the insights job saved last (`JobLog.insights()`); null
  /// when it has not saved them in this build's shape yet; none
  /// when they cannot be read (Upcoming then shows the ledger's reminders).
  Future<List<SavedRecurrence>?> _recurrences() async {
    try {
      return (await JobLog(CaptureKeyValueStore(api)).insights())?.recurrences;
    } on Object catch (e) {
      debugPrint('Saved insights not read: ${e.runtimeType}');
      return const [];
    }
  }

  /// When each person was last reminded (T12); none when it cannot be read
  /// (the rows then say nothing of it).
  Future<Map<int, DateTime>> _remindedAt() async {
    try {
      return await ReminderLog(CaptureKeyValueStore(api)).all();
    } on Object catch (e) {
      debugPrint('Reminders not read: ${e.runtimeType}');
      return const {};
    }
  }

  /// What auto-settle decided per credit (T13); none when it cannot be read
  /// (no "Paid back" labels or suggestions then).
  Future<Iterable<PaybackRecord>> _paybackRecords() async {
    try {
      return (await PaybackLog(CaptureKeyValueStore(api)).all()).values;
    } on Object catch (e) {
      debugPrint('Paybacks not read: ${e.runtimeType}');
      return const [];
    }
  }

  /// What the insights job found unusual per payment (T17); none when it
  /// cannot be read (no marks on the sheets then).
  Future<Map<String, UnusualRecord>> _unusualRecords() async {
    try {
      return await UnusualLog(CaptureKeyValueStore(api)).all();
    } on Object catch (e) {
      debugPrint('Unusual charges not read: ${e.runtimeType}');
      return const {};
    }
  }

  /// Auto-settle (T13): friends' payments settling their shares, Undo and
  /// the suggestions' answers, through this source's splits and people.
  @override
  late final Paybacks paybacks = Paybacks(
    splits: this,
    people: this,
    log: PaybackLog(CaptureKeyValueStore(api)),
    nudges: nudges,
    taps: taps,
    groups: this,
    now: now,
    onChanged: changed,
  );

  /// Split reminders (T12): the owner's UPI id (Prefs), when each person
  /// was last reminded, and the share sheet; the screens reload after one
  /// is shared.
  late final Reminders reminders = Reminders(
    prefs: prefsOf(api),
    log: ReminderLog(CaptureKeyValueStore(api)),
    sharer: sharer,
    now: now,
    onSent: changed,
  );

  /// Sets or removes a monthly budget (Prefs, one small write) and reloads
  /// the screens. The insights job picks it up at its next run (its period
  /// includes the budgets), so an alert for a threshold already reached
  /// comes with the next payment or app start, not while the user is
  /// looking at the figure.
  @override
  Future<void> setBudget(Category? category, int? limitMinor) async {
    await prefsOf(api).setBudget(category?.name, limitMinor);
    changed();
  }

  /// The add sheet's default account (Prefs); null when it cannot be read
  /// (the sheet then starts on the payee's account or cash).
  Future<String?> _lastEntryAccount() async {
    try {
      return await prefsOf(api).read(Prefs.lastEntryAccount);
    } on Object catch (e) {
      debugPrint('Last entry account not read: ${e.runtimeType}');
      return null;
    }
  }

  /// Remembers the account a payment just added named (Prefs), for the next
  /// one, written only when it changed (a write tells every Prefs listener).
  /// Never fails the add: a default is not worth losing a payment.
  Future<void> _rememberEntryAccount(String? accountId) async {
    try {
      final prefs = prefsOf(api);
      if (await prefs.read(Prefs.lastEntryAccount) == accountId) return;
      await prefs.write(Prefs.lastEntryAccount, accountId);
    } on Object catch (e) {
      debugPrint('Last entry account not saved: ${e.runtimeType}');
    }
  }

  /// The stored text of [messageIds] (SMS only; saved state, never logged).
  Future<Map<String, String>> _texts(List<String> messageIds) async {
    final ids = <int, String>{};
    for (final m in messageIds) {
      final id = smsEventId(m);
      if (id != null) ids[id] = m;
    }
    if (ids.isEmpty) return const {};
    final out = <String, String>{};
    // The queue serves at most [maxLinkedMessages] per call; the rest keep
    // their fallback titles.
    for (final q in await api.messages(ids.keys.take(maxLinkedMessages).toList())) {
      final m = ids[q.id];
      if (m != null) out[m] = q.body;
    }
    return out;
  }

  /// The messages linked to transaction [txnId]: the ledger's live evidence,
  /// with each message's sender and text from the capture queue (saved state
  /// only). A message whose text cannot be read is still listed, without it.
  @override
  Future<TxnDetail> detail(String txnId) async {
    final (evidence, decided, notes) = await _read((store) async {
      final evidence = await store.evidenceOf(txnId);
      return (evidence, await store.userDecisionsOf(evidence.map((e) => e.messageId)), await _notes(store, evidence));
    });
    return TxnDetail(
      messages: await linkedMessages(api, evidence, notes: notes),
      decisions: [
        for (final e in evidence)
          if (decided[e.messageId] case final d?) TxnDecision(messageId: e.messageId, kind: settleKindOf(d)),
      ],
    );
  }

  /// One stored message for "Show message": its reading from the ledger, its
  /// sender and text from the capture queue (saved state only; no content
  /// logged).
  @override
  Future<LinkedMessage?> message(String messageId) async {
    final record = await _read((store) => store.observation(messageId));
    if (record == null) return null;
    final o = record.observation;
    if (manualEntryId(messageId) case final entry?) {
      final note = (await _read((store) => store.manualEntry(entry)))?.note;
      return LinkedMessage(
        at: o.occurredAt?.toLocal(),
        sender: 'You',
        kind: MessageKind.manual,
        reader: TxnSource.manual,
        body: note,
      );
    }
    final id = smsEventId(messageId);
    QueuedMessage? q;
    if (id != null) {
      try {
        q = (await api.messages([id])).firstOrNull;
      } on Object catch (e) {
        debugPrint('Message read failed: ${e.runtimeType}');
      }
    }
    final narration = messageId.startsWith(statementMessagePrefix)
        ? (await _read((store) => store.statementRow(messageId)))?.narration
        : null;
    return LinkedMessage(
      institution: institutionName(o.institutionId),
      at: q?.sentAt ?? o.occurredAt?.toLocal(),
      sender: q?.sender ?? (narration != null ? 'Statement' : null) ?? institutionName(o.institutionId) ?? 'Unknown sender',
      kind: messageKindOf(o.source ?? MessageSource.sms),
      reader: sourceOf([record.reader]),
      body: q?.body ?? narration,
      messageId: messageId,
    );
  }

  /// Writes the user's decision to the ledger (one small write, on a tap)
  /// and reloads the screens.
  @override
  ///
  /// A statement row no longer waiting (a late SMS or another import
  /// recorded it since Review was drawn) is refused by the ledger: that is
  /// [StatementAlreadyRecorded] here ("Already recorded"), and the screens
  /// reload.
  Future<void> settle(String messageId, Settlement settlement) async {
    try {
      await _read((store) => store.settle(messageId, userDecisionOf(settlement)));
    } on StatementRowNotWaiting catch (e) {
      await _paymentsChanged();
      throw StatementAlreadyRecorded(e.txnId);
    }
    await _paymentsChanged();
  }

  @override
  Future<void> undo(String messageId) async {
    await _read((store) => store.settle(messageId, null));
    await _paymentsChanged();
  }

  // --- Moves between the owner's accounts (F4h) ---------------------------

  @override
  Future<void> pairMove(String debitTxnId, String creditTxnId) async {
    await _read((store) => store.decideOwnMove(debitTxnId, creditTxnId, paired: true));
    await _paymentsChanged();
  }

  @override
  Future<void> notMove(String debitTxnId, List<String> creditTxnIds) async {
    await _read((store) async {
      for (final c in creditTxnIds) {
        await store.decideOwnMove(debitTxnId, c, paired: false);
      }
    });
    await _paymentsChanged();
  }

  @override
  Future<void> forgetMove(String debitTxnId, String creditTxnId) async {
    await _read((store) => store.forgetOwnMove(debitTxnId, creditTxnId));
    await _paymentsChanged();
  }

  /// Writes the split to the ledger (one small write, on a tap) and reloads
  /// the screens. The ledger checks it adds up to the payment exactly.
  /// Friends' payments then keep what they paid ([Paybacks.splitSaved]).
  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    final before = {
      for (final x in (await _read((store) => store.split(txnId)))?.shares ?? const <StoredShare>[])
        x.person.id: x.paidMinor,
    };
    await _group(
      (store) => store.saveSplit(
        txnId,
        method: split.method,
        yourMinor: split.yourMinor,
        yourWeight: split.yourWeight,
        shares: [
          for (final x in split.shares) ShareInput(x.name, x.amountMinor, weight: x.weight, personId: x.personId),
        ],
        groupId: split.groupId,
      ),
    );
    try {
      await paybacks.splitSaved(txnId, paidBefore: before);
    } on Object catch (e) {
      debugPrint('Paybacks not kept: ${e.runtimeType}');
    }
    // A friend's payment that came before the split can settle it now.
    await _paymentsChanged();
  }

  @override
  Future<void> deleteSplit(String txnId) async {
    await _read((store) => store.deleteSplit(txnId));
    await _paymentsChanged();
  }

  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async {
    await _read(
      (store) async => store.settleShare(txnId, await _shareOf(store, txnId, person, personId), settled: settled),
    );
    changed();
  }

  @override
  Future<ShareChange> payShare(
    String txnId,
    String person,
    int deltaMinor, {
    int? personId,
    int? expectedPaid,
    DateTime? at,
  }) async {
    final out = await _read((store) async {
      final id = await _shareOf(store, txnId, person, personId);
      final share = (await store.split(txnId))!.shares.firstWhere((x) => x.person.id == id);
      if (deltaMinor == 0) {
        return ShareChange(
          appliedMinor: 0,
          paidMinor: share.paidMinor,
          amountMinor: share.amountMinor,
          settledAt: share.settledAt,
        );
      }
      final r = await store.payShare(txnId, id, deltaMinor, expectedPaid: expectedPaid, at: at);
      return ShareChange(
        appliedMinor: r.appliedMinor,
        paidMinor: r.paidMinor,
        amountMinor: share.amountMinor,
        changed: r.changed,
        settledAt: r.settledAt,
      );
    });
    if (out.appliedMinor != 0) changed();
    return out;
  }

  /// The person id of [person]'s share of the split of [txnId] (by
  /// [personId] when given); [StateError] when there is none.
  Future<int> _shareOf(LedgerStore store, String txnId, String person, int? personId) async {
    final key = personKey(person);
    final share = (await store.split(txnId))?.shares
        .where((x) => personId != null ? x.person.id == personId : personKey(x.person.name) == key)
        .firstOrNull;
    return share?.person.id ?? (throw StateError('no such share'));
  }

  // Groups and trips (T14, GroupActions): one small write each, then the
  // screens reload; payments moving in or out of a group chain insights
  // (as any split change).

  /// The groups feature over this source: shares paid through [payShare],
  /// friends reminded through [reminders], UPI apps opened through the
  /// platform.
  @override
  late final Groups groups = Groups(
    actions: this,
    splits: this,
    reminders: reminders,
    payLinks: sharer is PayLinkOpener ? sharer as PayLinkOpener : null,
    sharer: sharer,
    now: now,
  );

  @override
  Future<List<GroupView>> openGroups() async => [
    for (final g in await _read((s) => s.groups()))
      if (!g.archived)
        GroupView(id: g.id, name: g.name, members: [for (final m in g.members) GroupMember(m.id, m.name)]),
  ];

  @override
  Future<int> createGroup(GroupInput input) async {
    final g = await _group(
      (s) => s.createGroup(input.name, startsOn: input.startsOn, endsOn: input.endsOn, members: input.memberIds),
    );
    changed();
    return g.id;
  }

  @override
  Future<void> updateGroup(int id, GroupInput input) async {
    await _group((s) => s.updateGroup(id, name: input.name, startsOn: input.startsOn, endsOn: input.endsOn));
    changed();
  }

  @override
  Future<void> addMember(int groupId, int personId) async {
    await _group((s) => s.addGroupMember(groupId, personId));
    changed();
  }

  @override
  Future<void> removeMember(int groupId, int personId) async {
    await _group((s) => s.removeGroupMember(groupId, personId));
    changed();
  }

  @override
  Future<void> setArchived(int groupId, {required bool archived}) async {
    await _group((s) => s.setGroupArchived(groupId, archived: archived));
    changed();
  }

  @override
  Future<void> deleteGroup(int groupId) async {
    await _group((s) => s.deleteGroup(groupId));
    changed();
  }

  @override
  Future<int> addPayments(int groupId, List<String> txnIds) async {
    final n = await _group((s) => s.addToGroup(groupId, txnIds));
    await _paymentsChanged();
    return n;
  }

  @override
  Future<void> moveSplit(String txnId, int? groupId) async {
    await _group((s) => s.moveSplitToGroup(txnId, groupId));
    await _paymentsChanged();
  }

  @override
  Future<String> saveExpense(int groupId, ExpenseDraft draft, {String? entryId}) async {
    final e = await _group(
      (s) => s.saveExpense(
        groupId,
        ExpenseInput(
          title: draft.title,
          at: draft.at,
          totalMinor: draft.totalMinor,
          paidBy: draft.paidBy,
          yourMinor: draft.yourMinor,
          shares: [for (final x in draft.shares) ShareInput(x.name, x.amountMinor, personId: x.personId)],
        ),
        entryId: entryId,
      ),
    );
    changed();
    return e.txnId;
  }

  @override
  Future<String> recordSettlement(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    String? entryId,
  }) async {
    final e = await _group(
      (s) => s.recordSettlement(groupId, from: from, to: to, amountMinor: amountMinor, at: at, entryId: entryId),
    );
    changed();
    return e.txnId;
  }

  @override
  Future<SettledLine> settleLine(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    List<PartPay> parts = const [],
  }) async {
    final done = await _group(
      (s) => s.settleGroupLine(
        groupId,
        from: from,
        to: to,
        amountMinor: amountMinor,
        at: at,
        parts: [
          for (final p in parts)
            ShareApply(p.txnId, p.personId, deltaMinor: p.deltaMinor, expectedPaid: p.expectedPaid),
        ],
      ),
    );
    await _paymentsChanged();
    return SettledLine(
      parts: [
        for (final p in done.parts)
          (txnId: p.txnId, personId: p.personId, appliedMinor: p.appliedMinor, paidAfter: p.paidAfter),
      ],
      entryId: done.entryId,
      entryMinor: done.entryMinor,
      amountMinor: amountMinor,
    );
  }

  @override
  Future<int> undoSettle(SettledLine settled) async {
    final reverted = await _group(
      (s) => s.undoGroupSettle(
        GroupSettled(
          parts: [
            for (final p in settled.parts)
              ShareApplied(p.txnId, p.personId, appliedMinor: p.appliedMinor, paidAfter: p.paidAfter),
          ],
          entryId: settled.entryId,
          entryMinor: settled.entryMinor,
        ),
      ),
    );
    await _paymentsChanged();
    return reverted;
  }

  @override
  Future<bool> deleteGroupEntry(String entryId) async {
    final gone = await _group((s) => s.deleteGroupEntry(entryId));
    changed();
    return gone;
  }

  /// A groups write; storage's conflict as the app's ([GroupProblem]:
  /// screens never import storage).
  Future<T> _group<T>(Future<T> Function(LedgerStore) write) async {
    try {
      return await _read(write);
    } on GroupConflict catch (e) {
      throw GroupProblem(GroupProblemKind.values.byName(e.kind.name));
    }
  }

  // People (F7, PeopleActions): one small write each, then the screens
  // reload (the people remembered are listed as known).

  @override
  People get people => People(this, contacts);

  @override
  Future<List<KnownPerson>> allPeople() async => [for (final p in await _read((s) => s.people())) _known(p)];

  @override
  Future<KnownPerson> personNamed(String name) => _person((s) => s.personNamed(name));

  @override
  Future<KnownPerson> personWithPhone(String rawPhone, {String? name}) =>
      _person((s) => s.personWithPhone(rawPhone, name: name));

  @override
  Future<KnownPerson> personWithVpa(String rawVpa, {String? name}) =>
      _person((s) => s.personWithVpa(rawVpa, name: name));

  @override
  Future<KnownPerson> addVpa(int id, String rawVpa) => _person((s) => s.addPersonVpa(id, rawVpa));

  @override
  Future<KnownPerson> removeVpa(int id, String vpa) => _person((s) => s.removePersonVpa(id, vpa));

  @override
  Future<KnownPerson> renamePerson(int id, String name) => _person((s) => s.renamePerson(id, name));

  @override
  Future<KnownPerson> setPersonPhone(int id, String? rawPhone) => _person((s) => s.setPersonPhone(id, rawPhone));

  /// Merges, then the friends' payments recorded as [from]'s follow to
  /// [into] (T13), so their Undo still finds the shares. A record left
  /// behind (that write failed) only makes its Undo say nothing reopened.
  @override
  Future<KnownPerson> mergePeople(int from, {required int into}) async {
    final p = await _person((s) => s.mergePeople(from, into: into));
    try {
      await paybacks.log.movePerson(from, into: p.id, name: p.name, now: now());
      changed();
    } on Object catch (e) {
      debugPrint('Paybacks not moved: ${e.runtimeType}');
    }
    return p;
  }

  @override
  Future<KnownPerson?> personOfVpa(String vpa) async => switch (await _read((s) => s.personOfVpa(vpa))) {
    final p? => _known(p),
    null => null,
  };

  /// A people write, then the screens reload; storage's conflict as the
  /// app's ([PeopleConflict]: screens never import storage).
  Future<KnownPerson> _person(Future<Person> Function(LedgerStore) write) async {
    final Person p;
    try {
      p = await _read(write);
    } on PersonConflict catch (e) {
      throw PeopleConflict(switch (e.kind) {
        PersonConflictKind.nameTaken => PeopleConflictKind.nameTaken,
        PersonConflictKind.numberTaken => PeopleConflictKind.numberTaken,
        PersonConflictKind.splitsDiffer => PeopleConflictKind.splitsDiffer,
      }, payments: await _blocking(e.txnIds));
    }
    changed();
    return _known(p);
  }

  /// The payments [txnIds] as the user knows them: payee, date, amount
  /// (a payment no longer recorded by its split's amount alone).
  Future<List<BlockingPayment>> _blocking(List<String> txnIds) async {
    if (txnIds.isEmpty) return const [];
    return _read((store) async {
      return [
        for (final id in txnIds)
          switch (await store.txn(id)) {
            final t? => BlockingPayment(
              txnId: id,
              title: displayPayee(t.counterparty) ?? (t.direction == Direction.credit ? 'Money received' : 'Payment'),
              at: t.occurredAt.toLocal(),
              amountMinor: t.amountMinor,
            ),
            null => BlockingPayment(txnId: id, title: 'Payment', amountMinor: (await store.split(id))?.totalMinor),
          },
      ];
    });
  }

  static KnownPerson _known(Person p) => KnownPerson(id: p.id, name: p.name, phone: p.phone, vpas: p.vpas);

  /// Records a payment the user entered (one small write, on a tap), with
  /// the category they picked remembered, and reloads the screens.
  @override
  Future<EntrySaved> addEntry(EntryInput input) async {
    final saved = await _read((store) => store.addManual(_manualInput(input)));
    await _answered(input);
    await _rememberEntryAccount(input.accountId);
    await _paymentsChanged();
    return EntrySaved(saved.entry.messageId, inReview: saved.txnId == null);
  }

  @override
  Future<EntrySaved> editEntry(String entryId, EntryInput input) async {
    final saved = await _read((store) => store.editManual(_entryId(entryId), _manualInput(input)));
    await _answered(input);
    await _paymentsChanged();
    return EntrySaved(saved.entry.messageId, inReview: saved.txnId == null, looksRecorded: saved.lookalikes.isNotEmpty);
  }

  @override
  Future<List<String>> notSamePayment(String entryId) async {
    final converted = await _read((store) => store.separateManual(_entryId(entryId)));
    await _paymentsChanged();
    return converted;
  }

  @override
  Future<void> samePayment(String entryId, String txnId, {List<String> restore = const []}) async {
    await _read((store) => store.rejoinManual(_entryId(entryId), txnId, messages: restore));
    await _paymentsChanged();
  }

  @override
  Future<void> deleteEntry(String entryId) async {
    await _read((store) => store.deleteManual(_entryId(entryId)));
    await _paymentsChanged();
  }

  @override
  Future<void> restoreEntry(String entryId) async {
    await _read((store) => store.restoreManual(_entryId(entryId)));
    await _paymentsChanged();
  }

  @override
  Future<Undo> forgetCategory(Category category) async {
    final gone = await _read((store) => store.forgetCategory(category.name));
    await _paymentsChanged();
    return () async {
      await _read((store) => store.undoForgetCategory(gone));
      await _paymentsChanged();
    };
  }

  @override
  Future<void> choosePaymentCategory(String txnId, Category? category) async {
    await _read((store) => store.chooseCategory(txnCategoryKey(txnId), category?.name));
    // Its category is known now: no quick-label question about it (T21).
    if (nudges case final center? when category != null) await quickLabelAnswered(center, txnId, taps: taps);
    // Category budgets (T8) and saved insights follow.
    await _paymentsChanged();
  }

  // Quick labels (T20): one payment's name and category; Undo.

  @override
  Future<Undo> labelPayment(Txn txn, QuickLabel label) async {
    final id = txn.id ?? (throw ArgumentError.value(txn, 'txn', 'no id'));
    await _read((store) => applyLabel(_LedgerLabelWrites(store), _labels, txn, label, now: now()));
    if (nudges case final center?) await quickLabelAnswered(center, id, taps: taps);
    // Its payee, category and budgets change: insights follows.
    await _paymentsChanged();
    return () => unlabelPayment(txn);
  }

  @override
  Future<void> unlabelPayment(Txn txn) async {
    await _read((store) => removeLabel(_LedgerLabelWrites(store), _labels, txn));
    if (nudges case final center? when txn.id != null) await quickLabelAnswered(center, txn.id!, taps: taps);
    await _paymentsChanged();
  }

  @override
  Future<Undo> namePayments(List<(Txn, String?)> names) async {
    final undo = await applyNames(_labels, names, now: now());
    // Their titles change: insights follows.
    await _paymentsChanged();
    return () async {
      await undo();
      await _paymentsChanged();
    };
  }

  @override
  Future<Undo> choosePaymentCategories(Map<String, Category?> choices) async {
    final before = await _read((store) async {
      final had = await store.categoryChoices();
      for (final MapEntry(:key, :value) in choices.entries) {
        await store.chooseCategory(txnCategoryKey(key), value?.name);
      }
      return {for (final id in choices.keys) id: had[txnCategoryKey(id)]};
    });
    await _paymentsChanged();
    return () async {
      await _read((store) async {
        for (final MapEntry(:key, :value) in before.entries) {
          await store.chooseCategory(txnCategoryKey(key), value);
        }
      });
      await _paymentsChanged();
    };
  }

  PaymentLabels get _labels => PaymentLabels(CaptureKeyValueStore(api));

  // Notes (F5): the owner's text on one payment; no figure changes.

  @override
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false}) async {
    await _read((store) => store.setPaymentNote(txnId, note, restoring: restoring));
    changed();
  }

  // Payee memory (PayeeActions): one small write each, then the screens reload.

  @override
  Future<Undo> chooseCategory(PayeeRef payee, Category? category, {Txn? on}) async {
    final payments = [if (on?.id case final id?) txnCategoryKey(id), ?on?.entry?.id];
    final change = await _read(
      (store) => store.setPayeeCategory(payeeKeyOf(payee), category?.name, payments: payments),
    );
    if (nudges case final center?) {
      await askAnswered(center, payee, taps: taps);
      // Its category is known now: no quick-label question about it (T21);
      // the payee's other payments' questions go at the next insights run.
      if (on?.id case final id? when category != null) await quickLabelAnswered(center, id, taps: taps);
    }
    await _paymentsChanged();
    return () => _payeeWrite((store) => store.undoPayeeCategory(change), chain: true);
  }

  @override
  Future<void> setUsualAmount(PayeeRef payee, int? amountMinor) =>
      _payeeWrite((store) => store.setPayeeUsualAmount(payeeKeyOf(payee), amountMinor));

  @override
  Future<void> rename(PayeeRef payee, String? name) =>
      _payeeWrite((store) => store.setPayeeDisplayName(payeeKeyOf(payee), name), chain: true);

  @override
  Future<void> markAsked(PayeeRef payee) => _payeeWrite((store) => store.markPayeeAsked(payeeKeyOf(payee)));

  @override
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine, int? amountMinor}) => _payeeWrite(
    (store) => store.setPayeeFine(payeeKeyOf(payee), reason.name, fine: fine, amountMinor: amountMinor),
  );

  /// "This is fine" from the payment's sheet (T17): payee memory's flags,
  /// then the alert and any tap on it go; the screens reload. Nothing
  /// chains: no figure changes, and payments already scored stay scored.
  @override
  Future<Undo> markUnusualFine(Txn txn) async {
    final (payee, mark, id) = (txn.payeeRef, txn.unusual, txn.id);
    if (payee == null || mark == null || id == null) return () async {};
    final before = (await _read((store) => payeeChoicesOf(store, [payee])))[payee] ?? PayeeChoices.none;
    await acceptUnusual(this, payee, mark.reasons, txn.amountMinor, current: before);
    if (nudges case final center?) await unusualAnswered(center, id, taps: taps);
    return () => restoreUnusual(this, payee, mark.reasons, before);
  }

  /// Not a subscription (T10): a flag in the profile; screens reload. The
  /// reminders job reads it from the snapshot it loads, so nothing chains.
  /// "Not a payment" for a payee: a flag in its profile (all its payments,
  /// or those from now on); the screens and insights reload without them.
  @override
  Future<Undo> hidePayee(PayeeRef payee, {bool all = true, bool hide = true}) async {
    final before = (await _read((store) => payeeChoicesOf(store, [payee])))[payee] ?? PayeeChoices.none;
    Future<void> set(bool on, bool every) => _payeeWrite(
      (store) => store.setPayeeFine(payeeKeyOf(payee), hiddenFlag, fine: on, amountMinor: every ? hiddenAllAmount : 0),
      chain: true,
    );
    await set(hide, all);
    // Undo puts back the flag as it was (its time becomes now: "from now
    // on" undone that way starts again from the Undo, rare and harmless).
    return () => set(before.hidden, before.hiddenAll);
  }

  @override
  Future<void> setNotSubscription(PayeeRef payee, {required bool not}) =>
      _payeeWrite((store) => store.setPayeeFine(payeeKeyOf(payee), notSubscriptionFlag, fine: not));

  /// A card bill marked paid by hand (T11), or the Undo: payee memory's
  /// flag on the card, then the screens reload; nothing chains (no figure
  /// changes). Marking it paid takes its reminder back.
  @override
  Future<void> setBillPaid(String card, DateTime dueOn, {required bool paid}) async {
    await _payeeWrite((store) => store.setPayeeFine(payeeKeyOf(cardBillPayee(card)), billPaidFlag(dueOn), fine: paid));
    final center = nudges;
    if (center != null) await billAnswered(center, billTagOf(card, dueOn), taps: taps, paid: paid);
  }

  /// An entry saved with a payee and a category chose that payee's
  /// category: their question goes (ask once).
  Future<void> _answered(EntryInput i) async {
    final center = nudges;
    final payee = PayeeRef.entered(i.payee, credit: i.credit);
    if (center != null && payee != null && i.category != null) await askAnswered(center, payee, taps: taps);
  }

  /// One payee-memory write, then the screens reload. With [chain] (a
  /// category undone moves spend between category budgets; a new display
  /// name changes the payments insights sees) the insights job runs soon
  /// too; the other writes (asked, usual amount, "this is fine") change no
  /// figure, and `markAsked` runs inside the insights job itself.
  Future<void> _payeeWrite(Future<void> Function(LedgerStore) write, {bool chain = false}) async {
    await _read(write);
    if (chain) {
      await _paymentsChanged();
    } else {
      changed();
    }
  }

  static int _entryId(String messageId) => manualEntryId(messageId) ?? (throw ArgumentError.value(messageId));

  static ManualInput _manualInput(EntryInput i) => ManualInput(
    amountMinor: i.amountMinor,
    direction: i.credit ? Direction.credit : Direction.debit,
    occurredAt: i.at,
    payee: i.payee,
    accountId: i.accountId,
    note: i.note,
    // Remembered in the same write: for its payee, else for the entry.
    category: i.category?.name,
    categoryPayee: switch (PayeeRef.entered(i.payee, credit: i.credit)) {
      final p? => payeeKeyOf(p),
      null => null,
    },
  );

  /// The notes of the payments entered by hand among [evidence], by message id.
  static Future<Map<String, String>> _notes(LedgerStore store, List<Evidence> evidence) async => {
    for (final e in evidence)
      if (manualEntryId(e.messageId) case final id?)
        e.messageId: ?(await store.manualEntry(id))?.note
      // A statement row's text is its narration (F4f), shown where a
      // message's text is.
      else if (e.messageId.startsWith(statementMessagePrefix))
        e.messageId: ?(await store.statementRow(e.messageId))?.narration,
  };

  /// Runs [body] on the given ledger, or on one opened for it and closed
  /// after (reads, the user's decisions and splits).
  Future<T> _read<T>(Future<T> Function(LedgerStore) body) async {
    final given = ledger;
    if (given != null) return body(given);
    final LedgerStore store;
    try {
      store = await openLedger(api, sameIsolate: _inWorker);
    } on PlatformException catch (e) {
      if (e.code == 'UNSUPPORTED') throw coreBuild;
      debugPrint('MoneyLedger open failed: ${e.code}');
      throw cannotOpen;
    } on Object catch (e) {
      debugPrint('MoneyLedger open failed: ${e.runtimeType}');
      throw cannotOpen;
    }
    try {
      return await body(store);
    } finally {
      try {
        await store.close();
      } on Object catch (e) {
        debugPrint('MoneyLedger close failed: ${e.runtimeType}');
      }
    }
  }
}

/// [evidence] (one transaction's) as the detail sheet lists it: the sender,
/// text and sent time of each SMS from the capture queue; without the stored
/// message (gone, or not an SMS), the reading's time and institution. Logs
/// no content.
/// A payment entered by hand is listed as "Entered by you" with its note
/// ([notes], by message id) as its text.
Future<List<LinkedMessage>> linkedMessages(
  CaptureApi api,
  List<Evidence> evidence, {
  Map<String, String> notes = const {},
}) async {
  final ids = [for (final e in evidence) ?smsEventId(e.messageId)];
  var stored = <int, QueuedMessage>{};
  try {
    stored = {for (final m in await api.messages(ids.take(maxLinkedMessages).toList())) m.id: m};
  } on Object catch (e) {
    debugPrint('Linked messages read failed: ${e.runtimeType}');
  }
  return [
    for (final e in evidence)
      if (e.source == MessageSource.manual)
        LinkedMessage(
          at: e.observation.occurredAt?.toLocal(),
          sender: 'You',
          kind: MessageKind.manual,
          reader: TxnSource.manual,
          body: notes[e.messageId],
        )
      else
        _linked(e, stored[smsEventId(e.messageId)], text: notes[e.messageId]),
  ];
}

LinkedMessage _linked(Evidence e, QueuedMessage? q, {String? text}) => LinkedMessage(
  institution: institutionName(e.observation.institutionId),
  at: q?.sentAt ?? e.observation.occurredAt?.toLocal(),
  sender:
      q?.sender ??
      (e.source == MessageSource.statement ? 'Statement' : null) ??
      institutionName(e.observation.institutionId) ??
      'Unknown sender',
  kind: messageKindOf(e.source),
  reader: sourceOf([e.reader]),
  body: q?.body ?? text,
  messageId: e.messageId,
);

MessageKind messageKindOf(MessageSource s) => switch (s) {
  MessageSource.sms => MessageKind.sms,
  MessageSource.email => MessageKind.email,
  MessageSource.statement => MessageKind.statement,
  MessageSource.notification => MessageKind.notification,
  MessageSource.manual => MessageKind.manual,
};

/// A model is installed and selected (`llmModels`); false when it cannot be
/// told (core build, no platform side).
Future<bool> modelInstalled(CaptureApi api) async {
  try {
    return (await api.llmModels()).any((m) => m.active);
  } on Object {
    return false;
  }
}

/// The most messages whose text is fetched for one sheet (the queue's limit).
const maxLinkedMessages = 100;
