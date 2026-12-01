/// Choices for each field when the user corrects a reading: every piece of
/// the message that could be that field, as exact spans. The user picks;
/// nothing here guesses.
library;

import 'package:money_domain/money_domain.dart';

import 'proposal.dart';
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

  // Payees: runs of non-vocabulary tokens (names, VPAs, merchant codes and
  // their inner punctuation) joined by spaces on one line.
  bool payeePart(Token t) =>
      t.isFreeWord ||
      t.kind == TokenKind.vpa ||
      t.kind == TokenKind.id ||
      (t.kind == TokenKind.text && RegExp(r'^[*.&\-]+$').hasMatch(t.text));
  final payees = <FieldChoice>[];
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
    payees.add(choice(tokens[i].start, tokens[j].end));
    i = k;
  }

  return FieldCandidates(amounts, accounts, references, payees);
}

bool _parses(String s) {
  try {
    return Money.parse(s, 'INR').minor > 0;
  } on FormatException {
    return false;
  }
}
