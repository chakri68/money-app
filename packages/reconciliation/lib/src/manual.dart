/// Payments entered by hand (spec §3, manual quick entry): each is evidence of
/// source kind [MessageSource.manual], decided by `decide` like any message.
library;

import 'package:money_ingestion/money_ingestion.dart';

/// The reader of a hand-entered payment (its evidence's `reader`).
const manualReader = 'manual';

/// The institution of a cash payment entered by hand: never matched to a
/// message (no bank writes about cash).
const cashInstitutionId = 'cash';

/// The account id a hand-entered cash payment names (not an [Account] row:
/// a cash reading has no mask, so `accountOf` gives none).
const cashAccountId = 'acct:cash';

/// A hand-entered payment and a message about the same payment: the time the
/// user gives is rough (entered later, or the date picked and the time left
/// at "now").
const manualWindow = Duration(hours: 12);

/// The message id of hand-entered payment [entryId]: `manual:<id>`.
String manualMessageId(int entryId) => 'manual:$entryId';

/// The entry id in a `manual:<id>` message id, else null.
int? manualEntryId(String messageId) =>
    messageId.startsWith('manual:') ? int.tryParse(messageId.substring('manual:'.length)) : null;

/// The reading of a payment the user entered: [amountMinor] (above zero) in
/// [direction] to or from [payee] at [at], from the account [accountLast4] of
/// [institutionId] ([cashInstitutionId] for cash; both null when not said).
/// A [withdrawn] entry (deleted by the user) reads as no payment at all.
/// Checked by construction: the user typed the amount.
Observation manualReading({
  required int amountMinor,
  required Direction direction,
  required DateTime at,
  String? payee,
  String? accountLast4,
  String? institutionId,
  bool withdrawn = false,
}) {
  final name = payee?.trim();
  final named = name == null || name.isEmpty ? null : name;
  return Observation(
    status: withdrawn ? ObservationStatus.ignored : ObservationStatus.parsed,
    parser: manualReader,
    kind: withdrawn ? ObservationKind.other : ObservationKind.transaction,
    amountMinor: amountMinor,
    direction: direction,
    accountLast4: accountLast4,
    counterparty: named,
    // Shown as typed (the display ranks the user's name first).
    merchantSuggestion: named,
    reason: withdrawn ? 'deleted by you' : null,
    occurredAt: at,
    institutionId: institutionId,
    source: MessageSource.manual,
  );
}

/// A hand-entered cash payment.
bool isCash(Observation o) => o.source == MessageSource.manual && o.institutionId == cashInstitutionId;
