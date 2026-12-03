// Synthetic payees and amounts only.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show AnomalyReason, paymentsOf;
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/preview/sample_source.dart';

Txn _txn(String title, int minor, DateTime at, {bool credit = false, String? raw}) => Txn(
  id: 'id-$title-$minor-$at',
  at: at,
  title: title,
  amountMinor: minor,
  category: Category.other,
  credit: credit,
  payee: raw,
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
}
