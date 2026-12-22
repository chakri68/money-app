/// Ask (T18): plain-language questions answered from the ledger. The local
/// model only picks the query (`QuerySpec`, insights); code checks it,
/// resolves its names against the ledger and insights computes every
/// figure. The model reads the question in a job (Kotlin's model lane, kind
/// `question`, ADR-002): the sheet only saves the question, starts the job
/// and shows the saved run. Without a model (the core build, none
/// installed), with the model busy, or with an answer it cannot use, a small
/// rule reader answers instead (`askByRules`), and the answer says so.
///
/// Pure Dart over the app's types (the preview uses it too); the device's
/// model and job are behind [AskModel].
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint, immutable;
import 'package:money_ingestion/money_ingestion.dart'
    show askMessage, askQuestionMaxChars, askSystemPrompt, parseModelJson;

import 'insights.dart';
import 'kv.dart';
import 'snapshot.dart';

/// Other words for the app's categories (the rule reader's and the
/// resolver's; the model gets the keys).
final categoryWords = <Category, List<String>>{
  Category.food: ['restaurant', 'restaurants', 'eating out', 'dining', 'meals', 'food delivery'],
  Category.groceries: ['grocery', 'vegetables'],
  Category.transport: ['cab', 'cabs', 'taxi', 'ride', 'rides', 'auto', 'travel', 'fuel', 'petrol', 'metro'],
  Category.shopping: ['clothes'],
  Category.bills: ['bill', 'utilities', 'electricity', 'rent', 'recharge', 'insurance'],
  Category.subscriptions: ['subscription', 'streaming'],
  Category.investments: ['investment', 'sip', 'sips', 'mutual funds', 'stocks'],
  Category.transfers: ['transfer'],
  Category.gifts: ['gift', 'present', 'presents'],
  Category.income: ['salary'],
};

/// The app's categories as Ask names them (key, label, other words).
List<AskName> get askCategories => List<AskName>.unmodifiable([
  for (final c in Category.values) AskName(c.name, c.label, aliases: categoryWords[c] ?? const []),
]);

/// What a question's names may resolve to, from the payments the screens
/// list: payees most frequent first (their newest name, the raw
/// counterparty and a name the owner gave as aliases), the app's
/// categories, the people payments are split with, accounts and groups,
/// and the owner's notes on payments (each once, newest first).
AskVocabulary askVocabularyOf(MoneySnapshot data) {
  final payees = <String, ({String name, Set<String> aliases, int count})>{};
  for (final t in data.txns) {
    final ref = t.payeeRef;
    if (ref == null) continue;
    final p = payees[ref.key];
    final choice = data.payeeChoices[ref]?.displayName;
    payees[ref.key] = (
      // Newest first: the first name seen is the newest.
      name: p?.name ?? t.title,
      aliases: {...?p?.aliases, ?ref.raw, ?choice},
      count: (p?.count ?? 0) + 1,
    );
  }
  final ranked = payees.entries.toList()
    ..sort((a, b) {
      final c = b.value.count.compareTo(a.value.count);
      return c != 0 ? c : a.value.name.compareTo(b.value.name);
    });
  final people = <String, String>{};
  for (final name in data.knownPeople) {
    people.putIfAbsent(personKey(name), () => name);
  }
  for (final t in data.txns) {
    for (final s in t.split?.shares ?? const <SplitShare>[]) {
      people.putIfAbsent(personKey(s.name), () => s.name);
    }
  }
  final notes = <String>{};
  for (final t in [...data.txns]..sort((a, b) => b.at.compareTo(a.at))) {
    if (t.note?.trim() case final n? when n.isNotEmpty) notes.add(n);
  }
  return AskVocabulary(
    notes: notes.toList(),
    payees: [for (final e in ranked) AskName(e.key, e.value.name, aliases: e.value.aliases.toList())],
    categories: askCategories,
    people: [for (final e in people.entries) AskName(e.key, e.value)],
    accounts: [
      for (final a in {for (final t in data.txns) ?t.account}) AskName(a, a),
    ],
    groups: [
      for (final g in data.groups)
        AskGroupName(g.name, {
          for (final e in g.entries)
            if (!e.id.startsWith('entry:')) e.id,
        }),
    ],
  );
}

