/// Message tokenization and template signatures.
///
/// Messages from the same bank format share a signature even when amounts,
/// dates, references, UPI IDs and upper-case merchant names differ, so work
/// (LLM proposals, user confirmation) happens once per format.
library;

enum TokenKind { vpa, amount, caps, number, space, text }

final class Token {
  final TokenKind kind;
  final String text;
  final int start;
  int get end => start + text.length;
  const Token(this.kind, this.text, this.start);
  @override
  String toString() => '${kind.name}($text)';
}

const amountPrefix = r'(?:[Rr][Ss]\.?|INR|inr|₹)';
const amountNumber = r'[0-9][0-9,]*(?:\.[0-9]{1,2})?';

final _tokenizer = RegExp(
  r'(?<vpa>[A-Za-z0-9._\-]+@[A-Za-z0-9._\-]*[A-Za-z0-9])'
  '|(?<amount>$amountPrefix\\s*[0-9][0-9,]*(?:\\.[0-9]+)?)'
  r"|(?<caps>[A-Z][A-Z&'\-]+(?:[ ]+[A-Z][A-Z&'\-]+)*)"
  r'|(?<number>[0-9]+)'
  r'|(?<space>\s+)'
  r'|(?<text>.)',
  dotAll: true,
);

List<Token> tokenize(String body) {
  final out = <Token>[];
  for (final m in _tokenizer.allMatches(body)) {
    for (final kind in TokenKind.values) {
      final g = m.namedGroup(kind.name);
      if (g != null) {
        // Merge consecutive single-char text tokens into one literal run.
        if (kind == TokenKind.text &&
            out.isNotEmpty &&
            out.last.kind == TokenKind.text &&
            out.last.end == m.start) {
          final prev = out.removeLast();
          out.add(Token(TokenKind.text, prev.text + g, prev.start));
        } else {
          out.add(Token(kind, g, m.start));
        }
        break;
      }
    }
  }
  return out;
}

/// Stable format key: variable parts replaced by placeholders.
String templateSignature(String body) => tokenize(body).map((t) {
      switch (t.kind) {
        case TokenKind.vpa:
          return '{VPA}';
        case TokenKind.amount:
          return '{AMT}';
        case TokenKind.caps:
          return '{CAP}';
        case TokenKind.number:
          return '#';
        case TokenKind.space:
          return ' ';
        case TokenKind.text:
          return t.text.toLowerCase();
      }
    }).join();

/// Generic regex for a token outside any captured field.
String tokenPattern(Token t) => switch (t.kind) {
      TokenKind.vpa => r'[A-Za-z0-9._\-]+@[A-Za-z0-9._\-]*[A-Za-z0-9]',
      TokenKind.amount => '$amountPrefix\\s*[0-9][0-9,]*(?:\\.[0-9]+)?',
      TokenKind.caps => r"[A-Z][A-Z&'\-]+(?:[ ]+[A-Z][A-Z&'\-]+)*",
      TokenKind.number => r'[0-9]+',
      TokenKind.space => r'\s+',
      TokenKind.text => RegExp.escape(t.text),
    };
