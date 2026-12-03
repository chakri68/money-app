import 'snapshot.dart';

/// Payee keywords → category, India first. Data, not code: add a row to
/// teach a new payee. The first row whose words all appear, in order and as
/// whole words, in the payee wins, so put specific rows ("swiggy instamart")
/// before general ones ("swiggy"). Credits are always [Category.income];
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

/// The category of a payment to or from [payee].
Category categoryOf(String? payee, {required bool credit}) {
  if (credit) return Category.income;
  if (payee == null) return Category.other;
  final words = _words(payee);
  for (final (keyword, category) in _table) {
    if (_containsRun(words, keyword)) return category;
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
