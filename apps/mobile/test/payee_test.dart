// Synthetic payee strings shaped like what banks write; not real data.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/payee.dart';

void main() {
  test('the merchant suggestion comes first', () {
    expect(displayPayee('ACME*RETAIL 0042', merchant: 'Acme Retail'), 'Acme Retail');
    expect(displayPayee('blinkit.rzp@testbank', merchant: '  '), 'Blinkit');
  });

  test('a brand from a business UPI id; a personal one stays a short masked id', () {
    expect(displayPayee('blinkit.rzp@testbank'), 'Blinkit');
    expect(displayPayee('zepto-marketplace@ybl'), 'Zepto');
    expect(displayPayee('q123456789@ybl'), 'UPI ••6789');
    expect(displayPayee('VPA *4321@superyes'), 'UPI ••4321');
    expect(displayPayee('VPA *9876@oksbi'), 'UPI ••9876');
    expect(displayPayee('9876543210@paytm'), 'UPI ••3210');
  });

  test('ALL CAPS is title-cased, known acronyms kept; VPA and card artefacts stripped', () {
    expect(displayPayee('ICCL GROWW AUTOPAY'), 'ICCL Groww AutoPay');
    expect(displayPayee('ANTHROPIC* CLAUDE SUB'), 'Anthropic Claude');
    expect(displayPayee('ZOLOSTAYS HOMES PVT LTD'), 'Zolostays Homes');
    expect(displayPayee('SOMEPERSON'), 'Someperson');
    expect(displayPayee('VPA Acme Shop'), 'Acme Shop');
    expect(displayPayee('HDFC BANK CREDIT CARD'), 'HDFC Bank Credit Card');
    // Mixed case is the payee's own spelling: left alone.
    expect(displayPayee('McDonald\'s India'), 'McDonald\'s India');
  });

  test('never a reference-shaped string', () {
    expect(displayPayee('UMN 0123456789ab1234abcd'), isNull);
    expect(displayPayee('UMRN HDFC0000012345678'), isNull);
    expect(displayPayee('0123456789ab1234'), isNull);
    expect(displayPayee('123456789012'), isNull);
    expect(displayPayee('UMN 0123456789ab', merchant: 'YouTube'), 'YouTube');
    expect(displayPayee(null), isNull);
    expect(displayPayee('  '), isNull);
  });
}