/// The model's message for [question] over [vocab] on [today].
String askModelMessage(String question, AskVocabulary vocab, {required DateTime today}) => askMessage(
  question,
  today: today,
  categories: [for (final c in vocab.categories) c.key],
  payees: [for (final p in vocab.payees) p.name],
  notes: vocab.notes,
);

/// The model's answer as a spec, or null when it is not one (no JSON, a
/// value this version does not allow, a field it does not know such as a
/// misnamed `payee`, or no field at all): the rule reader answers instead,
/// so a slip never widens the answer. Tolerant of the small JSON slips the
/// SMS reader tolerates.
QuerySpec? readModelSpec(String raw) => QuerySpec.read(parseModelJson(raw), strict: true).spec;

/// The longest question the field takes: what the model reads of it.
const askFieldMaxChars = askQuestionMaxChars;

final _transferWords = RegExp(r'\b(card\s*bills?|credit\s*card\s*(bills?|payments?)|transfers?|transferred)\b');

/// [question] asks about card bills paid or transfers, which are never
/// spent or received: the answer says so and offers the transfers.
bool asksAboutTransfers(String question) => _transferWords.hasMatch(question.toLowerCase());

/// The transfers over [period], newest first.
QuerySpec transfersSpec(PeriodSpec period) =>
    QuerySpec(measure: AskMeasure.list, direction: AskDirection.transfer, period: period);

/// Where an answer's query came from.
enum AskReader {
  /// The local model.
  model,

  /// The rule reader.
  rules,

  /// The owner changed it with the chips.
  edited,
}

/// Why the rule reader answered.
enum AskNote {
  none,

  /// No local model here (none installed, or the core build).
  noModel,

  /// The model was reading messages.
  modelBusy,

  /// The model's answer was not a query the app can use.
  modelUnusable,

  /// The model did not read it (stopped, or the owner chose the rules).
  modelStopped,
}

enum AskStatus {
  /// The model is reading the question (its job runs).
  waiting,

  /// [AskRun.spec] holds the query.
  answered,

  /// Nothing in the question was understood.
  unreadable,

  /// The model was busy and the rules understood nothing: ask again later.
  busy,

  /// The model's job ended without reading it (stopped from its
  /// notification, or its engine failed): not started again by itself.
  stopped,
}

/// One question and what was made of it: saved (`ask:run`), so the sheet
/// shows the last answer when it opens again. Holds no figure: the answer
/// is computed from the current payments each time it is shown.
@immutable
final class AskRun {
  const AskRun({
    required this.id,
    required this.question,
    required this.askedAt,
    required this.status,
    this.spec,
    this.reader,
    this.note = AskNote.none,
  });

  /// A question for the model's job; [after]: the id of the run saved
  /// before it, so ids grow even when the clock does not.
  factory AskRun.waiting(String question, DateTime now, {int after = 0}) => AskRun(
    id: now.microsecondsSinceEpoch > after ? now.microsecondsSinceEpoch : after + 1,
    question: question,
    askedAt: now,
    status: AskStatus.waiting,
  );

  /// Unique per question (when it was asked, in microseconds; above the
  /// one before).
  final int id;
  final String question;
  final DateTime askedAt;
  final AskStatus status;
  final QuerySpec? spec;
  final AskReader? reader;
  final AskNote note;

  AskRun _with({required AskStatus status, QuerySpec? spec, AskReader? reader, AskNote note = AskNote.none}) =>
      AskRun(id: id, question: question, askedAt: askedAt, status: status, spec: spec, reader: reader, note: note);

  /// Answered with [spec] read by [reader].
  AskRun answered(QuerySpec spec, AskReader reader, {AskNote note = AskNote.none}) =>
      _with(status: AskStatus.answered, spec: spec, reader: reader, note: note);

  /// Read by the rules over [vocab], because of [note]. With the model busy
  /// and nothing understood: [AskStatus.busy].
  AskRun byRules(AskVocabulary vocab, AskNote note) {
    final spec = askByRules(question, vocab);
    if (spec != null) return answered(spec, AskReader.rules, note: note);
    return _with(status: note == AskNote.modelBusy ? AskStatus.busy : AskStatus.unreadable, note: note);
  }

  /// The model's job ended without reading it.
  AskRun stopped() => _with(status: AskStatus.stopped, note: AskNote.modelStopped);

