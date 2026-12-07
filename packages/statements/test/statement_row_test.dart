import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/synth.dart';

StatementRow row(String narration, {Direction direction = Direction.debit, int amount = 45000, String? ref}) => StatementRow(
      line: 7,
      day: const Day(2026, 11, 5),
      direction: direction,
      amountMinor: amount,
      balanceMinor: 100000,
      narration: narration,
      referenceCell: ref,
    );

(SourceMessage, Observation) build(StatementRow r, {ImportMode mode = ImportMode.checked, String? reference}) => statementRow(
      row: r,
      key: 'k1',
      reference: reference,
      formatId: 'f1',
      formatName: 'Acme savings, CSV',
      institutionId: 'acme',
      accountLast4: '2222',
      mode: mode,
    );

void main() {
  test('a row as a statement message and a parsed, checked reading', () {
    final (m, o) = build(row('UPI-ACME STORE-acmestore@okbank-ABCD0000001-612345678901-UPI'), reference: '612345678901');
    expect(m.id, 'stmt:k1');
    expect(m.source, MessageSource.statement);
    expect(m.sender, 'Acme savings, CSV');
    expect(m.senderKey, 'statement');
    expect(m.institutionId, 'acme');
    expect(m.sentAt, DateTime(2026, 11, 5, 12));
    expect(m.receivedAt, m.sentAt);
    expect(m.body, 'UPI-ACME STORE-acmestore@okbank-ABCD0000001-612345678901-UPI');

    expect(o.status, ObservationStatus.parsed);
    expect(o.kind, ObservationKind.transaction);
    expect(o.movesMoney, isTrue);
    expect(o.parser, 'statement:f1');
    expect(o.amountMinor, 45000);
    expect(o.direction, Direction.debit);
    expect(o.accountLast4, '2222');
    expect(o.reference, '612345678901');
    expect(o.counterparty, 'acmestore@okbank');
    expect(o.amountChecked, isTrue);
    expect(o.source, MessageSource.statement);
    expect(o.occurredAt, DateTime(2026, 11, 5, 12));
    expect(o.institutionId, 'acme');
    expect(o.rail, PayRail.upi);
  });

  test('match-only imports read as statement-unchecked', () {
    expect(build(row('x'), mode: ImportMode.matchOnly).$2.parser, 'statement-unchecked:f1');
  });

  test('counterparty: the narration collapsed and cut to 60 without a UPI id; none when empty', () {
    final long = 'NEFT CR-ACME   CORPORATION PRIVATE LIMITED-SALARY FOR THE MONTH OF NOVEMBER 2026 AND MORE';
    final o = build(row(long, direction: Direction.credit)).$2;
    expect(o.counterparty!.length, lessThanOrEqualTo(60));
    expect(o.counterparty, startsWith('NEFT CR-ACME CORPORATION'));
    expect(build(row('')).$2.counterparty, isNull);
    // An email address is not a UPI id.
    expect(narrationCounterparty('REFUND support@acme.com'), 'REFUND support@acme.com');
  });

  test('narrations of each rail, a NACH debit, a card bill payment and a card refund', () {
    expect(build(row('UPI-ACME STORE-acmestore@okbank-612345678901')).$2.rail, PayRail.upi);
    expect(build(row('ATW-512345XXXXXX1111-S1ACME01-SOMECITY')).$2.rail, isNull);
    expect(build(row('ATM WDL ACME BANK SOMECITY')).$2.rail, PayRail.other);
    expect(build(row('NEFT CR-ACME CORP-SALARY', direction: Direction.credit)).$2.rail, PayRail.other);
    expect(build(row('IMPS-612345678901-ACME PERSON')).$2.rail, PayRail.other);
    expect(build(row('POS 512345XXXXXX1111 ACME MART')).$2.rail, PayRail.other);

    // A NACH debit: no mandate wording the region knows ("mandate",
    // "AutoPay", "standing instruction"), so not marked a mandate today.
    final nach = build(row('ACH D- ACME MUTUAL FUND-ACMEMF00012345678')).$2;
    expect(nach.viaMandate, isFalse);
    // A narration that says mandate is.
    expect(build(row('UPI MANDATE ACME STREAMING acme@okbank')).$2.viaMandate, isTrue);

    final bill = build(row('CREDIT CARD BILL PAYMENT TO ACME CARD XX2391')).$2;
    expect(bill.cardPayment, isNotNull);
    expect(bill.cardPayment!.card, '2391');

    final refund = build(row('REFUND ACME STORE CREDIT CARD PAYMENT REVERSAL', direction: Direction.credit)).$2;
    expect(refund.cardPayment, isNull);
  });

  test('reading JSON round trips and is idempotent under withMessage', () {
    final (m, o) = build(row('UPI-ACME-acme@okbank'));
    final back = Observation.fromJson(jsonDecode(jsonEncode(o.toJson())) as Map<String, Object?>);
    expect(back.toJson(), o.toJson());
    expect(o.withMessage(m).toJson(), o.toJson());
  });

  test('a whole file: keys and references over all rows', () {
    final grid = readCsv(utf8.encode(synthCsv(synthMonth())));
    final header = detectHeaderRow(grid)!;
    final mapping = suggestMapping(grid, header, convention: BalanceConvention.held)!.mapping;
    final table = readRows(grid, header, mapping);
    final checks = checkStatement(table, mapping: mapping, today: const Day(2026, 12, 7));
    final out = statementRows(
      rows: table.rows,
      formatId: 'f1',
      formatName: 'Acme savings, CSV',
      institutionId: 'acme',
      accountLast4: '2222',
      mode: checks.mode,
    );
    expect(out, hasLength(synthMonth().length));
    expect(out.map((e) => e.$1.id).toSet(), hasLength(out.length));
    expect(out.every((e) => e.$2.parser == 'statement:f1'), isTrue);
    expect(out[1].$2.reference, '612345678901');
    expect(out[3].$2.reference, isNull);
    final total = out.fold(0, (s, e) => s + (e.$2.direction == Direction.credit ? 1 : -1) * e.$2.amountMinor!);
    expect(total, synthMonth().fold(0, (s, l) => s + l.signed));
  });
}
