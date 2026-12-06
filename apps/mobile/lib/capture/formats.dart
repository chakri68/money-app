import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import '../app/ask.dart' show AskCase, AskCaseOutcome;
import 'ai_read.dart';
import 'capture_api.dart';
import 'ledger.dart';
import 'ledger_snapshot.dart' show notePostedPayees;
import 'track_from.dart';

/// Messages sharing one format signature.
class FormatCluster {
  final String signature;
  final List<StoredEvent> events;
  FormatCluster(this.signature, this.events);
  StoredEvent get sample => events.first;
}

Future<RuleBook> loadRuleBook(CaptureApi api) async {
  final book = RuleBook();
  for (final json in await api.rules()) {
    try {
      book.add(TemplateRule.fromJson(jsonDecode(json) as Map<String, Object?>));
    } on Object {
      // A corrupt rule must not break parsing; it is simply skipped.
    }
  }
  return book;
}

String observationJson(Observation o, String body) =>
    jsonEncode({...o.toJson(), 'signature': templateSignature(body)});

/// A reading stored before observations had a kind. Its kind is only a guess
/// from the old reason (an old "not completed" hold may have been a completed
/// payment), so the apply job recomputes it from the message.
bool isLegacyReading(String resultJson) {
  try {
    return !(jsonDecode(resultJson) as Map<String, Object?>).containsKey('kind');
  } on Object {
    return true;
  }
}

/// The formats the Activity screen offers to confirm: [unconfirmedFormats]
/// over messages from the track-from date [from] on only. (The apply job
/// still uses every stored message when it drops stale readings.)
List<FormatCluster> formatsToConfirm(List<StoredEvent> events, RuleBook book, {required DateTime from}) =>
    unconfirmedFormats([for (final e in events) if (isTracked(e.message, from)) e], book);

/// Formats with no confirmed rule, largest first. Messages the generic parser
/// already ignores (OTPs, no amount) are left out.
List<FormatCluster> unconfirmedFormats(List<StoredEvent> events, RuleBook book) {
  final groups = <String, List<StoredEvent>>{};
  for (final e in events) {
    final o = Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>);
    if (o.status == ObservationStatus.ignored) continue;
    if (o.parser.startsWith('rule:')) continue;
    // Read by the model and validated: nothing to confirm.
    if (o.parser.startsWith('ai:') && o.status == ObservationStatus.parsed) continue;
    final sig = templateSignature(e.body);
    if (book.covers(sig)) continue;
    (groups[sig] ??= []).add(e);
  }
  return [for (final g in groups.entries) FormatCluster(g.key, g.value)]
    ..sort((a, b) => b.events.length.compareTo(a.events.length));
}

/// Whether a rule built from the model's first reading was confirmed by an
/// independent reading of a second message in the same format.
enum FormatCheck {
  /// The model read a second message exactly as the rule does.
  verified,

  /// The second reading differs: look before confirming.
  disagrees,

  /// Only one distinct message in this format: nothing to compare with.
  single,

  /// Second reading not done yet.
  pending,
}

/// The model's reading of one sample message of a format, validated, with
/// the rule it would become and how that rule reads other messages.
class FormatProposal {
  final ValidatedProposal validated;
  final int ms;
  final String model;
  final int eventId;

  /// The message the model read; spans are offsets into it.
  final String body;

  /// The rule this reading compiles to, or null when it cannot be one.
  final TemplateRule? rule;
  final FormatCheck check;

  /// Up to three other messages of the format, as the rule reads them.
  final List<(StoredEvent, Observation?)> preview;

  /// What is stored in ai_store (updated by the job as checks are added).
  final Map<String, Object?> stored;

  const FormatProposal(
    this.validated,
    this.ms, {
    required this.body,
    this.model = 'llm',
    this.eventId = 0,
    this.rule,
    this.check = FormatCheck.pending,
    this.preview = const [],
    this.stored = const {},
  });

  bool get confirmable => rule != null;
  bool get verified => rule != null && check == FormatCheck.verified;
}

/// Another message of [f] to cross-check the reading of [sampleId], if any.
StoredEvent? secondSample(FormatCluster f, int sampleId) {
  final first = f.events.where((e) => e.id == sampleId).firstOrNull;
  return f.events.where((e) => e.id != sampleId && e.body != first?.body).firstOrNull;
}

