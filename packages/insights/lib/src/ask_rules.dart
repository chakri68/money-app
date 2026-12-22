/// Ask (T18): a small deterministic reader for the common shapes of a
/// question ("Swiggy this month", "spent last week", "food in november",
/// "how many cab rides this week", "top 3 payees this year"). The local
/// model leads; this is the fallback when there is no model, it is busy, or
/// its answer is unusable. It writes the same [QuerySpec] the model does, so
/// the same checks and resolution follow.
library;

import 'ask_query.dart';
import 'ask_resolve.dart';
import 'payment.dart' show noteHas;

/// Words that carry no filter.
const _filler = {
  'a',
  'about',
  'all',
  'am',
  'an',
  'and',
  'any',
  'are',
  'at',
  'did',
  'do',
  'does',
  'during',
  'for',
  'from',
  'give',
  'go',
  'had',
  'has',
  'have',
  'how',
  'i',
  'in',
  'into',
  'is',
  'it',
  'me',
  'money',
  'much',
  'my',
  'of',
  'on',
  'over',
  'paid',
  'pay',
  'payment',
  'payments',
  'please',
  'rs',
  'inr',
  'so',
  'far',
  'spend',
  'spending',
  'spent',
  'tell',
  'that',
  'the',
  'there',
  'till',
  'to',
  'total',
  'until',
  'up',
  'was',
  'were',
  'what',
  'whats',
  'when',
  'where',
  'which',
  'who',
  'with',
  'we',
  'you',
  'cost',
  'costs',
  'expenses',
  'expense',
  'buy',
  'bought',
  'by',
  'per',
  'each',
  'times',
  'many',
  'number',
  'count',
  'average',
  'avg',
  'typical',
  'list',
  'show',
  'see',
  'received',
  'receive',
  'got',
  'get',
  'income',
  'earned',
  'credited',
  'top',
  'biggest',
  'most',
  'than',
  'more',
  'less',
  'under',
  'below',
  'above',
  'between',
  'transactions',
  'transaction',
  'this',
  'last',
  'past',
  'previous',
  'days',
  'day',
  'week',
  'month',
  'year',
  'today',
  'yesterday',
  'split',
  'splits',
  'shared',
  'since',
  'rupees',
};

