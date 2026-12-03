/// Choices for each field when the user corrects a reading: every piece of
/// the message that could be that field, as exact spans. The user picks;
/// nothing here guesses.
library;

import 'package:money_domain/money_domain.dart';

import 'proposal.dart';
import 'region.dart';
import 'template.dart';

final class FieldChoice {
  final FieldSpan span;
  final String text;
  const FieldChoice(this.span, this.text);

  @override
  bool operator ==(Object other) => other is FieldChoice && other.span == span;

  @override
  int get hashCode => span.hashCode;
}

final class FieldCandidates {
  final List<FieldChoice> amounts;
  final List<FieldChoice> accounts;
  final List<FieldChoice> references;
  final List<FieldChoice> payees;
  const FieldCandidates(this.amounts, this.accounts, this.references, this.payees);
}

final _afterPreposition = RegExp(
  r'\b(?:to|at|for|from|by)[ \t]+([^\n]+?)'
  r'(?=[ \t]+(?:on|via|ref|avl|bal|not|upi|dt)\b|[ \t]*\n|\.[ \t]|[ \t]*$)',
  caseSensitive: false,
);
final _ownAccount = RegExp(r'\b(?:a/?c|acct|account|card)\b', caseSensitive: false);

final _amountIn = RegExp('$amountPrefix\\s*($amountNumber)(?![0-9])');

FieldCandidates fieldCandidates(String body) {
  final tokens = tokenize(body);
  FieldChoice choice(int start, int end) => FieldChoice(FieldSpan(start, end), body.substring(start, end));

  final amounts = <FieldChoice>[
    for (final m in _amountIn.allMatches(body))
      if (_parses(m.group(1)!)) choice(m.end - m.group(1)!.length, m.end),
  ];

  final accounts = <FieldChoice>[];
  final references = <FieldChoice>[];
  for (final t in tokens) {
    if (t.kind == TokenKind.number) {
      final s = FieldSpan(t.start, t.end);
      if (t.text.length >= 4 && t.text.length <= 6 && accountInContext(body, s)) {
        accounts.add(choice(t.start, t.end));
      }
      if (t.text.length >= 6 && t.text.length <= 20) references.add(choice(t.start, t.end));
    } else if (t.kind == TokenKind.id) {
      // "XX1234" / "x1469": the digits at the end.
      final m = RegExp(r'^[A-Za-z]+([0-9]{4,6})$').firstMatch(t.text);
      if (m != null) {
        final start = t.end - m.group(1)!.length;
        if (accountInContext(body, FieldSpan(start, t.end))) {
          accounts.add(choice(start, t.end));
        }
      }
    }
  }

  // Payees, best first: the phrase after "to/at/for/from/by" up to the end
  // of the line or the next "on/via/ref/…" (keeps "HDFC BANK DIGITAL CREDIT"
  // whole), skipping the user's own account ("from HDFC Bank A/c 7709").
  final payees = <FieldChoice>[];
  final starts = {for (final t in tokens) t.start};
  final ends = {for (final t in tokens) t.end};
  for (final m in _afterPreposition.allMatches(body)) {
    // The lookahead consumes nothing, so group 1 ends where the match ends.
    final start = m.end - m.group(1)!.length;
    var end = m.end;
    while (end > start && ' .,:;'.contains(body[end - 1])) {
      end--;
    }
    if (end <= start || !starts.contains(start) || !ends.contains(end)) continue;
    final text = body.substring(start, end);
    if (_ownAccount.hasMatch(text) || !RegExp('[A-Za-z]').hasMatch(text)) continue;
    payees.add(choice(start, end));
  }

  // Then runs of non-vocabulary tokens (names, VPAs, merchant codes and
  // their inner punctuation) joined by spaces on one line.
  bool payeePart(Token t) =>
      t.isFreeWord ||
      t.kind == TokenKind.vpa ||
      t.kind == TokenKind.id ||
      (t.kind == TokenKind.text && RegExp(r'^[*.&\-]+$').hasMatch(t.text));
  var i = 0;
  while (i < tokens.length) {
    if (!payeePart(tokens[i]) || tokens[i].kind == TokenKind.text) {
      i++;
      continue;
    }
    var j = i;
    var k = i + 1;
    while (k < tokens.length) {
      final t = tokens[k];
      if (payeePart(t)) {
        if (t.kind != TokenKind.text) j = k;
        k++;
      } else if (t.kind == TokenKind.space && !t.text.contains('\n') &&
          k + 1 < tokens.length && payeePart(tokens[k + 1])) {
        k++;
      } else {
        break;
      }
    }
    final c = choice(tokens[i].start, tokens[j].end);
    if (!payees.contains(c)) payees.add(c);
    i = k;
  }

  return FieldCandidates(amounts, accounts, references, payees);
}

bool _parses(String s) {
  try {
    return Money.parse(s, india.currency).minor > 0;
  } on FormatException {
    return false;
  } on AmountOutOfRange {
    return false;
  }
}
