/// Text evidence for the direction of money, shared by the generic parser and
/// the LLM proposal validator so they can never disagree.
///
/// Verbs and fixed phrases only: bare "credit"/"debit" appear in
/// "Credit Card"/"Debit Card" and say nothing about direction.
library;

import 'institutions.dart';
import 'observation.dart';
import 'region.dart';

RegExp _evidence(Iterable<String> phrases) =>
    RegExp(phrases.join('|'), caseSensitive: false);

final debitEvidence = _evidence([
  ...india.debitPhrases,
  for (final i in institutions) ...i.debitPhrases,
]);

final creditEvidence = _evidence([
  ...india.creditPhrases,
  for (final i in institutions) ...i.creditPhrases,
]);

/// Not a completed transaction: future debits, reminders, failures, reversals.
final notPostedEvidence = _evidence(india.notPostedPhrases);

/// Any hint that money has not moved yet (see [Region.futurePhrases]).
final futureEvidence = _evidence(india.futurePhrases);

final _failedEvidence = _evidence(india.failedPhrases);
final _reversalEvidence = _evidence(india.reversalPhrases);

/// The kind the text gives a message that is not a completed transaction
/// (see [notPostedEvidence]): failed, reversal, else upcoming. Null when the
/// text has no such wording.
ObservationKind? notPostedKind(String body) {
  if (!notPostedEvidence.hasMatch(body)) return null;
  if (_failedEvidence.hasMatch(body)) return ObservationKind.failed;
  if (_reversalEvidence.hasMatch(body)) return ObservationKind.reversal;
  return ObservationKind.upcoming;
}

/// The kind the text alone gives a message, or null when it reads as a
/// transaction (or says nothing): [notPostedKind], else `upcoming` when there
/// is future wording ("due", "request"...) and no payment verb at all.
ObservationKind? textKind(String body) =>
    notPostedKind(body) ??
    (futureEvidence.hasMatch(body) && !debitEvidence.hasMatch(body) && !creditEvidence.hasMatch(body)
        ? ObservationKind.upcoming
        : null);
