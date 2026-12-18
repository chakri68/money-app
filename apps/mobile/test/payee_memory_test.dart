// Synthetic payees and amounts only.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason, paymentsOf;
import 'package:money_app/app/payee.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/preview/sample_source.dart';

Txn _txn(
  String title,
  int minor,
  DateTime at, {
  bool credit = false,
  String? raw,
  Category category = Category.other,
  String? account,
}) => Txn(
  id: 'id-$title-$minor-$at',
  at: at,
  title: title,
  amountMinor: minor,
  category: category,
  credit: credit,
  payee: raw,
  account: account,
);

void main() {
  group('PayeeRef', () {
    test('keyed by the display name (trimmed, spaces collapsed, lower case) and direction', () {
      final a = PayeeRef.named('  Corner   Shop ', credit: false, raw: 'CORNERSHOP.1@OKBANK')!;
      expect(a.key, 'corner shop');
      expect(a.raw, 'cornershop.1@okbank');
      expect(a, PayeeRef.named('corner shop', credit: false));
      expect(a, isNot(PayeeRef.named('corner shop', credit: true)));
      expect(PayeeRef.named(' ', credit: false), isNull);
      expect(PayeeRef.named(null, credit: false), isNull);
    });

    test("an entered payee is keyed as its posted payment's title will be", () {
      expect(PayeeRef.entered('blinkit.rzp@okaxis', credit: false)?.key, 'blinkit');
      expect(PayeeRef.entered('Zomato Ltd', credit: false)?.key, 'zomato');
      expect(PayeeRef.entered(null, credit: false), isNull);
    });

    test('a payment without a payee has none (its category is chosen for it alone)', () {
      final t = Txn(
        at: DateTime(2026, 12, 1),
        title: 'Payment',
        amountMinor: 1,
        category: Category.other,
        named: false,
      );
      expect(t.payeeRef, isNull);
      expect(_txn('Swiggy', 1, DateTime(2026, 12, 1)).payeeRef, PayeeRef.named('swiggy', credit: false));
    });
  });

  test("a profile joins the user's choices and what the payments say", () {
    final swiggy = PayeeRef.named('Swiggy', credit: false)!;
    final memory = PayeeMemory(
      {
        swiggy: const PayeeChoices(category: Category.groceries, fine: {AnomalyReason.oddHour}),
      },
      // Over the listed transactions, as the snapshot builds it.
      paymentsOf([
        _txn('Swiggy', 300, DateTime(2026, 11, 3)),
        _txn('Swiggy', 100, DateTime(2026, 11, 1)),
        _txn('Swiggy', 1000, DateTime(2026, 11, 2)),
        _txn('Swiggy', 5000, DateTime(2026, 11, 4), credit: true),
      ]),
    );
    final p = memory.of(swiggy);
    expect(p.category, Category.groceries);
    expect(p.count, 3);
    expect(p.firstSeen, DateTime(2026, 11, 1));
    expect(p.lastSeen, DateTime(2026, 11, 3));
    expect(p.usualMinor, 300, reason: 'the median, nothing confirmed');
    expect(p.isFine(AnomalyReason.oddHour), isTrue);
    expect(p.isFine(AnomalyReason.newPayee), isFalse);
    final refund = memory.of(PayeeRef.named('Swiggy', credit: true)!);
    expect((refund.category, refund.count), (null, 1));
    final unknown = memory.of(PayeeRef.named('New Place', credit: false)!);
    expect((unknown.category, unknown.count, unknown.usualMinor, unknown.firstSeen), (null, 0, null, null));
  });

  test("a confirmed usual amount wins over the median", () {
    final a = PayeeRef.named('Gym', credit: false)!;
    final memory = PayeeMemory({a: const PayeeChoices(usualMinor: 150000)}, const []);
    expect(memory.of(a).usualMinor, 150000);
  });

  test("category order: the payment's choice, the payee's, the model's, the keyword table's", () {
    const payee = PayeeChoices(category: Category.groceries);
    expect(shownCategory(forPayment: Category.bills, payee: payee, text: 'swiggy', credit: false), (
      Category.bills,
      true,
    ));
    expect(shownCategory(payee: payee, suggested: 'shopping', text: 'swiggy', credit: false), (
      Category.groceries,
      true,
    ));
    expect(shownCategory(suggested: 'shopping', text: 'swiggy', credit: false), (Category.shopping, false));
    expect(shownCategory(text: 'swiggy', credit: false), (Category.food, false));
    expect(shownCategory(payee: PayeeChoices.none, text: 'swiggy', credit: false), (Category.food, false));
  });

  test('the preview keeps payee choices in memory through the same API', () async {
    final source = SampleMoneySource();
    var s = await source.load();
    final t = s.txns.firstWhere((t) => t.payeeRef != null && !t.credit);
    final ref = t.payeeRef!;
    await source.chooseCategory(ref, Category.bills);
    await source.setUsualAmount(ref, 4200);
    await source.rename(ref, ' Renamed ');
    await source.markAsked(ref);
    await source.setFine(ref, AnomalyReason.farAboveUsual, fine: true);
    s = await source.load();
    final p = s.payees.of(ref);
    expect(p.category, Category.bills);
    expect(p.choices.usualMinor, 4200);
    expect(p.choices.displayName, 'Renamed');
    expect(s.txns.where((x) => x.payeeRef == ref).map((x) => x.title).toSet(), {'Renamed'}, reason: 'the name shows');
    expect(p.choices.askedCategoryAt, isNotNull);
    expect(p.isFine(AnomalyReason.farAboveUsual), isTrue);
    expect(
      s.txns.where((x) => x.payeeRef == ref).every((x) => x.category == Category.bills && x.categoryChosen),
      isTrue,
    );
    await source.chooseCategory(ref, null);
    await source.setFine(ref, AnomalyReason.farAboveUsual, fine: false);
    s = await source.load();
    expect(s.payees.of(ref).category, isNull);
    expect(s.payees.of(ref).choices.usualMinor, 4200, reason: 'other choices stay');
    expect(s.payees.of(ref).isFine(AnomalyReason.farAboveUsual), isFalse);
  });

  group('smart defaults (the add sheet)', () {
    final now = DateTime(2026, 12, 3, 20);
    DateTime ago(int days) => DateTime(2026, 12, 3 - days, 12);
    const accounts = [
      AccountChoice('acct:cash', 'Cash'),
      AccountChoice('acct:card', 'Card ••0001'),
      AccountChoice('acct:bank', 'A/c ••0002'),
    ];

    PayeeMemory memoryOf(List<Txn> txns, [Map<PayeeRef, PayeeChoices> choices = const {}]) =>
        PayeeMemory(choices, paymentsOf(txns));

    test('suggestions: ranked by insights, per direction, named as listed, computed once', () {
      final memory = memoryOf([
        _txn('Corner Shop', 100, ago(1)),
        _txn('Corner Shop', 100, ago(3)),
        _txn('Tea Point', 100, ago(0)),
        _txn('Old Gym', 100, ago(200)),
        _txn('Friend A', 100, ago(0), credit: true),
        // No payee: never suggested.
        Txn(at: ago(0), title: 'Payment', amountMinor: 1, category: Category.other, named: false),
      ]);
      final spent = memory.suggestions(credit: false, now: now);
      expect([for (final s in spent) s.name], ['Corner Shop', 'Tea Point', 'Old Gym']);
      expect(spent.first.payee, PayeeRef.named('Corner Shop', credit: false));
      expect([for (final s in memory.suggestions(credit: true, now: now)) s.name], ['Friend A']);
      expect(identical(memory.suggestions(credit: false, now: now), spent), isTrue);
    });

    test('before anything is typed: no transfers, investments, masked names or payees older than 90 days; typing finds them', () {
      final memory = memoryOf(
        [
          _txn('Tea Point', 100, ago(1)),
          _txn('Index Fund', 500000, ago(1), category: Category.investments),
          _txn('Own Wallet', 100000, ago(1), category: Category.transfers),
          _txn('UPI ••0101', 2000, ago(1)),
          _txn('Asha Rao', 30000, ago(2)),
          _txn('Old Gym', 100, ago(200)),
          // The user's choice decides: a payee they moved to Food is offered.
          _txn('Gift Fund', 100, ago(3), category: Category.investments),
        ],
        {PayeeRef.named('Gift Fund', credit: false)!: const PayeeChoices(category: Category.food)},
      );
      final all = memory.suggestions(credit: false, now: now);
      List<String> names(String typed) => [for (final s in matchingPayees(all, typed)) s.name];
      expect(names(''), ['Tea Point', 'Asha Rao', 'Gift Fund'], reason: 'people are kept');
      expect(names('ind'), ['Index Fund']);
      expect(names('own'), ['Own Wallet']);
      expect(names('upi'), ['UPI ••0101']);
      expect(names('old'), ['Old Gym']);
    });

    test("a chip's name entered as the payee keys the same payee (round trip)", () {
      // Synthetic raw names through the loader's naming, as the chips show them.
      final raws = [
        'ACME FOODS PVT LTD',
        'zomatoltd',
        'blinkit.rzp@okaxis',
        'rahul.sharma@okbank',
        '9876543210@ybl',
        'gpay-11223344@okbank',
        'H&M',
        'CORNER SHOP COM',
        'VPA tea.point@upi',
      ];
      final txns = [
        for (final (i, raw) in raws.indexed)
          for (final credit in [false, true])
            _txn(displayPayee(raw, merchant: null) ?? 'Payment', 100 + i, ago(i), credit: credit, raw: raw),
      ];
      final memory = memoryOf(txns);
      for (final credit in [false, true]) {
        final all = memory.suggestions(credit: credit, now: now);
        expect(all, hasLength(raws.length));
        for (final s in all) {
          expect(PayeeRef.entered(s.name, credit: credit), s.payee, reason: s.name);
        }
      }
    });

    test('matching: prefix of the name or of a word, case ignored; the exact one left out; at most six', () {
      final all = [
        for (final n in ['Corner Shop', 'Tea Point', 'Blue Tea House', 'Shopper Stop', 'Teal Mart'])
          PayeeSuggestion(PayeeRef.named(n, credit: false)!, n),
      ];
      List<String> names(String typed) => [for (final s in matchingPayees(all, typed)) s.name];
      expect(names(''), hasLength(5));
      expect(names('  te '), ['Tea Point', 'Blue Tea House', 'Teal Mart']);
      expect(names('SHOP'), ['Corner Shop', 'Shopper Stop']);
      expect(names('ea'), isEmpty, reason: 'not a match inside a word');
      expect(names('tea point'), isEmpty, reason: 'already picked');
      final many = [for (var i = 0; i < 9; i++) PayeeSuggestion(PayeeRef.named('Shop $i', credit: false)!, 'Shop $i')];
      expect(matchingPayees(many, 'shop'), hasLength(6));
    });

    test('category: the payee choice, else their last payment, else the keyword table; Income when received', () {
      final memory = memoryOf(
        [_txn('Corner Shop', 100, ago(1), category: Category.groceries), _txn('Tea Point', 100, ago(1))],
        {PayeeRef.named('Tea Point', credit: false)!: const PayeeChoices(category: Category.food)},
      );
      expect(entryCategory(memory, 'Tea Point', credit: false), Category.food);
      expect(entryCategory(memory, ' corner  shop ', credit: false), Category.groceries);
      expect(entryCategory(memory, 'Swiggy', credit: false), Category.food, reason: 'keyword table');
      expect(entryCategory(null, 'Corner Shop', credit: false), Category.other);
      expect(entryCategory(memory, 'Corner Shop', credit: true), Category.income);
    });

    test('usual amount: the confirmed one, else a steady median, else none', () {
      final steady = [for (var i = 0; i < 3; i++) _txn('Tea Point', 1800 + i * 10, ago(i))];
      final spread = [for (final (i, m) in [1000, 5000, 20000].indexed) _txn('Corner Shop', m, ago(i))];
      final two = [_txn('Bakery', 5000, ago(1)), _txn('Bakery', 5000, ago(2))];
      final tea = PayeeRef.named('Tea Point', credit: false)!;
      final memory = memoryOf([...steady, ...spread, ...two]);
      expect(memory.of(tea).suggestedMinor, 1810);
      expect(memory.of(PayeeRef.named('Corner Shop', credit: false)!).suggestedMinor, isNull);
      expect(memory.of(PayeeRef.named('Bakery', credit: false)!).suggestedMinor, isNull);
      final confirmed = memoryOf([...spread], {
        PayeeRef.named('Corner Shop', credit: false)!: const PayeeChoices(usualMinor: 4500),
      });
      expect(confirmed.of(PayeeRef.named('Corner Shop', credit: false)!).suggestedMinor, 4500);
    });

    test("account: the payee's last known one, else the last entry's, else the first (cash)", () {
      final memory = memoryOf([
        _txn('Corner Shop', 100, ago(3), account: 'A/c ••0002'),
        _txn('Corner Shop', 100, ago(1), account: 'Card ••0001'),
        _txn('Corner Shop', 100, ago(0)),
        _txn('Tea Point', 100, ago(1), account: 'Card ••9999'),
      ]);
      PayeeProfile p(String n) => memory.of(PayeeRef.named(n, credit: false)!);
      expect(entryAccount(accounts, payee: p('Corner Shop'), lastUsed: 'acct:bank'), 'acct:card');
      // An account no longer offered falls through.
      expect(entryAccount(accounts, payee: p('Tea Point'), lastUsed: 'acct:bank'), 'acct:bank');
      expect(entryAccount(accounts, payee: p('New Place'), lastUsed: 'acct:gone'), 'acct:cash');
      expect(entryAccount(accounts), 'acct:cash');
      expect(entryAccount(const []), isNull);
    });
  });
}
