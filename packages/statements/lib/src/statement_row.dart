/// A checked statement row as a message and its reading (D1, plan §4), so
/// it goes through `LedgerStore.record` like any message.
library;

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show accountIdFor;

import 'checks.dart' show ImportMode, RowOrder;
import 'keys.dart';
import 'rows.dart';

/// Longest counterparty taken from a narration.
const narrationCounterpartyLength = 60;

/// The reader name of a statement row's reading: `statement:<formatId>`
/// for a checked import, `statement-unchecked:<formatId>` for match-only
/// (D3).
String statementParser(String formatId, ImportMode mode) =>
    mode == ImportMode.checked ? 'statement:$formatId' : 'statement-unchecked:$formatId';

/// A UPI id in a narration (as `railIn` finds one: no domain dot after the
/// provider, so an email address is not one). Unlike in an SMS, a hyphen
/// is not part of the handle: bank narrations use it between fields
/// ("UPI-ACME STORE-acme@okbank-…").
final _vpa = RegExp(
  r'(?<![A-Za-z0-9._])[A-Za-z0-9][A-Za-z0-9._]*@[A-Za-z][A-Za-z0-9]*(?![A-Za-z0-9]|\.[A-Za-z0-9])',
);

/// The counterparty a row gives: a UPI id in its narration, else the
/// narration (whitespace collapsed) cut to 60 characters; null when empty.
String? narrationCounterparty(String narration) {
  final vpa = _vpa.firstMatch(narration)?.group(0);
  if (vpa != null) return vpa;
  final n = collapse(narration);
  if (n.isEmpty) return null;
  return n.length <= narrationCounterpartyLength ? n : n.substring(0, narrationCounterpartyLength).trimRight();
}

/// [row] (whose key is [key] and reference [reference], from [rowKeys] and
/// [rowReferences] over its file) as a [SourceMessage] and its
/// [Observation], built by code from the mapped cells: never by the model.
///
/// The message: id `stmt:<key>`, source statement, sender [formatName],
/// sender key `statement`, dated local noon of the row's day (inside its
/// own day in every period and window, within 12 h of any time that day),
/// body the narration. The reading: parsed transaction, amount and
/// direction from the row (`amountChecked`), the account's [accountLast4],
/// with `withMessage` applied (rail, mandate and card-payment hints read
/// from the narration by code).
(SourceMessage, Observation) statementRow({
  required StatementRow row,
  required String key,
  String? reference,
  required String formatId,
  required String formatName,
  String? institutionId,
  required String accountLast4,
  required ImportMode mode,
}) {
  final at = row.day.noon;
  final message = SourceMessage(
    id: statementMessageId(key),
    source: MessageSource.statement,
    sender: formatName,
    senderKey: 'statement',
    institutionId: institutionId,
    sentAt: at,
    receivedAt: at,
    body: row.narration,
  );
  final reading = Observation(
    status: ObservationStatus.parsed,
    parser: statementParser(formatId, mode),
    kind: ObservationKind.transaction,
    amountMinor: row.amountMinor,
    direction: row.direction,
    accountLast4: accountLast4,
    reference: reference,
    counterparty: narrationCounterparty(row.narration),
    amountChecked: true,
  ).withMessage(message);
  return (message, reading);
}

/// Every row of one import as messages and readings, keys and references
/// computed over the whole file (they depend on the other rows). The
/// account is one value: its id in the keys is `accountIdFor(institution,
/// last 4)`, the same id the readings give the ledger, so the two can
/// never disagree. [order] is the order continuity proved (else the dates
/// say).
List<(SourceMessage, Observation)> statementRows({
  required List<StatementRow> rows,
  required String formatId,
  required String formatName,
  String? institutionId,
  required String accountLast4,
  required ImportMode mode,
  RowOrder? order,
  Region? region,
}) {
  final keys = rowKeys(accountIdFor(institutionId, accountLast4), rows, order: order);
  final refs = rowReferences(rows, region: region);
  return [
    for (var i = 0; i < rows.length; i++)
      statementRow(
        row: rows[i],
        key: keys[i],
        reference: refs[i],
        formatId: formatId,
        formatName: formatName,
        institutionId: institutionId,
        accountLast4: accountLast4,
        mode: mode,
      ),
  ];
}
