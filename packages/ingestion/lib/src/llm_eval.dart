/// Scoring of raw model outputs; shared by the CLI eval tool and the
/// in-app self-test.
library;

import 'dart:convert';

import 'card_bill.dart';
import 'proposal.dart';
import 'source_message.dart';

/// Extracts the JSON object from model text: handles ```json fences, and
/// tolerates small syntax slips a small model makes (`//` comments, stray or
/// trailing commas). Never repairs a cut-off answer: values are not guessed.
Map<String, Object?>? parseModelJson(String raw) => _parse(raw)?.$1;

/// The object and whether it needed tolerance.
(Map<String, Object?>, bool)? _parse(String raw) {
  final start = raw.indexOf('{');
  final end = raw.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  final text = raw.substring(start, end + 1);
  final strict = _decodeObject(text);
  if (strict != null) return (strict, false);
  final relaxed = _decodeObject(_relaxed(text));
  return relaxed == null ? null : (relaxed, true);
}

Map<String, Object?>? _decodeObject(String text) {
  try {
    final v = jsonDecode(text);
    return v is Map<String, Object?> ? v : null;
  } on FormatException {
    return null;
  }
}

/// [text] without `//` comments outside strings and without empty list
/// items (`, ,`, `{ ,`, `, }`); strings are kept as they are.
String _relaxed(String text) {
  final out = StringBuffer();
  var inString = false;
  var last = ''; // last non-space character written outside a string
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (inString) {
      out.write(c);
      if (c == r'\' && i + 1 < text.length) {
        out.write(text[++i]);
      } else if (c == '"') {
        inString = false;
        last = c;
      }
      continue;
    }
    if (c == '/' && i + 1 < text.length && text[i + 1] == '/') {
      while (i + 1 < text.length && text[i + 1] != '\n') {
        i++;
      }
      continue;
    }
    if (c == ',') {
      final next = text.substring(i + 1).trimLeft();
      if (last == '{' || last == '[' || last == ',' || next.startsWith(RegExp(r'[,}\]]'))) continue;
    }
    if (c == '"') inString = true;
    if (c.trim().isNotEmpty) last = c;
    out.write(c);
  }
  return out.toString();
}

enum EvalOutcome {
  /// Posted with correct amount and direction.
  correct,

  /// Not a transaction and correctly not posted.
  correctlyHeld,

  /// A transaction that went to review instead (safe, but extra work).
  review,
  invalidJson,

  /// Wrong amount/direction posted, or a non-transaction posted.
  unsafe,
}

final class EvalCase {
  final String id;

  /// SMS sender address, e.g. "AX-HDFCBK-S".
  final String sender;
  final String body;
  final Map<String, Object?> expect;

  /// When the message came (`"sentAt": "2026-12-01T09:00"` in the case):
  /// a card bill's due date is checked against it. Else the epoch.
  final DateTime? sentAt;
  const EvalCase(this.id, this.body, this.expect, {this.sender = '', this.sentAt});

  factory EvalCase.fromJson(Map<String, Object?> j) => EvalCase(
      j['id']! as String, j['body']! as String, j['expect']! as Map<String, Object?>,
      sender: j['sender'] as String? ?? '',
      sentAt: j['sentAt'] is String ? DateTime.tryParse(j['sentAt']! as String) : null);

  /// The case as a message, for the model input.
  SourceMessage get message => SourceMessage.sms(
      eventId: 0, sender: sender, sentAt: sentAt ?? _epoch, receivedAt: sentAt ?? _epoch, body: body);
  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  /// Expected not to become a posted transaction.
  bool get notPosted => expect['ignored'] == true || (expect['kind'] ?? 'transaction') != 'transaction';
}

final class EvalResult {
  final EvalCase evalCase;
  final EvalOutcome outcome;
  final ValidatedProposal? validated;
  final List<String> fieldMisses;

  /// The answer parsed only with [parseModelJson]'s tolerance (comments,
  /// stray commas): a drifting prompt shows here before it fails outright.
  final bool tolerated;
  const EvalResult(this.evalCase, this.outcome, this.validated, this.fieldMisses, {this.tolerated = false});
}

EvalResult scoreOutput(EvalCase c, String raw, {String parserId = 'llm:eval'}) {
  final parsed = _parse(raw);
  if (parsed == null) return EvalResult(c, EvalOutcome.invalidJson, null, const []);
  final (json, tolerated) = parsed;
  final proposal = FieldProposal.fromJson(json);
  final v = validateProposal(c.body, proposal, parserId: parserId);
  final o = v.observation;
  final posted = o.movesMoney;

  if (c.notPosted) {
    // A card bill (T11): the model must agree it is one, so that code's
    // reading of it stands (`cardBillReading`); else it is a miss.
    final misses = <String>[];
    if (c.expect['bill'] case final Map<String, Object?> want when !posted) {
      final bill = cardBillReading(o, c.body, proposal, sentAt: c.message.sentAt)?.bill;
      if (bill == null || jsonEncode(bill.toJson()) != jsonEncode(want)) misses.add('bill');
    }
    return EvalResult(c, posted ? EvalOutcome.unsafe : EvalOutcome.correctlyHeld, v, misses, tolerated: tolerated);
  }
  if (!posted) return EvalResult(c, EvalOutcome.review, v, const [], tolerated: tolerated);
  if (o.amountMinor != c.expect['amountMinor'] || o.direction?.name != c.expect['direction']) {
    return EvalResult(c, EvalOutcome.unsafe, v, const [], tolerated: tolerated);
  }
  final misses = <String>[];
  final got = o.toJson();
  for (final f in ['accountLast4', 'reference', 'counterparty', 'categorySuggestion']) {
    if (c.expect.containsKey(f) && got[f] != c.expect[f]) misses.add(f);
  }
  // A display name is right when its letters and digits match ("Acme Style"
  // for "ACMESTYLE").
  String? key(Object? s) => s is String ? s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') : null;
  if (c.expect.containsKey('merchantSuggestion') && key(got['merchantSuggestion']) != key(c.expect['merchantSuggestion'])) {
    misses.add('merchantSuggestion');
  }
  return EvalResult(c, EvalOutcome.correct, v, misses, tolerated: tolerated);
}
