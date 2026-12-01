/// Message tokenization and template signatures.
///
/// Messages from the same bank format share a signature even when amounts,
/// dates, references, UPI IDs and names differ, so work (LLM proposals, user
/// confirmation) happens once per format.
///
/// Words are split into two groups:
/// * vocabulary words (bank boilerplate, direction verbs, status words) stay
///   literal in signatures and rule patterns, so a rule confirmed on a debit
///   can never match a credit or a failure notice;
/// * every other run of words (payee names, merchants, places) is a wildcard.
library;

enum TokenKind { url, vpa, amount, id, word, number, space, text }

/// Bumped whenever [templateSignature] changes; rules record the version they
/// were built with (see TemplateRule.legacy).
const signatureVersion = 4;

final class Token {
  final TokenKind kind;
  final String text;
  final int start;
  int get end => start + text.length;
  const Token(this.kind, this.text, this.start);

  /// A word that stays literal (see [smsVocabulary]).
  bool get isVocab => kind == TokenKind.word && isVocabWord(text);

  /// A word that is treated as variable (names, merchants, places).
  bool get isFreeWord => kind == TokenKind.word && !isVocabWord(text);

  @override
  String toString() => '${kind.name}($text)';
}

const amountPrefix = r'(?:[Rr][Ss]\.?|INR|inr|₹)';
const amountNumber = r'[0-9][0-9,]*(?:\.[0-9]{1,2})?';

/// Boilerplate and meaning-bearing words of Indian bank/UPI messages.
/// Lower-case. "A/C" is tokenized as one word.
const smsVocabulary = <String>{
  // direction and status: must never become wildcards
  'sent', 'spent', 'paid', 'debited', 'deducted', 'withdrawn', 'purchase',
  'credited', 'received', 'deposited', 'refunded', 'refund', 'reversed',
  'reversal', 'failed', 'declined', 'will', 'be', 'to', 'from', 'by',
  'mandate', 'emandate', 'autopay', 'sip', 'standing', 'instruction',
  'collect', 'request', 'due', 'bill', 'payment', 'towards', 'otp',
  // structure
  'on', 'at', 'for', 'in', 'of', 'is', 'the', 'has', 'been', 'your', 'you',
  'ur', 'an', 'and', 'or', 'if', 'not', 'do', 'with', 'via', 'now', 'here',
  'ref', 'no', 'rrn', 'utr', 'id', 'umn', 'vpa', 'info', 'txn',
  'transaction', 'avl', 'bal', 'balance', 'available', 'limit', 'amount',
  'acct', 'account', 'ac', 'card', 'credit', 'debit', 'ending', 'upi', 'neft',
  'imps', 'rtgs', 'atm', 'pos', 'cr', 'dr', 'rs', 'inr', 'hdfc', 'bank',
  'hdfcbank', 'netbanking', 'net', 'banking', 'mobile', 'call', 'sms',
  'block', 'dear', 'customer', 'alert', 'update', 'thank', 'thanks', 'team',
  'regards', 'valid', 'share', 'min', 'total', 'statement', 'generated',
  'date', 'dt', 'successfully', 'visit', 'click', 'mins', 'minutes', 'security', 'reasons', 'never', 'anyone',
  'a/c', 'e-mandate', 'a', 'i',
};

bool isVocabWord(String w) => smsVocabulary.contains(w.toLowerCase());

final _tokenizer = RegExp(
  // Whole links: their random codes must not split a format.
  r'(?<url>https?://\S+)'
  r'|(?<vpa>[A-Za-z0-9._\-]+@[A-Za-z0-9._\-]*[A-Za-z0-9])'
  '|(?<amount>$amountPrefix\\s*[0-9][0-9,]*(?:\\.[0-9]+)?)'
  // Mixed letter+digit IDs: link slugs, IFSC codes, masked accounts (XX1234).
  r'|(?<id>\b(?=[A-Za-z]*[0-9])(?=[0-9]*[A-Za-z])[A-Za-z0-9]{4,}\b)'
  // A hyphen never joins words ("LIMITED-NAME" is "LIMITED", "-", "NAME",
  // so either part can be selected), except in the vocabulary word "e-mandate".
  r"|(?<word>(?:[Ee]-[Mm]andate\b)|[A-Za-z][A-Za-z'&]*(?:/[A-Za-z]{1,2}\b)?)"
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

/// Index just past a run of free words starting at [i]: free words joined by
/// spaces (not newlines), also across a dot as in "MR. RAHUL K". The run never
/// reaches index [limit] (used to stop before a captured field).
/// Returns [i] when tokens[i] is not a free word.
int freeRunEnd(List<Token> tokens, int i, {int? limit}) {
  final n = limit ?? tokens.length;
  if (i >= n || !tokens[i].isFreeWord) return i;
  bool inlineSpace(int k) =>
      k < n && tokens[k].kind == TokenKind.space && !tokens[k].text.contains('\n');
  bool free(int k) => k < n && tokens[k].isFreeWord;
  var j = i + 1;
  while (true) {
    if (inlineSpace(j) && free(j + 1)) {
      j += 2;
    } else if (j < n && tokens[j].kind == TokenKind.text && tokens[j].text == '.' &&
        inlineSpace(j + 1) && free(j + 2)) {
      j += 3;
    } else if (j < n && tokens[j].kind == TokenKind.text && tokens[j].text == '-' && free(j + 1)) {
      // "LIMITED-NAME" is still one name for grouping.
      j += 2;
    } else {
      return j;
    }
  }
}

/// Stable format key: variable parts replaced by placeholders.
String templateSignature(String body) {
  final tokens = tokenize(body);
  final b = StringBuffer();
  var i = 0;
  while (i < tokens.length) {
    final t = tokens[i];
    if (t.isFreeWord) {
      b.write('{X}');
      i = freeRunEnd(tokens, i);
      continue;
    }
    b.write(switch (t.kind) {
      TokenKind.url => '{URL}',
      TokenKind.vpa => '{VPA}',
      TokenKind.amount => '{AMT}',
      TokenKind.id => '{ID}',
      TokenKind.number => '#',
      TokenKind.space => t.text.contains('\n') ? '\n' : ' ',
      TokenKind.word => t.text.toLowerCase(),
      TokenKind.text => t.text,
    });
    i++;
  }
  return b.toString();
}

/// Regex for a single token outside any captured field.
String tokenPattern(Token t) => switch (t.kind) {
      TokenKind.url => r'https?://\S+',
      TokenKind.vpa => r'[A-Za-z0-9._\-]+@[A-Za-z0-9._\-]*[A-Za-z0-9]',
      TokenKind.amount => '$amountPrefix\\s*[0-9][0-9,]*(?:\\.[0-9]+)?',
      TokenKind.id => r'[A-Za-z0-9]+',
      TokenKind.word => t.isVocab ? RegExp.escape(t.text) : r"[A-Za-z][A-Za-z'&]*",
      TokenKind.number => r'[0-9]+',
      TokenKind.space => t.text.contains('\n') ? r'\s*\n\s*' : r'[ \t]+',
      TokenKind.text => RegExp.escape(t.text),
    };

/// Regex for a run of free words (names): anything up to the next literal.
const freeRunPattern = r'[^\n]+?';
