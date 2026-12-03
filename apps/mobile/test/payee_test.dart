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
    // A store id after the brand (a store payment shape, made up).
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

  test('a mandate id is never a name, whatever its digit share', () {
    // "UMN <32 hex>": mostly letters, still an id.
    expect(displayPayee('UMN 0123456789abcdef0123456789abcdef'), isNull);
    expect(displayPayee('UMRN abcdef0123456789abcdef'), isNull);
    expect(displayPayee('0123456789abcdef0123456789abcdef'), isNull);
    // A model "name" copied from the id is rejected too.
    expect(displayPayee('UMN 0123456789abcdef0123456789abcdef', merchant: '0123456789ab1038ecab'), isNull);
  });

  test('a gateway-first merchant id stays masked, not named after the gateway', () {
    expect(displayPayee('gpay-11234567890@okbizaxis'), 'UPI ••7890');
    expect(displayPayee('bharatpe.90012345678@fbpe'), 'UPI ••5678');
    expect(displayPayee('pos.1234567@icici'), 'UPI ••4567');
    expect(displayPayee('mab.012345678900018@axisbank'), 'UPI ••0018');
  });

  test("the model's short names are kept", () {
    expect(displayPayee('hnm.payu@icici', merchant: 'H&M'), 'H&M');
    expect(displayPayee('onemg.rzp@icici', merchant: '1mg'), '1mg');
  });

  test('a business, as far as the app can tell (ask once asks only them)', () {
    // The model names only businesses.
    expect(looksLikeBusiness('rahul.sharma@okaxis', merchant: 'Acme Cafe'), isTrue);
    for (final shop in [
      'acmestyle.40912345@okicici',
      'blinkit.rzp@okaxis',
      'billing@streamco.com',
      'ACME FOODS PVT LTD',
      'PYU*ACMEFOODS BLR',
      'ZENFOODSLTD',
    ]) {
      expect(looksLikeBusiness(shop), isTrue, reason: shop);
    }
    for (final maybePerson in [
      'rahul.sharma@okaxis',
      '9876543210@ybl',
      'asha.9876543210@okhdfc',
      'gpay-11234567@okbizaxis',
      'friend@gmail.com',
      'ASHA RAO',
      null,
      ' ',
    ]) {
      expect(looksLikeBusiness(maybePerson), isFalse, reason: maybePerson);
    }
  });
}
