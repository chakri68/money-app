import 'package:money_domain/money_domain.dart' show formatInr;

import '../app/card_bills.dart';
import '../app/insights.dart' show AnomalyReason, Cadence, MoneyFlow, paymentsOf;
import '../app/jobs/saved_insights.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
import '../app/unusual_charges.dart';

/// A made-up message for a sample review item (the preview's "Show message").
LinkedMessage? sampleReviewMessage(String id) => switch (id) {
  'sample-review-1' => LinkedMessage(
    at: DateTime(2026, 11, 21, 13, 4),
    sender: 'VM-MYBANK',
    institution: 'My Bank',
    kind: MessageKind.sms,
    reader: TxnSource.parser,
    body: 'Rs 300.00 spent on card x2391 at UPI-Q8812@ybl on 21-11-26. (sample message)',
  ),
  'sample-review-2' => LinkedMessage(
    at: DateTime(2026, 11, 16, 11, 20),
    sender: 'Statement',
    kind: MessageKind.statement,
    reader: TxnSource.statement,
    body: '16/11/26 DMART AVENUE 2,134.00 Dr (sample statement row)',
  ),
  'sample-review-3' => LinkedMessage(
    at: DateTime(2026, 11, 22, 9, 41),
    sender: 'VM-MYBANK',
    institution: 'My Bank',
    kind: MessageKind.sms,
    reader: TxnSource.ai,
    body: 'Rs 185.00 debited from a/c x2539 to Cafe Mocha. Not you? Call us. (sample message)',
  ),
  'sample-review-4' => LinkedMessage(
    at: DateTime(2026, 11, 23, 18, 2),
    sender: 'VM-MYBANK',
    institution: 'My Bank',
    kind: MessageKind.sms,
    reader: TxnSource.parser,
    body: 'Rs 1,240.00 paid to BigBasket. Avl bal Rs 12,000.00. (sample message)',
  ),
  _ => null,
};

/// The sample's person-like UPI payment (quick labels offered, T20) and
/// the one labelled Auto.
const samplePersonLike = 'sample-person';
const sampleLabelled = 'sample-person-labelled';