/// Builds the full proposal for [f] from its stored model output.
FormatProposal? proposalFrom(FormatCluster f, Map<String, Object?> j) {
  final e = f.events.where((e) => e.id == j['eventId']).firstOrNull;
  if (e == null) return null;
  final model = j['model']! as String;
  final v = validateProposal(
      e.body, FieldProposal.fromJson(parseModelJson(j['raw']! as String) ?? const {}),
      parserId: 'llm:$model');

  TemplateRule? rule;
  if (v.observation.movesMoney && v.spans.containsKey(Field.amount)) {
    try {
      rule = TemplateRule.compile(
          id: formatId(f.signature), body: e.body, spans: v.spans, direction: v.observation.direction!);
    } on RuleCompileError {
      rule = null;
    }
  }

  var check = FormatCheck.pending;
  final second = secondSample(f, e.id);
  final c = j['check'] as Map<String, Object?>?;
  if (second == null) {
    check = FormatCheck.single;
  } else if (c != null && rule != null) {
    final ce = f.events.where((x) => x.id == c['eventId']).firstOrNull;
    if (ce != null) {
      final cv = validateProposal(
          ce.body, FieldProposal.fromJson(parseModelJson(c['raw']! as String) ?? const {}),
          parserId: 'llm:$model');
      check = checkRule(rule, ce.body, cv) == RuleCheck.agrees ? FormatCheck.verified : FormatCheck.disagrees;
    }
  }

  final preview = <(StoredEvent, Observation?)>[
    if (rule != null)
      for (final o in f.events.where((x) => x.id != e.id).take(3)) (o, rule.apply(o.body)),
  ];

  return FormatProposal(v, j['ms']! as int,
      body: e.body,
      model: model,
      eventId: e.id,
      rule: rule,
      check: check,
      preview: preview,
      stored: j);
}

/// Kept for callers that only have raw model output (tests, tools).
FormatProposal readProposal(String body, String raw, int ms, String model) {
  final json = parseModelJson(raw) ?? const <String, Object?>{};
  final v = validateProposal(body, FieldProposal.fromJson(json), parserId: 'llm:$model');
  return FormatProposal(v, ms, body: body, model: model);
}

String proposalKey(String signature) => 'proposal:${formatId(signature)}';

/// Saved proposals for [formats], keyed by signature. A proposal whose sample
/// message is no longer in the format is dropped (it will be read again).
///
/// Readings are found by format id, or else by the message they read, so they
/// survive changes to how formats are grouped.
Future<Map<String, FormatProposal>> loadProposals(CaptureApi api, List<FormatCluster> formats) async {
  final stored = <String, Map<String, Object?>>{};
  for (final e in (await api.aiGet('proposal:')).entries) {
    try {
      stored[e.key] = jsonDecode(e.value) as Map<String, Object?>;
    } on Object {
      continue;
    }
  }
  final byEvent = <int, Map<String, Object?>>{
    for (final j in stored.values)
      if (j['eventId'] is int) j['eventId']! as int: j,
  };
  final out = <String, FormatProposal>{};
  for (final f in formats) {
    final j = stored[proposalKey(f.signature)] ??
        f.events.map((e) => byEvent[e.id]).nonNulls.firstOrNull;
    if (j == null) continue;
    try {
      final p = proposalFrom(f, j);
      if (p != null) out[f.signature] = p;
    } on Object {
      continue;
    }
  }
  return out;
}

/// Saves [p] under its format's current key (it may have been found by message).
Future<void> _resaveProposal(CaptureApi api, FormatCluster f, Map<String, Object?> j) =>
    api.aiPut(proposalKey(f.signature), jsonEncode(j));

/// Stable id for a format signature (FNV-1a 32-bit).
String formatId(String signature) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(signature)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return 'f${h.toRadixString(16).padLeft(8, '0')}';
}

/// Marks a format as not a transaction: all its messages are ignored. Undo
/// like any rule. Messages are re-parsed by the `apply` job.
Future<void> ignoreFormat(CaptureApi api, FormatCluster c) async {
  final rule = TemplateRule.ignore(id: formatId(c.signature), body: c.sample.body);
  await api.saveRule(rule.id, jsonEncode(rule.toJson()));
  await api.aiDelete(proposalKey(c.signature));
}

/// Formats where no message has any money-movement wording: promotions,
/// offers, notices. Offered for bulk ignore (the user still ticks them).
bool hasNoTransactionWording(FormatCluster f) => f.events.every(
    (e) => !debitEvidence.hasMatch(e.body) && !creditEvidence.hasMatch(e.body));

