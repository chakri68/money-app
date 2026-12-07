/// Message -> observation, using confirmed rules first.
library;

import 'dart:convert';

import 'card_bill.dart';
import 'direction_words.dart';
import 'generic_sms_parser.dart';
import 'observation.dart';
import 'proposal.dart';
import 'template.dart';
import 'template_rule.dart';

/// Rules indexed by format signature.
final class RuleBook {
  final Map<String, List<TemplateRule>> _bySignature = {};

  /// Rules built with an older signature version: tried by pattern alone.
  final List<TemplateRule> _legacy = [];

  RuleBook([Iterable<TemplateRule> rules = const []]) {
    rules.forEach(add);
  }

  void add(TemplateRule r) {
    if (r.legacy) {
      _legacy.add(r);
    } else {
      (_bySignature[r.signature] ??= []).add(r);
    }
  }

  bool covers(String signature) => _bySignature.containsKey(signature);

  int get length => _bySignature.values.fold(0, (a, l) => a + l.length) + _legacy.length;

  Iterable<TemplateRule> get rules => [..._bySignature.values.expand((l) => l), ..._legacy];

  Iterable<TemplateRule> get legacyRules => _legacy;

  bool hasRule(String id) => rules.any((r) => r.id == id);

  Observation parse(String body) => match(body)?.$2 ?? parseGenericSms(body);

  /// The confirmed rule that reads [body], with its reading, or null.
  ///
  /// Every rule reading goes through here (resolveReading, [parse],
  /// [reparseIfStale]), so it is checked against the text once: a rule's
  /// reading is never posted when the text says the message is not a
  /// completed transaction (free words are wildcards, so one format can cover
  /// "executed" and "registered"). `ignore` rules are unaffected.
  (TemplateRule, Observation)? match(String body) {
    for (final r in [..._bySignature[templateSignature(body)] ?? const <TemplateRule>[], ..._legacy]) {
      final o = r.apply(body);
      if (o != null) return (r, _textChecked(body, o));
    }
    return null;
  }
}

/// [rule]'s reading, held in review with the text's kind when the text says
/// the message is not a completed transaction ([textKind]), as the generic
/// parser does.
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
    // The confirmed format read the amount; only the kind is in doubt.
    amountChecked: rule.amountChecked,
    reason: 'not a completed transaction (${kind.name}; your confirmed format reads it as a payment)',
  );
}

/// The rule id an observation came from, or null.
String? ruleIdOf(Observation o) => o.parser.startsWith('rule:') ? o.parser.substring(5) : null;

/// Re-parse decision for a stored message after rules were added or removed,
/// or after the generic parser improved: returns the new observation, or null
/// when the stored one is still what the current code would produce.
///
/// * parsed by a rule that still exists: kept (rules are what the user confirmed);
/// * parsed by a rule that no longer exists: parsed again;
/// * otherwise: parsed again (a new rule, or an improved generic parser) and
///   returned if the result differs.
///
/// The message context of [current] (time, institution, source) is kept, and
/// the mandate and card-payment marks read from [body] as
/// `Observation.withMessage` does; its rail mark is kept as stored.
Observation? reparseIfStale(String body, Observation current, RuleBook book) {
  final id = ruleIdOf(current);
  if (id != null && book.hasRule(id)) return null;
  final parsed = book.parse(body);
  final next = parsed.withContext(
      occurredAt: current.occurredAt,
      institutionId: current.institutionId,
      source: current.source,
      viaMandate: mandateIn(body),
      // As stored (a reading from before T20 has none): never a reason to re-parse.
      rail: current.rail,
      cardPayment: parsed.kind == ObservationKind.transaction ? cardPaymentIn(body) : null,
      cashWithdrawal: parsed.kind == ObservationKind.transaction && parsed.direction == Direction.debit && cashWithdrawalIn(body),
      loanPayment: parsed.kind == ObservationKind.transaction &&
          parsed.direction == Direction.debit &&
          mandateIn(body) &&
          loanPaymentIn(body),
      transferWording: parsed.kind == ObservationKind.transaction && transferWordingIn(body));
  if (id == null && jsonEncode(next.toJson()) == jsonEncode(current.toJson())) return null;
  return next;
}

/// Model fields shown on screen only: a dropped one never blocks a format
/// check (they are not evidence).
const displayOnlyFields = {'merchant_name', 'category'};

/// Outcome of checking a rule against the model's independent reading of a
/// second message in the same format.
enum RuleCheck {
  /// Rule and model agree on every field both read.
  agrees,

  /// They disagree on at least one field, or one of them could not read it.
  disagrees,
}

/// Compares [rule] applied to [body] with the model's validated reading of the
/// same message. Amount and direction must match exactly; other fields must
/// match whenever the model gave them. An evidence field the model gave that
/// failed validation (not in the text) also counts as disagreement; the
/// display-only fields ([displayOnlyFields]) never do.
RuleCheck checkRule(TemplateRule rule, String body, ValidatedProposal model) {
  final r = rule.apply(body);
  final m = model.observation;
  if (r == null || m.status != ObservationStatus.parsed || m.kind != r.kind) return RuleCheck.disagrees;
  if (model.dropped.any((f) => !displayOnlyFields.contains(f))) return RuleCheck.disagrees;
  if (r.amountMinor != m.amountMinor || r.direction != m.direction) return RuleCheck.disagrees;
  bool same(String? a, String? b) =>
      b == null || (a != null && a.trim().toLowerCase() == b.trim().toLowerCase());
  if (!same(r.accountLast4, m.accountLast4)) return RuleCheck.disagrees;
  if (!same(r.reference, m.reference)) return RuleCheck.disagrees;
  if (!same(r.counterparty, m.counterparty)) return RuleCheck.disagrees;
  return RuleCheck.agrees;
}
