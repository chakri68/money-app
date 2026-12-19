import 'snapshot.dart';

/// Payee keywords → category, India first: the fallback when the model has
/// not picked a category (no model installed, a confirmed format or the
/// basic parser read the payment, or the model said "other"); the model's
/// pick wins (see [categoryOf]). Data, not code: add a row to teach a new
/// payee. The first row whose words all appear, in order and as
/// whole words, in the payee wins, so put specific rows ("swiggy instamart")
/// before general ones ("swiggy"). A row also matches at the start of a UPI
/// id's local part ("uberindia@axl", "zeptomarketplace@ybl"), for keywords of
/// [vpaPrefixMin] letters or more (short ones like "ola" or "sip" would match
/// unrelated ids; [vpaPrefixExcluded] lists longer ones that do). Credits are
/// always [Category.income];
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
  // Clothes, home and electronics stores.
  ('westside', Category.shopping),
  ('zara', Category.shopping),
  ('h&m', Category.shopping),
  ('hnm', Category.shopping),
  ('pantaloons', Category.shopping),
  // Whole-word "lifestyle" and "trends" are too common alone.
  ('lifestyle stores', Category.shopping),
  ('reliance trends', Category.shopping),
  ('uniqlo', Category.shopping),
  // "Max" alone is too common a word.
  ('max fashion', Category.shopping),
  ('max retail', Category.shopping),
  ('decathlon', Category.shopping),
  ('ikea', Category.shopping),
  ('croma', Category.shopping),
  ('reliance digital', Category.shopping),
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

/// Keywords that are also given names: never matched inside a UPI id
/// ("claudelle@okaxis", "zara.khan@okaxis"), only as words outside one.
const vpaPrefixExcluded = {'claude', 'zara'};

final _vpa = RegExp(r'([a-z0-9._-]+)@');

/// The payee's UPI id local parts, letters and digits only.
List<String> _vpaLocals(String payee) => [
  for (final m in _vpa.allMatches(payee.toLowerCase())) m.group(1)!.replaceAll(RegExp(r'[^a-z0-9]'), ''),
];

/// The category of a payment to or from [payee]. [suggested] is the model's
/// pick (a `readingCategories` name, display only): it wins for a debit,
/// unless it is "other" or "income" (a spend is not income), unknown, or
/// absent, or a category the owner hid; then the keyword table decides
/// (skipping hidden ones too). Credits are always income for now (see TODO:
/// classify credits).
Category categoryOf(String? payee, {required bool credit, String? suggested}) {
  if (credit) return Category.income;
  final model = Category.byName(suggested);
  if (model != null && model != Category.other && model != Category.income && !model.hidden) return model;
  if (payee == null) return Category.other;
  final words = _words(payee);
  // Words outside UPI ids, for keywords that are also given names.
  final plain = _words(payee.toLowerCase().replaceAll(RegExp(r'[a-z0-9._/-]+@[a-z0-9.]+'), ' '));
  final locals = _vpaLocals(payee);
  for (final (keyword, category) in _table) {
    if (category.hidden) continue;
    final joined = keyword.join();
    if (_containsRun(vpaPrefixExcluded.contains(joined) ? plain : words, keyword)) return category;
    if (joined.length >= vpaPrefixMin &&
        !vpaPrefixExcluded.contains(joined) &&
        locals.any((l) => l.startsWith(joined))) {
      return category;
    }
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
