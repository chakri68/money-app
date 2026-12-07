// F4h cash withdrawals: read by code from the message's wording. Synthetic.
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

void main() {
  test('withdrawals at an ATM or as cash are found; payments and deposits are not', () {
    for (final body in [
      'Rs.2,000.00 withdrawn at ATM SAMPLE CITY from A/c XX2222 on 05-12-26.',
      'INR 3000.00 debited from A/c XX2222 for ATM cash withdrawal on 05-Dec-26',
      'ATM WDL 0042 SAMPLE CITY',
      'Cash withdrawal of Rs 500 from your account XX2222',
      'NFS/CWDR/612345678901/SAMPLE CITY',
    ]) {
      expect(cashWithdrawalIn(body), isTrue, reason: body);
    }
    for (final body in [
      'Rs.649.00 spent on your Acme Card XX2391 at SAMPLE MART',
      'Rs.2,000.00 deposited in A/c XX2222 at a cash deposit machine',
      'UPI-SAMPLE KITCHEN-kitchen@okbank',
      'Find the nearest ATM on our app',
    ]) {
      expect(cashWithdrawalIn(body), isFalse, reason: body);
    }
  });

  test('only a debit transaction is marked, and the mark is stored only when set', () {
    final at = DateTime(2026, 12, 5, 9);
    SourceMessage m(String body) =>
        SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', sentAt: at, receivedAt: at, body: body);
    const debit = Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 200000, direction: Direction.debit);
    final w = debit.withMessage(m('Rs.2,000.00 withdrawn at ATM SAMPLE CITY from A/c XX2222'));
    expect(w.cashWithdrawal, isTrue);
    expect(w.toJson()['cash'], isTrue);
    expect(Observation.fromJson(w.toJson()).cashWithdrawal, isTrue);
    const credit = Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 200000, direction: Direction.credit);
    expect(credit.withMessage(m('ATM WDL reversed: Rs.2,000.00 credited')).cashWithdrawal, isFalse);
    expect(debit.withMessage(m('Rs.649.00 spent at SAMPLE MART')).toJson().containsKey('cash'), isFalse);
  });
}
