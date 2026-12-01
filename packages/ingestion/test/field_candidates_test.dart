import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

List<String> texts(List<FieldChoice> c) => [for (final x in c) x.text];

void main() {
  test('UPI mandate debit', () {
    const b =
        'UPI Mandate:\nSent Rs.130.00\nfrom HDFC Bank A/c 7709\nTo Google Play\n29/11/26\n'
        'Ref 612300004403\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808';
    final c = fieldCandidates(b);
    expect(texts(c.amounts), ['130.00']);
    expect(texts(c.accounts), ['7709']);
    expect(texts(c.references), containsAll(['612300004403', '18002586161']));
    expect(texts(c.payees), contains('Google Play'));
  });

  test('card UPI with a split VPA and masked card', () {
    const b =
        'A transaction of Rs. 270.00 was made using your HDFC Bank Acme Plus Credit Card at '
        'me10000001 mairtel via UPI 612300004401 on 06/11/26 at 23:25. Not you?';
    final c = fieldCandidates(b);
    expect(texts(c.amounts), ['270.00']);
    expect(c.accounts, isEmpty);
    expect(texts(c.payees), contains('me10000001 mairtel'));
    expect(texts(c.references), contains('612300004401'));
  });

  test('debit card spend', () {
    const b =
        'Spent Rs.2194.39 From HDFC Bank Card x1469 At OPENAI *CHATGPT SUBSCR On '
        '2026-12-01:16:26:21 Bal Rs.111521.60 Not You?';
    final c = fieldCandidates(b);
    expect(texts(c.amounts), ['2194.39', '111521.60']);
    expect(texts(c.accounts), ['1469']);
    expect(texts(c.payees), contains('OPENAI *CHATGPT SUBSCR'));
  });

  test('a rule can be built from chosen candidates', () {
    const b =
        'UPI Mandate:\nSent Rs.130.00\nfrom HDFC Bank A/c 7709\nTo Google Play\n29/11/26\n'
        'Ref 612300004403\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808';
    final c = fieldCandidates(b);
    final rule = TemplateRule.compile(
      id: 'u',
      body: b,
      spans: {
        SmsField.amount: c.amounts.single.span,
        SmsField.account: c.accounts.single.span,
        SmsField.reference: c.references.firstWhere((x) => x.text == '612300004403').span,
        SmsField.counterparty: c.payees.firstWhere((x) => x.text == 'Google Play').span,
      },
      direction: Direction.debit,
    );
    final o = rule.apply(b.replaceAll('130.00', '499.00').replaceAll('Google Play', 'NETFLIX COM'))!;
    expect(o.amountMinor, 49900);
    expect(o.counterparty, 'NETFLIX COM');
    expect(o.accountLast4, '7709');
  });

  test('ignore rules ignore the whole format and round-trip', () {
    const promo =
        'Welcome Bonus\nGet 10% cashback up to Rs.50 on your first load of min Rs.100 on '
        'HDFC Bank Digital Rupee app. Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0001 T&C';
    final r = TemplateRule.fromJson(TemplateRule.ignore(id: 'p', body: promo).toJson());
    expect(r.kind, RuleKind.ignore);
    final o = RuleBook([r]).parse(promo.replaceAll('smpl0001', 'smpl0002'));
    expect(o.status, ObservationStatus.ignored);
    expect(ruleIdOf(o), 'p');
  });

  test('links with and without digits share one format', () {
    String promo(String code) =>
        'Welcome Bonus\nGet 10% cashback on HDFC Bank Digital Rupee app. '
        'Load: https://1.hdfc.bank.in/HDFCBK/s/$code T&C';
    expect(templateSignature(promo('smpl0001')), templateSignature(promo('smpl0002')));
  });

  test('legacy rules still match and can be re-keyed', () {
    const b = 'Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo REKHA\nOn 30/11/26';
    final v = validateProposal(
      b,
      const FieldProposal(amount: '10.00', direction: 'debit'),
      parserId: 't',
    );
    final fresh = TemplateRule.compile(id: 'l', body: b, spans: v.spans, direction: Direction.debit);
    final old = TemplateRule.fromJson({...fresh.toJson(), 'signature': 'old', 'version': 1});
    expect(old.legacy, isTrue);
    final book = RuleBook([old]);
    expect(ruleIdOf(book.parse(b)), 'l');
    final up = old.withSignatureOf(b);
    expect(up.legacy, isFalse);
    expect(RuleBook([up]).covers(templateSignature(b)), isTrue);
  });

  test('multi-word payees with bank words stay whole', () {
    const b =
        'Sent Rs.0.44\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\n'
        'Ref 612300004405\nNot You?';
    final p = texts(fieldCandidates(b).payees);
    expect(p.first, 'HDFC BANK DIGITAL CREDIT');
    expect(p, isNot(contains('HDFC Bank A/C *7709')));
  });

  test('payee phrase stops before "on" and "via"', () {
    const b = 'Rs 199.00 used on HDFC Bank ACME Card at AMAZON INDIA CYBS SI on 13/11/26 22:27.Not You?';
    expect(texts(fieldCandidates(b).payees).first, 'AMAZON INDIA CYBS SI');
    const m = 'UPI Mandate:\nSent Rs.6000.00\nfrom HDFC Bank A/c 7709\nTo ICCL GROWW AUTOPAY\n03/11/26';
    expect(texts(fieldCandidates(m).payees).first, 'ICCL GROWW AUTOPAY');
  });

  test('a payee with bank words compiles into a working rule', () {
    const b =
        'Sent Rs.0.44\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\n'
        'Ref 612300004405\nNot You?';
    final c = fieldCandidates(b);
    final rule = TemplateRule.compile(
      id: 'x',
      body: b,
      spans: {SmsField.amount: c.amounts.single.span, SmsField.counterparty: c.payees.first.span},
      direction: Direction.debit,
    );
    expect(rule.apply(b.replaceAll('0.44', '1.20'))!.counterparty, 'HDFC BANK DIGITAL CREDIT');
  });

  test('a code after a hyphen is its own token and can be a reference', () {
    const b =
        'Update! INR 5,000.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26 for NEFT Cr-HSBC0000123-ABC '
        'PQR-HSBCN33412345678 Avl bal INR 9,000.00';
    final words = tokenize(b).where((t) => t.kind != TokenKind.space).map((t) => t.text).toList();
    expect(words, containsAllInOrder(['PQR', '-', 'HSBCN33412345678']));
    expect(words, containsAllInOrder(['30', '-', 'NOV', '-', '26']));
    expect(tokenize('e-mandate registered').first.text, 'e-mandate');
    expect(tokenize('E-Mandate!').first.text, 'E-Mandate');

    final ref = b.indexOf('HSBCN');
    final amt = b.indexOf('5,000.00');
    final rule = TemplateRule.compile(
      id: 'x',
      body: b,
      spans: {SmsField.amount: FieldSpan(amt, amt + 8), SmsField.reference: FieldSpan(ref, ref + 16)},
      direction: Direction.credit,
    );
    final o = rule.apply(b.replaceAll('HSBCN33412345678', 'HSBCN33499999999').replaceAll('PQR-', 'XYZ-'))!;
    expect(o.reference, 'HSBCN33499999999');
  });

  test('hyphenated names split for selection but group as one name', () {
    const a =
        'Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo GROWW INVEST TECH PRIVATE LIMITED-JOHN\nOn 30/11/26';
    const b = 'Sent Rs.20.00\nFrom HDFC Bank A/C *7709\nTo ZOMATO\nOn 29/11/26';
    final words = tokenize(a).map((t) => t.text).toList();
    expect(words, containsAllInOrder(['LIMITED', '-', 'JOHN']));
    expect(templateSignature(a), templateSignature(b));

    final start = a.indexOf('GROWW');
    final end = a.indexOf('LIMITED') + 'LIMITED'.length;
    final amt = a.indexOf('10.00');
    final rule = TemplateRule.compile(
      id: 'x',
      body: a,
      spans: {SmsField.amount: FieldSpan(amt, amt + 5), SmsField.counterparty: FieldSpan(start, end)},
      direction: Direction.debit,
    );
    expect(rule.apply(a)!.counterparty, 'GROWW INVEST TECH PRIVATE LIMITED');
  });
}