/// Saves the rule for a confirmed format. Messages are re-parsed by the
/// `apply` job (start it afterwards).
Future<void> confirmFormat(CaptureApi api, FormatCluster c, FormatProposal p) async {
  final rule = p.rule;
  if (rule == null) throw const RuleCompileError('reading cannot become a rule');
  await api.saveRule(rule.id, jsonEncode(rule.toJson()));
  await api.aiDelete(proposalKey(c.signature));
}

/// A confirmed rule and the messages it currently parses.
class RuleSummary {
  final String id;
  final RuleKind kind;
  final List<(StoredEvent, Observation)> messages;
  const RuleSummary(this.id, this.kind, this.messages);
}

List<RuleSummary> ruleSummaries(List<(StoredEvent, Observation)> items, RuleBook book) {
  final by = <String, List<(StoredEvent, Observation)>>{
    for (final r in book.rules) r.id: [],
  };
  final kinds = {for (final r in book.rules) r.id: r.kind};
  for (final it in items) {
    final id = ruleIdOf(it.$2);
    if (id != null) by[id]?.add(it);
  }
  return [for (final e in by.entries) RuleSummary(e.key, kinds[e.key]!, e.value)]
    ..sort((a, b) => b.messages.length.compareTo(a.messages.length));
}

/// Builds a transaction rule from the user's own field choices.
TemplateRule ruleFromChoices({
  required FormatCluster format,
  required String body,
  required Direction direction,
  required FieldChoice amount,
  FieldChoice? account,
  FieldChoice? reference,
  FieldChoice? payee,
}) =>
    TemplateRule.compile(
      id: formatId(format.signature),
      body: body,
      spans: {
        Field.amount: amount.span,
        if (account != null) Field.account: account.span,
        if (reference != null) Field.reference: reference.span,
        if (payee != null) Field.counterparty: payee.span,
      },
      direction: direction,
    );

Future<void> saveRule(CaptureApi api, FormatCluster c, TemplateRule rule) async {
  await api.saveRule(rule.id, jsonEncode(rule.toJson()));
  await api.aiDelete(proposalKey(c.signature));
}

// --- Jobs (run in AiJobWorker's headless engine) ---------------------------

Future<String?> activeModelName(CaptureApi api) async =>
    (await api.llmModels()).where((m) => m.active).firstOrNull?.name;

bool _formatDone(FormatCluster f, FormatProposal? p) =>
    p != null && (p.rule == null || p.check != FormatCheck.pending);

/// For every unconfirmed format: has the model read one sample, then, when the
/// reading can become a rule, a second message to verify it. Each reading is
/// saved as soon as it is ready, so a restarted job continues where it was.
Future<void> runFormatsJob(CaptureApi api) async {
  final model = await activeModelName(api);
  if (model == null) return;
  final formats = unconfirmedFormats(await api.events(), await loadRuleBook(api));
  final have = await loadProposals(api, formats);
  final todo = formats.where((f) => !_formatDone(f, have[f.signature])).toList();
  var done = formats.length - todo.length;

  Future<Map<String, Object?>> read(StoredEvent e) async {
    final r = await api.llmPropose(smsExtractSystemPrompt, modelInput(e.message));
    return {'eventId': e.id, 'raw': r.raw, 'ms': r.ms};
  }

  for (final f in todo) {
    if (await api.jobCancelled()) return;
    // Overall progress, so a resumed job doesn't look like it started over.
    await api.jobProgress(done, formats.length);
    // Confirmed meanwhile (the apply lane runs alongside)? Skip it.
    if ((await loadRuleBook(api)).covers(f.signature)) {
      done++;
      continue;
    }
    var j = have[f.signature]?.stored;
    if (j == null) {
      j = {...await read(f.sample), 'model': model};
      await api.aiPut(proposalKey(f.signature), jsonEncode(j));
    } else {
      await _resaveProposal(api, f, j);
    }
    final p = proposalFrom(f, j);
    final second = p == null ? null : secondSample(f, p.eventId);
    if (p != null && p.rule != null && second != null && j['check'] == null) {
      if (await api.jobCancelled()) return;
      j = {...j, 'check': await read(second)};
      await api.aiPut(proposalKey(f.signature), jsonEncode(j));
    }
    done++;
  }
  await api.jobProgress(formats.length, formats.length);
}

