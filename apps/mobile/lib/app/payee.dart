/// How a payee is named on screen. Display only: stored readings, matching
/// and format signatures keep the raw counterparty.
///
/// The model's or parser's merchant suggestion comes first, then the
/// counterparty, each cleaned; the first that gives a name wins. Cleaning:
/// - drops a "VPA " prefix and card-network '*' separators
///   ("ANTHROPIC* CLAUDE SUB" → "Anthropic Claude");
/// - a business UPI id gives its brand (`blinkit.rzp@…` → "Blinkit"); a
///   personal-looking one (masked `*4321@…`, or mostly digits like
///   `q100200300@ybl`) a short masked id ("UPI ••0300");
/// - title-cases ALL CAPS, keeping known acronyms ("ICCL Groww AutoPay");
///   mixed case is the payee's own spelling and is kept;
/// - drops trailing company and subscription noise (Pvt, Ltd, Sub, Com);
/// - never returns a reference-shaped string (a mandate UMN, a UTR, a long
///   run of digits and hex): null instead, so the caller says what it is.
String? displayPayee(String? counterparty, {String? merchant}) {
  for (final s in [merchant, counterparty]) {
    final d = _clean(s);
    if (d != null) return d;
  }
  return null;
}

/// Kept as written when title-casing ALL CAPS names.
const payeeAcronyms = {
  'ICCL', 'UPI', 'NEFT', 'IMPS', 'RTGS', 'SIP', 'EMI', 'ATM', 'HDFC', 'ICICI', 'SBI', 'IDFC', 'LIC', 'BSE', //
  'NSE', 'NPS', 'PPF', 'EPF', 'IRCTC', 'KFC', 'PVR', 'BESCOM', 'BBMP', 'GST', 'HP', 'BPCL', 'IOCL', 'MSEDCL',
};

const _spelled = {'AUTOPAY': 'AutoPay'};

/// Trailing words that add nothing to a payee's name.
const _noise = {
  'sub',
  'subs',
  'subscr',
  'subscription',
  'pvt',
  'ltd',
  'limited',
  'private',
  'llp',
  'inc',
  'llc',
  'com',
};

final _space = RegExp(r'\s+');
final _referenceWord = RegExp(r'^(umn|umrn|utr|rrn|ref|txn|txnid)\b', caseSensitive: false);

String? _clean(String? raw) {
  if (raw == null) return null;
  var s = raw.replaceAll(_space, ' ').trim().replaceFirst(RegExp(r'^vpa\s+', caseSensitive: false), '');
  if (s.isEmpty || _isReference(s)) return null;
  final at = s.indexOf('@');
  if (at > 0 && !s.substring(0, at).contains(' ')) return _fromVpa(s.substring(0, at));
  s = s.replaceAll('*', ' ').replaceAll(_space, ' ').trim();
  final words = s.split(' ');
  while (words.length > 1 && _noise.contains(words.last.toLowerCase().replaceAll('.', ''))) {
    words.removeLast();
  }
  s = words.join(' ').replaceAll(RegExp(r'^[\s\-.,]+|[\s\-.,]+$'), '');
  if (s.isEmpty) return null;
  return _allCaps(s) ? _titleCase(s) : s;
}

bool _isReference(String s) {
  if (_referenceWord.hasMatch(s)) return true;
  if (s.contains('@')) return false;
  final compact = s.replaceAll(RegExp(r'[\s….]'), '');
  if (compact.length < 8 || !RegExp(r'^[A-Za-z0-9]+$').hasMatch(compact)) return false;
  final digits = compact.replaceAll(RegExp(r'\D'), '').length;
  return digits * 5 >= compact.length * 2;
}

/// The brand of a business UPI id's local part, else a short masked id.
String _fromVpa(String local) {
  final masked = local.startsWith('*');
  final l = local.replaceAll('*', '');
  final digits = l.replaceAll(RegExp(r'\D'), '');
  if (!masked && digits.length < 6) {
    final first = l.split(RegExp(r'[._\-]')).first;
    final brand = RegExp(r'^[A-Za-z]+').stringMatch(first) ?? '';
    if (brand.length >= 3) return brand[0].toUpperCase() + brand.substring(1).toLowerCase();
  }
  final tail = digits.length >= 4 ? digits.substring(digits.length - 4) : l.substring(l.length < 4 ? 0 : l.length - 4);
  return 'UPI ••$tail';
}

bool _allCaps(String s) => RegExp(r'[A-Z].*[A-Z]').hasMatch(s) && !RegExp(r'[a-z]').hasMatch(s);

String _titleCase(String s) => s
    .split(' ')
    .map((w) {
      if (payeeAcronyms.contains(w) || RegExp(r'\d').hasMatch(w)) return w;
      final spelled = _spelled[w];
      if (spelled != null) return spelled;
      return w.isEmpty ? w : w[0] + w.substring(1).toLowerCase();
    })
    .join(' ');
