// Synthetic payee strings shaped like what banks write; not real data.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/payee.dart';

void main() {
  test("the model's name comes first", () {
    expect(displayPayee('ACME*RETAIL 0042', merchant: 'Acme Retail'), 'Acme Retail');
    expect(displayPayee('trendwear.40961234@hdfcbank', merchant: 'Trendwear'), 'Trendwear');
    expect(displayPayee('blinkit.rzp@testbank', merchant: '  '), 'Blinkit');
    // Lower case from the model is capitalised; its own mixed case is kept.
    expect(displayPayee('blinkit.rzp@testbank', merchant: 'blinkit'), 'Blinkit');
    expect(displayPayee('x@y', merchant: 'McAcme Foods'), 'McAcme Foods');
  });

  test('a brand from a business UPI id: gateway markers and store ids dropped', () {
    expect(displayPayee('blinkit.rzp@testbank'), 'Blinkit');
    expect(displayPayee('zepto-marketplace@ybl'), 'Zepto');
    expect(displayPayee('zomato.payu@hdfcbank'), 'Zomato');
    expect(displayPayee('acmeshop.stores@axisbank'), 'Acmeshop');
    // A store id after the brand (the shape of a real ₹2,340 store payment).
    expect(displayPayee('trendwear.40961234@hdfcbank'), 'Trendwear');
    expect(displayPayee('trendwear_4096@okaxis'), 'Trendwear');
    expect(displayPayee('acmefood21@hdfcbank'), 'Acmefood');
    // The part after the last '/' only.
    expect(displayPayee('upi/acmecafe.rzp@icici'), 'Acmecafe');
  });

  test("a person's UPI id gives their name; masked and phone-number ids stay masked", () {
    expect(displayPayee('rahul.sharma@okhdfc'), 'Rahul Sharma');
    expect(displayPayee('priya_k.menon@oksbi'), 'Priya Menon');
    expect(displayPayee('q123456789@ybl'), 'UPI ••6789');
    expect(displayPayee('VPA *4321@superyes'), 'UPI ••4321');
    expect(displayPayee('VPA *9876@oksbi'), 'UPI ••9876');
    expect(displayPayee('9876543210@paytm'), 'UPI ••3210');
    expect(displayPayee('ravi.9876543210@ybl'), 'UPI ••3210');
  });

  test("an email address is named from its domain's brand, unless it is a mail host", () {
    expect(displayPayee('billing@acmestream.com'), 'Acmestream');
    expect(displayPayee('noreply@mail.acmebank.co.in'), 'Acmebank');
    expect(displayPayee('asha.rao@gmail.com'), 'Asha Rao');
  });

  test('ALL CAPS and all lower case are title-cased, known acronyms kept; VPA and card artefacts stripped', () {
    expect(displayPayee('ICCL GROWW AUTOPAY'), 'ICCL Groww AutoPay');
    expect(displayPayee('ANTHROPIC* CLAUDE SUB'), 'Anthropic Claude');
    expect(displayPayee('ZOLOSTAYS HOMES PVT LTD'), 'Zolostays Homes');
    expect(displayPayee('SOMEPERSON'), 'Someperson');
    expect(displayPayee('VPA Acme Shop'), 'Acme Shop');
    expect(displayPayee('HDFC BANK CREDIT CARD'), 'HDFC Bank Credit Card');
    expect(displayPayee('acme tea stall'), 'Acme Tea Stall');
    // Mixed case is the payee's own spelling: left alone.
    expect(displayPayee('McDonald\'s India'), 'McDonald\'s India');
  });

  test('company suffixes are dropped, also when glued on', () {
    expect(displayPayee('ACMEFOODLTD'), 'Acmefood');
    expect(displayPayee('Acme Foods Pvt Ltd'), 'Acme Foods');
    expect(displayPayee('ACMEPVTLTD'), 'Acme');
    expect(displayPayee('acmeltd.payu@icici'), 'Acme');
    // Too little left: kept.
    expect(displayPayee('LTD'), 'Ltd');
  });

  test('reference-shaped words are dropped; a name with none left is null', () {
    expect(displayPayee('UMN 0123456789ab1234abcd'), isNull);
    expect(displayPayee('UMRN HDFC0000012345678'), isNull);
    expect(displayPayee('0123456789ab1234'), isNull);
    expect(displayPayee('123456789012'), isNull);
    expect(displayPayee('UTR:123456789012'), isNull);
    expect(displayPayee('UMN 0123456789ab', merchant: 'YouTube'), 'YouTube');
    expect(displayPayee('Acme Order 12345678'), 'Acme Order');
    expect(displayPayee('ACMEPAY 9876543210'), 'Acmepay');
    expect(displayPayee(null), isNull);
    expect(displayPayee('  '), isNull);
  });
}
