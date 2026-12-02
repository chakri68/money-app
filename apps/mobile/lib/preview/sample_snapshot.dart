import '../app/snapshot.dart';

/// Made-up data for the web preview. Never real messages or people.
MoneySnapshot sampleSnapshot() {
  final now = DateTime(2026, 11, 24, 20, 15);
  DateTime ago(int days, int h, int m) => DateTime(now.year, now.month, now.day - days, h, m);

  final txns = <Txn>[
    Txn(at: ago(0, 19, 42), title: 'Swiggy', amountMinor: 64800, category: Category.food,
        account: 'Card ••2391', splitWith: ['Asha', 'Ravi']),
    Txn(at: ago(0, 9, 5), title: 'Rapido', amountMinor: 11200, category: Category.transport, account: 'UPI ••2539'),
    Txn(at: ago(0, 8, 30), title: 'Blue Tokai Coffee', amountMinor: 32000, category: Category.food,
        account: 'UPI ••2539'),
    Txn(at: ago(1, 21, 10), title: 'Zepto', amountMinor: 118650, category: Category.groceries,
        account: 'Card ••2391'),
    Txn(at: ago(1, 13, 0), title: 'Asha', amountMinor: 50000, credit: true, category: Category.transfers,
        account: 'UPI ••2539'),
    Txn(at: ago(2, 18, 25), title: 'Uber', amountMinor: 38700, category: Category.transport, account: 'Card ••2391'),
    Txn(at: ago(2, 10, 0), title: 'Index fund SIP', amountMinor: 500000, category: Category.investments,
        account: 'A/c ••2539', source: TxnSource.rule),
    Txn(at: ago(3, 20, 55), title: 'Amazon', amountMinor: 249900, category: Category.shopping,
        account: 'Card ••2391'),
    Txn(at: ago(4, 12, 40), title: 'Electricity bill', amountMinor: 186000, category: Category.bills,
        account: 'UPI ••2539'),
    Txn(at: ago(5, 9, 0), title: 'Music streaming', amountMinor: 11900, category: Category.subscriptions,
        account: 'Card ••4492', source: TxnSource.rule),
    Txn(at: ago(6, 22, 5), title: 'Zomato', amountMinor: 56300, category: Category.food, account: 'Card ••2391'),
    Txn(at: ago(7, 19, 30), title: 'PVR Cinemas', amountMinor: 92000, category: Category.other,
        account: 'Card ••2391', splitWith: ['Ravi']),
    Txn(at: ago(8, 11, 15), title: 'DMart', amountMinor: 213400, category: Category.groceries,
        account: 'UPI ••2539', source: TxnSource.statement),
    Txn(at: ago(9, 8, 45), title: 'Metro card top-up', amountMinor: 50000, category: Category.transport,
        account: 'UPI ••2539'),
    Txn(at: ago(10, 14, 0), title: 'Cash', amountMinor: 200000, category: Category.other, source: TxnSource.manual),
    Txn(at: ago(23, 10, 0), title: 'Salary', amountMinor: 18500000, credit: true, category: Category.income,
        account: 'A/c ••2539', source: TxnSource.rule),
  ];

  // A plausible daily curve up to "today" (24th).
  const daily = [
    4200, 32000, 18800, 0, 61200, 9600, 213400, 15400, 88000, 12000, 0, 7600, 54300, 23100,
    200000, 50000, 213400, 92000, 56300, 11900, 186000, 249900, 538700, 168650,
  ];

  return MoneySnapshot(
    month: DateTime(2026, 11),
    spentMinor: daily.fold(0, (a, b) => a + b),
    spentLastMonthMinor: 3120000,
    incomeMinor: 18500000,
    dailySpendMinor: daily,
    upcoming: [
      UpcomingCharge(title: 'Video streaming', amountMinor: 14900, due: DateTime(2026, 11, 26), via: 'AutoPay'),
      UpcomingCharge(title: 'Index fund SIP', amountMinor: 500000, due: DateTime(2026, 12, 1), via: 'E-Mandate'),
      UpcomingCharge(title: 'Credit card bill', amountMinor: 4218000, due: DateTime(2026, 12, 4), via: 'Card ••2391'),
      UpcomingCharge(title: 'Mobile plan', amountMinor: 34900, due: DateTime(2026, 12, 6), via: 'AutoPay'),
    ],
    coverage: 0.94,
    people: const [PersonBalance('Asha', 21600), PersonBalance('Ravi', 67600), PersonBalance('Meera', -45000)],
    txns: txns,
    review: const [
      ReviewItem(
        kind: ReviewKind.check,
        title: 'Payee unclear',
        detail: 'A card payment named only by a UPI code. Who was it?',
        amountMinor: 30000,
      ),
      ReviewItem(
        kind: ReviewKind.check,
        title: 'Possible duplicate',
        detail: 'Same amount and time as a statement row: link them?',
        amountMinor: 213400,
      ),
      ReviewItem(
        kind: ReviewKind.format,
        title: 'New message format',
        detail: 'The AI read 3 messages of a format it has not seen. Check one.',
      ),
      ReviewItem(
        kind: ReviewKind.held,
        title: '4 reminders held back',
        detail: '“Will be deducted” notices. Shown under Upcoming, not spent.',
      ),
    ],
  );
}
