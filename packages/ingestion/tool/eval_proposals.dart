// Scores raw model outputs against an eval set, through the same validation
// the app uses (lib/src/llm_eval.dart).
//
//   dart run tool/eval_proposals.dart <eval.jsonl> <outputs.jsonl> [label]
//
// outputs.jsonl: {"id", "raw": "<model text>", "ms": <latency>}
import 'dart:convert';
import 'dart:io';

import 'package:money_ingestion/money_ingestion.dart';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('usage: eval_proposals <eval.jsonl> <outputs.jsonl> [label]');
    exit(64);
  }
  List<Map<String, Object?>> load(String path) => [
        for (final l in File(path).readAsLinesSync().where((l) => l.trim().isNotEmpty))
          jsonDecode(l) as Map<String, Object?>,
      ];
  final cases = load(args[0]).map(EvalCase.fromJson).toList();
  final outs = {for (final o in load(args[1])) o['id']! as String: o};
  final label = args.length > 2 ? args[2] : 'model';

  final counts = {for (final o in EvalOutcome.values) o: 0};
  final latencies = <int>[];
  for (final c in cases) {
    final out = outs[c.id];
    if (out == null) {
      print('${c.id}: no output');
      continue;
    }
    if (out['ms'] is int) latencies.add(out['ms']! as int);
    final r = scoreOutput(c, out['raw']! as String, parserId: 'llm:$label');
    counts[r.outcome] = counts[r.outcome]! + 1;
    final o = r.validated?.observation;
    final detail = switch (r.outcome) {
      EvalOutcome.correct => r.fieldMisses.isEmpty ? '' : ' (missed ${r.fieldMisses.join(', ')})',
      EvalOutcome.review || EvalOutcome.correctlyHeld => ' (${o?.reason})',
      EvalOutcome.unsafe => ' amount=${o?.amountMinor} dir=${o?.direction?.name}',
      EvalOutcome.invalidJson => '',
    };
    final name = o?.merchantSuggestion == null ? '' : ' name="${o!.merchantSuggestion}"';
    print('${c.id}: ${r.outcome.name}$detail$name');
  }
  latencies.sort();
  print('\n== $label: ${cases.length} messages');
  print(EvalOutcome.values.map((o) => '${o.name}: ${counts[o]}').join('   '));
  if (latencies.isNotEmpty) {
    print('latency ms: median ${latencies[latencies.length ~/ 2]}, max ${latencies.last}');
  }
}
