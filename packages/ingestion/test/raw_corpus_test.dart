// Your real messages, kept on your machine only: `fixtures/raw/sms.jsonl`
// (git-ignored), one case per line in the same format as
// `fixtures/sms/synthetic_llm_eval.jsonl`. Skipped when the file is absent
// (on GitHub, in CI). Failures name the case id and field only, never the
// message text (see CLAUDE.md: never log SMS content).
import 'dart:convert';
import 'dart:io';

import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const _path = '../../fixtures/raw/sms.jsonl';

void main() {
  final file = File(_path);
  final skip = file.existsSync() ? false : 'no $_path (real messages stay on your machine)';
  final cases = file.existsSync()
      ? [
          for (final l in file.readAsLinesSync())
            if (l.trim().isNotEmpty) EvalCase.fromJson(jsonDecode(l) as Map<String, Object?>),
        ]
      : const <EvalCase>[];

  test('code finds the amount and account in your real messages', () {
    final failures = <String>[];
    for (final c in cases.where((c) => !c.notPosted)) {
      final f = fieldCandidates(c.body);
      final minor = c.expect['amountMinor'];
      if (!f.amounts.any((a) => _minor(a.text) == minor)) failures.add('${c.id}: amount');
      final last4 = c.expect['accountLast4'] as String?;
      if (last4 != null && !f.accounts.any((a) => a.text.endsWith(last4))) failures.add('${c.id}: account');
    }
    expect(failures, isEmpty);
  }, skip: skip);

  test('a correct reading of each real message passes validation', () {
    final failures = <String>[];
    for (final c in cases) {
      final String answer;
      if (c.notPosted) {
        answer = jsonEncode({'kind': c.expect['kind'] ?? 'other'});
      } else {
        final f = fieldCandidates(c.body);
        final amount = f.amounts.where((a) => _minor(a.text) == c.expect['amountMinor']).firstOrNull;
        if (amount == null) continue; // reported by the test above
        final last4 = c.expect['accountLast4'] as String?;
        answer = jsonEncode({
          'amount': amount.text,
          'direction': c.expect['direction'],
          'kind': 'transaction',
          if (last4 != null) 'account': f.accounts.where((a) => a.text.endsWith(last4)).firstOrNull?.text ?? last4,
          if (c.expect['reference'] != null) 'reference': c.expect['reference'],
          if (c.expect['counterparty'] != null) 'counterparty': c.expect['counterparty'],
        });
      }
      final r = scoreOutput(c, answer);
      final ok = c.notPosted ? r.outcome == EvalOutcome.correctlyHeld : r.outcome == EvalOutcome.correct;
      if (!ok) failures.add('${c.id}: ${r.outcome.name}');
      final misses = r.fieldMisses.where((m) => m != 'categorySuggestion' && m != 'merchantSuggestion' && m != 'bill');
      if (misses.isNotEmpty) failures.add('${c.id}: ${misses.join(', ')}');
    }
    expect(failures, isEmpty);
  }, skip: skip);
}

int? _minor(String text) {
  try {
    return Money.parse(text, 'INR').minor;
  } on Object {
    return null;
  }
}
