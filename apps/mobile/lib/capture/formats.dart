import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'capture_api.dart';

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

String observationJson(SmsObservation o, String body) =>
    jsonEncode({...o.toJson(), 'signature': templateSignature(body)});

/// Formats with no confirmed rule, largest first. Messages the generic parser
/// already ignores (OTPs, no amount) are left out.
List<FormatCluster> unconfirmedFormats(List<StoredEvent> events, RuleBook book) {
  final groups = <String, List<StoredEvent>>{};
  for (final e in events) {
    final o = SmsObservation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>);
    if (o.status == ObservationStatus.ignored) continue;
    if (o.parser.startsWith('rule:')) continue;
    final sig = templateSignature(e.body);
    if (book.covers(sig)) continue;
    (groups[sig] ??= []).add(e);
  }
  return [for (final g in groups.entries) FormatCluster(g.key, g.value)]
    ..sort((a, b) => b.events.length.compareTo(a.events.length));
}

/// The model's reading of one sample message of a format, validated.
class FormatProposal {
  final ValidatedProposal validated;
  final int ms;
  final String model;

  /// The message the model read; spans are offsets into it.
  final String body;
  const FormatProposal(this.validated, this.ms, {required this.body, this.model = 'llm'});
  bool get confirmable =>
      validated.observation.status == ObservationStatus.parsed &&
      validated.spans.containsKey(SmsField.amount);
}

FormatProposal readProposal(String body, String raw, int ms, String model) {
  final json = parseModelJson(raw) ?? const <String, Object?>{};
  final v = validateProposal(body, FieldProposal.fromJson(json), parserId: 'llm:$model');
  return FormatProposal(v, ms, body: body, model: model);
}

String proposalKey(String signature) => 'proposal:${formatId(signature)}';

/// Saved proposals for [formats], keyed by signature. A proposal whose sample
/// message is no longer in the format is dropped (it will be read again).
Future<Map<String, FormatProposal>> loadProposals(CaptureApi api, List<FormatCluster> formats) async {
  final stored = await api.aiGet('proposal:');
  final out = <String, FormatProposal>{};
  for (final f in formats) {
    final s = stored[proposalKey(f.signature)];
    if (s == null) continue;
    try {
      final j = jsonDecode(s) as Map<String, Object?>;
      final e = f.events.where((e) => e.id == j['eventId']).firstOrNull;
      if (e == null) continue;
      out[f.signature] = readProposal(e.body, j['raw']! as String, j['ms']! as int, j['model']! as String);
    } on Object {
      continue;
    }
  }
  return out;
}

/// Stable id for a format signature (FNV-1a 32-bit).
String formatId(String signature) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(signature)) {
    h ^= b;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return 'f${h.toRadixString(16).padLeft(8, '0')}';
}

/// Turns a confirmed proposal into a rule and re-parses the whole cluster.
/// Returns how many messages the rule now parses.
Future<int> confirmFormat(CaptureApi api, FormatCluster c, FormatProposal p) async {
  final rule = TemplateRule.compile(
    id: formatId(c.signature),
    body: p.body,
    spans: p.validated.spans,
    direction: p.validated.observation.direction!,
  );
  await api.saveRule(rule.id, jsonEncode(rule.toJson()));
  var n = 0;
  for (final e in c.events) {
    final o = rule.apply(e.body);
    if (o == null) continue;
    await api.complete(e.id, status: 'processed', resultJson: observationJson(o, e.body));
    n++;
  }
  await api.aiDelete(proposalKey(c.signature));
  return n;
}

// --- Jobs (run in AiJobWorker's headless engine) ---------------------------

Future<String?> activeModelName(CaptureApi api) async =>
    (await api.llmModels()).where((m) => m.active).firstOrNull?.name;

/// Reads one sample of every unconfirmed format not read yet. Each result is
/// saved as soon as it is ready, so a restarted job continues where it was.
Future<void> runFormatsJob(CaptureApi api) async {
  final model = await activeModelName(api);
  if (model == null) return;
  final formats = unconfirmedFormats(await api.events(), await loadRuleBook(api));
  final have = await loadProposals(api, formats);
  final todo = formats.where((f) => !have.containsKey(f.signature)).toList();
  for (var i = 0; i < todo.length; i++) {
    if (await api.jobCancelled()) return;
    // Overall progress, so a resumed job doesn't look like it started over.
    await api.jobProgress(have.length + i, formats.length);
    final sample = todo[i].sample;
    final r = await api.llmPropose(smsExtractSystemPrompt, 'SMS: ${sample.body}');
    await api.aiPut(
      proposalKey(todo[i].signature),
      jsonEncode({'eventId': sample.id, 'raw': r.raw, 'ms': r.ms, 'model': model}),
    );
  }
  await api.jobProgress(formats.length, formats.length);
}

Future<void> runSelfTestJob(CaptureApi api) async {
  final model = await activeModelName(api);
  if (model == null) return;
  final r = await runSelfTest(api, progress: (d, n) => api.jobProgress(d, n), cancelled: api.jobCancelled);
  if (r == null) return;
  await api.aiPut('selftest:$model',
      jsonEncode({'summary': r.summary, 'at': DateTime.now().millisecondsSinceEpoch}));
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
  const SelfTestReport(this.counts, this.medianMs, this.total);

  String get summary {
    final c = counts;
    return '${c[EvalOutcome.correct]} correct · ${c[EvalOutcome.correctlyHeld]} held · '
        '${c[EvalOutcome.review]} review · ${c[EvalOutcome.invalidJson]} bad JSON · '
        '${c[EvalOutcome.unsafe]} unsafe · ~${(medianMs / 1000).toStringAsFixed(1)} s each';
  }
}

/// Null when cancelled part-way.
Future<SelfTestReport?> runSelfTest(
  CaptureApi api, {
  void Function(int done, int total)? progress,
  Future<bool> Function()? cancelled,
}) async {
  final lines = (await rootBundle.loadString('assets/llm_selftest.jsonl'))
      .split('\n')
      .where((l) => l.trim().isNotEmpty);
  final cases = [for (final l in lines) EvalCase.fromJson(jsonDecode(l) as Map<String, Object?>)];
  final counts = {for (final o in EvalOutcome.values) o: 0};
  final ms = <int>[];
  for (var i = 0; i < cases.length; i++) {
    if (cancelled != null && await cancelled()) return null;
    progress?.call(i, cases.length);
    final r = await api.llmPropose(smsExtractSystemPrompt, 'SMS: ${cases[i].body}');
    ms.add(r.ms);
    final s = scoreOutput(cases[i], r.raw);
    counts[s.outcome] = counts[s.outcome]! + 1;
  }
  ms.sort();
  return SelfTestReport(counts, ms[ms.length ~/ 2], cases.length);
}