/// Made-up data for the web preview. Never real messages or people.
MoneySnapshot sampleSnapshot() {
  final now = DateTime(2026, 11, 24, 20, 15);
  DateTime ago(int days, int h, int m) => DateTime(now.year, now.month, now.day - days, h, m);

  final txns = <Txn>[
    Txn(
      id: 'sample-1',
      at: ago(0, 19, 42),
      title: 'Swiggy',
      payee: 'swiggy.food@mybank',
      // The model's merchant name: a business, never offered quick labels.
      merchant: 'Swiggy',
      amountMinor: 64800,
      category: Category.food,
      account: 'Card ••2391',
      split: const TxnSplit(
        totalMinor: 64800,
        method: SplitMethod.equal,
        yourMinor: 21600,
        shares: [SplitShare('Asha', 21600), SplitShare('Ravi', 21600)],
      ),
    ),
    Txn(
      id: 'sample-2',
      at: ago(0, 9, 5),
      title: 'Rapido',
      amountMinor: 11200,
      category: Category.transport,
      account: 'UPI ••2539',
    ),
    // A UPI payment to a person (T20): a ride paid to the driver's own UPI
    // id; its sheet offers the quick labels.
    Txn(
      id: samplePersonLike,
      at: ago(0, 18, 5),
      title: 'Ramesh Kumar',
      payee: 'ramesh.kumar.sample@okexample',
      amountMinor: 14000,
      category: Category.other,
      account: 'UPI ••2539',
    ),
    // Another, labelled Auto by the owner (the preview's source applies
    // its label: "Auto last month" counts it).
    Txn(
      id: sampleLabelled,
      at: ago(1, 8, 40),
      title: 'Suresh Rao',
      payee: 'suresh.rao.sample@okexample',
      amountMinor: 9500,
      category: Category.other,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-3',
      at: ago(0, 8, 30),
      title: 'Blue Tokai Coffee',
      amountMinor: 32000,
      category: Category.food,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-4',
      at: ago(1, 21, 10),
      title: 'Zepto',
      amountMinor: 118650,
      category: Category.groceries,
      account: 'Card ••2391',
    ),
    Txn(
      id: 'sample-5',
      at: ago(1, 13, 0),
      title: 'Asha',
      amountMinor: 50000,
      credit: true,
      category: Category.transfers,
      account: 'UPI ••2539',
    ),
    // Friends paying back (T13): Asha's ₹300 settled her Zomato part by
    // itself; Ravi's ₹500 matched none of his parts (a suggestion on his
    // sheet). Both stay money received.
    Txn(
      id: samplePaybackSuggested,
      at: DateTime(2026, 11, 23, 10, 5),
      title: 'Ravi',
      payee: '9876501234@okexample',
      amountMinor: 50000,
      credit: true,
      category: Category.transfers,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-6',
      at: ago(2, 18, 25),
      title: 'Uber',
      amountMinor: 38700,
      category: Category.transport,
      account: 'Card ••2391',
      split: const TxnSplit(
        totalMinor: 38700,
        method: SplitMethod.equal,
        yourMinor: 19350,
        shares: [SplitShare('Meera', 19350, settled: true)],
      ),
    ),
    Txn(
      id: 'sample-7',
      at: ago(2, 10, 0),
      title: 'Index fund SIP',
      amountMinor: 500000,
      category: Category.investments,
      account: 'A/c ••2539',
      source: TxnSource.rule,
    ),
    Txn(
      id: 'sample-8',
      at: ago(3, 20, 55),
      title: 'Amazon',
      amountMinor: 249900,
      category: Category.shopping,
      account: 'Card ••2391',
    ),
    Txn(
      id: samplePaybackSettled,
      at: DateTime(2026, 11, 20, 18, 20),
      title: 'Asha',
      payee: 'asha.sample@okexample',
      amountMinor: 30000,
      credit: true,
      category: Category.transfers,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-9',
      at: ago(4, 12, 40),
      title: 'Electricity bill',
      amountMinor: 186000,
      category: Category.bills,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-10',
      at: ago(5, 9, 0),
      title: 'Music streaming',
      amountMinor: 11900,
      category: Category.subscriptions,
      account: 'Card ••4492',
      source: TxnSource.rule,
    ),
    // Ravi's ₹200, applied by hand to his PVR part (part paid, T13).
    Txn(
      id: samplePaybackPart,
      at: ago(5, 8, 30),
      title: 'Ravi',
      payee: '9876501234@okexample',
      amountMinor: 20000,
      credit: true,
      category: Category.transfers,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-11',
      at: ago(6, 22, 5),
      title: 'Zomato',
      amountMinor: 56300,
      category: Category.food,
      account: 'Card ••2391',
      split: const TxnSplit(
        totalMinor: 56300,
        method: SplitMethod.amounts,
        yourMinor: 26300,
        shares: [SplitShare('Asha', 30000, settled: true)],
      ),
    ),
    Txn(
      id: 'sample-12',
      at: ago(7, 19, 30),
      title: 'PVR Cinemas',
      amountMinor: 92000,
      category: Category.other,
      account: 'Card ••2391',
      // Ravi's part was ₹660; his ₹200 paid part of it (₹460 open).
      split: const TxnSplit(
        totalMinor: 92000,
        method: SplitMethod.amounts,
        yourMinor: 26000,
        shares: [SplitShare('Ravi', 66000, paidMinor: 20000)],
      ),
    ),
    Txn(
      id: 'sample-13',
      at: ago(8, 11, 15),
      title: 'DMart',
      amountMinor: 213400,
      category: Category.groceries,
      account: 'UPI ••2539',
      source: TxnSource.statement,
    ),
    Txn(
      id: 'sample-14',
      at: ago(9, 8, 45),
      title: 'Metro card top-up',
      amountMinor: 50000,
      category: Category.transport,
      account: 'UPI ••2539',
    ),
    Txn(
      id: 'sample-15',
      at: ago(10, 14, 0),
      title: 'Cash',
      amountMinor: 200000,
      category: Category.other,
      source: TxnSource.manual,
    ),
    // A card bill paid from the bank (T11): the bank's debit and the card's
    // "payment received" are one payment, and neither is spend or income.
    Txn(
      id: 'sample-bill-paid',
      at: ago(6, 10, 30),
      title: 'Acme Card ••4492',
      payee: 'Credit Card XX4492',
      amountMinor: sampleBillPaidMinor,
      category: Category.bills,
      account: 'A/c ••2539',
      source: TxnSource.rule,
      paysCard: '4492',
      transfer: true,
    ),
    Txn(
      id: 'sample-bill-received',
      at: ago(5, 9, 10),
      title: 'Payment received',
      named: false,
      amountMinor: sampleBillPaidMinor,
      credit: true,
      category: Category.transfers,
      account: 'Card ••4492',
      paysCard: '4492',
      transfer: true,
    ),
    Txn(
      id: 'sample-16',
      at: ago(23, 10, 0),
      title: 'Salary',
      amountMinor: 18500000,
      credit: true,
      category: Category.income,
      account: 'A/c ••2539',
      source: TxnSource.rule,
    ),
    // Last month (October): what a budget's starting hint is from.
    for (final (i, (day, title, amount, category)) in const [
      (28, 'House rent', 1800000, Category.other),
      (21, 'FreshMart', 645000, Category.groceries),
      (17, 'Electronics store', 340000, Category.shopping),
      (12, 'Pizza place', 235000, Category.food),
      (6, 'Cab rides', 98000, Category.transport),
    ].indexed)
      Txn(
        id: 'sample-${17 + i}',
        at: DateTime(2026, 10, day, 13),
        title: title,
        amountMinor: amount,
        category: category,
        account: 'Card ••2391',
      ),
  ];

  // A plausible daily curve up to "today" (24th).
  const daily = [
    4200,
    32000,
    18800,
    0,
    61200,
    9600,
    213400,
    15400,
    88000,
    12000,
    0,
    7600,
    54300,
    23100,
    200000,
    50000,
    213400,
    92000,
    56300,
    11900,
    186000,
    249900,
    538700,
    168650,
  ];

  return MoneySnapshot(
    month: DateTime(2026, 11),
    asOf: DateTime(2026, 11, 24, 21),
    spentMinor: daily.fold(0, (a, b) => a + b),
    spentLastMonthMinor: 3120000,
    incomeMinor: 18500000,
    dailySpendMinor: daily,
    // Reminders the ledger noticed (no due date in the ledger); renewals
    // come from the saved recurrences below, card bills from [cardBills].
    upcoming: [
      UpcomingCharge(title: 'Index fund SIP', amountMinor: 500000, noticed: DateTime(2026, 11, 23), via: 'E-Mandate'),
    ],
    recurrences: sampleRecurrences(),
    cardBills: cardBillsOf(sampleBillsSeen(), paymentsOf(txns)),
    coverage: 0.94,
    people: balancesOf([...txns.map((t) => t.splitPayment).nonNulls, ...sampleOrphanedSplits()]),
    knownPeople: const ['Asha', 'Meera', 'Ravi', 'Kabir'],
    txns: txns,
    review: [
      const ReviewItem(
        id: 'sample-review-1',
        kind: ReviewKind.check,
        title: 'Payee unclear',
        detail: 'A card payment named only by a UPI code. Who was it?',
        amountMinor: 30000,
      ),
      ReviewItem(
        id: 'sample-review-2',
        kind: ReviewKind.check,
        title: 'Possible duplicate',
        detail: 'Same amount and time as a statement row: link them?',
        amountMinor: 213400,
        candidates: [
          for (final t in txns.where((t) => t.id == 'sample-13'))
            ReviewCandidate(txnId: t.id!, title: t.title, amountMinor: t.amountMinor, at: t.at, account: t.account),
        ],
      ),
      const ReviewItem(
        id: 'sample-review-3',
        kind: ReviewKind.check,
        title: 'The model and the text disagree',
        detail: 'Cafe Mocha · 22 Nov. The model says it failed; the text reads as a payment.',
        amountMinor: 18500,
      ),
      const ReviewItem(
        id: 'sample-review-4',
        kind: ReviewKind.waiting,
        title: 'Several amounts',
        detail: 'BigBasket · 23 Nov. The message has more than one amount: which was paid?',
      ),
      const ReviewItem(
        kind: ReviewKind.format,
        title: 'New message format',
        detail: 'The AI read 3 messages of a format it has not seen. Check one.',
      ),
      const ReviewItem(
        kind: ReviewKind.held,
        title: '4 reminders held back',
        detail: '“Will be deducted” notices. Shown under Upcoming, not spent.',
      ),
    ],
  );
}

