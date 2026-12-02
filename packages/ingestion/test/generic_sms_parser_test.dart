// Synthetic messages only. Real HDFC formats come from fixtures/ in P1.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

void main() {
  test('simple UPI debit', () {
    final o = parseGenericSms(
        'Sent Rs.250.00 From Bank A/C *1234 To zomato@hdfcbank On 01/12/26 '
        'Ref 612345678901');
    expect(o.status, ObservationStatus.parsed);
    expect(o.amountMinor, 25000);
    expect(o.direction, Direction.debit);
    expect(o.accountLast4, '1234');
    expect(o.reference, '612345678901');
    expect(o.counterparty, startsWith('zomato@hdfcbank'));
  });

  test('credit with Indian grouping', () {
    final o = parseGenericSms(
        'Rs. 1,23,456.50 credited to a/c XX9876 on 01-12-26 by NEFT');
    expect(o.status, ObservationStatus.parsed);
    expect(o.amountMinor, 12345650);
    expect(o.direction, Direction.credit);
    expect(o.accountLast4, '9876');
  });

  test('OTP is ignored even if it mentions an amount', () {
    final o = parseGenericSms(
        '123456 is your OTP for txn of Rs 999.00. Do not share.');
    expect(o.status, ObservationStatus.ignored);
    expect(o.reason, 'otp');
  });

  test('multiple amounts go to review instead of guessing', () {
    final o = parseGenericSms(
        'Rs 500.00 debited from A/c XX1234. Avl Bal Rs 12,000.00');
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'multiple amounts');
    expect(o.amountMinor, 50000);
  });

  test('both directions mentioned goes to review', () {
    final o = parseGenericSms(
        'Rs 100 debited and refund credited for order 42');
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'direction unclear');
  });

  test('non-financial text is ignored', () {
    expect(parseGenericSms('Your parcel is out for delivery').status,
        ObservationStatus.ignored);
  });

  test('more than two decimals goes to review, never rounded', () {
    final o = parseGenericSms('Rs 10.505 debited from a/c 1234');
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'malformed amount');
    expect(o.amountMinor, isNull);
  });

  test('json round trip', () {
    final o = parseGenericSms('Rs 42 spent on card 4321 at CAFE');
    final back = Observation.fromJson(o.toJson());
    expect(back.toJson(), o.toJson());
  });

  test('upcoming mandate debits are not posted', () {
    const b = 'E-Mandate!\nRs.6000.00 will be deducted on 01/12/26, 00:00:00\n'
        'For Groww Invest Tech Private Limited Stocks SIP mandate\nMaintain Balance\n-HDFC Bank';
    final o = parseGenericSms(b);
    expect(o.status, ObservationStatus.needsReview);
    expect(o.reason, 'not a completed transaction');
    expect(o.kind, ObservationKind.upcoming);
  });
}
