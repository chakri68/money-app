/// Ask (T18): a [QuerySpec]'s names resolved against what the ledger knows,
/// then answered by [evaluate] over the same payments and rules as every
/// other figure (transfers never spend or income, full amounts, refunds
/// income). A name that is not clearly one the ledger knows is asked back,
/// never dropped or guessed: an answer is never silently wider than the
/// question.
library;

import 'ask_query.dart';
import 'payment.dart';
import 'period.dart';
import 'spend_query.dart';

/// Something the ledger knows by name: a payee ([key] the payments'
/// [Payment.payeeKey]), a category ([Payment.category]), a person
/// ([Share.personId]) or an account ([Payment.account]). [aliases] are other
/// names it goes by (a raw counterparty, a name the user gave, a synonym).
final class AskName {
  const AskName(this.key, this.name, {this.aliases = const []});
  final String key;

  /// As the screens show it.
  final String name;
  final List<String> aliases;

  @override
  String toString() => 'AskName($key, $name)';
}

/// A group or trip: its payments by [Payment.id].
final class AskGroupName {
  const AskGroupName(this.name, this.ids);
  final String name;
  final Set<String> ids;
}

/// What a spec's names may resolve to: the ledger's payees, the app's
/// categories, the people payments are split with, the accounts and the
/// groups. Built by the app from the same snapshot the screens show.
final class AskVocabulary {
  const AskVocabulary({
    this.payees = const [],
    this.categories = const [],
    this.people = const [],
    this.accounts = const [],
    this.groups = const [],
    this.notes = const [],
  });

  /// Most frequent first (the prompt takes the first ones).
  final List<AskName> payees;
  final List<AskName> categories;
  final List<AskName> people;
  final List<AskName> accounts;
  final List<AskGroupName> groups;

  /// The owner's notes on payments, each once, newest first.
  final List<String> notes;

  /// The category named [key], if any.
  AskName? category(String key) => categories.where((c) => c.key == key).firstOrNull;
}

/// The kinds of name a spec gives.
enum AskTerm { payee, category, person, account, group, note }

/// A name the ledger does not clearly know: [suggestions] are the names it
/// might mean ([ambiguous]: it matches each of them equally; else the
/// closest spelling, "did you mean").
final class AskUnknown {
  const AskUnknown(this.term, this.text, {this.suggestions = const [], this.ambiguous = false});
  final AskTerm term;

  /// As the question or the model wrote it.
  final String text;
  final List<String> suggestions;
  final bool ambiguous;

  @override
  bool operator ==(Object other) =>
      other is AskUnknown &&
      other.term == term &&
      other.text == text &&
      other.ambiguous == ambiguous &&
      other.suggestions.join('\u0000') == suggestions.join('\u0000');

  @override
  int get hashCode => Object.hash(term, text, ambiguous, suggestions.join('\u0000'));

  @override
  String toString() => 'AskUnknown(${term.name}, $text, $suggestions${ambiguous ? ', ambiguous' : ''})';
}

/// One part of the query as the answer shows it (a chip).
enum AskPart { measure, period, payee, category, person, account, amount, group, note, groupBy }

final class AskChip {
  const AskChip(this.part, this.label);
  final AskPart part;
  final String label;

  @override
  bool operator ==(Object other) => other is AskChip && other.part == part && other.label == label;
  @override
  int get hashCode => Object.hash(part, label);
  @override
  String toString() => 'AskChip(${part.name}, $label)';
}

/// What resolving a spec gave: a query to answer ([AskQuery]) or the names
/// to ask back about ([AskUnresolved]).
sealed class AskResolution {
  const AskResolution(this.spec);

  /// For [AskQuery]: the spec with the ledger's own names (what to save and
  /// edit); for [AskUnresolved]: as given.
  final QuerySpec spec;
}

/// A spec every name of which the ledger knows: the only way to an answer.
final class AskQuery extends AskResolution {
  const AskQuery._(super.spec, this.query, this.chips, this.transfersQuery);

  /// The insights query it runs.
  final SpendQuery query;

  /// The same filters over transfers (null when it asks for transfers).
  final SpendQuery? transfersQuery;

  /// The query in words, in order: what it measures, when, over what.
  final List<AskChip> chips;

  /// "Swiggy · Nov 2026 · Spent".
  String get summary => [for (final c in _summaryOrder(chips)) c.label].join(' · ');

  Period get period => query.period;
}

/// Some names are not clearly known: nothing is answered until they are.
final class AskUnresolved extends AskResolution {
  const AskUnresolved(super.spec, this.unknowns);
  final List<AskUnknown> unknowns;
}

