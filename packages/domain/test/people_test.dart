// All numbers, names and UPI ids in this file are synthetic test data.
import 'dart:math';

import 'package:money_domain/money_domain.dart';
import 'package:test/test.dart';

void main() {
  group('normalisePhone', () {
    test('Indian numbers default to +91', () {
      for (final raw in [
        '9876543210',
        '98765 43210',
        '98765-43210',
        '(98765) 43-210',
        '09876543210',
        '0 98765 43210',
        '919876543210',
        '+91 98765 43210',
        '+91-98765-43210',
        '0091 98765 43210',
        ' +919876543210 ',
        '\u202a+91 98765 43210\u202c', // direction marks from a chat
        '+91 0 98765 43210', // trunk 0 after the country code
        '+91 (0) 98765-43210',
        '9876543210p1',
        '98765 43210,123',
        '9876543210;5',
        '9876543210 ext 5',
        '9876543210 x12',
        '9876543210#',
      ]) {
        expect(normalisePhone(raw), '+919876543210', reason: raw);
      }
    });

    test('foreign numbers keep their country code', () {
      expect(normalisePhone('+44 20 7946 0958'), '+442079460958');
      expect(normalisePhone('+1 (415) 555-0132'), '+14155550132');
      expect(normalisePhone('001 415 555 0132'), '+14155550132');
      expect(normalisePhone('+971 50 123 4567'), '+971501234567');
    });

    test('not a phone number: null', () {
      for (final raw in [
        '',
        '   ',
        'asha',
        '12345',
        '98765432', // too short without a country code
        '+91 98765', // +91 needs ten digits
        '+91 98765 432109',
        '0987654321', // ten digits starting 0
        '+1234567', // under eight digits
        '+1234567890123456', // over fifteen
        '98765#43210',
        '+',
        '+91 00 98765 43210',
        'p9876543210',
      ]) {
        expect(normalisePhone(raw), isNull, reason: raw);
      }
    });

    test('national number of an Indian phone', () {
      expect(indianNationalNumber('+919876543210'), '9876543210');
      expect(indianNationalNumber('+14155550132'), isNull);
    });
  });

  group('UPI ids', () {
    test('normalised: trimmed, lower case; handles are letters and digits', () {
      expect(normaliseVpa(' Asha.Rao@OkAxis '), 'asha.rao@okaxis');
      expect(normaliseVpa('9876543210@ybl'), '9876543210@ybl');
      expect(normaliseVpa('asha-r_1@paytm'), 'asha-r_1@paytm');
      for (final bad in ['asha', '@ybl', 'a@ybl', 'asha@', 'asha@ok axis', 'asha@gmail.com', 'as ha@ybl', 'asha@1bl']) {
        expect(normaliseVpa(bad), isNull, reason: bad);
        expect(isVpa(bad), isFalse, reason: bad);
      }
    });

    test('found in counterparty text, emails not', () {
      expect(vpasIn('UPI/9876543210@ybl/Payment from Asha'), ['9876543210@ybl']);
      expect(vpasIn('VPA Asha.R@okaxis on 01-12'), ['asha.r@okaxis']);
      expect(vpasIn('mail asha@example.com'), isEmpty);
      expect(vpasIn('Swiggy'), isEmpty);
      // Bank narrations join fields with '-' (HDFC-like and ICICI-like shapes).
      expect(vpasIn('UPI-ASHA RAO-9876543210@YBL-SBIN0001234-123456789012-PAYMENT'), [
        '9876543210@ybl',
        'rao-9876543210@ybl',
      ]);
      expect(vpasIn('UPI/123456789012/Dinner/9876543210@okaxis/ICIC'), ['9876543210@okaxis']);
      expect(vpasIn('UPI-asha.r@okaxis-HDFC0000123'), ['asha.r@okaxis', 'upi-asha.r@okaxis']);
    });
  });

  group('VPA memory', () {
    const asha = PersonHandles(1, phone: '+919876543210');
    const ravi = PersonHandles(2, phone: '+14155550132', vpas: {'ravi@okicici'});
    const meera = PersonHandles(3);

    test('a VPA on a person is theirs; a phone-number VPA is its owner', () {
      expect(personForVpa('ravi@okicici', [asha, ravi, meera]), 2);
      expect(personForVpa('RAVI@okicici', [asha, ravi, meera]), 2);
      expect(personForVpa('9876543210@ybl', [asha, ravi, meera]), 1);
      expect(personForVpa('9876543210@okaxis', [asha, ravi, meera]), 1);
      expect(personForVpa('4155550132@ybl', [asha, ravi, meera]), isNull, reason: 'only Indian numbers are UPI ids');
      expect(personForVpa('1111111111@ybl', [asha, ravi, meera]), isNull);
      expect(personForVpa('not a vpa', [asha, ravi, meera]), isNull);
    });

    test('a UPI id the user said is not theirs is never matched to them by phone', () {
      const refused = PersonHandles(1, phone: '+919876543210', notTheirs: {'9876543210@ybl'});
      expect(personForVpa('9876543210@ybl', [refused]), isNull);
      expect(personForVpa('9876543210@okaxis', [refused]), 1);
      expect(vpasToRemember(['UPI/9876543210@ybl/x'], [refused]), isEmpty);
    });

    test('a VPA already on someone wins over a phone match', () {
      const other = PersonHandles(4, vpas: {'9876543210@ybl'});
      expect(personForVpa('9876543210@ybl', [asha, other]), 4);
    });

    test('counterparties: new phone-number VPAs to remember, each once', () {
      expect(
        vpasToRemember(
          [
            'UPI/9876543210@ybl/x',
            'from 9876543210@ybl',
            'ravi@okicici', // already on Ravi
            'stranger@okaxis', // nobody's
            '9876543210@okaxis',
            'Swiggy',
          ],
          [asha, ravi, meera],
        ),
        {'9876543210@ybl': 1, '9876543210@okaxis': 1},
      );
      expect(vpasToRemember(['9876543210@ybl'], [meera]), isEmpty);
    });
  });

  group('UpiLink', () {
    test('builds the NPCI link: rupees from paise, INR, fixed order', () {
      expect(
        UpiLink(payee: 'Asha.Rao@okaxis', payeeName: 'Asha Rao', amountMinor: 12550, note: 'Dinner').toString(),
        'upi://pay?pa=asha.rao@okaxis&pn=Asha%20Rao&am=125.50&tn=Dinner&cu=INR',
      );
      expect(UpiLink(payee: 'a1@ybl').toString(), 'upi://pay?pa=a1@ybl&cu=INR');
      expect(UpiLink(payee: 'a1@ybl', amountMinor: 1).amount, '0.01');
      expect(UpiLink(payee: 'a1@ybl', amountMinor: 100).amount, '1.00');
      expect(UpiLink(payee: 'a1@ybl', amountMinor: 90001).amount, '900.01');
      expect(UpiLink(payee: 'a1@ybl', payeeName: '  ', note: '').toString(), 'upi://pay?pa=a1@ybl&cu=INR');
      final padded = UpiLink(payee: 'a1@ybl', payeeName: ' Asha ', note: ' tea ');
      expect((padded.payeeName, padded.note), ('Asha', 'tea'));
      expect(UpiLink.parse(padded.toString()), padded, reason: 'a padded name round-trips');
      expect(UpiLink.parse('upi://pay?pa=a1@ybl&cu=inr').payee, 'a1@ybl');
    });

    test('escapes &, =, #, %, + and spaces; never + for a space', () {
      final link = UpiLink(payee: 'a1@ybl', payeeName: 'A & B = C #1', note: '50% + tip').toString();
      expect(link, 'upi://pay?pa=a1@ybl&pn=A%20%26%20B%20%3D%20C%20%231&tn=50%25%20%2B%20tip&cu=INR');
      expect(link.contains('+'), isFalse);
      expect(UpiLink.parse(link).payeeName, 'A & B = C #1');
      expect(UpiLink.parse(link).note, '50% + tip');
    });

    test('unicode names are UTF-8 percent-encoded', () {
      final link = UpiLink(payee: 'a1@ybl', payeeName: 'आशा 🙂').toString();
      expect(link, 'upi://pay?pa=a1@ybl&pn=%E0%A4%86%E0%A4%B6%E0%A4%BE%20%F0%9F%99%82&cu=INR');
      expect(UpiLink.parse(link).payeeName, 'आशा 🙂');
    });

    test('refuses a bad payee or amount', () {
      expect(() => UpiLink(payee: 'asha'), throwsArgumentError);
      expect(() => UpiLink(payee: 'a1@ybl', amountMinor: 0), throwsArgumentError);
      expect(() => UpiLink(payee: 'a1@ybl', amountMinor: -5), throwsArgumentError);
      expect(() => UpiLink(payee: 'a1@ybl', amountMinor: maxAbsMinor + 1), throwsArgumentError);
    });

    test('parse refuses what is not a pay link', () {
      for (final bad in [
        'https://example.com',
        'upi://pay?pn=x&cu=INR',
        'upi://pay?pa=nope&cu=INR',
        'upi://pay?pa=a1@ybl&cu=USD',
        'upi://pay?pa=a1@ybl&am=1.234',
        'upi://pay?pa=a1@ybl&am=-1',
        'upi://pay?pa=a1@ybl&am=0',
        'upi://pay?pa=a1@ybl&am=1e3',
        'upi://pay?pa=a1@ybl&pn=%ZZ',
        'upi://pay?pa=a1@ybl&pn=%E0%A4',
        'upi://pay?pa=a1@ybl&pn=%',
      ]) {
        expect(() => UpiLink.parse(bad), throwsFormatException, reason: bad);
      }
      expect(UpiLink.parse('upi://pay?pa=a1@ybl&am=125.5').amountMinor, 12550);
      expect(UpiLink.parse('upi://pay?pa=a1@ybl&pn=a+b').payeeName, 'a+b', reason: '+ is a plus');
    });

    test('property: round-trips exactly; the amount is exact paise', () {
      final rnd = Random(20261204);
      const alphabet = [
        'a', 'Z', '0', ' ', '&', '=', '#', '%', '+', '?', '/', '@', '.', '-', '_', '~', "'", '"', //
        'é', 'आ', 'ல', '₹', '🙂', '中',
      ];
      String text() => [for (var i = rnd.nextInt(12); i > 0; i--) alphabet[rnd.nextInt(alphabet.length)]].join();
      for (var i = 0; i < 2000; i++) {
        final minor = switch (rnd.nextInt(4)) {
          0 => null,
          1 => 1 + rnd.nextInt(100),
          2 => 1 + rnd.nextInt(1 << 31),
          _ => maxAbsMinor - rnd.nextInt(1000),
        };
        final name = rnd.nextBool() ? text() : null;
        final note = rnd.nextBool() ? text() : null;
        final link = UpiLink(payee: 'p${rnd.nextInt(1 << 20)}@okaxis', payeeName: name, amountMinor: minor, note: note);
        final s = link.toString();
        expect(s.contains('+'), isFalse);
        expect(s.contains(' '), isFalse);
        expect(RegExp(r'^upi://pay\?[A-Za-z0-9\-._~@%=&]+$').hasMatch(s), isTrue, reason: s);
        final back = UpiLink.parse(s);
        expect(back.payee, link.payee);
        expect(back.amountMinor, minor);
        String? trimmed(String? t) => t == null || t.trim().isEmpty ? null : t.trim();
        expect(back.payeeName, trimmed(name));
        expect(back.note, trimmed(note));
        expect(back, link);
        if (minor != null) {
          expect(Money.parse(link.amount!, 'INR').minor, minor);
          expect(link.amount, '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}');
        }
      }
    });
  });
}
