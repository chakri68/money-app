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
      // F4h re-review: a footer or a place name never cancels a withdrawal.
      'Rs.2000 withdrawn at ATM SAMPLE CITY from A/c XX2222. Charges may apply as per bank rules.',
      'ATM WDL SAMPLE TAX CONSULTANTS ROAD',
    ]) {
      expect(cashWithdrawalIn(body), isTrue, reason: body);
    }
    for (final body in [
      'Rs.649.00 spent on your Acme Card XX2391 at SAMPLE MART',
      'Rs.2,000.00 deposited in A/c XX2222 at a cash deposit machine',
      'UPI-SAMPLE KITCHEN-kitchen@okbank',
      'Find the nearest ATM on our app',
      // F4h review I2: charges, fees, GST and cash-back are never withdrawals.
      'Rs.21.00 debited from A/c XX2222 towards ATM withdrawal charges',
      'ATM WDL CHGS INCL GST',
      'Rs 10 debited: excess cash withdrawal fee',
      'Rs 500 spent at ATM CAFE BAR. Cash back Rs 0',
      'UPI-ATMOS STORE-atmos@okbank',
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

  test('a loan EMI or insurance premium: a mandate debit so worded, nothing else', () {
    final at = DateTime(2026, 12, 5, 9);
    SourceMessage m(String body) =>
        SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', sentAt: at, receivedAt: at, body: body);
    const debit = Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 1250000, direction: Direction.debit);
    expect(debit.withMessage(m('Rs.12,500.00 debited from A/c XX2222 for NACH: SAMPLE FINANCE LOAN EMI')).loanPayment, isTrue);
    expect(debit.withMessage(m('ACH D- SAMPLE LIFE INSURANCE PREMIUM')).loanPayment, isTrue);
    expect(debit.withMessage(m('UPI Mandate: Sent Rs.1,250.00 to SAMPLE INSURANCE')).loanPayment, isTrue);
    // Not a mandate: a one-off payment that names a loan stays as it is.
    expect(debit.withMessage(m('Rs.12,500.00 paid via UPI to sample.loans@okbank')).loanPayment, isFalse);
    // A mandate for a streaming plan is not a loan.
    expect(debit.withMessage(m('UPI Mandate: Sent Rs.649.00 to STREAMCO')).loanPayment, isFalse);
    expect(debit.withMessage(m('NACH: SAMPLE FINANCE LOAN EMI')).toJson()['loan'], isTrue);
  });

  test('transfer wording: IMPS, NEFT, RTGS, self, own account, a wallet top-up', () {
    for (final body in [
      'IMPS of Rs.25,000.00 to A/c XX3333',
      'NEFT CR-ACME CORP',
      'Self transfer of Rs.5,000',
      'TRF TO OWN A/C XX3333',
      'Rs.500.00 added to your Pay Wallet',
      'Wallet top-up of Rs.500 successful',
    ]) {
      expect(transferWordingIn(body), isTrue, reason: body);
    }
    for (final body in ['Rs.649.00 spent at SAMPLE MART', 'UPI-SAMPLE KITCHEN-kitchen@okbank', 'Paid Rs.500 from your wallet to STORE']) {
      expect(transferWordingIn(body), isFalse, reason: body);
    }
  });

  test('F4h re-review: Premium plans stay subscriptions; an insurance or policy premium is Loans & EMIs', () {
    final at = DateTime(2026, 12, 5, 9);
    SourceMessage m(String body) =>
        SourceMessage(id: 'sms:1', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', sentAt: at, receivedAt: at, body: body);
    const debit = Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 12900, direction: Direction.debit);
    for (final body in [
      'AutoPay (E-mandate) Successful! Rs 129 for YouTube Premium',
      'UPI Mandate: Rs 119 debited for Spotify Premium',
      'e-NACH to Premium Motors service plan',
    ]) {
      expect(debit.withMessage(m(body)).loanPayment, isFalse, reason: body);
    }
    for (final body in [
      'UPI Mandate: Rs 2,400 debited for your health insurance premium',
      'NACH debit: LIC policy premium Rs 5,600',
      'E-Mandate: premium for policy 0042 debited',
      'NACH: SAMPLE FINANCE HOME LOAN EMI',
    ]) {
      expect(debit.withMessage(m(body)).loanPayment, isTrue, reason: body);
    }
  });
}
