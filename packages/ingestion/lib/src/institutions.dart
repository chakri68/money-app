/// Registry of banks, card issuers and wallets: who sends the messages
/// (DLT sender ids) and any wording specific to them. Data, not code.
///
/// Region-wide words live in [india] (region.dart). Starter entries other
/// than HDFC carry sender ids only; a missing id only leaves a message
/// unlabelled.
library;

enum InstitutionType { bank, card, wallet, merchant }

final class Institution {
  final String id;
  final String name;
  final InstitutionType type;

  /// DLT core ids (see [senderKey]), upper-case.
  final List<String> smsSenders;

  /// Lower-case words that stay literal in signatures.
  final Set<String> vocabulary;

  /// Regex sources (case-insensitive) for this institution's wording.
  final List<String> debitPhrases;
  final List<String> creditPhrases;

  const Institution({
    required this.id,
    required this.name,
    required this.type,
    required this.smsSenders,
    this.vocabulary = const {},
    this.debitPhrases = const [],
    this.creditPhrases = const [],
  });
}

final List<Institution> institutions = [
  const Institution(
    id: 'hdfc',
    name: 'HDFC Bank',
    type: InstitutionType.bank,
    smsSenders: ['HDFCBK', 'HDFCBN'],
    vocabulary: {'hdfc', 'hdfcbank'},
    debitPhrases: [
      // HDFC card/UPI-on-card: "A transaction of Rs. 766.00 was made using your
      // HDFC Bank ... Credit Card at <merchant>".
      r'\btransaction of\b[^\n]{0,40}?\bwas made using your\b',
      // "Rs 199.00 used on HDFC Bank ACME Card at AMAZON ..."
      r'\bused on\b[^\n]{0,40}?\bcard\b',
    ],
  ),
  const Institution(
    id: 'icici',
    name: 'ICICI Bank',
    type: InstitutionType.bank,
    smsSenders: ['ICICIB', 'ICICIT'],
  ),
  const Institution(
    id: 'sbi',
    name: 'State Bank of India',
    type: InstitutionType.bank,
    smsSenders: ['SBIINB', 'SBIPSG'],
  ),
  const Institution(
    id: 'sbicard',
    name: 'SBI Card',
    type: InstitutionType.card,
    smsSenders: ['SBICRD'],
  ),
  const Institution(
    id: 'axis',
    name: 'Axis Bank',
    type: InstitutionType.bank,
    smsSenders: ['AXISBK'],
  ),
  const Institution(
    id: 'kotak',
    name: 'Kotak Mahindra Bank',
    type: InstitutionType.bank,
    smsSenders: ['KOTAKB'],
  ),
  const Institution(
    id: 'paytmbank',
    name: 'Paytm Payments Bank',
    type: InstitutionType.wallet,
    smsSenders: ['PAYTMB'],
  ),
];

/// DLT core id of a sender address: drops a 2-letter leading operator part and
/// a 1-letter trailing suffix, upper-cased. Phone numbers pass through.
/// "VM-HDFCBK-S" -> "HDFCBK", "AX-ICICIB" -> "ICICIB".
String senderKey(String address) {
  final parts = address.trim().split('-');
  if (parts.length > 1 && parts.first.length == 2) parts.removeAt(0);
  if (parts.length > 1 && parts.last.length == 1) parts.removeLast();
  return parts.join('-').toUpperCase();
}

Institution? institutionForSender(String address) {
  final key = senderKey(address);
  for (final i in institutions) {
    if (i.smsSenders.contains(key)) return i;
  }
  return null;
}
