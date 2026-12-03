/// How a payee is named on screen. Display only: stored readings, matching
/// and format signatures keep the raw counterparty.
///
/// The model names the payee (ADR-003: its `merchant_name`, validated as
/// grounded in the counterparty) and that name wins. This cleanup is for the
/// rest: messages with no model reading (no model installed, confirmed
/// formats, the basic parser), a person's UPI id (masked when it is a phone
/// number), and light tidying of the model's name. Cleaning:
/// - drops a "VPA " prefix and card-network '*' separators
///   ("ANTHROPIC* CLAUDE SUB" → "Anthropic Claude");
/// - a business UPI id gives its brand (`blinkit.rzp@…`, a store id
///   `shopname.12345678@…` → "Shopname"); a person's gives their name
///   (`rahul.sharma@…` → "Rahul Sharma"); a masked or phone-number id a short
///   masked id ("UPI ••0300"); an email address its domain's brand
///   (`billing@netflix.com` → "Netflix");
/// - title-cases ALL CAPS and all lower case, keeping known acronyms
///   ("ICCL Groww AutoPay"); mixed case is the payee's own spelling and is
///   kept;
/// - drops trailing company and subscription noise (Pvt, Ltd, Sub, Com),
///   also glued on ("Zomatoltd" → "Zomato");
/// - drops reference-shaped words (a mandate UMN, a UTR, a long run of
///   digits and hex) and keeps the rest when a word of 3+ letters is left
///   ("PAYTM 9876543210" → "Paytm"); else null, so the caller says what it
///   is.
String? displayPayee(String? counterparty, {String? merchant}) =>
    // The model's name may be short ("H&M", "1mg"); a counterparty needs a
    // word of 3+ letters.
    _clean(merchant, minLetters: 1) ?? _clean(counterparty);

/// How [displayPayee] starts a masked id's name ("UPI ••0300"): a
/// placeholder, not a payee anyone would type.
const maskedPayeePrefix = 'UPI ••';

/// [name] is [displayPayee]'s placeholder for a masked or phone-number UPI
/// id (a person's, or a shared QR), not a real name.
bool isMaskedPayee(String name) => name.startsWith(maskedPayeePrefix);

/// The payee of a payment is a business (a shop, a service), not a person,
/// as far as the app can tell; when it cannot tell, false. The model leads
/// (ADR-003): it names every business ([merchant], its `merchant_name`) and
/// never a private person, so a named merchant is a business. Without the
/// model's name, only the [counterparty]'s shape says so: a UPI id with a
/// gateway or store part (`acme.rzp@…`, `acme.40912345@…`), an email
/// address at a brand's domain, or a company or card descriptor
/// (`ACME FOODS PVT LTD`, `PYU*ACME`). A plain name or a personal UPI id
/// (`rahul.sharma@…`, a phone number) may be a person: false. Ask once
/// asks only about businesses (people are never asked).
bool looksLikeBusiness(String? counterparty, {String? merchant}) {
  if (merchant != null && merchant.trim().isNotEmpty) return true;
  final s = counterparty?.trim().replaceFirst(RegExp(r'^vpa\s+', caseSensitive: false), '');
  if (s == null || s.isEmpty) return false;
  final at = s.indexOf('@');
  if (at > 0 && !s.contains(' ')) {
    final domain = s.substring(at + 1).toLowerCase().split('.');
    if (domain.length > 1) {
      // An email address: a brand's domain, not a mail host.
      return !_mailHosts.contains(domain.first) && domain.first.length >= 3;
    }
    final segments = s.substring(0, at).toLowerCase().split(RegExp(r'[._\-/]')).where((p) => p.isNotEmpty).toList();
    if (segments.length < 2 || upiGatewayPrefixes.contains(segments.first)) return false;
    bool storeId(String p) => RegExp(r'^\d+$').hasMatch(p) && !RegExp(r'^(91)?[6-9]\d{9}$').hasMatch(p);
    return RegExp(r'^[a-z]{3,}$').hasMatch(segments.first) &&
        segments.skip(1).every((p) => storeId(p) || upiMarkers.contains(p));
  }
  if (s.contains('*')) return true;
  final words = s.toLowerCase().split(RegExp(r'[\s.,]+'));
  return words.any(_companyWords.contains) || words.any((w) => _gluedNoise.hasMatch(w));
}

