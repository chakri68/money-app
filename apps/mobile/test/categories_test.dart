import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/categories.dart';
import 'package:money_app/app/snapshot.dart';

void main() {
  Category debit(String? payee) => categoryOf(payee, credit: false);

  test('payee keywords pick the category, case and punctuation aside', () {
    expect(debit('SWIGGY'), Category.food);
    expect(debit('swiggy.stores@axb'), Category.food);
    expect(debit('Zomato Ltd'), Category.food);
    expect(debit('Swiggy Instamart'), Category.groceries);
    expect(debit('Uber India'), Category.transport);
    expect(debit('rapido@ybl'), Category.transport);
    expect(debit('OLA CABS'), Category.transport);
    expect(debit('zepto marketplace'), Category.groceries);
    expect(debit('BLINKIT'), Category.groceries);
    expect(debit('BigBasket'), Category.groceries);
    expect(debit('AMAZON PAY INDIA'), Category.shopping);
    expect(debit('Flipkart'), Category.shopping);
    expect(debit('MYNTRA DESIGNS'), Category.shopping);
    expect(debit('SIP purchase'), Category.investments);
    expect(debit('ABC Mutual Fund'), Category.investments);
    expect(debit('Zerodha Broking'), Category.investments);
    expect(debit('GROWW'), Category.investments);
  });

  test('whole words only: no match inside another word', () {
    expect(debit('Motorola store'), Category.other);
    expect(debit('gossip cafe'), Category.other);
  });

  test('credits are income; unknown or missing payees are other', () {
    expect(categoryOf('Swiggy', credit: true), Category.income);
    expect(debit('me10000001@okaxis'), Category.other);
    expect(debit(null), Category.other);
    expect(debit(''), Category.other);
  });

  test('the table is data: every keyword is lower case and non-empty', () {
    for (final (k, _) in categoryKeywords) {
      expect(k, isNotEmpty);
      expect(k, k.toLowerCase());
    }
  });
}