/// What the insights job found unusual in the sample (T17), by payment:
/// Amazon's ₹2,499 to a payee never paid before, over the ₹2,000 minimum.
final sampleUnusual = {
  'sample-8': UnusualRecord(
    txnId: 'sample-8',
    state: UnusualState.sent,
    at: DateTime(2026, 11, 21, 20, 56),
    paidAt: DateTime(2026, 11, 21, 20, 55),
    amountMinor: 249900,
    reasons: const [AnomalyReason.newPayee],
    title: 'Amazon',
    payeeKey: 'amazon',
    newPayeeMinMinor: 200000,
  ),
};

/// The sample credits from friends (T13): one settled a split, one is a
/// suggestion.
const samplePaybackSettled = 'sample-paid-1';
const samplePaybackSuggested = 'sample-paid-2';
const samplePaybackPart = 'sample-paid-3';

/// The sample bill paid from the bank (and received by the card).
const sampleBillPaidMinor = 845000;

/// Made-up card bills (T11) as their messages gave them: card ••2391's due
/// in three days, unpaid; card ••4492's paid from the bank before its due
/// date.
List<BillSeen> sampleBillsSeen() => [
  BillSeen(
    messageId: 'sample-bill-msg-1',
    card: '2391',
    issuer: 'Acme',
    totalMinor: 4218000,
    minimumMinor: 211000,
    dueOn: DateTime(2026, 11, 27),
    at: DateTime(2026, 11, 21, 10),
  ),
  BillSeen(
    messageId: 'sample-bill-msg-2',
    card: '4492',
    issuer: 'Acme',
    totalMinor: sampleBillPaidMinor,
    minimumMinor: 42300,
    dueOn: DateTime(2026, 11, 20),
    at: DateTime(2026, 11, 1, 9),
  ),
];

