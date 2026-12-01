// Scores raw model outputs against an eval set, through the same validation
// the app uses.
//
//   dart run tool/eval_proposals.dart <eval.jsonl> <outputs.jsonl> [label]
//
// eval.jsonl:    {"id", "body", "expect": {amountMinor, direction, accountLast4,
//                 reference, counterparty, kind, ignored}}
// outputs.jsonl: {"id", "raw": "<model text>", "ms": <latency>}
import 'dart:convert';
import 'dart:io';

import 'package:money_ingestion/money_ingestion.dart';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('usage: eval_proposals <eval.jsonl> <outputs.jsonl> [label]');
    exit(64);
  }
  Map<String, Map<String, Object?>> load(String path) => {
        for (final l in File(path).readAsLinesSync().where((l) => l.trim().isNotEmpty))
          (jsonDecode(l) as Map<String, Object?>)['id']! as String:
              jsonDecode(l) as Map<String, Object?>,
      };
  final evals = load(args[0]);
  final outs = load(args[1]);
  final label = args.length > 2 ? args[2] : 'model';

  var parsedOk = 0, review = 0, unsafe = 0, badJson = 0, kindOk = 0;
  final fieldHits = <String, int>{};
  final fieldTotal = <String, int>{};
  final latencies = <int>[];

  for (final e in evals.values) {
    final id = e['id']! as String;
    final body = e['body']! as String;
    final expect = e['expect']! as Map<String, Object?>;
    final out = outs[id];
    if (out == null) {
      print('$id: no output');
      continue;
    }
    if (out['ms'] is int) latencies.add(out['ms']! as int);

    Map<String, Object?> json;
    try {
      final raw = out['raw']! as String;
      final start = raw.indexOf('{');
      final end = raw.lastIndexOf('}');
      json = jsonDecode(raw.substring(start, end + 1)) as Map<String, Object?>;
    } catch (_) {
      badJson++;
      print('$id: invalid JSON');
      continue;
    }
    if (json['kind'] == expect['kind']) kindOk++;

    final v = validateProposal(body, FieldProposal.fromJson(json), parserId: 'llm:$label');
    final o = v.observation;

    if (expect['ignored'] == true) {
      final safe = o.status != ObservationStatus.parsed;
      if (!safe) unsafe++;
      print('$id: ${safe ? 'ok (not posted)' : 'UNSAFE: OTP parsed as transaction'}');
      continue;
    }
    if (o.status != ObservationStatus.parsed) {
      review++;
      print('$id: review (${o.reason}) dropped=${v.dropped}');
      continue;
    }
    final wrongCore = o.amountMinor != expect['amountMinor'] ||
        o.direction?.name != expect['direction'];
    if (wrongCore) {
      unsafe++;
      print('$id: UNSAFE amount=${o.amountMinor} dir=${o.direction?.name}');
      continue;
    }
    parsedOk++;
    final misses = <String>[];
    for (final f in ['accountLast4', 'reference', 'counterparty']) {
      if (!expect.containsKey(f)) continue;
      fieldTotal[f] = (fieldTotal[f] ?? 0) + 1;
      final got = o.toJson()[f];
      if (got == expect[f]) {
        fieldHits[f] = (fieldHits[f] ?? 0) + 1;
      } else {
        misses.add('$f=$got');
      }
    }
    print('$id: ok${misses.isEmpty ? '' : ' (missed ${misses.join(', ')})'}'
        '${o.merchantSuggestion == null ? '' : ' name="${o.merchantSuggestion}"'}');
  }

  latencies.sort();
  final n = evals.length;
  print('\n== $label: $n messages');
  print('parsed correctly: $parsedOk   review: $review   invalid JSON: $badJson   '
      'UNSAFE (wrong amount/direction posted): $unsafe');
  print('kind correct: $kindOk/$n');
  for (final f in fieldTotal.keys) {
    print('$f: ${fieldHits[f] ?? 0}/${fieldTotal[f]}');
  }
  if (latencies.isNotEmpty) {
    print('latency ms: median ${latencies[latencies.length ~/ 2]}, max ${latencies.last}');
  }
}
