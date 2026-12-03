// Card bills (T11). Every message here is SYNTHETIC: invented banks, cards
// and numbers, never real SMS content.
import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

final _sent = DateTime(2026, 11, 21, 10);

CardBill? bill(String body, {DateTime? sentAt}) => readCardBill(body, sentAt: sentAt ?? _sent);

void main() {
  group('readCardBill', () {
    test('reads card, total, minimum and due date across bank wordings', () {
      final cases = <String, (String, int, int?, DateTime)>{
        'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, Min Amt Due Rs.620.00, due by 15-12-26.':
            ('2391', 1234000, 62000, DateTime(2026, 12, 15)),
        'ICICI Bank Credit Card XX2468 statement is sent to your registered email. Total Amount Due: INR 8,456.50; '
                'Minimum Amount Due: INR 430.00; Due Date: 05-JAN-27.':
            ('2468', 845650, 43000, DateTime(2027, 1, 5)),
        'Reminder: Your SBI Card ending 1357 statement: Total Amt Due Rs.23,999.00, Min Amt Due Rs.1,200.00. '
                'Payable by 02/12/2026. Ignore if already paid.':
            ('1357', 2399900, 120000, DateTime(2026, 12, 2)),
        'Your Axis Bank Credit Card XX9753 bill of INR 4,560.00 is due on 18-12-2026. Minimum amount due INR 230.00.':
            ('9753', 456000, 23000, DateTime(2026, 12, 18)),
        'Acme Express Card ending 51005: statement balance Rs.31,200.00, minimum payment due Rs.1,560.00, '
                'payment due date December 20, 2026.':
            ('1005', 3120000, 156000, DateTime(2026, 12, 20)),
        'Northwind Card no. XXXX7788 Total outstanding Rs 9,999 payable before 2026-12-30.':
            ('7788', 999900, null, DateTime(2026, 12, 30)),
        'Statement for card x3141 generated on 21-11-26. Total due: ₹5,000.00. MAD ₹250.00. Pay by 11th Dec 2026.':
            ('3141', 500000, 25000, DateTime(2026, 12, 11)),
      };
      for (final MapEntry(key: body, value: (card, total, min, due)) in cases.entries) {
        final b = bill(body);
        expect(b, isNotNull, reason: body);
        expect((b!.card, b.totalMinor, b.minimumMinor, b.dueOn), (card, total, min, due), reason: body);
      }
    });

    test('rejects messages that are not a bill, or whose figures do not check out', () {
      for (final body in [
        // No card number.
        'Your credit card bill: Total Amt Due Rs.12,340.00, due by 15-12-26.',
        // No due date, or one before the message, or too far ahead.
        'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, Min Amt Due Rs.620.00.',
        'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, due by 15-11-26.',
        'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, due by 15-03-27.',
        // Not a date.
        'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, due by 31-02-27.',
        // No total label: a spend, a promo, an OTP.
        'Rs.849.00 spent on your Acme Bank Credit Card ending 4444 at ACME MART on 25/11/26.',
        'Pay your Acme Card XX2391 bill on AcmePay by 30-11-26 and get Rs.50 cashback!',
        '483920 is the OTP for txn of Rs.2,499.00 on card ending 9876 by 25-11-26.',
        // Two different totals; a minimum above the total.
        'Card XX2391: Total Amt Due Rs.12,340.00. Total Amt Due Rs.13,000.00. Due by 15-12-26.',
        'Card XX2391: Total Amt Due Rs.620.00, Min Amt Due Rs.12,340.00, due by 15-12-26.',
        // Two cards named.
        'Card XX2391 and Card XX5520: Total Amt Due Rs.12,340.00, due by 15-12-26.',
        // Two possible due dates, neither after due wording.
        'Card XX2391: Total Amt Due Rs.12,340.00 for 25-11-26 and 30-11-26.',
      ]) {
        expect(bill(body), isNull, reason: body);
      }
    });

    test('dates without a year are the next such day; more card number shapes (T11 review M2)', () {
      final cases = <String, (String, DateTime)>{
        'Card XX2391: Total Amt Due Rs.1,000.00, due by 15 Dec.': ('2391', DateTime(2026, 12, 15)),
        'Card XX2391: Total Amt Due Rs.1,000.00. Due date 15/12.': ('2391', DateTime(2026, 12, 15)),
        'Card XX2391: Total Amt Due Rs.1,000.00, pay by Dec 15th.': ('2391', DateTime(2026, 12, 15)),
        'Card XX 2391: Total Amt Due Rs.1,000.00, due by 15-12-26.': ('2391', DateTime(2026, 12, 15)),
        'Card 4XXX XXXX XXXX 2391: Total Amt Due Rs.1,000.00, due by 15-12-26.': ('2391', DateTime(2026, 12, 15)),
        'Acme Bank Credit Card Account 4xxx2391: Total Amt Due Rs.1,000.00, due by 15-12-26.': ('2391', DateTime(2026, 12, 15)),
      };
      for (final MapEntry(key: body, value: (card, due)) in cases.entries) {
        final b = bill(body);
        expect((b?.card, b?.dueOn), (card, due), reason: body);
      }
      // Across the new year: a December message, a January date.
      expect(bill('Card XX2391: Total Amt Due Rs.1,000.00, due by 5 Jan.', sentAt: DateTime(2026, 12, 20))!.dueOn,
          DateTime(2027, 1, 5));
      // Past this year's day and more than 60 days to next year's: none.
      expect(bill('Card XX2391: Total Amt Due Rs.1,000.00, due by 15/11.'), isNull);
      // A word that starts like a month is no date.
      expect(bill('Card XX2391: Total Amt Due Rs.1,000.00, 15 declined, due by 15-12-26.')!.dueOn, DateTime(2026, 12, 15));
    });

    test('the date nearest after due wording wins over another date (T11 review M9)', () {
      expect(bill('Card XX2391: Total Amt Due Rs.5,000.00, due by 15-12-26 (last payment Rs.5,000 on 01-12-26).')!.dueOn,
          DateTime(2026, 12, 15));
    });

    test('the due date may be the day the message came; a statement date that day is not it', () {
      final b = bill('Card XX2391 statement dated 21-11-26: Total Amt Due Rs.1,000.00, due by 11-12-26.');
      expect(b!.dueOn, DateTime(2026, 12, 11));
      expect(bill('Card XX2391: Total Amt Due Rs.1,000.00 due today 21-11-26.')!.dueOn, DateTime(2026, 11, 21));
    });

    test('round-trips as JSON; an unreadable one is null', () {
      final b = bill('HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, Min Amt Due Rs.620.00, due by 15-12-26.')!;
      expect(b.toJson(), {'card': '2391', 'total': 1234000, 'min': 62000, 'due': '2026-12-15'});
      expect(CardBill.fromJson(jsonDecode(jsonEncode(b.toJson()))), b);
      expect(CardBill.fromJson({'card': '2391', 'total': 0, 'due': '2026-12-15'}), isNull);
      expect(CardBill.fromJson({'card': '2391', 'total': 5, 'due': 'soon'}), isNull);
      expect(CardBill.fromJson('x'), isNull);
    });
  });

  group('cardBillReading (the model leads, code reads)', () {
    const body = 'HDFC Bank Credit Card XX2391: Total Amt Due Rs.12,340.00, Min Amt Due Rs.620.00, due by 15-12-26.';
    Observation read(Map<String, Object?> answer, {DateTime? sentAt, RuleBook? book}) => resolveReading(
      body,
      book ?? RuleBook(),
      ai: FieldProposal.fromJson(answer),
      model: 'm',
      sentAt: sentAt ?? _sent,
    );

    test('the model says upcoming with the total: an upcoming item for the total, bill attached', () {
      final o = read({'amount': '12,340.00', 'kind': 'upcoming'});
      expect(o.status, ObservationStatus.parsed);
      expect(o.kind, ObservationKind.upcoming);
      expect(o.amountMinor, 1234000);
      expect(o.amountChecked, isTrue);
      expect(o.accountLast4, '2391');
      expect(o.parser, 'ai:m');
      expect(o.bill, CardBill(card: '2391', totalMinor: 1234000, minimumMinor: 62000, dueOn: DateTime(2026, 12, 15)));
      expect(o.movesMoney, isFalse);
    });

    test('the minimum, no amount, or "balance" (a statement) agree too', () {
      expect(read({'amount': '620.00', 'kind': 'upcoming'}).bill, isNotNull);
      expect(read({'amount': null, 'kind': 'upcoming'}).bill, isNotNull);
      final statement = read({'amount': null, 'kind': 'balance'});
      expect(statement.bill, isNotNull);
      expect(statement.status, ObservationStatus.parsed, reason: 'a bill leaves review and is not ignored');
    });

    test('the model calling it a payment, or another amount, is a disagreement: no bill', () {
      expect(read({'amount': '12,340.00', 'direction': 'debit', 'kind': 'transaction'}).bill, isNull);
      expect(read({'amount': '1,000.00', 'kind': 'upcoming'}).bill, isNull);
      expect(read({'amount': null, 'kind': 'other'}).bill, isNull);
      expect(read({'amount': null, 'kind': 'failed'}).bill, isNull);
    });

    test('no usable answer (garbled, or no model yet): code\'s bill, provisional (T11 review M3)', () {
      for (final o in [
        read(const {}),
        resolveReading(body, RuleBook(), sentAt: _sent),
      ]) {
        expect(o.bill?.checked, isFalse);
        expect(o.bill?.totalMinor, 1234000);
        expect((o.status, o.kind, o.movesMoney), (ObservationStatus.parsed, ObservationKind.upcoming, false));
      }
      final stored = read(const {}).bill!.toJson();
      expect(stored['unchecked'], isTrue);
      expect(CardBill.fromJson(stored)!.checked, isFalse);
      expect(read({'kind': 'upcoming'}).bill!.toJson().containsKey('unchecked'), isFalse);
      // A promo look-alike the model calls "other" stays hidden.
      expect(read({'amount': null, 'kind': 'other'}).bill, isNull);
    });

    test('without the message date there is no bill; a format marked "not a payment" stays ignored', () {
      expect(resolveReading(body, RuleBook(), ai: FieldProposal.fromJson({'kind': 'upcoming'})).bill, isNull);
      final ignore = RuleBook([TemplateRule.ignore(id: 'r', body: body)]);
      final o = read({'amount': '12,340.00', 'kind': 'upcoming'}, book: ignore);
      expect(o.status, ObservationStatus.ignored);
      expect(o.bill, isNull);
    });

    test('an "ignore if paid" reminder is still a bill, never a payment', () {
      const reminder = 'Reminder: Your SBI Card ending 1357 statement: Total Amt Due Rs.23,999.00, '
          'Min Amt Due Rs.1,200.00. Payable by 02/12/2026. Ignore if already paid.';
      final o = resolveReading(reminder, RuleBook(),
          ai: FieldProposal.fromJson({'amount': '23,999.00', 'kind': 'upcoming'}), sentAt: DateTime(2026, 11, 12));
      expect(o.bill?.totalMinor, 2399900);
      expect(o.movesMoney, isFalse);
    });

    test('the bill is kept by withMessage and in the stored JSON; readings without one encode as before', () {
      final o = read({'amount': '12,340.00', 'kind': 'upcoming'});
      final m = SourceMessage.sms(eventId: 1, sender: 'AX-HDFCBK-S', sentAt: _sent, receivedAt: _sent, body: body);
      final stored = Observation.fromJson(jsonDecode(jsonEncode(o.withMessage(m).toJson())) as Map<String, Object?>);
      expect(stored.bill, o.bill);
      expect(jsonEncode(stored.withMessage(m).toJson()), jsonEncode(o.withMessage(m).toJson()));
      final plain = parseGenericSms('Rs 42.00 spent on card 4321 at CAFE');
      expect(plain.toJson().containsKey('bill'), isFalse);
      expect(plain.toJson().containsKey('cardPayment'), isFalse);
    });
  });

  group('cardPaymentIn', () {
    test('a bank debit naming the card, or the card\'s "payment received"', () {
      expect(cardPaymentIn('Rs.12,340.00 debited from Acme Bank A/c XX1111 towards Credit Card XX2391 payment on 10-12-26.'),
          const CardPayment(card: '2391'));
      expect(cardPaymentIn('Payment of Rs.18,450.00 received towards your Acme Bank Credit Card XX9876 on 25-11-26. Thank you.'),
          const CardPayment(card: '9876'));
      expect(cardPaymentIn('Rs 5,000 paid from A/c XX1111 for credit card bill payment via BillDesk.'), const CardPayment());
      expect(cardPaymentIn('CC payment of INR 2,000.00 credited to card ending 7788.'), const CardPayment(card: '7788'));
      // T11 review M4: "due" in an acknowledgement, and "paid ... to".
      expect(cardPaymentIn('Payment of Rs.12,340 received on your Card XX2391. Total due is now Rs.0.00'),
          const CardPayment(card: '2391'));
      expect(cardPaymentIn('Rs 12,340 paid from A/c XX1111 to Acme Credit Card XX2391 via NetBanking'),
          const CardPayment(card: '2391'));
    });

    test('a purchase, a refund, a reminder or a plain debit is not one', () {
      for (final body in [
        'Payment of Rs.500.00 made using your Acme Credit Card XX2391 at ACME MART.',
        'Rs.199.00 refunded to your Acme Bank Credit Card XX2391. Payment reference 1234.',
        'Your credit card payment of Rs.12,340.00 is due on 15-12-26.',
        'Rs.120.00 sent from A/c XX1111 to RAPIDO.',
        'Your credit card payment of Rs.300.00 failed.',
        'Your credit card payment of Rs.12,340.00 will be debited on 15-12-26.',
        // T11 review I1: purchases worded like a bill payment.
        'Rs.200.00 debited from your Acme RuPay Credit Card XX2391 towards UPI payment to shop@upi',
        'Rs.499.00 debited on your Credit Card XX2391 for NETFLIX. Payment successful.',
      ]) {
        expect(cardPaymentIn(body), isNull, reason: body);
      }
    });

    test('withMessage marks a transaction only, and is idempotent', () {
      const body = 'Rs.12,340.00 debited from Acme Bank A/c XX1111 towards Credit Card XX2391 payment on 10-12-26.';
      final m = SourceMessage.sms(eventId: 2, sender: 'AX-HDFCBK-S', sentAt: _sent, receivedAt: _sent, body: body);
      final o = parseGenericSms(body).withMessage(m);
      expect(o.movesMoney, isTrue);
      expect(o.cardPayment, const CardPayment(card: '2391'));
      expect(Observation.fromJson(jsonDecode(jsonEncode(o.toJson())) as Map<String, Object?>).cardPayment, o.cardPayment);
      expect(jsonEncode(o.withMessage(m).toJson()), jsonEncode(o.toJson()));
      const upcoming = Observation(status: ObservationStatus.parsed, parser: 'x', kind: ObservationKind.upcoming);
      expect(upcoming.withMessage(m).cardPayment, isNull);
    });
  });
}