List<AskChip> _summaryOrder(List<AskChip> chips) => [
  for (final p in [
    AskPart.payee,
    AskPart.category,
    AskPart.person,
    AskPart.account,
    AskPart.group,
    AskPart.note,
    AskPart.amount,
    AskPart.period,
    AskPart.measure,
    AskPart.groupBy,
  ])
    ...chips.where((c) => c.part == p),
];

/// Resolves [spec]'s names against [vocab] at [now]. A name resolves when
/// it is one the ledger knows (case, spaces and punctuation aside, or one of
/// its aliases), or when it is the start of, or whole words in, exactly one
/// known name ("uber" for "Uber India"). Anything else is an [AskUnknown]:
/// several names fit (ambiguous), or a close spelling is suggested, or none.
AskResolution resolveAsk(QuerySpec spec, AskVocabulary vocab, {required DateTime now}) {
  final unknowns = <AskUnknown>[];

  List<AskName> each(AskTerm term, List<String> texts, List<AskName> names) {
    final out = <AskName>[];
    for (final t in texts) {
      switch (matchName(t, names)) {
        case NameFound(:final name):
          if (!out.any((o) => o.key == name.key)) out.add(name);
        case NameUnclear(:final candidates, :final ambiguous):
          unknowns.add(AskUnknown(term, t, suggestions: [for (final c in candidates) c.name], ambiguous: ambiguous));
      }
    }
    return out;
  }

  final payees = each(AskTerm.payee, spec.payees, vocab.payees);
  final categories = each(AskTerm.category, spec.categories, vocab.categories);
  final person = spec.person == null ? null : each(AskTerm.person, [spec.person!], vocab.people).firstOrNull;
  final accounts = spec.account == null ? null : _accounts(spec.account!, vocab.accounts, unknowns);
  AskGroupName? group;
  if (spec.group case final g?) {
    final names = [for (final x in vocab.groups) AskName(x.name, x.name)];
    switch (matchName(g, names)) {
      case NameFound(:final name):
        group = vocab.groups.firstWhere((x) => x.name == name.key);
      case NameUnclear(:final candidates, :final ambiguous):
        unknowns.add(
          AskUnknown(AskTerm.group, g, suggestions: [for (final c in candidates) c.name], ambiguous: ambiguous),
        );
    }
  }
  // Words from the owner's notes: some note must have them all, else it is
  // asked back (the notes that share a word as suggestions).
  if (spec.note case final n? when !vocab.notes.any((x) => noteHas(x, n))) {
    final asked = noteWords(n).where((w) => w.length >= 3).toList();
    final near = [
      for (final x in vocab.notes)
        if (asked.any((w) => noteHas(x, w))) x,
    ].take(4).toList();
    unknowns.add(AskUnknown(AskTerm.note, n, suggestions: near));
  }
  if (unknowns.isNotEmpty) return AskUnresolved(spec, List.unmodifiable(unknowns));

  final canonical = spec.copyWith(
    payees: [for (final p in payees) p.name],
    categories: [for (final c in categories) c.key],
    person: () => person?.name,
    group: () => group?.name,
  );
  final period = spec.period.resolve(now);
  final flow = switch (canonical.flow) {
    AskDirection.paid => MoneyFlow.spend,
    AskDirection.received => MoneyFlow.income,
    AskDirection.transfer => MoneyFlow.transfer,
  };
  SpendQuery build(MoneyFlow flow, {bool plain = false}) => SpendQuery(
    period: period,
    flow: flow,
    measure: plain
        ? Measure.total
        : switch (spec.measure) {
            AskMeasure.count => Measure.count,
            AskMeasure.average => Measure.average,
            _ => Measure.total,
          },
    groupBy: plain
        ? GroupBy.none
        : switch (spec.groupBy) {
            AskGroupBy.none => GroupBy.none,
            AskGroupBy.payee => GroupBy.payee,
            AskGroupBy.category => GroupBy.category,
            AskGroupBy.month => GroupBy.month,
            AskGroupBy.day => GroupBy.day,
          },
    payees: payees.isEmpty ? null : {for (final p in payees) p.key},
    categories: categories.isEmpty ? null : {for (final c in categories) c.key},
    person: person?.key,
    accounts: accounts == null ? null : {for (final a in accounts) a.key},
    ids: group?.ids,
    note: spec.note,
    minMinor: spec.minMinor,
    maxMinor: spec.maxMinor,
    top: plain ? null : canonical.limit,
  );
  final query = build(flow);
  // The transfers the same filters match (card bills paid, money moved
  // between own accounts): never spent or received, so the answer can say
  // what it left out.
  final transfers = flow == MoneyFlow.transfer ? null : build(MoneyFlow.transfer, plain: true);
  final chips = <AskChip>[
    AskChip(AskPart.measure, measureLabel(canonical.measure, canonical.flow)),
    AskChip(AskPart.period, spec.period.label(now)),
    for (final p in payees) AskChip(AskPart.payee, p.name),
    for (final c in categories) AskChip(AskPart.category, c.name),
    if (person != null) AskChip(AskPart.person, 'With ${person.name}'),
    if (accounts != null) AskChip(AskPart.account, accounts.map((a) => a.name).join(', ')),
    if (group != null) AskChip(AskPart.group, group.name),
    if (spec.note case final n?) AskChip(AskPart.note, 'Note: $n'),
    if (amountLabel(spec.minMinor, spec.maxMinor) case final a?) AskChip(AskPart.amount, a),
    if (spec.groupBy != AskGroupBy.none) AskChip(AskPart.groupBy, groupByLabel(spec.groupBy, canonical.limit)),
  ];
  return AskQuery._(canonical, query, List.unmodifiable(chips), transfers);
}