/// Brings stored messages in line with the saved rules: applies new rules and
/// undoes removed ones. With [verifiedOnly], first saves a rule for every
/// verified format. Then reconciles the ledger with every stored reading
/// ([reconcileAll]; [ledger] if given, else one opened for this run), which
/// also records what a failed or missing ledger write left out. Idempotent;
/// an interrupted run is finished by the next. Rewrites and reconcile-all
/// may rename payees, so payee memory's upkeep (`notePostedPayees`) runs
/// first. Returns
/// whether it recorded anything (the caller chains the insights job).
Future<bool> runApplyJob(CaptureApi api, {bool verifiedOnly = false, LedgerStore? ledger}) =>
    withLedger(api, ledger, (ledger) => _apply(api, verifiedOnly, ledger));

Future<bool> _apply(CaptureApi api, bool verifiedOnly, LedgerStore? ledger) async {
  if (verifiedOnly) {
    final formats = unconfirmedFormats(await api.events(), await loadRuleBook(api));
    final proposals = await loadProposals(api, formats);
    for (final f in formats) {
      final p = proposals[f.signature];
      if (p != null && p.verified) await confirmFormat(api, f, p);
    }
  }
  var book = await loadRuleBook(api);
  var events = await api.events();

  // Re-key rules built with an older signature version, using a message they
  // parsed (or match).
  if (book.legacyRules.isNotEmpty) {
    for (final r in book.legacyRules) {
      final e = events.where((e) => r.apply(e.body) != null).firstOrNull;
      if (e != null) await api.saveRule(r.id, jsonEncode(r.withSignatureOf(e.body).toJson()));
    }
    book = await loadRuleBook(api);
  }

  // Drop readings of formats that no longer need one.
  final open = {
    for (final f in unconfirmedFormats(events, book))
      for (final e in f.events) e.id,
  };
  for (final e in (await api.aiGet('proposal:')).entries) {
    try {
      final id = (jsonDecode(e.value) as Map<String, Object?>)['eventId'];
      if (!open.contains(id)) await api.aiDelete(e.key);
    } on Object {
      await api.aiDelete(e.key);
    }
  }
  events = await api.events();

  // Every stored reading is recomputed from the model's reading (if any),
  // the current rules and the current parser code; only changes are written.
  // All rows are kept current, but only those from the track-from date on
  // are recorded in the ledger.
  final from = await loadTrackFrom(api);
  final reads = await loadReads(api);
  final changes = <(StoredEvent, Observation)>[];
  for (final e in events) {
    final Observation next;
    try {
      next = readingFor(e.body, book, reads[e.id], sentAt: e.message.sentAt).withMessage(e.message);
    } on Object catch (err) {
      // One message the code cannot read keeps its stored reading; the rest
      // go on. Never the message: only the kind of error.
      debugPrint('MoneyLlm apply skipped a message: ${err.runtimeType}');
      continue;
    }
    // Legacy readings (no kind) are always rewritten.
    if (isLegacyReading(e.resultJson) || observationJson(next, e.body) != e.resultJson) {
      changes.add((e, next));
    }
  }
  // Before any rewrite and before reconcile-all (which records stored
  // re-readings the ledger missed): only writes what is missing.
  if (ledger != null) await notePostedPayees(ledger, trackFrom: from);
  // Progress covers both passes: rewritten readings, then the ledger.
  final total = changes.length + (ledger == null ? 0 : events.where((e) => isTracked(e.message, from)).length);
  var recorded = 0;
  for (var i = 0; i < changes.length; i++) {
    if (i % 25 == 0) {
      if (await api.jobCancelled()) return recorded > 0;
      await api.jobProgress(i, total);
    }
    final (e, o) = changes[i];
    await api.complete(e.id, status: 'processed', resultJson: observationJson(o, e.body));
    // The new reading is the current one: record it now, whatever its reader
    // (reconcile-all only backfills and never downgrades).
    if (isTracked(e.message, from)) {
      await recordInLedger(ledger, e.message, o);
      recorded++;
    }
  }
  if (ledger != null) {
    recorded += await reconcileAll(ledger, await api.events(), from: from, fresh: api.events, onItem: (i, n) async {
      if (i % 25 != 0) return false;
      if (await api.jobCancelled()) return true;
      await api.jobProgress(changes.length + i, total);
      return false;
    });
  }
  await api.jobProgress(total, total);
  return ledger != null && recorded > 0;
}