/// Words only a company's name carries.
const _companyWords = {'pvt', 'ltd', 'limited', 'private', 'llp', 'inc', 'llc', 'corp', 'corporation', 'company'};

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

/// Company suffixes sometimes glued to a name ("ZOMATOLTD").
final _gluedNoise = RegExp(r'^(.{3,}?)(pvtltd|privatelimited|limited|private|ltd)$', caseSensitive: false);

/// Parts of a UPI id that name a payment gateway or a store, not a payee
/// (`blinkit.rzp@…`, `swiggy.stores@…`).
const upiMarkers = {
  'rzp', 'razorpay', 'payu', 'pyu', 'cashfree', 'cf', 'billdesk', 'paytm', 'phonepe', 'bharatpe', 'ccavenue', //
  'juspay', 'easebuzz', 'pinelabs', 'ezetap', 'stores', 'store', 'merchant', 'pos', 'pay', 'upi', 'online',
  'marketplace', 'retail', 'payments',
};

/// First parts of shared merchant UPI ids (QR and POS gateways): the shop is
/// not named, so the id stays masked.
const upiGatewayPrefixes = {'gpay', 'bharatpe', 'phonepe', 'paytmqr', 'mab', 'bhim', 'yespay', 'ibkpos'};

/// Mail hosts: the local part of an address there names a person.
const _mailHosts = {'gmail', 'yahoo', 'outlook', 'hotmail', 'icloud', 'rediffmail', 'live', 'protonmail', 'ymail'};

final _space = RegExp(r'\s+');
final _referenceWord = RegExp(r'^(utr|rrn|ref|txn|txnid)$', caseSensitive: false);
final _mandateWord = RegExp(r'^(umn|umrn)$', caseSensitive: false);

String? _clean(String? raw, {int minLetters = 3}) {
  if (raw == null) return null;
  var s = raw.replaceAll(_space, ' ').trim().replaceFirst(RegExp(r'^vpa\s+', caseSensitive: false), '');
  if (s.isEmpty) return null;
  final at = s.indexOf('@');
  if (at > 0 && !s.substring(0, at).contains(' ') && !s.substring(at).contains(' ')) {
    return _fromAddress(s.substring(0, at), s.substring(at + 1));
  }
  s = s.replaceAll(RegExp(r'[*:#]'), ' ').replaceAll(_space, ' ').trim();
  final words = s.split(' ');
  // A mandate id ("UMN <id>") is never a name: the caller says "AutoPay".
  if (words.length > 1 && _mandateWord.hasMatch(words.first)) return null;
  // A leading UTR/Ref word and reference-shaped words are not a name.
  if (words.length > 1 && _referenceWord.hasMatch(words.first)) words.removeAt(0);
  words.removeWhere(_isReference);
  if (!words.any((w) => RegExp('[A-Za-z]{$minLetters}').hasMatch(w))) return null;
  while (words.length > 1 && _noise.contains(words.last.toLowerCase().replaceAll('.', ''))) {
    words.removeLast();
  }
  s = _unglue(words.join(' ').replaceAll(RegExp(r'^[\s\-.,]+|[\s\-.,]+$'), ''));
  if (s.isEmpty) return null;
  return _allCaps(s) || _allLower(s) ? _titleCase(s) : s;
}

/// A reference-shaped word: 8+ letters and digits with 40% or more digits,
/// or a long hex id (a mandate's "0123456789ab…", whatever its digit share),
/// or 16+ letters and digits with 4+ digits.
bool _isReference(String w) {
  final compact = w.replaceAll(RegExp(r'[….]'), '');
  if (compact.length < 8 || !RegExp(r'^[A-Za-z0-9]+$').hasMatch(compact)) return false;
  final digits = compact.replaceAll(RegExp(r'\D'), '').length;
  if (digits * 5 >= compact.length * 2) return true;
  if (compact.length >= 12 && digits >= 2 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(compact)) return true;
  return compact.length >= 16 && digits >= 4;
}

