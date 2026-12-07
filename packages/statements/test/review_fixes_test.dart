// The F4a review's findings (`f4a-review.md`), one test or more each.
import 'dart:convert';
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/synth.dart';

const today = Day(2026, 12, 7);

Grid csv(String text) => readCsv(utf8.encode(text));

StatementTable readSuggested(Grid g, {int header = 0}) => readRows(g, header, suggestMapping(g, header, convention: BalanceConvention.held)!.mapping);

List<int> signedOf(StatementTable t) => [for (final r in t.rows) r.signedMinor];

const twoCols = StatementMapping(
  roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.balance],
  shape: DirectionShape.twoColumns, balance: BalanceConvention.held,
);

void main() {
  group('C2: amount lines before the first row are never dropped', () {
    test('a broken date on the first line is an issue and blocks checked', () {
      final g = csv('Date,Narration,Value Dt,Withdrawal,Deposit,Balance\n'
          '31/11/26,Rent,01/12/26,25000.00,,75000.00\n'
          '02/12/26,Shop,02/12/26,1000.00,,74000.00\n'
          '03/12/26,Food,03/12/26,500.00,,73500.00\n');
      final t = readSuggested(g);
      expect(t.issues, [const RowIssue(1, RowProblem.badDate)]);
      expect(checkStatement(t, mapping: suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping, today: today).mode, ImportMode.matchOnly);
    });

    test('an empty date cell on the first line, or after an undated note, is an issue', () {
      for (final first in [',Rent,25000.00,,75000.00', 'Statement start,,,,\n,Rent,25000.00,,75000.00']) {
        final g = csv('Date,Narration,Debit,Credit,Balance\n$first\n02/12/26,Shop,1000.00,,74000.00\n03/12/26,Food,500.00,,73500.00\n');
        final t = readRows(g, 0, twoCols);
        expect(t.issues.map((i) => i.problem), [RowProblem.noDate], reason: first);
        expect(checkStatement(t, mapping: twoCols, today: today).mode, ImportMode.matchOnly, reason: first);
      }
    });
  });

  group('I1: continuity checks the oldest row', () {
    test('one row with no opening balance is not checked; with one that leads in, it is', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n02/12/26,Shop,1000.00,,74000.00\n');
      final t = readRows(g, 0, twoCols);
      final c = checkContinuity(t.rows, convention: BalanceConvention.held);
      expect(c.passed, isFalse);
      expect(c.failed, isFalse);
      expect(checkStatement(t, mapping: twoCols, today: today).mode, ImportMode.matchOnly);
      // Swapped columns read the same one row: still not checked.
      final swapped = twoCols.copyWith(roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyIn, ColumnRole.moneyOut, ColumnRole.balance]);
      expect(checkStatement(readRows(g, 0, swapped), mapping: swapped, today: today).mode, ImportMode.matchOnly);
      expect(checkContinuity(t.rows, printedOpening: 7500000, convention: BalanceConvention.held).passed, isTrue);
      expect(checkContinuity(t.rows, printedOpening: 7500000, convention: BalanceConvention.held).openingChecked, isTrue);
      expect(checkContinuity(t.rows, printedOpening: 7300000, convention: BalanceConvention.held).failed, isTrue);
    });

    test('a printed opening found by label leads continuity in', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '02/12/26,Shop,1000.00,,74000.00\n'
          '03/12/26,Food,500.00,,73500.00\n'
          'Summary,,,,\n'
          'Opening,90000.00,,,\n');
      final t = readRows(g, 0, twoCols);
      final printed = findPrintedTotals(g, opening: 'Opening');
      expect(printed.opening, 9000000);
      final c = checkStatement(t, mapping: twoCols, today: today, printed: printed);
      expect(c.continuity.failed, isTrue);
      expect(c.mode, ImportMode.matchOnly);
    });
  });

  group('I2: totals that ran and failed block checked; one side does not pass', () {
    test('continuity passes but the printed closing disagrees: match only', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/12/26,Opening Balance,,,75000.00\n'
          '02/12/26,Shop,1000.00,,74000.00\n'
          '03/12/26,Food,500.00,,73500.00\n'
          '03/12/26,Closing Balance,,,99999.00\n');
      final t = readRows(g, 0, twoCols);
      final c = checkStatement(t, mapping: twoCols, today: today);
      expect(c.continuity.passed, isTrue);
      expect(c.totals!.failed, isTrue);
      expect(c.mode, ImportMode.matchOnly);
    });

    test('only total debits: not checked, even when it agrees', () {
      final g = csv('Date,Narration,Debit,Credit\n02/12/26,Shop,1000.00,\n03/12/26,Pay,,99999.00\nTotal debits,1000.00\n');
      final m = twoCols.copyWith(roles: twoCols.roles.sublist(0, 4));
      final t = readRows(g, 0, m);
      final printed = findPrintedTotals(g, totalOut: 'Total debits');
      expect(printed.totalOut, 100000);
      final c = checkStatement(t, mapping: m, today: today, printed: printed);
      expect(c.totals!.passed, isFalse);
      expect(c.totals!.failed, isFalse);
      expect(c.mode, ImportMode.matchOnly);
    });

    test('sums that would overflow fail', () {
      final rows = [
        for (var i = 0; i < 9300; i++)
          StatementRow(line: i, day: const Day(2026, 11, 1), direction: Direction.debit, amountMinor: 1000000000000000),
      ];
      final t = checkTotals(rows, const PrintedTotals(totalOut: 1, totalIn: 0), convention: BalanceConvention.held);
      expect(t.overflow, isTrue);
      expect(t.failed, isTrue);
    });
  });

  group('I3: opening and closing lines are never rows', () {
    test('with no balance column, their value comes from the amount cell', () {
      final g = csv('Date,Narration,Debit,Credit\n'
          '01/11/26,Opening Balance,,10000.00\n'
          '02/11/26,Shop,450.00,\n'
          '30/11/26,Closing Balance,,9550.00\n');
      final m = twoCols.copyWith(roles: twoCols.roles.sublist(0, 4));
      final t = readRows(g, 0, m);
      expect(signedOf(t), [-45000]);
      expect(t.printedOpening, 1000000);
      expect(t.printedClosing, 955000);
      expect(checkStatement(t, mapping: m, today: today).totals!.passed, isTrue);
    });

    test('with a balance column, a line that also has an amount is a payment', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n01/11/26,Opening balance adj,,5.00,100.00\n');
      expect(signedOf(readRows(g, 0, twoCols)), [500]);
    });
  });

  group('I4: ordinals in time order, the same in either file order', () {
    // The failed-UPI pattern: a debit, its reversal, the retry, one day.
    final day = [
      SynthLine(const Day(2026, 11, 2), -50000, 'UPI-ALPHA-alpha@okbank-612345678901-UPI'),
      SynthLine(const Day(2026, 11, 2), 50000, 'UPI REVERSAL-612345678901'),
      SynthLine(const Day(2026, 11, 2), -50000, 'UPI-BETA-beta@okbank-612345678902-UPI'),
    ];
    final withNeighbours = [SynthLine(const Day(2026, 11, 1), 100000, 'NEFT CR'), ...day, SynthLine(const Day(2026, 11, 3), -100, 'FEE')];

    Map<String, String?> keyToRef(List<SynthLine> lines, {required bool newestFirst, bool balance = true}) {
      final g = csv(synthCsv(lines, newestFirst: newestFirst, preamble: false, footer: false, balance: balance));
      final t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
      final c = checkContinuity(t.rows, convention: BalanceConvention.held);
      final keys = rowKeys('acct:acme:2222', t.rows, order: c.passed ? c.order : null);
      final refs = rowReferences(t.rows);
      return {for (var i = 0; i < keys.length; i++) keys[i]: '${refs[i]}|${t.rows[i].narration}'};
    }

    test('with a balance, both file orders give each row the same key', () {
      expect(keyToRef(withNeighbours, newestFirst: true), keyToRef(withNeighbours, newestFirst: false));
    });

    test('one day alone with no opening balance: both orders balance, so the order is unknown', () {
      // The limit of D4 (recorded in decisions): nothing tells the in-day
      // order; the key set is still the same, so nothing counts twice.
      final g = csv(synthCsv(day, preamble: false, footer: false));
      final t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
      expect(keyToRef(day, newestFirst: true).keys.toSet(), keyToRef(day, newestFirst: false).keys.toSet());
      expect(checkContinuity(t.rows.reversed.toList(), convention: BalanceConvention.held).passed, isTrue);
    });

    test('without a balance, dates set the order', () {
      expect(keyToRef(withNeighbours, newestFirst: true, balance: false), keyToRef(withNeighbours, newestFirst: false, balance: false));
    });

    test('days newest first with each day oldest first balances, with the same keys', () {
      final lines = [
        SynthLine(const Day(2026, 11, 1), 100000, 'NEFT CR'),
        SynthLine(const Day(2026, 11, 2), -50000, 'A'),
        SynthLine(const Day(2026, 11, 2), 20000, 'B'),
        SynthLine(const Day(2026, 11, 2), -7000, 'C'),
        SynthLine(const Day(2026, 11, 3), -100, 'FEE'),
      ];
      final g = csv(synthCsv(lines, preamble: false, footer: false));
      final asc = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping).rows;
      // Rebuild the file: days newest first, rows in a day oldest first.
      final byDay = <Day, List<StatementRow>>{};
      for (final r in asc) {
        byDay.putIfAbsent(r.day, () => []).add(r);
      }
      final mixed = [for (final d in byDay.keys.toList().reversed) ...byDay[d]!];
      final c = checkContinuity(mixed, convention: BalanceConvention.held);
      expect(c.passed, isTrue);
      expect(c.order, RowOrder.daysNewestFirstRowsOldestFirst);
      final keysMixed = rowKeys('a', mixed, order: c.order);
      final keysAsc = rowKeys('a', asc, order: RowOrder.oldestFirst);
      expect({for (var i = 0; i < mixed.length; i++) keysMixed[i]: mixed[i].narration},
          {for (var i = 0; i < asc.length; i++) keysAsc[i]: asc[i].narration});
    });
  });

  test('I5: a huge spreadsheet integer is not an amount (no wrap)', () {
    expect(amountFromNumber(184467440737095517), isNull);
    expect(readAmount(const NumberCell(184467440737095517)), isA<AmountBad>());
    expect(amountFromNumber(10000000000000), 1000000000000000);
    expect(amountFromNumber(10000000000001), isNull);
  });

  group('minor findings', () {
    test('a continuation of a line that could not be read does not join the row above', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/11/26,Good,10.00,,90.00\n'
          '02/11/26,Broken,1.234,,80.00\n'
          ',RRN 612345678901,,,\n');
      final t = readRows(g, 0, twoCols);
      expect(t.rows.single.narration, 'Good');
      expect(rowReferences(t.rows), [null]);
    });

    test('a page header repeated mid-table is skipped', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/11/26,a,10.00,,90.00\n'
          'Date,Narration,Debit,Credit,Balance\n'
          '02/11/26,b,10.00,,80.00\n');
      final t = readRows(g, 0, twoCols);
      expect(t.rows, hasLength(2));
      expect(t.repeatedHeaders, 1);
      expect(t.issues, isEmpty);
    });

    test('blank same-day date cells: an issue, or the date above when the mapping says so', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '01/11/26,a,10.00,,90.00\n'
          ',b,10.00,,80.00\n'
          '02/11/26,c,10.00,,70.00\n');
      final t = readRows(g, 0, twoCols);
      expect(t.issues, [const RowIssue(2, RowProblem.noDate)]);
      final inherit = readRows(g, 0, twoCols.copyWith(inheritDate: true));
      expect(inherit.issues, isEmpty);
      expect([for (final r in inherit.rows) r.day], [const Day(2026, 11, 1), const Day(2026, 11, 1), const Day(2026, 11, 2)]);
      expect(checkContinuity(inherit.rows, convention: BalanceConvention.held).passed, isTrue);
    });

    test('an unlabelled balance line at the top of a newest-first file is not its opening', () {
      final g = csv('Date,Narration,Debit,Credit,Balance\n'
          '03/11/26,,,,70.00\n'
          '03/11/26,c,10.00,,70.00\n'
          '02/11/26,b,10.00,,80.00\n'
          '01/11/26,a,10.00,,90.00\n'
          '01/11/26,,,,100.00\n');
      final t = readRows(g, 0, twoCols);
      expect(t.leadingBalance, 7000);
      expect(t.trailingBalance, 10000);
      final c = checkContinuity(t.rows, leadingBalance: t.leadingBalance, trailingBalance: t.trailingBalance, convention: BalanceConvention.held);
      expect(c.passed, isTrue);
      expect(c.openingChecked, isTrue);
      expect(c.order, RowOrder.newestFirst);
    });

    test('a phone-number UPI id is not an RRN', () {
      final rows = [
        StatementRow(line: 1, day: const Day(2026, 11, 1), direction: Direction.debit, amountMinor: 100, narration: 'UPI-PERSON-919876543210@okbank-PAY'),
      ];
      expect(rowReferences(rows), [null]);
    });

    test('suggestMapping never returns a mapping readRows refuses', () {
      final g = csv('Date,Narration,Col A,Col B\n01/11/26,a,1.00,7.00\n02/11/26,b,2.00,3.00\n03/11/26,c,4.00,1.00\n');
      final s = suggestMapping(g, 0, convention: BalanceConvention.held);
      expect(s, isNull);
    });

    test('numericColumns stops at its limit and samples the first lines', () {
      final header = [for (var i = 0; i < 20; i++) 'C$i'].join(',');
      final line = [for (var i = 0; i < 20; i++) '$i.00'].join(',');
      final g = csv('$header\n${List.filled(5, line).join('\n')}\n');
      expect(numericColumns(g, 0, limit: 9), hasLength(9));
      expect(proveMapping(g, 0, const StatementMapping(roles: [], shape: DirectionShape.twoColumns, balance: BalanceConvention.held)), isNull);
    });

    test('a damaged saved mapping throws; totals can be cleared', () {
      final good = const StatementMapping(
        roles: [ColumnRole.date, ColumnRole.amount],
        shape: DirectionShape.signed,
        totals: TotalsLabels(opening: 'opening'), balance: BalanceConvention.held,
      ).toJson();
      expect(StatementMapping.fromJson(good).balance, BalanceConvention.held);
      for (final change in <Map<String, Object?>>[
        {'negativeIsOut': 'yes'},
        {'balance': 'sideways'},
        {'balance': null},
        {'inheritDate': 1},
        {'totals': 'x'},
        {'totals': {'opening': 3}},
      ]) {
        expect(() => StatementMapping.fromJson({...good, ...change}), throwsA(isA<StatementException>()), reason: '$change');
      }
      expect(StatementMapping.fromJson(good).copyWith(clearTotals: true).totals, isNull);
    });

    test('zoned times are read as the region\'s day of that instant (India, +05:30)', () {
      expect(parseDateText('2026-12-05T20:00:00Z'), const Day(2026, 12, 6));
      expect(parseDateText('2026-12-05 23:30:00+05:30'), const Day(2026, 12, 5));
      expect(parseDateText('05/12/2026 11:30 PM +0530'), const Day(2026, 12, 5));
      expect(parseDateText('2026-12-05 25:00:00Z'), isNull);
      expect(parseDateText('2026-12-05 23:30'), const Day(2026, 12, 5)); // no zone: the written day
    });

    test('CSV: padded rows, a stray byte, comma-heavy preamble lines', () {
      final padded = 'a,b,c${List.filled(300, ',').join()}\n';
      expect(readCsv(utf8.encode(padded)).rows.single, hasLength(3));
      final stray = [...utf8.encode('Date,Amount\n01/11/26,₹1,200.00\n'), 0xFF];
      expect(decodeStatementText(stray), contains('₹'));
      const tsv = 'Acme Bank, Branch One, Some Road, Some City\n'
          'Customer, Flat 1, Block 2, Some City\n'
          'Date\tNarration\tAmount\tBalance\n'
          '01/11/26\tA\t1.00\t9.00\n'
          '02/11/26\tB\t2.00\t7.00\n';
      expect(sniffDelimiter(tsv), '\t');
    });

    test('UTF-16 with a lone surrogate does not throw', () {
      expect(decodeStatementText([0xFF, 0xFE, 0x00, 0xD8, 0x41, 0x00]), hasLength(2));
    });

    test('redacted toString', () {
      expect('${const Day(2026, 11, 5)}', 'Day');
      expect('${const AmountValue(12345)}', 'AmountValue');
    });
  });

  group('open questions settled in F4a', () {
    test('Q2: a debit and its reversal keep a shared RRN; the same direction twice drops it', () {
      StatementRow r(Direction d, String n) =>
          StatementRow(line: 1, day: const Day(2026, 11, 2), direction: d, amountMinor: 50000, narration: n);
      expect(rowReferences([r(Direction.debit, 'UPI 612345678901'), r(Direction.credit, 'REV 612345678901')]),
          ['612345678901', '612345678901']);
      expect(rowReferences([r(Direction.debit, 'UPI 612345678901'), r(Direction.debit, 'UPI 612345678901')]), [null, null]);
    });

    test('Q3: dates all 12 or less are flagged; the printed period, then the smaller span, break the tie', () {
      String file(List<String> dates) =>
          'Date,Narration,Debit,Credit\n${[for (final d in dates) '$d,x,1.00,'].join('\n')}\n';
      // Day first spans 1–3 Feb; month first spans 2 Jan–2 Mar.
      final g = csv(file(['01/02/2026', '02/02/2026', '03/02/2026']));
      final s = suggestMapping(g, 0, convention: BalanceConvention.held)!;
      expect(s.dateOrderAmbiguous, isTrue);
      expect(s.mapping.dateOrder, DateOrder.dayFirst);
      // Month first spans 2–4 Jan; day first 1 Feb–1 Apr: the smaller span wins.
      expect(suggestMapping(csv(file(['01/02/2026', '01/03/2026', '01/04/2026'])), 0, convention: BalanceConvention.held)!.mapping.dateOrder, DateOrder.monthFirst);
      // The printed period decides when it can.
      final within = suggestMapping(g, 0, period: (const Day(2026, 1, 1), const Day(2026, 3, 31)), convention: BalanceConvention.held)!;
      expect(within.mapping.dateOrder, DateOrder.dayFirst);
      // The span says month first (2–3 Jan); the period (Feb–Mar) says day
      // first (1 Feb, 1 Mar), and wins.
      final two = csv(file(['01/02/2026', '01/03/2026']));
      expect(suggestMapping(two, 0, convention: BalanceConvention.held)!.mapping.dateOrder, DateOrder.monthFirst);
      final byPeriod = suggestMapping(two, 0, period: (const Day(2026, 2, 1), const Day(2026, 3, 31)), convention: BalanceConvention.held)!;
      expect(byPeriod.mapping.dateOrder, DateOrder.dayFirst);
      expect(byPeriod.dateOrderAmbiguous, isTrue);
      // A day over 12 is evidence: not ambiguous.
      expect(suggestMapping(csv(file(['13/02/2026', '02/02/2026'])), 0, convention: BalanceConvention.held)!.dateOrderAmbiguous, isFalse);
      // Same day either way (05/05): not ambiguous.
      expect(suggestMapping(csv(file(['05/05/2026'])), 0, convention: BalanceConvention.held)!.dateOrderAmbiguous, isFalse);
    });

    test('Q6: bare DR, CR, BAL and CHQNO headers; a rail "Type" column is not Dr/Cr', () {
      final roles = suggestRoles([for (final h in ['Date', 'Particulars', 'Chqno', 'DR', 'CR', 'BAL', 'Type']) TextCell(h)]);
      expect(roles, [
        ColumnRole.date,
        ColumnRole.narration,
        ColumnRole.reference,
        ColumnRole.moneyOut,
        ColumnRole.moneyIn,
        ColumnRole.balance,
        ColumnRole.ignore,
      ]);
      expect(suggestRoles([TextCell('Dr/Cr')]), [ColumnRole.drCr]);
      // A Dr/Cr-named column holding rail names is dropped from the mapping.
      final g = csv('Date,Narration,Amount,Dr/Cr\n01/11/26,a,-1.00,UPI\n02/11/26,b,2.00,NEFT\n');
      final m = suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping;
      expect(m.shape, DirectionShape.signed);
      expect(m.columnOf(ColumnRole.drCr), isNull);
    });
  });

  test('statementRows keys with the same account id the readings give', () {
    final g = csv(synthCsv(synthMonth()));
    final t = readRows(g, 4, suggestMapping(g, 4, convention: BalanceConvention.held)!.mapping);
    final out = statementRows(rows: t.rows, formatId: 'f', formatName: 'F', institutionId: 'acme', accountLast4: '2222', mode: ImportMode.checked);
    expect([for (final e in out) e.$1.id], [for (final k in rowKeys('acct:acme:2222', t.rows)) statementMessageId(k)]);
  });

  test('grid-level fuzz: odd numbers and dates never throw or give a bad amount', () {
    final rnd = Random(3);
    final values = <Cell>[
      const NumberCell(double.nan),
      const NumberCell(double.infinity),
      const NumberCell(-1e300),
      const NumberCell(184467440737095517),
      const NumberCell(-45.5),
      const NumberCell(0.005),
      const NumberCell(45000),
      const DateCell(2026, 2, 30),
      const DateCell(2026, 11, 5),
      const TextCell('1,00,000.00 Dr'),
      const TextCell(''),
      const TextCell('Opening Balance'),
    ];
    for (var n = 0; n < 300; n++) {
      final rows = <List<Cell>>[
        [const TextCell('Date'), const TextCell('Narration'), const TextCell('Debit'), const TextCell('Credit'), const TextCell('Balance')],
        for (var i = 0; i < 1 + rnd.nextInt(12); i++) [for (var c = 0; c < 5; c++) values[rnd.nextInt(values.length)]],
      ];
      final g = Grid(StatementFileKind.xls, rows, date1904: rnd.nextBool());
      final s = suggestMapping(g, 0, convention: BalanceConvention.held);
      if (s == null) continue;
      final t = readRows(g, 0, s.mapping);
      for (final r in t.rows) {
        expect(r.amountMinor, inInclusiveRange(1, 1000000000000000));
      }
      checkStatement(t, mapping: s.mapping, today: today);
      rowKeys('a', t.rows);
    }
  });
}