List<AskName>? _accounts(String text, List<AskName> accounts, List<AskUnknown> unknowns) {
  final digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.length >= 2 && digits.length == text.replaceAll(RegExp(r'[\s*xX•.]'), '').length) {
    final found = [
      for (final a in accounts)
        if (a.key.replaceAll(RegExp(r'\D'), '').endsWith(digits)) a,
    ];
    if (found.isNotEmpty) return found;
    unknowns.add(AskUnknown(AskTerm.account, text));
    return null;
  }
  switch (matchName(text, accounts)) {
    case NameFound(:final name):
      return [name];
    case NameUnclear(:final candidates, :final ambiguous):
      unknowns.add(
        AskUnknown(AskTerm.account, text, suggestions: [for (final c in candidates) c.name], ambiguous: ambiguous),
      );
      return null;
  }
}

/// "Spent", "Received", "Times paid"...
String measureLabel(AskMeasure m, AskDirection flow) => switch (m) {
  AskMeasure.spent => 'Spent',
  AskMeasure.received => 'Received',
  _ when flow == AskDirection.transfer => switch (m) {
    AskMeasure.count => 'Transfers made',
    AskMeasure.average => 'Average transfer',
    _ => 'Transfers',
  },
  AskMeasure.count => flow == AskDirection.received ? 'Times received' : 'Times paid',
  AskMeasure.average => flow == AskDirection.received ? 'Average received' : 'Average payment',
  AskMeasure.list => flow == AskDirection.received ? 'Money received' : 'Payments',
};

/// "By payee", "Top 3 payees", "By month".
String groupByLabel(AskGroupBy g, int? limit) => switch (g) {
  AskGroupBy.none => 'Total',
  AskGroupBy.payee => limit == null ? 'By payee' : 'Top $limit payees',
  AskGroupBy.category => limit == null ? 'By category' : 'Top $limit categories',
  AskGroupBy.month => 'By month',
  AskGroupBy.day => 'By day',
};

/// "Over ₹500", "Under ₹2,000", "₹500 – ₹2,000"; null with no bounds.
String? amountLabel(int? min, int? max) => switch ((min, max)) {
  (null, null) => null,
  (final a?, null) => 'Over ${askRupees(a)}',
  (null, final b?) => 'Under ${askRupees(b)}',
  (final a?, final b?) => '${askRupees(a)} – ${askRupees(b)}',
};

/// [minor] as "₹1,23,456" (Indian grouping; paise only when there are any).
String askRupees(int minor) {
  final r = (minor ~/ 100).toString();
  final head = r.length > 3 ? r.substring(0, r.length - 3) : '';
  final tail = r.length > 3 ? r.substring(r.length - 3) : r;
  final groups = <String>[];
  for (var i = head.length; i > 0; i -= 2) {
    groups.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
  }
  final p = minor % 100;
  return '₹${[...groups, tail].join(',')}${p == 0 ? '' : '.${p.toString().padLeft(2, '0')}'}';
}

/// How a typed name matched the known ones.
sealed class NameMatch {
  const NameMatch();
}

/// Exactly one known name.
final class NameFound extends NameMatch {
  const NameFound(this.name);
  final AskName name;
}

/// None, or not clearly one: [candidates] it may mean.
final class NameUnclear extends NameMatch {
  const NameUnclear(this.candidates, {this.ambiguous = false});
  final List<AskName> candidates;
  final bool ambiguous;
}

/// The most names offered back for an unclear one.
const askMaxSuggestions = 4;

