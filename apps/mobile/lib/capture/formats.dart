import 'dart:convert';

import 'package:flutter/foundation.dart';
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

class FormatProposal {
  final ValidatedProposal validated;
  final int ms;
  const FormatProposal(this.validated, this.ms);
  bool get confirmable =>
      validated.observation.status == ObservationStatus.parsed &&
      validated.spans.containsKey(SmsField.amount);
}

Future<FormatProposal> proposeFormat(CaptureApi api, FormatCluster c, {String model = 'llm'}) async {
  final r = await api.llmPropose(smsExtractSystemPrompt, 'SMS: ${c.sample.body}');
  final json = parseModelJson(r.raw) ?? const <String, Object?>{};
  final v = validateProposal(c.sample.body, FieldProposal.fromJson(json), parserId: 'llm:$model');
  return FormatProposal(v, r.ms);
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
    body: c.sample.body,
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
  return n;
}

// --- Self-test -----------------------------------------------------------

/// Last self-test summary per model name, and the progress of a running
/// test. Kept outside any widget so scrolling the card away loses nothing.
final selfTestResults = ValueNotifier<Map<String, String>>({});
final selfTestProgress = ValueNotifier<String?>(null);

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

/// Runs the bundled cases on the active model and records the summary.
Future<SelfTestReport> runSelfTestFor(CaptureApi api, String model) async {
  try {
    final r = await runSelfTest(api, progress: (d, n) => selfTestProgress.value = 'Self-test $d/$n…');
    selfTestResults.value = {...selfTestResults.value, model: r.summary};
    debugPrint('MoneyLlm self-test $model: ${r.summary}');
    return r;
  } finally {
    selfTestProgress.value = null;
  }
}

Future<SelfTestReport> runSelfTest(CaptureApi api, {void Function(int done, int total)? progress}) async {
  final lines = (await rootBundle.loadString('assets/llm_selftest.jsonl'))
      .split('\n')
      .where((l) => l.trim().isNotEmpty);
  final cases = [for (final l in lines) EvalCase.fromJson(jsonDecode(l) as Map<String, Object?>)];
  final counts = {for (final o in EvalOutcome.values) o: 0};
  final ms = <int>[];
  for (var i = 0; i < cases.length; i++) {
    final r = await api.llmPropose(smsExtractSystemPrompt, 'SMS: ${cases[i].body}');
    ms.add(r.ms);
    final s = scoreOutput(cases[i], r.raw);
    counts[s.outcome] = counts[s.outcome]! + 1;
    progress?.call(i + 1, cases.length);
  }
  ms.sort();
  return SelfTestReport(counts, ms[ms.length ~/ 2], cases.length);
}
