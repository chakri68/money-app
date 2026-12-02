import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

void main() {
  test('senderKey strips operator prefix and suffix', () {
    expect(senderKey('VM-HDFCBK-S'), 'HDFCBK');
    expect(senderKey('AX-ICICIB'), 'ICICIB');
    expect(senderKey('ax-icicib-t'), 'ICICIB');
    expect(senderKey('+919812345678'), '+919812345678');
  });

  test('institutionForSender', () {
    expect(institutionForSender('JD-HDFCBN-T')?.id, 'hdfc');
    expect(institutionForSender('VM-HDFCBK-S')?.id, 'hdfc');
    expect(institutionForSender('AX-ICICIB-S')?.id, 'icici');
    expect(institutionForSender('XX-NOBANK-S'), isNull);
    expect(institutionForSender('+919812345678'), isNull);
  });

  test('only HDFC carries vocabulary and phrases this round', () {
    for (final i in institutions.where((i) => i.id != 'hdfc')) {
      expect(i.vocabulary, isEmpty, reason: i.id);
      expect(i.debitPhrases, isEmpty, reason: i.id);
      expect(i.creditPhrases, isEmpty, reason: i.id);
    }
    final hdfc = institutions.firstWhere((i) => i.id == 'hdfc');
    expect(hdfc.vocabulary, containsAll(['hdfc', 'hdfcbank']));
    expect(hdfc.type, InstitutionType.bank);
  });

  test('india region', () {
    expect(india.currency, 'INR');
    expect(india.vocabulary, isNot(contains('hdfc')));
    expect(india.referenceShape.hasMatch('612345678901'), isTrue);
    expect(india.ifscShape.hasMatch('HSBC0000123'), isTrue);
    expect(smsVocabulary, containsAll(['hdfc', 'hdfcbank', 'debited']));
  });

  test('the registry and the vocabulary cannot be changed at run time', () {
    expect(() => institutions.add(institutions.first), throwsUnsupportedError);
    expect(() => smsVocabulary.add('acme'), throwsUnsupportedError);
    expect(isVocabWord('acme'), isFalse);
  });
}