/// Matches [text] against [names]: equal (case, spaces and punctuation
/// aside) to a name, key or alias; else the start of, or whole words in,
/// exactly one name; else unclear: several fit (ambiguous), or the closest
/// spelling (at most 1 letter off for short names, 2 for longer).
NameMatch matchName(String text, List<AskName> names) {
  final t = _flat(text);
  if (t.isEmpty) return const NameUnclear([]);
  List<String> forms(AskName n) => [n.name, n.key, ...n.aliases];

  final equal = _distinct([
    for (final n in names)
      if (forms(n).any((f) => _flat(f) == t)) n,
  ]);
  if (equal.length == 1) return NameFound(equal.single);
  if (equal.length > 1) return NameUnclear(equal.take(askMaxSuggestions).toList(), ambiguous: true);

  final words = _words(text);
  final partial = _distinct([
    for (final n in names)
      if (forms(n).any((f) => (t.length >= 3 && _flat(f).startsWith(t)) || _hasRun(_words(f), words))) n,
  ]);
  if (partial.length == 1) return NameFound(partial.single);
  if (partial.length > 1) return NameUnclear(partial.take(askMaxSuggestions).toList(), ambiguous: true);

  final allowed = t.length <= 5 ? 1 : 2;
  var best = allowed + 1;
  var close = <AskName>[];
  for (final n in names) {
    final d = forms(n).map((f) => _distance(_flat(f), t, best)).reduce((a, b) => a < b ? a : b);
    if (d < best) {
      best = d;
      close = [n];
    } else if (d == best && d <= allowed) {
      close.add(n);
    }
  }
  return NameUnclear(_distinct(close).take(askMaxSuggestions).toList());
}

List<AskName> _distinct(List<AskName> names) {
  final seen = <String>{};
  return [
    for (final n in names)
      if (seen.add(n.key)) n,
  ];
}

String _flat(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

List<String> _words(String s) => [for (final m in RegExp(r'[a-z0-9]+').allMatches(s.toLowerCase())) m[0]!];

bool _hasRun(List<String> words, List<String> run) {
  if (run.isEmpty) return false;
  for (var i = 0; i + run.length <= words.length; i++) {
    var ok = true;
    for (var j = 0; j < run.length && ok; j++) {
      ok = words[i + j] == run[j];
    }
    if (ok) return true;
  }
  return false;
}

/// Levenshtein distance, stopping early once every path is over [cap].
int _distance(String a, String b, int cap) {
  if ((a.length - b.length).abs() > cap) return cap + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      if (cur[j] < rowMin) rowMin = cur[j];
    }
    if (rowMin > cap) return cap + 1;
    prev = cur;
  }
  return prev[b.length];
}

/// An answer: insights' result for a resolved query.
final class AskAnswer {
  const AskAnswer(this.query, this.result, {this.transfers = const Aggregate()});
  final AskQuery query;
  final SpendResult result;

  /// Transfers the same filters match, which the answer leaves out (card
  /// bills paid, money moved between own accounts).
  final Aggregate transfers;

  /// The headline is money (else a count).
  bool get isMoney => query.spec.measure != AskMeasure.count;

  /// The headline figure: paise for money, else a count; null for an
  /// average of nothing.
  int? get value => switch (query.spec.measure) {
    AskMeasure.count => result.all.count,
    AskMeasure.average => result.all.averageMinor,
    _ => result.all.totalMinor,
  };

  int get count => result.all.count;
  List<Group> get groups => result.groups;

  /// Newest first.
  List<Payment> get payments => result.payments;
}

/// Answers [query] over [payments] (the payments as the screens list them).
///
/// Transfers asked for ([AskDirection.transfer]) are what the ledger counts
/// as transfers ([MoneyFlow.transfer]: today card bill payments) and the
/// payments in the Transfers category ([askTransfersCategory]), which the
/// other answers count as spent or received as the screens do.
AskAnswer answerAsk(AskQuery query, Iterable<Payment> payments) {
  final list = payments.toList();
  final asked = query.query.flow == MoneyFlow.transfer
      ? [for (final p in list) p.category == askTransfersCategory && p.flow != MoneyFlow.transfer ? _asTransfer(p) : p]
      : list;
  return AskAnswer(
    query,
    evaluate(query.query, asked),
    transfers: query.transfersQuery == null ? const Aggregate() : evaluate(query.transfersQuery!, list).all,
  );
}

/// The category key of the app's Transfers category.
const askTransfersCategory = 'transfers';

Payment _asTransfer(Payment p) => Payment(
  id: p.id,
  at: p.at,
  amountMinor: p.amountMinor,
  flow: MoneyFlow.transfer,
  category: p.category,
  payeeKey: p.payeeKey,
  payee: p.payee,
  account: p.account,
  shares: p.shares,
  paidBy: p.paidBy,
  ownSettled: p.ownSettled,
  mandate: p.mandate,
  timeKnown: p.timeKnown,
  paysCard: p.paysCard,
  note: p.note,
);