/// "Zomatoltd" → "Zomato" (what is left keeps 3+ letters).
String _unglue(String s) {
  final words = s.split(' ');
  final m = _gluedNoise.firstMatch(words.last);
  if (m != null && RegExp(r'[A-Za-z]{3}').hasMatch(m.group(1)!)) words[words.length - 1] = m.group(1)!;
  return words.join(' ');
}

/// A UPI id ([domain] has no dot) or an email address.
String _fromAddress(String local, String domain) {
  final labels = domain.toLowerCase().split('.');
  if (labels.length > 1) {
    // An email address: its domain's brand, unless it is a mail host.
    const tlds = {'com', 'in', 'co', 'net', 'org', 'io', 'app', 'mail', 'email', 'www'};
    final brand = labels.lastWhere((l) => !tlds.contains(l), orElse: () => '');
    if (brand.length >= 3 && !_mailHosts.contains(brand)) return _capitalise(brand);
  }
  return _fromVpa(local.substring(local.lastIndexOf('/') + 1));
}

/// A UPI id's local part as a name: a business's brand, a person's name, or
/// a short masked id when it is masked or a phone number.
String _fromVpa(String local) {
  final masked = local.contains('*');
  final l = local.replaceAll('*', '');
  final digits = l.replaceAll(RegExp(r'\D'), '');
  final tail = digits.length >= 4 ? digits.substring(digits.length - 4) : l.substring(l.length < 4 ? 0 : l.length - 4);
  final short = '$maskedPayeePrefix$tail';
  if (masked || l.isEmpty) return short;
  final segments = l.toLowerCase().split(RegExp(r'[._\-]')).where((p) => p.isNotEmpty).toList();
  if (segments.isEmpty) return short;
  final first = segments.first;
  // A gateway first ("gpay-1123…", "bharatpe.900…", "pos.123…") names the
  // gateway, not the shop: never a brand.
  final gatewayFirst = upiMarkers.contains(first) || upiGatewayPrefixes.contains(first);
  // A brand followed by a store id (digits, but not a phone number) or a
  // gateway marker.
  bool storeId(String p) => RegExp(r'^\d+$').hasMatch(p) && !RegExp(r'^(91)?[6-9]\d{9}$').hasMatch(p);
  if (!gatewayFirst &&
      RegExp(r'^[a-z]{3,}$').hasMatch(first) &&
      segments.length > 1 &&
      segments.skip(1).every((p) => storeId(p) || upiMarkers.contains(p))) {
    return _capitalise(_unglue(first));
  }
  // Mostly digits: a phone number or an account-like id.
  final letters = l.replaceAll(RegExp(r'[^A-Za-z]'), '').length;
  if (digits.length >= 6 && digits.length >= letters) return short;
  // Otherwise the letter runs as words ("rahul.sharma" → "Rahul Sharma",
  // "acmefood21" → "Acmefood").
  final words = [
    for (final p in segments)
      if (RegExp(r'^[a-z]+').stringMatch(p) case final w? when w.length >= 2 && !upiMarkers.contains(w)) w,
  ];
  if (words.isEmpty || words.join().length < 3) return short;
  return words.map((w) => _capitalise(_unglue(w))).join(' ');
}

String _capitalise(String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase();

bool _allCaps(String s) => RegExp(r'[A-Z].*[A-Z]').hasMatch(s) && !RegExp(r'[a-z]').hasMatch(s);

bool _allLower(String s) => RegExp(r'[a-z]').hasMatch(s) && !RegExp(r'[A-Z]').hasMatch(s);

String _titleCase(String s) => s
    .split(' ')
    .map((w) {
      final upper = w.toUpperCase();
      if (payeeAcronyms.contains(upper)) return upper;
      // Digits or '&' ("H&M", "24x7"): kept as written.
      if (RegExp(r'[\d&]').hasMatch(w)) return w;
      final spelled = _spelled[upper];
      if (spelled != null) return spelled;
      return w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase();
    })
    .join(' ');
