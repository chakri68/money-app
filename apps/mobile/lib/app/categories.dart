import 'snapshot.dart';

/// Payee keywords → category, India first. Data, not code: add a row to
/// teach a new payee. The first row whose words all appear, in order and as
/// whole words, in the payee wins, so put specific rows ("swiggy instamart")
/// before general ones ("swiggy"). A row also matches at the start of a UPI
/// id's local part ("uberindia@axl", "zeptomarketplace@ybl"), for keywords of
/// [vpaPrefixMin] letters or more (short ones like "ola" or "sip" would match
/// unrelated ids). Credits are always [Category.income];
/// anything else is [Category.other]. The user cannot edit these yet.
const List<(String, Category)> categoryKeywords = [
  // Groceries before food: Instamart is Swiggy's grocery store.
  ('swiggy instamart', Category.groceries),
  ('instamart', Category.groceries),
  ('swiggy', Category.food),
  ('zomato', Category.food),
  ('uber', Category.transport),
  ('rapido', Category.transport),
  ('ola', Category.transport),
  ('olacabs', Category.transport),
  ('zepto', Category.groceries),
  ('blinkit', Category.groceries),
  ('bigbasket', Category.groceries),
  ('big basket', Category.groceries),
  ('dmart', Category.groceries),
  // Subscriptions before shopping: Prime is Amazon's.
  ('amazon prime', Category.subscriptions),
  ('prime video', Category.subscriptions),
  ('youtube', Category.subscriptions),
  ('jiohotstar', Category.subscriptions),
  ('hotstar', Category.subscriptions),
  ('netflix', Category.subscriptions),
  ('spotify', Category.subscriptions),
  ('anthropic', Category.subscriptions),
  ('claude', Category.subscriptions),
  ('openai', Category.subscriptions),
  ('chatgpt', Category.subscriptions),
  // Rent and housing.
  ('zolostays', Category.bills),
  ('nestaway', Category.bills),
  ('stanza living', Category.bills),
  ('rent', Category.bills),
  ('amazon', Category.shopping),
  ('flipkart', Category.shopping),
  ('myntra', Category.shopping),
  ('ajio', Category.shopping),
  ('sip', Category.investments),
  ('mutual fund', Category.investments),
  ('zerodha', Category.investments),
  ('groww', Category.investments),
];

final _word = RegExp(r'[a-z0-9]+');

List<String> _words(String s) => [for (final m in _word.allMatches(s.toLowerCase())) m.group(0)!];

final _table = [for (final (k, c) in categoryKeywords) (_words(k), c)];

/// Shortest keyword (letters, spaces removed) matched as a UPI id prefix.
const vpaPrefixMin = 4;

final _vpa = RegExp(r'([a-z0-9._-]+)@');

/// The payee's UPI id local parts, letters and digits only.
List<String> _vpaLocals(String payee) => [
  for (final m in _vpa.allMatches(payee.toLowerCase())) m.group(1)!.replaceAll(RegExp(r'[^a-z0-9]'), ''),
];

/// The category of a payment to or from [payee].
Category categoryOf(String? payee, {required bool credit}) {
  if (credit) return Category.income;
  if (payee == null) return Category.other;
  final words = _words(payee);
  final locals = _vpaLocals(payee);
  for (final (keyword, category) in _table) {
    if (_containsRun(words, keyword)) return category;
    final joined = keyword.join();
    if (joined.length >= vpaPrefixMin && locals.any((l) => l.startsWith(joined))) return category;
  }
  return Category.other;
}

bool _containsRun(List<String> words, List<String> run) {
  for (var i = 0; i + run.length <= words.length; i++) {
    var ok = true;
    for (var j = 0; j < run.length && ok; j++) {
      ok = words[i + j] == run[j];
    }
    if (ok) return true;
  }
  return false;
}
