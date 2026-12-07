// F4a re-review 2 ("Re-review 2" in `f4a-review.md`): N3 and the
// "Grand Sum" Minor.
import 'dart:convert';

import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

const today = Day(2026, 12, 7);
const held = BalanceConvention.held;

Grid csv(String text) => readCsv(utf8.encode(text));

void main() {
  group('N3: where the money columns came from is derived, never declared', () {
    // A card file with unnamed money columns and an owed balance, read as
    // held: the proof fills the columns with every charge read as money in.
    const card = 'Date,Particulars,Col A,Col B,Col C\n'
        '01/11/26,Opening,,,5000.00\n'
        '03/11/26,ACME STORE,450.00,,5450.00\n'
        '09/11/26,ACME FUEL,1200.00,,6650.00\n'
        '15/11/26,PAYMENT RECEIVED,,3000.00,3650.00\n'
        '20/11/26,ACME STREAMING,99.00,,3749.00\n';

    test('a proved mapping rebuilt through the constructor or copyWith stays match only', () {
      final g = csv(card);
      final s = suggestMapping(g, 0, convention: held)!;
      expect(s.proved, isTrue);
      expect(s.directionNeedsConfirm, isTrue);
      final proved = s.mapping;
      // As a mapping screen would rebuild it from its role chips.
      final rebuilt = StatementMapping(
        roles: List.of(proved.roles),
        dateOrder: proved.dateOrder,
        shape: proved.shape,
        negativeIsOut: proved.negativeIsOut,
        balance: proved.balance,
      );
      final copied = proved.copyWith(inheritDate: false);
      for (final m in [proved, rebuilt, copied]) {
        final t = readRows(g, 0, m);
        expect(t.moneyFromHeaders, isFalse);
        final c = checkStatement(t, mapping: m, today: today);
        expect(c.continuity.passed, isTrue);
        expect(c.directionUnconfirmed, isTrue);
        expect(c.mode, ImportMode.matchOnly);
      }
      // Only the owner's confirmation opens the gate.
      expect(checkStatement(readRows(g, 0, rebuilt), mapping: rebuilt.confirmDirection(), today: today).mode, ImportMode.checked);
    });

    test('money columns picked by hand that the headers do not name need confirming', () {
      final g = csv('Date,Narration,Debit,Credit,Notes A,Notes B,Balance\n'
          '01/11/26,a,10.00,,10.00,,90.00\n'
          '02/11/26,b,,5.00,,5.00,95.00\n');
      const named = StatementMapping(
        roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.ignore, ColumnRole.ignore, ColumnRole.balance],
        shape: DirectionShape.twoColumns,
        balance: held,
      );
      final byHand = named.copyWith(roles: [
        ColumnRole.date, ColumnRole.narration, ColumnRole.ignore, ColumnRole.ignore, ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.balance,
      ]);
      final swapped = named.copyWith(roles: [
        ColumnRole.date, ColumnRole.narration, ColumnRole.moneyIn, ColumnRole.moneyOut, ColumnRole.ignore, ColumnRole.ignore, ColumnRole.balance,
      ]);
      expect(readRows(g, 0, named).moneyFromHeaders, isTrue);
      expect(readRows(g, 0, byHand).moneyFromHeaders, isFalse);
      expect(readRows(g, 0, swapped).moneyFromHeaders, isFalse);
      final t = readRows(g, 0, byHand);
      expect(checkStatement(t, mapping: byHand, today: today).mode, ImportMode.matchOnly);
      expect(checkStatement(readRows(g, 0, named), mapping: named, today: today).mode, ImportMode.checked);
    });

    test('a saved mapping carries no column-origin flag', () {
      final m = suggestMapping(csv(card), 0, convention: held)!.mapping;
      expect(m.toJson().containsKey('moneyFromHeaders'), isFalse);
    });
  });

  test('inheritDate without a balance column never makes a row (an unknown footer such as "Grand Sum")', () {
    final g = csv('Date,Narration,Debit,Credit\n'
        '01/11/26,Shop,250.00,\n'
        ',Grand Sum,25250.00,\n');
    const m = StatementMapping(
      roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn],
      shape: DirectionShape.twoColumns,
      balance: held,
      inheritDate: true,
    );
    final t = readRows(g, 0, m);
    expect(t.rows, hasLength(1));
    expect(t.issues, [const RowIssue(2, RowProblem.noDate)]);
  });
}