/// Made-up linked messages for a sample transaction's detail sheet: an SMS
/// worded from its fields (a statement row for a statement transaction, none
/// for one entered by hand), plus an email receipt for split ones.
/// The made-up SMS id of sample payment [txnId] (its sheet's message).
String sampleMessageId(String? txnId) => 'sms:$txnId';

TxnDetail sampleDetail(Txn t) {
  final rs = 'Rs.${formatInr(t.amountMinor, symbol: false).replaceAll(',', '')}';
  final mask = t.account?.split('••').last ?? '0000';
  final payee = t.title.toUpperCase();
  final date = '${t.at.day.toString().padLeft(2, '0')}-${t.at.month.toString().padLeft(2, '0')}-${t.at.year % 100}';
  final card = t.account?.startsWith('Card') ?? false;
  return TxnDetail(
    messages: switch (t.source) {
      TxnSource.manual => const [],
      TxnSource.statement => [
        LinkedMessage(
          at: t.at,
          sender: 'Account statement',
          messageId: 'stmt:${t.id}',
          kind: MessageKind.statement,
          reader: TxnSource.statement,
          body: '$date  $payee  $rs Dr (sample row)',
        ),
      ],
      _ => [
        LinkedMessage(
          at: t.at,
          sender: 'VM-MYBANK',
          institution: 'My Bank',
          messageId: sampleMessageId(t.id),
          kind: MessageKind.sms,
          reader: t.source,
          body: t.credit
              ? '$rs credited to a/c **$mask from $payee on $date. (sample message)'
              : card
              ? '$rs spent on card ending $mask at $payee on $date. Not you? Call your bank. (sample message)'
              : '$rs debited from a/c **$mask to $payee on $date. UPI ref 000000000000. (sample message)',
        ),
        if (t.splitWith.isNotEmpty)
          LinkedMessage(
            at: t.at.add(const Duration(minutes: 3)),
            sender: 'Order receipts',
            kind: MessageKind.email,
            reader: TxnSource.ai,
            body: 'Your $payee order: total ${formatInr(t.amountMinor)}. (sample receipt)',
          ),
      ],
    },
  );
}

