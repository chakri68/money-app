import 'direction_words.dart';
import 'generic_sms_parser.dart';
import 'observation.dart';
import 'proposal.dart';
import 'sms_pipeline.dart';
import 'template.dart';
import 'template_rule.dart';

/// Messages the model reads: anything with an amount in it. OTPs are dropped
/// at capture and again by the validator.
bool needsAiReading(String body) => tokenize(body).any((t) => t.kind == TokenKind.amount);

/// The reading shown for a message (ADR-003: the model reads every money
/// message; confirmed formats are a cross-check).
///
/// * Formats the user marked "not a payment" stay ignored.
/// * Not read by the model yet: confirmed rule, else the generic parser
///   (provisional until the model reads it).
/// * The model's reading, once validated, is the answer, unless a confirmed
///   rule reads the message differently (kind, amount, direction, or a field
///   both have): then it goes to review, keeping the model's kind (a rule
///   never makes a non-transaction a transaction).
/// * A model reading that fails validation falls back to a confirmed rule,
///   else stays in review with the validator's reason.
/// * A confirmed rule's reading is never posted when the text says the
///   message is not a completed transaction ([textKind]): free words are
///   wildcards, so one format can cover "executed" and "registered". It goes
///   to review with the text's kind, as the generic parser does.
Observation resolveReading(String body, RuleBook book, {FieldProposal? ai, String model = 'model'}) {
  final m = book.match(body);
  if (m != null && m.$1.kind == RuleKind.ignore) return m.$2;
  if (ai == null) return m == null ? parseGenericSms(body) : _textChecked(body, m.$2);

  final v = validateProposal(body, ai, parserId: 'ai:$model').observation;
  final rule = m?.$2;
  final ruleParsed = rule != null && rule.status == ObservationStatus.parsed;
  if (v.status == ObservationStatus.parsed) {
    if (ruleParsed && _differ(rule, v)) {
      return Observation(
        status: ObservationStatus.needsReview,
        parser: v.parser,
        kind: v.kind,
        amountMinor: v.amountMinor,
        direction: v.direction,
        accountLast4: v.accountLast4,
        reference: v.reference,
        counterparty: v.counterparty,
        merchantSuggestion: v.merchantSuggestion,
        reason: 'AI and your confirmed format disagree',
      );
    }
    return v;
  }
  return ruleParsed ? _textChecked(body, rule) : v;
}

/// [rule]'s reading, held in review when the text says the message is not a
/// completed transaction.
Observation _textChecked(String body, Observation rule) {
  if (rule.status != ObservationStatus.parsed) return rule;
  final kind = textKind(body);
  if (kind == null) return rule;
  return Observation(
    status: ObservationStatus.needsReview,
    parser: rule.parser,
    kind: kind,
    amountMinor: rule.amountMinor,
    direction: rule.direction,
    accountLast4: rule.accountLast4,
    reference: rule.reference,
    counterparty: rule.counterparty,
    reason: 'not a completed transaction (${kind.name}; your confirmed format reads it as a payment)',
  );
}

bool _differ(Observation a, Observation b) {
  bool field(String? x, String? y) => x != null && y != null && x.toLowerCase() != y.toLowerCase();
  return a.kind != b.kind ||
      a.amountMinor != b.amountMinor ||
      a.direction != b.direction ||
      field(a.accountLast4, b.accountLast4) ||
      field(a.reference, b.reference) ||
      field(a.counterparty, b.counterparty);
}
