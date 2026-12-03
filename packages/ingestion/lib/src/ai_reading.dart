import 'card_bill.dart';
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
///   else stays in review with the validator's reason. A reading with no
///   usable amount (unparseable output, or an amount that is not in the
///   message: [ValidatedProposal.amountRejected]) is no reading at all: the
///   generic parser's reading stands too, still provisional (never verified),
///   so a bad model answer never withdraws a payment already counted. So is
///   an answer with the basic parser's amount but no direction
///   ([ValidatedProposal.directionMissing]); a direction the text does not
///   back stays a disagreement (review).
/// * A confirmed rule's reading is never posted when the text says the
///   message is not a completed transaction (checked in [RuleBook.match]).
/// * With the message's [sentAt], a card bill (T11) that code reads in the
///   text and the model agrees with ([cardBillReading]) is the reading: an
///   upcoming item for its total, with the bill attached; with no usable
///   model answer, a provisional one. A format the user marked "not a
///   payment" stays ignored.
Observation resolveReading(String body, RuleBook book, {FieldProposal? ai, String model = 'model', DateTime? sentAt}) {
  final r = _resolve(body, book, ai: ai, model: model);
  if (sentAt == null || book.match(body)?.$1.kind == RuleKind.ignore) return r;
  return cardBillReading(r, body, ai, sentAt: sentAt) ?? r;
}

Observation _resolve(String body, RuleBook book, {FieldProposal? ai, required String model}) {
  final m = book.match(body);
  if (m != null && m.$1.kind == RuleKind.ignore) return m.$2;
  if (ai == null) return m?.$2 ?? parseGenericSms(body);

  final checked = validateProposal(body, ai, parserId: 'ai:$model');
  final v = checked.observation;
  // The rule's reading before the text check (see [RuleBook.match]): a rule
  // that reads a not-completed message as a payment still disagrees with
  // the model's non-transaction kind.
  final ruleRaw = m?.$1.apply(body);
  final ruleParsed = ruleRaw != null && ruleRaw.status == ObservationStatus.parsed;
  if (v.status == ObservationStatus.parsed) {
    if (ruleParsed && _differ(ruleRaw, v)) {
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
        categorySuggestion: v.categorySuggestion,
        // Checked when the confirmed format and the validated model agree
        // on amount and direction (they differ on payee, reference, ...).
        amountChecked: ruleRaw.amountMinor == v.amountMinor && ruleRaw.direction == v.direction,
        reason: 'AI and your confirmed format disagree',
      );
    }
    return v;
  }
  if (ruleParsed) return m!.$2;
  if (checked.amountRejected) {
    // The rule's own hold (text says not completed) beats no reading.
    if (m != null) return m.$2;
    final g = parseGenericSms(body);
    if (g.status == ObservationStatus.parsed) return g;
  }
  if (checked.directionMissing && m == null) {
    // Same amount, no direction from the model: nothing against the basic
    // parser's reading.
    final g = parseGenericSms(body);
    if (g.status == ObservationStatus.parsed && g.amountMinor == v.amountMinor) return g;
  }
  return v;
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