/// A made-up split whose payment is no longer recorded (orphaned): shown on
/// the Splits tab, never dropped.
List<SplitPayment> sampleOrphanedSplits() => [
  SplitPayment(
    txnId: 'sample-gone-1',
    title: 'Concert tickets',
    at: DateTime(2026, 11, 9, 18, 30),
    orphaned: true,
    split: const TxnSplit(
      totalMinor: 180000,
      method: SplitMethod.equal,
      yourMinor: 90000,
      shares: [SplitShare('Meera', 90000)],
    ),
  ),
];

/// Made-up recurring payments as the insights job would save them (T10):
/// four subscriptions renewing (one whose price went up, one yearly), one
/// stopped, and a SIP that is not a subscription.
List<SavedRecurrence> sampleRecurrences() {
  SavedRecurrence r(
    String name,
    Category category,
    Cadence cadence,
    int amount,
    DateTime last,
    DateTime next, {
    int? previous,
    bool mandate = false,
    bool lapsed = false,
    bool subscription = true,
    String? lastId,
  }) => SavedRecurrence(
    payeeKey: name.toLowerCase(),
    payee: name,
    category: category.name,
    flow: MoneyFlow.spend,
    cadence: cadence,
    currentMinor: amount,
    previousMinor: previous,
    lastMinor: amount,
    lastAt: last,
    lastId: lastId,
    nextAt: next,
    priceChanged: previous != null,
    priceChangedAt: previous != null ? last : null,
    spreadPercent: 0,
    mandate: mandate,
    lapsed: lapsed,
    confidence: 100,
    count: 6,
    subscription: subscription,
  );
  final (m, y) = (Cadence.monthly, Cadence.yearly);
  return [
    r('Video streaming', Category.subscriptions, m, 14900, DateTime(2026, 10, 26, 6), DateTime(2026, 11, 26, 6), mandate: true),
    r('Index fund SIP', Category.investments, m, 500000, DateTime(2026, 11, 22, 10), DateTime(2026, 12, 22, 10),
        mandate: true, subscription: false, lastId: 'sample-7'),
    r('Mobile plan', Category.bills, m, 34900, DateTime(2026, 11, 6, 8), DateTime(2026, 12, 6, 8), mandate: true),
    r('Music streaming', Category.subscriptions, m, 11900, DateTime(2026, 11, 19, 9), DateTime(2026, 12, 19, 9),
        previous: 9900, lastId: 'sample-10'),
    r('Cloud storage', Category.subscriptions, y, 150000, DateTime(2026, 2, 14, 12), DateTime(2027, 2, 14, 12)),
    r('Gym', Category.other, m, 99900, DateTime(2026, 8, 3, 7), DateTime(2026, 9, 3, 7), lapsed: true),
  ];
}