  /// The owner changed the query: answered with [spec], no model involved.
  /// Normalised as it is saved (a direction its measure does not take is
  /// dropped), so the run held in memory equals the saved one.
  AskRun edited(QuerySpec spec) =>
      _with(status: AskStatus.answered, spec: QuerySpec.read(spec.toJson()).spec ?? spec, reader: AskReader.edited);

  Map<String, Object?> toJson() => {
    'id': id,
    'q': question,
    'at': askedAt.millisecondsSinceEpoch,
    'status': status.name,
    if (spec case final s?) 'spec': s.toJson(),
    if (reader case final r?) 'reader': r.name,
    if (note != AskNote.none) 'note': note.name,
  };

  /// Null for anything that is not a run this version wrote.
  static AskRun? fromJson(Object? json) {
    if (json case {'id': final int id, 'q': final String question, 'at': final int at, 'status': final String status}) {
      final s = AskStatus.values.asNameMap()[status];
      if (s == null) return null;
      final spec = json['spec'] == null ? null : QuerySpec.read(json['spec']).spec;
      if (s == AskStatus.answered && spec == null) return null;
      return AskRun(
        id: id,
        question: question,
        askedAt: DateTime.fromMillisecondsSinceEpoch(at),
        status: s,
        spec: spec,
        reader: AskReader.values.asNameMap()[json['reader']],
        note: AskNote.values.asNameMap()[json['note']] ?? AskNote.none,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is AskRun && jsonEncode(other.toJson()) == jsonEncode(toJson());
  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// The saved question and the recent ones, in the shared encrypted store
/// (the UI and the model's job). Device-only in a backup (`BackupScope`):
/// questions may be sensitive and describe one phone's use.
class AskLog {
  AskLog(this.store);
  final KeyValueStore store;

  /// The last question and what was made of it.
  static const runKey = 'ask:run';

  /// The recent questions, newest first.
  static const recentKey = 'ask:recent';

  /// How many recent questions are kept.
  static const keep = 20;

  Future<String?> _raw(String key) async => (await store.read(key))[key];

  Future<AskRun?> current() async {
    final raw = await _raw(runKey);
    if (raw == null) return null;
    try {
      return AskRun.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  Future<void> save(AskRun run) => store.write(runKey, jsonEncode(run.toJson()));

  /// Saves [next] only while [run] is still the saved run, as it was (a
  /// question asked meanwhile, or the owner choosing the rules, wins). False
  /// when it was not.
  Future<bool> replace(AskRun run, AskRun next) async {
    final raw = await _raw(runKey);
    if (raw == null) return false;
    try {
      if (AskRun.fromJson(jsonDecode(raw)) != run) return false;
    } on FormatException {
      return false;
    }
    return store.update(runKey, raw, jsonEncode(next.toJson()));
  }

  Future<List<String>> recent() async {
    final raw = await _raw(recentKey);
    if (raw == null) return const [];
    try {
      return [
        for (final q in jsonDecode(raw) as List)
          if (q is String) q,
      ];
    } on Object {
      return const [];
    }
  }

  /// [question] first in the recent ones (once, whatever its case).
  Future<void> remember(String question) async {
    final list = [
      question,
      for (final q in await recent())
        if (q.toLowerCase() != question.toLowerCase()) q,
    ].take(keep).toList();
    await store.write(recentKey, jsonEncode(list));
  }

  Future<void> forgetRecent() => store.delete(recentKey);
}

/// The local model, as Ask uses it (device: the model lane's `question`
/// job; preview and tests: fakes).
abstract interface class AskModel {
  /// A model is installed and can be used here.
  Future<bool> available();

  /// Starts reading the saved waiting question in the background; false
  /// when the model is busy (reading messages).
  Future<bool> start();

  /// The question job is running now.
  Future<bool> running();

  /// Stops the question job (the owner chose the rules).
  Future<void> cancel();
}

/// The model's job body (pure; the device runs it in the model lane): the
/// [run]'s question to the model through [propose], its answer read
/// strictly; unusable (or the model failing) → the rule reader, saying so.
Future<AskRun> answerQuestion(
  AskRun run,
  AskVocabulary vocab, {
  required DateTime now,
  required Future<String> Function(String system, String message) propose,
}) async {
  String? raw;
  try {
    raw = await propose(askSystemPrompt, askModelMessage(run.question, vocab, today: now));
  } on Object catch (e) {
    // The type only: never the question or the answer.
    debugPrint('Ask: model failed: ${e.runtimeType}');
  }
  final spec = raw == null ? null : readModelSpec(raw);
  return spec != null ? run.answered(spec, AskReader.model) : run.byRules(vocab, AskNote.modelUnusable);
}

/// Asking, for the sheet: saves each question and what was made of it, and
/// starts the model's job when there is a model. Notifies when the saved
/// run may have changed ([changed]: the job ended).
class AskService extends ChangeNotifier {
  AskService({required KeyValueStore store, this.model, DateTime Function()? clock})
    : log = AskLog(store),
      clock = clock ?? DateTime.now;

  final AskLog log;

  /// Null: no model in this build (the rules answer).
  final AskModel? model;
  final DateTime Function() clock;

  Future<AskRun?> last() => log.current();
  Future<List<String>> recent() => log.recent();

  /// Asks [question] over [vocab]: the model's job when it can run, else the
  /// rules at once (the returned run says why).
  Future<AskRun> ask(String question, AskVocabulary vocab) async {
    final q = question.trim().replaceAll(RegExp(r'\s+'), ' ');
    final now = clock();
    final before = await log.current();
    await log.remember(q);
    final waiting = AskRun.waiting(q, now, after: before?.id ?? 0);
    final m = model;
    if (m == null || !await _available(m)) return _save(waiting.byRules(vocab, AskNote.noModel));
    await log.save(waiting);
    return switch (await _start(m)) {
      true => waiting,
      false => _save(waiting.byRules(vocab, AskNote.modelBusy)),
      null => _save(waiting.byRules(vocab, AskNote.noModel)),
    };
  }

  /// The owner changed [run]'s query with the chips: answered again from
  /// [spec] (insights only, no model).
  Future<AskRun> edit(AskRun run, QuerySpec spec) => _save(run.edited(spec));

  /// A suggestion the app wrote itself, with its query: answered at once,
  /// no model involved.
  Future<AskRun> askSuggested(AskSuggestion suggestion) async {
    final before = await log.current();
    final run = AskRun.waiting(suggestion.question, clock(), after: before?.id ?? 0);
    return _save(run.answered(suggestion.spec, AskReader.rules));
  }

  /// A question still waiting when the sheet opens (its job was cut and
  /// not run again yet): starts the job again, or answers with the rules
  /// when the model is busy or cannot start. The saved run (null: none).
  Future<AskRun?> resume(AskVocabulary vocab) async {
    final run = await log.current();
    final m = model;
    if (run == null || run.status != AskStatus.waiting) return run;
    if (m == null || !await _available(m)) return _settle(run, run.byRules(vocab, AskNote.noModel));
    try {
      if (await m.running()) return run;
    } on Object catch (e) {
      debugPrint('Ask: job state not read: ${e.runtimeType}');
    }
    return switch (await _start(m)) {
      true => run,
      false => _settle(run, run.byRules(vocab, AskNote.modelBusy)),
      null => _settle(run, run.byRules(vocab, AskNote.noModel)),
    };
  }

  /// The owner tapped "Use simple rules" while the model read [run] (or
  /// after it stopped): the rules answer, and the job is stopped.
  Future<AskRun> useRules(AskRun run, AskVocabulary vocab) async {
    final next = await _settle(run, run.byRules(vocab, AskNote.modelStopped));
    if (run.status == AskStatus.waiting && model != null) {
      try {
        await model!.cancel();
      } on Object catch (e) {
        debugPrint('Ask: model job not stopped: ${e.runtimeType}');
      }
    }
    return next;
  }

  /// The question job ended: a question still waiting (the job was stopped
  /// from its notification, or its engine failed) is marked stopped, so the
  /// sheet leaves waiting and does not start the job again by itself.
  Future<void> jobEnded() async {
    try {
      final run = await log.current();
      if (run != null && run.status == AskStatus.waiting && !await (model?.running() ?? Future.value(false))) {
        await log.replace(run, run.stopped());
      }
    } on Object catch (e) {
      debugPrint('Ask: question job end not saved: ${e.runtimeType}');
    }
    notifyListeners();
  }

  /// [next] when [run] is still the saved run, else what is saved.
  Future<AskRun> _settle(AskRun run, AskRun next) async {
    final saved = await log.replace(run, next);
    notifyListeners();
    return saved ? next : (await log.current() ?? next);
  }

  /// Starts the model's job: false when busy, null when it cannot start
  /// here (no job system).
  Future<bool?> _start(AskModel m) async {
    try {
      return await m.start();
    } on Object catch (e) {
      debugPrint('Ask: model job not started: ${e.runtimeType}');
      return null;
    }
  }

  Future<bool> _available(AskModel m) async {
    try {
      return await m.available();
    } on Object catch (e) {
      debugPrint('Ask: model state not read: ${e.runtimeType}');
      return false;
    }
  }

  Future<AskRun> _save(AskRun run) async {
    await log.save(run);
    notifyListeners();
    return run;
  }

  /// The saved run may have changed (the question job ended).
  void changed() => notifyListeners();
}

/// A question the app suggests, with its query: written by code, so it is
/// answered at once without the model.
@immutable
final class AskSuggestion {
  const AskSuggestion(this.question, this.spec);
  final String question;
  final QuerySpec spec;
}

/// A few questions from the owner's own payments: the top payee this
/// month, the top category, last month, the top payees.
List<AskSuggestion> askSuggestions(MoneySnapshot data) {
  final payments = paymentsOf(data.txns);
  final month = Period.month(data.asOf);
  final byPayee = evaluate(SpendQuery(period: month, groupBy: GroupBy.payee, top: 1), payments).groups;
  final byCategory = data.monthByCategory.groups.where((g) => g.key != Category.other.name);
  return [
    if (byPayee.firstOrNull?.name case final name?) AskSuggestion('$name this month', QuerySpec(payees: [name])),
    if (byCategory.firstOrNull case final g?)
      AskSuggestion('${categoryOfKey(g.key).label} this month', QuerySpec(categories: [g.key])),
    const AskSuggestion('Spent last month', QuerySpec(period: NamedSpec(NamedPeriod.lastMonth))),
    const AskSuggestion(
      'Top 5 payees this year',
      QuerySpec(period: NamedSpec(NamedPeriod.thisYear), groupBy: AskGroupBy.payee, limit: 5),
    ),
  ];
}

/// Synthetic payees the on-phone Ask self-test asks over.
const askSelfTestPayees = ['Acme Foods', 'Ravi Kumar', 'Uber India', 'Bright Grocers', 'Metro Rail', 'Cafe Del'];

/// How the model did on one self-test case.
enum AskCaseOutcome {
  /// The same query as expected (after resolving the names).
  right,

  /// A usable query, but not the expected one.
  wrong,

  /// Not a query the app can use.
  unusable,
}

/// One synthetic Ask self-test case (`assets/ask_selftest.jsonl`): a
/// question asked on [today] over [askSelfTestPayees], and the query
/// expected.
final class AskCase {
  const AskCase(this.id, this.question, this.today, this.expected);
  final String id;
  final String question;
  final DateTime today;
  final QuerySpec expected;

  static AskCase? fromJson(Object? json) {
    if (json case {'id': final String id, 'question': final String q, 'today': final String today, 'expect': final e}) {
      final at = DateTime.tryParse(today);
      final spec = QuerySpec.read(e).spec;
      if (at == null || spec == null) return null;
      return AskCase(id, q, at, spec);
    }
    return null;
  }

  static final vocab = AskVocabulary(
    payees: [for (final p in askSelfTestPayees) AskName(p.toLowerCase(), p)],
    categories: askCategories,
  );

  /// The model's message for this case.
  String get message => askModelMessage(question, vocab, today: today);

  /// [raw] (the model's answer) against [expected], both resolved: right
  /// when they run the same query (the same measure, filters, period and
  /// limit), however the JSON says it (`{"month":10}` or with its year, an
  /// explicit default direction).
  AskCaseOutcome score(String raw) {
    final got = readModelSpec(raw);
    if (got == null) return AskCaseOutcome.unusable;
    final a = resolveAsk(got, vocab, now: today);
    final b = resolveAsk(expected, vocab, now: today);
    if (a is! AskQuery || b is! AskQuery) return AskCaseOutcome.wrong;
    final same = a.spec.measure == b.spec.measure && a.query == b.query && a.spec.limit == b.spec.limit;
    return same ? AskCaseOutcome.right : AskCaseOutcome.wrong;
  }
}