Future<void> runSelfTestJob(CaptureApi api) async {
  final model = await activeModelName(api);
  if (model == null) return;
  final r = await runSelfTest(
    api,
    progress: (d, n) => api.jobProgress(d, n),
    cancelled: api.jobCancelled,
    // With the owner's notes on (F3), the cases are read through the notes
    // pass too, and scored again.
    notes: (await loadNotes(api)).notes,
  );
  if (r == null) return;
  await api.aiPut('selftest:$model',
      jsonEncode({'summary': r.summary, 'details': r.details, 'at': DateTime.now().millisecondsSinceEpoch}));
}

/// Saved self-test summaries by model name.
Future<Map<String, String>> loadSelfTests(CaptureApi api) async {
  final out = <String, String>{};
  for (final e in (await api.aiGet('selftest:')).entries) {
    try {
      out[e.key.substring('selftest:'.length)] =
          (jsonDecode(e.value) as Map<String, Object?>)['summary']! as String;
    } on Object {
      continue;
    }
  }
  return out;
}

// --- Self-test -----------------------------------------------------------

class SelfTestReport {
  final Map<EvalOutcome, int> counts;
  final int medianMs;
  final int total;

  /// Cases with a field (account, reference, payee, name, category) read wrong.
  final int fieldMisses;

  /// Answers that parsed only with the tolerant parser (comments, stray
  /// commas): counted apart, so "0 bad JSON" still means clean JSON.
  final int tolerated;

  /// Per case: "id outcome [missed fields]" (synthetic cases only).
  final List<String> details;

  /// Ask's cases (T18): questions turned into the expected query, of all.
  final int askRight;
  final int askTotal;

  /// Ask's median time per question (the model's read only), in ms.
  final int askMedianMs;

  /// With the owner's notes (F3): the cases read through the notes pass
  /// too, by outcome (null: no notes, not run). The money fields cannot
  /// change (the pass gives names and categories only), so a drop here is
  /// a name or category the notes made wrong, or a pass that broke.
  final Map<EvalOutcome, int>? notesCounts;

  /// With the notes: cases with a field read wrong, and notes answers that
  /// gave nothing usable (the reading without notes stood).
  final int notesFieldMisses;
  final int notesUnusable;
  const SelfTestReport(this.counts, this.medianMs, this.total,
      {this.fieldMisses = 0,
      this.tolerated = 0,
      this.details = const [],
      this.askRight = 0,
      this.askTotal = 0,
      this.askMedianMs = 0,
      this.notesCounts,
      this.notesFieldMisses = 0,
      this.notesUnusable = 0});

  String get summary {
    final c = counts;
    final right = c[EvalOutcome.correct]! + c[EvalOutcome.correctlyHeld]!;
    return '$right/$total right (${c[EvalOutcome.correctlyHeld]} correctly held back) · '
        '${c[EvalOutcome.review]} to review · ${c[EvalOutcome.unsafe]} unsafe · '
        '${c[EvalOutcome.invalidJson]} bad JSON${tolerated > 0 ? ' ($tolerated more with slips)' : ''} · '
        '$fieldMisses with a wrong detail · '
        '~${(medianMs / 1000).toStringAsFixed(1)} s each'
        '${askTotal > 0 ? ' · Ask $askRight/$askTotal right, ~${(askMedianMs / 1000).toStringAsFixed(1)} s each' : ''}'
        '${notesSummary == null ? '' : ' · $notesSummary'}';
  }

  /// "With your notes: 23/23 right · 1 with a wrong detail", or null when
  /// the notes were not tried.
  String? get notesSummary {
    final n = notesCounts;
    if (n == null) return null;
    final right = n[EvalOutcome.correct]! + n[EvalOutcome.correctlyHeld]!;
    return 'With your notes: $right/$total right · $notesFieldMisses with a wrong detail'
        '${notesUnusable > 0 ? ' · $notesUnusable notes answers unusable' : ''}';
  }
}

