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

  test('subscriptions and rent, as the phone showed them (synthetic shapes)', () {
    expect(debit('ANTHROPIC* CLAUDE SUB'), Category.subscriptions);
    expect(debit('OPENAI *CHATGPT SUBSCR'), Category.subscriptions);
    expect(debit('ChatGPT Plus'), Category.subscriptions);
    expect(debit('YOUTUBE PREMIUM'), Category.subscriptions);
    expect(debit('youtubepremium@hdfcbank'), Category.subscriptions);
    expect(debit('JIOHOTSTAR'), Category.subscriptions);
    expect(debit('Disney Hotstar'), Category.subscriptions);
    expect(debit('NETFLIX COM'), Category.subscriptions);
    expect(debit('Spotify India'), Category.subscriptions);
    expect(debit('Amazon Prime'), Category.subscriptions);
    expect(debit('PRIME VIDEO'), Category.subscriptions);
    expect(debit('AMAZON PAY INDIA'), Category.shopping, reason: 'Amazon without Prime is shopping');
    expect(debit('ZOLOSTAYS HOMES PVT LTD'), Category.bills);
    expect(debit('NestAway Technologies'), Category.bills);
    expect(debit('STANZA LIVING'), Category.bills);
    expect(debit('House rent December'), Category.bills);
    expect(debit('Parent gift'), Category.other, reason: 'rent only as a whole word');
  });

  test('a keyword also matches at the start of a UPI id', () {
    expect(debit('uberindia@axl'), Category.transport);
    expect(debit('zeptomarketplace@ybl'), Category.groceries);
    expect(debit('Paid to swiggyinstamart@icici'), Category.groceries);
    expect(debit('bigbasketonline@hdfc'), Category.groceries);
    // Only at the start of the local part, and not for short keywords.
    expect(debit('myuber@ybl'), Category.other);
    expect(debit('olafandco@okaxis'), Category.other);
    expect(debit('sipwala@okaxis'), Category.other);
    // Not without an '@'.
    expect(debit('uberindia'), Category.other);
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
