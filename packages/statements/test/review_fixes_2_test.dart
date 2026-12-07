// The F4a re-review's findings ("Re-review: fix wave e87cb33" in
// `f4a-review.md`), one test or more each.
import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/synth.dart';

const today = Day(2026, 12, 7);
const held = BalanceConvention.held, owed = BalanceConvention.owed;

Grid csv(String text) => readCsv(utf8.encode(text));

List<int> signedOf(StatementTable t) => [for (final r in t.rows) r.signedMinor];

({MappingSuggestion s, StatementTable t, StatementChecks c}) run(String text, BalanceConvention convention) {
  final g = csv(text);
  final h = detectHeaderRow(g)!;
  final s = suggestMapping(g, h, convention: convention)!;
  final t = readRows(g, h, s.mapping);
  return (s: s, t: t, c: checkStatement(t, mapping: s.mapping, today: today));
}

void main() {
  // A card month, true directions: charges out, the bill payment in.
  final card = [
    SynthLine(const Day(2026, 11, 3), -45000, 'ACME STORE SOMECITY'),
    SynthLine(const Day(2026, 11, 9), -120000, 'ACME FUEL SOMECITY'),
    SynthLine(const Day(2026, 11, 15), 300000, 'PAYMENT RECEIVED THANK YOU'),
    SynthLine(const Day(2026, 11, 20), -9900, 'ACME STREAMING'),
  ];
  final inverted = [for (final l in card) -l.signed];

  group('N1: directions resting on the convention need the owner to confirm one', () {
    test('card, charges positive, owed balance positive, read as held: balances inverted, flagged, not checked', () {
      // Charges written positive and the balance owed (rising with them).
      final flipped = [for (final l in card) SynthLine(l.day, -l.signed, l.narration)];
      final r = run(synthCsv(flipped, shape: 'signed', opening: 500000, footer: false), held);
      expect(r.s.proved, isFalse);
      expect(signedOf(r.t), inverted); // the trap: every direction inverted
      expect(r.c.continuity.passed, isTrue);
      expect(r.s.directionNeedsConfirm, isTrue);
      expect(r.c.directionUnconfirmed, isTrue);
      expect(r.c.mode, ImportMode.matchOnly);
    });

    test('card whose balance is printed negative, read as owed (from the account type): flagged, not checked', () {
      final r = run(synthCsv(card, shape: 'signed', opening: -500000, footer: false), owed);
      expect(signedOf(r.t), inverted);
      expect(r.c.continuity.passed, isTrue);
      expect(r.s.directionNeedsConfirm, isTrue);
      expect(r.c.mode, ImportMode.matchOnly);
    });

    test('bank signed export with the wrong pick owed: the proof flips the sign, flagged, not checked', () {
      final month = synthMonth();
      final r = run(synthCsv(month, shape: 'signed', footer: false), owed);
      expect(r.s.proved, isTrue);
      expect(signedOf(r.t), [for (final l in month) -l.signed]);
      expect(r.s.directionNeedsConfirm, isTrue);
      expect(r.c.mode, ImportMode.matchOnly);
    });

    test('the owner confirms a direction: checked, and the confirmation is saved with the format', () {
      final month = synthMonth();
      final r = run(synthCsv(month, shape: 'signed', footer: false), held);
      expect(signedOf(r.t), [for (final l in month) l.signed]);
      expect(r.c.mode, ImportMode.matchOnly);
      final confirmed = r.s.mapping.confirmDirection();
      expect(checkStatement(r.t, mapping: confirmed, today: today).mode, ImportMode.checked);
      final back = StatementMapping.fromJson(jsonDecode(jsonEncode(confirmed.toJson())) as Map<String, Object?>);
      expect(back.directionConfirmed, isTrue);
      expect(back, confirmed);
      // Any change to what decides directions clears it.
      expect(confirmed.copyWith(negativeIsOut: false).directionConfirmed, isFalse);
      expect(confirmed.copyWith(balance: owed).directionConfirmed, isFalse);
      expect(confirmed.copyWith(inheritDate: true).directionConfirmed, isTrue);
    });

    test('money columns the proof filled need confirming; named columns and markers do not', () {
      const unnamed = 'Date,Particulars,Col A,Col B,Col C\n'
          '01/11/26,Opening,,,1000.00\n'
          '02/11/26,Thing one,250.00,,750.00\n'
          '03/11/26,Thing two,,100.00,850.00\n'
          '04/11/26,Thing three,50.00,,800.00\n';
      final p = run(unnamed, held);
      expect(p.s.proved, isTrue);
      expect(p.t.moneyFromHeaders, isFalse);
      expect(p.s.directionNeedsConfirm, isTrue);
      expect(p.c.mode, ImportMode.matchOnly);

      for (final shape in ['two', 'drcr', 'suffix']) {
        final r = run(synthCsv(synthMonth(), shape: shape, footer: false), held);
        expect(r.s.directionNeedsConfirm, isFalse, reason: shape);
        expect(r.c.mode, ImportMode.checked, reason: shape);
      }
    });
  });

  group('N2: inheritDate never makes a footer or a stray line a row', () {
    final m = StatementMapping(
      roles: const [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn],
      shape: DirectionShape.twoColumns,
      balance: held,
      inheritDate: true,
    );
    final withBalance = m.copyWith(roles: [...m.roles, ColumnRole.balance]);

    test('footer totals with no balance column end the table', () {
      final g = csv('Date,Narration,Debit,Credit\n'
          '01/11/26,Shop,250.00,\n'
          ',Food,10000.00,\n'
          '02/11/26,Fuel,15000.00,\n'
          ',Total debits,25250.00,\n'
          ',Total credits,,0.00\n');
      final t = readRows(g, 0, m);
      // Fix wave 3: with no balance column nothing inherits (the undated
      // "Food" line is an issue); the totals still end the table.
      expect(signedOf(t), [-25000, -1500000]);
      expect(t.issues, [const RowIssue(2, RowProblem.noDate)]);
      expect(t.endLine, 4);
    });

    test('with a balance column, an undated line without a balance is an issue', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/11/26,Shop,250.00,,750.00\n'
          ',Food,100.00,,650.00\n'
          ',Stray,25250.00,,\n');
      final t = readRows(g, 0, withBalance);
      expect(signedOf(t), [-25000, -10000]);
      expect(t.issues, [const RowIssue(3, RowProblem.noDate)]);
    });

    test('no narration, or right after a line that could not be read: an issue', () {
      final g = csv('Date,Narration,Debit,Credit\n'
          '01/11/26,Shop,250.00,\n'
          ',,100.00,\n'
          '02/11/26,Broken,1.234,\n'
          ',Food,100.00,\n');
      final t = readRows(g, 0, m);
      expect(signedOf(t), [-25000]);
      expect(t.issues.map((i) => (i.line, i.problem)), [
        (2, RowProblem.noDate),
        (3, RowProblem.badAmount),
        (4, RowProblem.noDate),
      ]);
    });
  });

  group('opening and closing lines count only at the ends', () {
    final m = StatementMapping(
      roles: const [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn],
      shape: DirectionShape.twoColumns,
      balance: held,
    );

    test('a payment between rows whose narration starts with the words is never swallowed', () {
      final g = csv('Date,Narration,Debit,Credit\n'
          '01/12/26,Shop,250.00,\n'
          '02/12/26,Closing bal of FD 1234 trf,,50000.00\n'
          '03/12/26,Food,100.00,\n');
      final t = readRows(g, 0, m);
      expect(t.printedClosing, isNull);
      expect(t.issues, [const RowIssue(2, RowProblem.balanceLineMidTable)]);
      expect(checkStatement(t, mapping: m, today: today).mode, ImportMode.matchOnly);
    });

    test('after the last row it is the closing balance; a newest-first opening at the end counts', () {
      final g = csv('Date,Narration,Debit,Credit\n'
          '03/12/26,Food,100.00,\n'
          '01/12/26,Shop,250.00,\n'
          '01/12/26,Opening Balance,,1000.00\n');
      final t = readRows(g, 0, m);
      expect(t.printedOpening, 100000);
      expect(t.issues, isEmpty);
    });

    test('a mid-table B/F with an amount and an empty balance cell gets its own reason', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/12/26,Shop,250.00,,750.00\n'
          ',Balance B/F,,750.00,\n'
          '03/12/26,Food,100.00,,650.00\n');
      final t = readRows(g, 0, m.copyWith(roles: [...m.roles, ColumnRole.balance]));
      expect(t.printedOpening, isNull);
      expect(t.issues, [const RowIssue(2, RowProblem.balanceLineMidTable)]);
      expect(signedOf(t), [-25000, -10000]);
    });

    test('a page B/F carrying the balance in the balance column is harmless', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/12/26,Shop,250.00,,750.00\n'
          ',Balance B/F,,,750.00\n'
          '03/12/26,Food,100.00,,650.00\n');
      final t = readRows(g, 0, m.copyWith(roles: [...m.roles, ColumnRole.balance]));
      expect(t.issues, isEmpty);
      expect(t.printedOpening, isNull);
    });
  });

  test('delimiter: a TSV of alternating widths beats a comma-heavy preamble', () {
    final preamble = [for (var i = 0; i < 12; i++) 'Acme Bank, Branch $i, Road $i, Some City, Some State, 100001'];
    final text = [
      ...preamble,
      // Same width as the address lines, so they make one long run with a date.
      'Printed on, 05/12/2026, 10:15, Page 1, of 1, Acme',
      'Date\tNarration\tDebit\tCredit',
      '01/11/26\tShop\t250.00',
      '02/11/26\tSalary\t\t50000.00',
      '03/11/26\tFood\t100.00',
      '04/11/26\tRefund\t\t20.00',
    ].join('\n');
    expect(sniffDelimiter(text), '\t');
  });

  test('a zoned time is dated on the region\'s day, wherever the device is', () {
    // 20:00 UTC is 01:30 the next day in India (+05:30), on any device.
    expect(parseDateText('2026-12-05T20:00:00Z'), const Day(2026, 12, 6));
    expect(parseDateText('2026-12-05T17:00:00Z'), const Day(2026, 12, 5));
    expect(parseDateText('2026-12-05 23:30:00+05:30'), const Day(2026, 12, 5));
    expect(parseDateText('2026-12-05 08:00:00-08:00'), const Day(2026, 12, 5));
    expect(parseDateText('2026-12-05 20:00:00-08:00'), const Day(2026, 12, 6));
    final utcRegion = Region(
      currency: 'X',
      amountPrefix: '',
      amountNumber: '',
      vocabulary: {},
      debitPhrases: [],
      creditPhrases: [],
      notPostedPhrases: [],
      futurePhrases: [],
      failedPhrases: [],
      reversalPhrases: [],
      referenceShape: RegExp(r'^$'),
      ifscShape: RegExp(r'^$'),
    );
    expect(parseDateText('2026-12-05T20:00:00Z', region: utcRegion), const Day(2026, 12, 5));
  });

  test('accountIdFor lives in money_ingestion: statements keys with the readings\' account id', () {
    expect(accountIdFor('acme', '2222'), 'acct:acme:2222');
    expect(accountIdFor(null, '2222'), 'acct:?:2222');
  });
}