/// Null when cancelled part-way.
Future<SelfTestReport?> runSelfTest(
  CaptureApi api, {
  void Function(int done, int total)? progress,
  Future<bool> Function()? cancelled,
  List<String> notes = const [],
}) async {
  final lines = (await rootBundle.loadString('assets/llm_selftest.jsonl'))
      .split('\n')
      .where((l) => l.trim().isNotEmpty);
  final cases = [for (final l in lines) EvalCase.fromJson(jsonDecode(l) as Map<String, Object?>)];
  final askLines = (await rootBundle.loadString('assets/ask_selftest.jsonl'))
      .split('\n')
      .where((l) => l.trim().isNotEmpty);
  final asks = [for (final l in askLines) ?AskCase.fromJson(jsonDecode(l))];
  final counts = {for (final o in EvalOutcome.values) o: 0};
  // The cases read through the notes pass too, with the owner's notes (F3).
  final withNotes = notes.isNotEmpty;
  final steps = cases.length * (withNotes ? 2 : 1) + asks.length;
  final raws = <String>[];
  final ms = <int>[];
  final details = <String>[];
  var misses = 0;
  var tolerated = 0;
  for (var i = 0; i < cases.length; i++) {
    if (cancelled != null && await cancelled()) return null;
    progress?.call(i, steps);
    final r = await api.llmPropose(smsExtractSystemPrompt, modelInput(cases[i].message));
    raws.add(r.raw);
    ms.add(r.ms);
    final s = scoreOutput(cases[i], r.raw);
    counts[s.outcome] = counts[s.outcome]! + 1;
    if (s.fieldMisses.isNotEmpty) misses++;
    if (s.tolerated) tolerated++;
    final d = '${cases[i].id} ${s.outcome.name}'
        '${s.fieldMisses.isEmpty ? '' : ' wrong:${s.fieldMisses.join(',')}'}'
        '${s.outcome == EvalOutcome.review ? ' (${s.validated?.observation.reason})' : ''}'
        '${s.tolerated ? ' (slips)' : ''}';
    details.add(d);
    // Self-test messages are synthetic, so the model's answer may be logged.
    debugPrint('MoneyLlm selftest $d raw=${r.raw.replaceAll('\n', ' ')}');
  }
  ms.sort();
  // With the owner's notes: each case's reading through the notes pass,
  // scored again. The notes and the pass's answers are the owner's: never
  // logged (only the synthetic case's id and outcome).
  Map<EvalOutcome, int>? notesCounts;
  var notesMisses = 0;
  var notesUnusable = 0;
  if (withNotes) {
    notesCounts = {for (final o in EvalOutcome.values) o: 0};
    for (var i = 0; i < cases.length; i++) {
      if (cancelled != null && await cancelled()) return null;
      progress?.call(cases.length + i, steps);
      var raw = raws[i];
      if (wantsOwnerNotes(raw)) {
        final r = await api.llmPropose(ownerNotesSystemPrompt, ownerNotesInput(notes, cases[i].message, raw));
        if (parseModelJson(r.raw) == null) notesUnusable++;
        raw = withOwnerNotes(raw, r.raw);
      }
      final s = scoreOutput(cases[i], raw);
      notesCounts[s.outcome] = notesCounts[s.outcome]! + 1;
      if (s.fieldMisses.isNotEmpty) notesMisses++;
      details.add('${cases[i].id} notes:${s.outcome.name}'
          '${s.fieldMisses.isEmpty ? '' : ' wrong:${s.fieldMisses.join(',')}'}');
    }
  }
  // Ask's cases (T18): each question to the Ask prompt, scored on the query.
  var askRight = 0;
  final askMs = <int>[];
  for (var i = 0; i < asks.length; i++) {
    if (cancelled != null && await cancelled()) return null;
    progress?.call(steps - asks.length + i, steps);
    final r = await api.llmPropose(askSystemPrompt, asks[i].message);
    askMs.add(r.ms);
    final outcome = asks[i].score(r.raw);
    if (outcome == AskCaseOutcome.right) askRight++;
    final d = '${asks[i].id} ${outcome.name} ${r.ms} ms';
    details.add(d);
    // Synthetic questions, so the model's answer may be logged.
    debugPrint('MoneyLlm selftest $d raw=${r.raw.replaceAll('\n', ' ')}');
  }
  askMs.sort();
  return SelfTestReport(counts, ms[ms.length ~/ 2], cases.length,
      fieldMisses: misses,
      tolerated: tolerated,
      details: details,
      askRight: askRight,
      askTotal: asks.length,
      askMedianMs: askMs.isEmpty ? 0 : askMs[askMs.length ~/ 2],
      notesCounts: notesCounts,
      notesFieldMisses: notesMisses,
      notesUnusable: notesUnusable);
}