/// Reads [question] into a spec with [vocab]'s names (payees by their whole
/// name or an alias, categories by name, key or alias, people after
/// "with"). Words left over are taken as one payee name, which resolution
/// then asks back about when the ledger does not know it. Null when nothing
/// in the question was understood.
QuerySpec? askByRules(String question, AskVocabulary vocab) {
  final words = [
    for (final m in RegExp(r"[a-z0-9]+(?:[.,'][a-z0-9]+)*").allMatches(question.toLowerCase().replaceAll('₹', ' ')))
      m[0]!.replaceAll("'", ''),
  ];
  if (words.isEmpty) return null;
  final used = List.filled(words.length, false);
  var understood = false;
  bool isWord(int i, Set<String> set) => i >= 0 && i < words.length && set.contains(words[i]);
  void use(int from, int count) {
    for (var i = from; i < from + count && i < words.length; i++) {
      used[i] = true;
    }
    understood = true;
  }

  var transfers = false;
  // Card bill payments and the Transfers category are the transfers view:
  // "card bill payments", "transfers last month".
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final n = w == 'card' && isWord(i + 1, const {'bill', 'bills', 'payment', 'payments'})
        ? 2
        : const {'transfer', 'transfers', 'transferred'}.contains(w)
        ? 1
        : 0;
    if (n == 0) continue;
    transfers = true;
    use(i, n);
    if (isWord(i + n, const {'payment', 'payments', 'paid'})) use(i + n, 1);
  }

  // Who first: "with Asha" (a split), then whole payee and category names,
  // so a month in a name ("August Bakers") is not read as the period.
  String? person;
  for (var i = 0; i + 1 < words.length && person == null; i++) {
    if (words[i] != 'with') continue;
    for (var n = 3; n >= 1 && person == null; n--) {
      if (i + 1 + n > words.length) continue;
      final phrase = words.sublist(i + 1, i + 1 + n).join(' ');
      if (matchName(phrase, vocab.people) case NameFound(:final name) when _exact(phrase, name)) {
        person = name.name;
        use(i, n + 1);
      }
    }
  }
  final payees = <String>[];
  final categories = <String>[];
  for (var n = 4; n >= 1; n--) {
    for (var i = 0; i + n <= words.length; i++) {
      if (used.sublist(i, i + n).any((u) => u)) continue;
      final phrase = words.sublist(i, i + n).join(' ');
      if (n == 1 && _filler.contains(phrase)) continue;
      if (_whole(phrase, vocab.categories) case final c?) {
        if (!categories.contains(c.key)) categories.add(c.key);
        use(i, n);
      } else if (_whole(phrase, vocab.payees) case final p?) {
        if (!payees.contains(p.name)) payees.add(p.name);
        use(i, n);
      }
    }
  }

  // When.
  PeriodSpec? period;
  for (var i = 0; i < words.length && period == null; i++) {
    if (used[i]) continue;
    final w = words[i];
    final next = i + 1 < words.length && !used[i + 1] ? words[i + 1] : null;
    final named = switch ((w, next)) {
      ('today', _) => (NamedPeriod.today, 1),
      ('yesterday', _) => (NamedPeriod.yesterday, 1),
      ('this', 'week') => (NamedPeriod.thisWeek, 2),
      ('this', 'month') => (NamedPeriod.thisMonth, 2),
      ('this', 'year') => (NamedPeriod.thisYear, 2),
      ('last' || 'previous', 'week') => (NamedPeriod.lastWeek, 2),
      ('last' || 'previous', 'month') => (NamedPeriod.lastMonth, 2),
      ('last' || 'previous', 'year') => (NamedPeriod.lastYear, 2),
      _ => null,
    };
    if (named != null) {
      period = NamedSpec(named.$1);
      use(i, named.$2);
      continue;
    }
    // "last 30 days", "past 7 days"
    if ((w == 'last' || w == 'past') && next != null && i + 2 < words.length && words[i + 2].startsWith('day')) {
      final n = int.tryParse(next);
      if (n != null && n >= 1 && n <= askMaxDays) {
        period = LastDaysSpec(n);
        use(i, 3);
        continue;
      }
    }
    if (monthOfWord(w) case final m? when w != 'may' || i > 0 && isWord(i - 1, const {'in', 'of', 'during', 'for'})) {
      final year = next == null ? null : int.tryParse(next);
      if (year != null && year >= askFirstYear && year <= askLastYear) {
        period = MonthSpec(m, year: year);
        use(i, 2);
      } else {
        period = MonthSpec(m);
        use(i, 1);
      }
    }
  }

  // What.
  var measure = AskMeasure.spent;
  AskDirection? direction;
  final text = ' ${words.join(' ')} ';
  bool says(String phrase) => text.contains(' $phrase ');
  if (says('how many') || says('number of') || says('count') || says('times')) {
    measure = AskMeasure.count;
  } else if (says('average') || says('avg') || says('typical')) {
    measure = AskMeasure.average;
  } else if (says('list') || says('show')) {
    measure = AskMeasure.list;
  }
  final incoming = const {'received', 'receive', 'got', 'income', 'earned', 'credited'}.any(says);
  if (incoming) {
    if (measure == AskMeasure.spent) {
      measure = AskMeasure.received;
    } else {
      direction = AskDirection.received;
    }
  }
  if (measure != AskMeasure.spent || incoming || says('spent') || says('spend')) understood = true;

  if (transfers) {
    direction = AskDirection.transfer;
    if (measure == AskMeasure.spent || measure == AskMeasure.received) measure = AskMeasure.list;
  }

  // Broken down how.
  var groupBy = AskGroupBy.none;
  int? limit;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w == 'top' || w == 'biggest') {
      final n = i + 1 < words.length ? int.tryParse(words[i + 1]) : null;
      if (n != null && n >= 1 && n <= askMaxLimit) {
        limit = n;
        use(i, 2);
      } else {
        limit = 5;
        use(i, 1);
      }
      groupBy = AskGroupBy.payee;
    }
  }
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final by = isWord(i - 1, const {'by', 'per', 'each'}) || w == 'monthly' || w == 'daily';
    final g = switch (w) {
      'category' || 'categories' => AskGroupBy.category,
      'payee' || 'payees' || 'merchant' || 'merchants' || 'shop' || 'shops' || 'store' || 'stores' => AskGroupBy.payee,
      'month' || 'monthly' when by => AskGroupBy.month,
      'day' || 'daily' when by => AskGroupBy.day,
      _ => null,
    };
    if (g == null) continue;
    if (by || g == AskGroupBy.category || g == AskGroupBy.payee) {
      groupBy = g;
      use(i, 1);
    }
  }
  if (groupBy == AskGroupBy.month || groupBy == AskGroupBy.day) limit = null;

  // Amount bounds: "over 500", "under ₹2,000", "more than 1000".
  int? min;
  int? max;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final isMin = w == 'over' || w == 'above' || (w == 'more' && isWord(i + 1, const {'than'}));
    final isMax = w == 'under' || w == 'below' || (w == 'less' && isWord(i + 1, const {'than'}));
    if (!isMin && !isMax) continue;
    var at = (w == 'more' || w == 'less') ? i + 2 : i + 1;
    // "over rs 500", "under inr 2,000"
    if (isWord(at, const {'rs', 'inr', 'rupees'})) at++;
    if (at >= words.length) continue;
    final minor = rupeesToMinor(words[at]);
    if (minor == null) continue;
    if (isMin) {
      min = minor;
    } else {
      max = minor;
    }
    use(i, at - i + 1);
  }
  if (min != null && max != null && min > max) (min, max) = (max, min);

  // Anything left is a name the ledger may not know: asked back.
  final left = [
    for (final (i, w) in words.indexed)
      if (!used[i] && !_filler.contains(w) && int.tryParse(w) == null) w,
  ];
  // Words of the owner's own notes ("the goa trip"): the payments noted so.
  String? note;
  if (left.isNotEmpty) {
    final words = left.take(4).join(' ');
    if (vocab.notes.any((x) => noteHas(x, words))) {
      note = words;
      understood = true;
    }
  }
  if (note == null && left.isNotEmpty && payees.length < askMaxNames) {
    final name = left.take(4).join(' ');
    if (name.length <= askMaxNameLength) {
      payees.add(name);
      understood = true;
    }
  }
  if (!understood && period == null) return null;
  return QuerySpec(
    measure: measure,
    period: period ?? const NamedSpec(NamedPeriod.thisMonth),
    payees: payees.take(askMaxNames).toList(),
    categories: categories.take(askMaxNames).toList(),
    direction: measure.takesDirection ? direction : null,
    person: person,
    note: note,
    minMinor: min,
    maxMinor: max,
    groupBy: groupBy,
    limit: groupBy == AskGroupBy.payee || groupBy == AskGroupBy.category ? limit : null,
  );
}

/// The name [phrase] is in full (an alias counts), not just a part of it.
AskName? _whole(String phrase, List<AskName> names) {
  final m = matchName(phrase, names);
  return m is NameFound && _exact(phrase, m.name) ? m.name : null;
}

bool _exact(String phrase, AskName n) {
  String flat(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final p = flat(phrase);
  return [n.name, n.key, ...n.aliases].any((f) => flat(f) == p);
}
