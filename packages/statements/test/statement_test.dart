import 'dart:convert';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_statements/money_statements.dart';
import 'package:test/test.dart';

import 'support/synth.dart';

const today = Day(2026, 12, 7);

/// [csv] read, header found, mapping suggested, rows read.
({Grid grid, int header, StatementMapping mapping, StatementTable table}) read(String csv) {
  final grid = readCsv(utf8.encode(csv));
  final header = detectHeaderRow(grid)!;
  final mapping = suggestMapping(grid, header, convention: BalanceConvention.held)!.mapping;
  return (grid: grid, header: header, mapping: mapping, table: readRows(grid, header, mapping));
}

List<int> signedOf(StatementTable t) => [for (final r in t.rows) r.signedMinor];

void main() {
  final month = synthMonth();
  final expected = [for (final l in month) l.signed];

  group('header detection', () {
    test('the first row of three text cells with a dated row under it, past the preamble', () {
      final r = read(synthCsv(month));
      expect(r.header, 4);
      expect(r.mapping.roles, [
        ColumnRole.date,
        ColumnRole.narration,
        ColumnRole.reference,
        ColumnRole.valueDate,
        ColumnRole.moneyOut,
        ColumnRole.moneyIn,
        ColumnRole.balance,
      ]);
      expect(r.mapping.shape, DirectionShape.twoColumns);
    });

    test('a separator row under the header is skipped', () {
      final r = read(synthCsv(month, separatorRow: true));
      expect(r.header, 4);
      expect(signedOf(r.table), expected);
    });

    test('no preamble: the header is the first row', () {
      expect(read(synthCsv(month, preamble: false)).header, 0);
    });

    test('no dated rows under any header: none found', () {
      final g = readCsv(utf8.encode('Date,Narration,Amount\nfoo,bar,baz\n'));
      expect(detectHeaderRow(g), isNull);
    });

    test('preamble hints: masked account digits and the printed period', () {
      final r = read(synthCsv(month));
      final hints = readPreamble(r.grid, r.header);
      expect(hints.last4, '2222');
      expect(hints.period, (const Day(2026, 11, 1), const Day(2026, 11, 30)));
    });
  });

  group('direction shapes', () {
    for (final shape in ['two', 'drcr', 'suffix', 'signed']) {
      test('$shape: suggested, read and continuous', () {
        final r = read(synthCsv(month, shape: shape));
        expect(r.mapping.isValid, isTrue);
        expect(r.table.issues, isEmpty);
        expect(signedOf(r.table), expected);
        expect(checkContinuity(r.table.rows, convention: BalanceConvention.held).passed, isTrue);
      });
    }

    test('TSV and semicolon files read the same rows', () {
      for (final d in ['\t', ';', '|']) {
        final r = read(synthCsv(month, shape: 'signed', delimiter: d, indian: false));
        expect(signedOf(r.table), expected, reason: d);
      }
    });

    test('suggested shapes', () {
      expect(read(synthCsv(month, shape: 'drcr')).mapping.shape, DirectionShape.amountWithDrCrColumn);
      expect(read(synthCsv(month, shape: 'suffix')).mapping.shape, DirectionShape.amountWithSuffix);
      expect(read(synthCsv(month, shape: 'signed')).mapping.shape, DirectionShape.signed);
    });

    group('card files with an owed balance (C1)', () {
      // A card month: charges are money out, the bill payment money in; the
      // balance is what is owed, so it rises with each charge.
      final card = [
        SynthLine(const Day(2026, 11, 3), -45000, 'ACME STORE SOMECITY'),
        SynthLine(const Day(2026, 11, 9), -120000, 'ACME FUEL SOMECITY'),
        SynthLine(const Day(2026, 11, 15), 300000, 'PAYMENT RECEIVED THANK YOU'),
        SynthLine(const Day(2026, 11, 20), -9900, 'ACME STREAMING'),
      ];
      // Owed ₹5,000 at the start: held -5,000.
      String cardCsv(String shape, {bool positiveCharges = false}) {
        if (!positiveCharges) return synthCsv(card, shape: shape, opening: -500000, owed: true, footer: false);
        // Charges written positive and payments negative, the balance owed:
        // the same figures as the held balance of the sign-flipped lines.
        final flipped = [for (final l in card) SynthLine(l.day, -l.signed, l.narration)];
        return synthCsv(flipped, shape: shape, opening: 500000, footer: false);
      }

      List<int> owedRead(String csv) {
        final grid = readCsv(utf8.encode(csv));
        final h = detectHeaderRow(grid)!;
        final s = suggestMapping(grid, h, convention: BalanceConvention.owed)!;
        expect(s.mapping.balance, BalanceConvention.owed);
        final t = readRows(grid, h, s.mapping);
        final c = checkStatement(t, mapping: s.mapping, today: today);
        expect(c.mode, ImportMode.checked);
        return signedOf(t);
      }

      final truth = [for (final l in card) l.signed];

      test('Debit/Credit columns: charges are money out', () {
        expect(owedRead(cardCsv('two')), truth);
      });

      test('a Dr/Cr suffix: Dr charges are money out', () {
        expect(owedRead(cardCsv('suffix')), truth);
      });

      test('a signed column with positive charges: the sign is proved under the owed convention', () {
        final grid = readCsv(utf8.encode(cardCsv('signed', positiveCharges: true)));
        final h = detectHeaderRow(grid)!;
        final s = suggestMapping(grid, h, convention: BalanceConvention.owed)!;
        expect(s.mapping.negativeIsOut, isFalse);
        expect(signedOf(readRows(grid, h, s.mapping)), truth);
      });

      test('read as held, a card file never passes with directions swapped', () {
        for (final shape in ['two', 'suffix']) {
          final grid = readCsv(utf8.encode(cardCsv(shape)));
          final h = detectHeaderRow(grid)!;
          final s = suggestMapping(grid, h, convention: BalanceConvention.held)!;
          // The header words and the markers stand: Debit stays money out,
          // Dr stays a debit; the balances do not follow, so match only.
          expect(s.proved, isFalse, reason: shape);
          final t = readRows(grid, h, s.mapping);
          expect(signedOf(t), truth, reason: shape);
          final c = checkStatement(t, mapping: s.mapping, today: today);
          expect(c.continuity.failed, isTrue, reason: shape);
          expect(c.mode, ImportMode.matchOnly, reason: shape);
        }
      });

      test('a Dr/Cr marker wins over negativeIsOut', () {
        const csv = 'Date,Narration,Amount\n01/11/26,a,100.00 Dr\n02/11/26,b,50.00 Cr\n03/11/26,c,-20.00\n';
        final g = readCsv(utf8.encode(csv));
        for (final neg in [true, false]) {
          final m = StatementMapping(
            roles: const [ColumnRole.date, ColumnRole.narration, ColumnRole.amount],
            shape: DirectionShape.signed,
            negativeIsOut: neg, balance: BalanceConvention.held,
          );
          final t = readRows(g, 0, m);
          expect(signedOf(t).sublist(0, 2), [-10000, 5000], reason: 'negativeIsOut $neg');
          expect(t.rows[2].direction, neg ? Direction.debit : Direction.credit);
        }
      });
    });

    test('unlabelled money columns are proved by continuity', () {
      const csv = 'Date,Particulars,Col A,Col B,Col C\n'
          '01/11/26,Opening,,,1000.00\n'
          '02/11/26,Thing one,250.00,,750.00\n'
          '03/11/26,Thing two,,100.00,850.00\n'
          '04/11/26,Thing three,50.00,,800.00\n';
      final g = readCsv(utf8.encode(csv));
      final h = detectHeaderRow(g)!;
      final m = suggestMapping(g, h, convention: BalanceConvention.held)!.mapping;
      expect(m.roles, [ColumnRole.date, ColumnRole.narration, ColumnRole.moneyOut, ColumnRole.moneyIn, ColumnRole.balance]);
      final t = readRows(g, h, m);
      expect(t.leadingBalance, 100000); // a dated line with a balance and no amount, before any row
      expect(signedOf(t), [-25000, 10000, -5000]);
    });

    test('both columns filled, missing Dr/Cr and a bad amount are row issues', () {
      const csv = 'Date,Narration,Withdrawal,Deposit,Balance\n'
          '01/11/26,a,10.00,5.00,100.00\n'
          '02/11/26,b,1.234,,100.00\n'
          '03/11/26,c,10.00,,90.00\n';
      final g = readCsv(utf8.encode(csv));
      final t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
      expect(t.issues, [const RowIssue(1, RowProblem.bothDirections), const RowIssue(2, RowProblem.badAmount)]);
      expect(t.rows.single.line, 3);

      const drcr = 'Date,Narration,Amount,Dr/Cr\n01/11/26,a,10.00,?\n';
      final g2 = readCsv(utf8.encode(drcr));
      const m = StatementMapping(
        roles: [ColumnRole.date, ColumnRole.narration, ColumnRole.amount, ColumnRole.drCr],
        shape: DirectionShape.amountWithDrCrColumn, balance: BalanceConvention.held,
      );
      expect(readRows(g2, 0, m).issues, [const RowIssue(1, RowProblem.noDirection)]);
    });
  });

  group('dates in the file', () {
    for (final style in ['dd/mm/yy', 'dd/mm/yyyy', 'dd-mm-yyyy', 'dd.mm.yyyy', 'dd-mmm-yyyy', 'dd mmm yy', 'yyyy-mm-dd']) {
      test(style, () {
        final r = read(synthCsv(month, dateStyle: style));
        expect([for (final row in r.table.rows) row.day], [for (final l in month) l.day]);
      });
    }

    test('month-first files are found by a second part over 12', () {
      final r = read(synthCsv(month, dateStyle: 'mm/dd/yyyy'));
      expect(r.mapping.dateOrder, DateOrder.monthFirst);
      expect([for (final row in r.table.rows) row.day], [for (final l in month) l.day]);
    });

    test('all parts 12 or less: day first (the region default); continuity cannot tell', () {
      final early = [for (final l in month.where((l) => l.day.day <= 12)) l];
      final r = read(synthCsv(early, dateStyle: 'dd/mm/yyyy'));
      expect(r.mapping.dateOrder, DateOrder.dayFirst);
      expect(r.table.rows.first.day, const Day(2026, 11, 1));
    });

    test('value dates are read', () {
      final r = read(synthCsv(month));
      expect(r.table.rows.first.valueDay, const Day(2026, 11, 1));
    });
  });

  group('multi-line narrations, blanks, footer', () {
    const csv = 'Date,Narration,Ref,Debit,Credit,Balance\n'
        '01/11/26,Opening Balance,,,,1000.00\n'
        '02/11/26,UPI-ACME STORE-acme,123,100.00,,900.00\n'
        ',store@okbank-PAYMENT,,,,\n'
        ',FOR GROCERIES,,,,\n'
        '\n'
        '********,***,,,,\n'
        '03/11/26,ZERO LINE,,0.00,,900.00\n'
        '04/11/26,NEFT CR,,,50.00,950.00\n'
        'Closing Balance,,,,,950.00\n'
        'Total,,,100.00,50.00,\n'
        'This is a computer generated statement.\n'
        '05/11/26,After the end,,10.00,,940.00\n';
    late StatementTable t;
    setUp(() {
      final g = readCsv(utf8.encode(csv));
      t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
    });

    test('continuation lines join the narration', () {
      expect(t.rows.first.narration, 'UPI-ACME STORE-acme store@okbank-PAYMENT FOR GROCERIES');
      expect(t.continuationLines, 2);
    });

    test('opening and closing lines are balances, not rows; zero rows skipped and counted', () {
      expect(t.printedOpening, 100000);
      expect(t.printedClosing, 95000);
      expect(t.zeroRows, 1);
      expect(signedOf(t), [-10000, 5000]);
    });

    test('the footer ends the table; a dated row after it is an issue', () {
      expect(t.endLine, 10);
      expect(t.issues, [const RowIssue(12, RowProblem.afterEnd)]);
    });

    test('a broken date with amounts is an issue, not the end', () {
      const broken = 'Date,Narration,Debit,Credit,Balance\n'
          '01/11/26,a,10.00,,90.00\n'
          '32/11/26,b,10.00,,80.00\n'
          '03/11/26,c,10.00,,70.00\n';
      final g = readCsv(utf8.encode(broken));
      final t = readRows(g, 0, suggestMapping(g, 0, convention: BalanceConvention.held)!.mapping);
      expect(t.issues, [const RowIssue(2, RowProblem.badDate)]);
      expect(t.rows.length, 2);
    });
  });

  group('balance continuity', () {
    test('ascending passes; opening and closing derived', () {
      final r = read(synthCsv(month));
      final c = checkContinuity(r.table.rows, convention: BalanceConvention.held);
      expect(c.passed, isTrue);
      expect(c.oldestFirst, isTrue);
      expect(c.opening, 1000000);
      expect(c.closing, 1000000 + expected.fold(0, (a, b) => a + b));
    });

    test('descending (newest first) passes', () {
      final r = read(synthCsv(month, newestFirst: true));
      final c = checkContinuity(r.table.rows, convention: BalanceConvention.held);
      expect(c.passed, isTrue);
      expect(c.oldestFirst, isFalse);
      expect(c.opening, 1000000);
    });

    test('overdraft: a Dr balance is negative', () {
      final r = read(synthCsv(month, opening: -200000));
      expect(r.table.rows.first.balanceMinor, -200000 + 5000000);
      final c = checkContinuity(r.table.rows, convention: BalanceConvention.held);
      expect(c.passed, isTrue);
      expect(c.opening, -200000);
      final low = read(synthCsv([SynthLine(const Day(2026, 11, 3), -300000, 'ATM')], opening: 100000, footer: false));
      expect(low.table.rows.single.balanceMinor, -200000);
      expect(checkContinuity(low.table.rows, printedOpening: 100000, convention: BalanceConvention.held).passed, isTrue);
    });

    test('one broken row is found, in date order either way', () {
      for (final newestFirst in [false, true]) {
        final good = synthCsv(month, newestFirst: newestFirst);
        final csv = good.replaceFirst('"10,000.00"', '"10,000.01"');
        expect(csv, isNot(good));
        final r = read(csv);
        final c = checkContinuity(r.table.rows, convention: BalanceConvention.held);
        expect(c.passed, isFalse, reason: 'newestFirst $newestFirst');
        final bad = r.table.rows.firstWhere((row) => row.amountMinor == 1000001);
        // Oldest first, the broken row itself fails; newest first, read in date
        // order, so does it.
        expect(c.firstBadLine, bad.line, reason: 'newestFirst $newestFirst');
      }
    });

    test('a printed opening that does not lead in fails', () {
      final r = read(synthCsv(month, preamble: false, footer: false));
      expect(checkContinuity(r.table.rows, printedOpening: 1000000, convention: BalanceConvention.held).passed, isTrue);
      expect(checkContinuity(r.table.rows, printedOpening: 999999, convention: BalanceConvention.held).passed, isFalse);
    });

    test('no balance column: not checked', () {
      final r = read(synthCsv(month, balance: false));
      final c = checkContinuity(r.table.rows, convention: BalanceConvention.held);
      expect(c.passed, isFalse);
      expect(c.rowsWithoutBalance, month.length);
    });
  });

  group('printed totals and mode', () {
    test('opening + in - out = closing, and the sums', () {
      final r = read(synthCsv(month, balance: false));
      final printed = findPrintedTotals(r.grid, opening: 'Opening Balance', closing: 'Closing Bal', totalOut: 'Debits', totalIn: 'Credits');
      expect(printed.opening, 1000000);
      final t = checkTotals(r.table.rows, printed, convention: BalanceConvention.held);
      expect(t.passed, isTrue);
      expect(t.balanceChecked && t.sumsChecked, isTrue);
      final wrong = checkTotals(r.table.rows, PrintedTotals(opening: printed.opening, closing: printed.closing! + 1), convention: BalanceConvention.held);
      expect(wrong.passed, isFalse);
      expect(wrong.balanceFailed, isTrue);
      expect(checkTotals(r.table.rows, const PrintedTotals(), convention: BalanceConvention.held).passed, isFalse);
    });

    test('checked with continuity; checked with totals and no balance; else match only', () {
      final withBalance = read(synthCsv(month));
      expect(checkStatement(withBalance.table, mapping: withBalance.mapping, today: today).mode, ImportMode.checked);

      final noBalance = read(synthCsv(month, balance: false));
      expect(checkStatement(noBalance.table, mapping: noBalance.mapping, today: today).mode, ImportMode.matchOnly);
      final printed = findPrintedTotals(noBalance.grid, totalOut: 'Debits', totalIn: 'Credits');
      expect(checkStatement(noBalance.table, mapping: noBalance.mapping, today: today, printed: printed).mode, ImportMode.checked);
    });

    test('shape: dates out of order, a future row, outside the printed period', () {
      final mixed = [month[0], month[5], month[3]];
      final r = read(synthCsv(mixed, footer: false));
      expect(checkShape(r.table, today: today).problems.map((p) => p.$2), [ShapeProblem.datesOutOfOrder]);
      final future = read(synthCsv(month, footer: false));
      final s = checkShape(future.table, today: const Day(2026, 11, 20));
      expect(s.problems.map((p) => p.$2), [ShapeProblem.futureDate]);
      final outside = checkShape(future.table, today: today, period: (const Day(2026, 11, 2), const Day(2026, 11, 30)));
      expect(outside.problems.map((p) => p.$2), [ShapeProblem.outsidePeriod]);
      expect(checkStatement(future.table, mapping: future.mapping, today: const Day(2026, 11, 20)).mode, ImportMode.matchOnly);
    });
  });

  group('mapping JSON', () {
    test('round trip, v2', () {
      final m = StatementMapping(
        roles: const [ColumnRole.date, ColumnRole.narration, ColumnRole.amount, ColumnRole.balance],
        dateOrder: DateOrder.monthFirst,
        shape: DirectionShape.signed,
        negativeIsOut: false,
        totals: const TotalsLabels(opening: 'opening balance', closing: 'closing balance'), balance: BalanceConvention.held,
      );
      final j = jsonDecode(jsonEncode(m.toJson())) as Map<String, Object?>;
      expect(j['v'], 2);
      expect(StatementMapping.fromJson(j), m);
    });

    test('other versions and damaged values are refused', () {
      for (final j in <Map<String, Object?>>[
        {'v': 1, 'roles': [], 'dateOrder': 'dayFirst', 'shape': 'signed'},
        {'v': 2, 'roles': ['nope'], 'dateOrder': 'dayFirst', 'shape': 'signed'},
        {'v': 2, 'roles': 'x', 'dateOrder': 'dayFirst', 'shape': 'signed'},
        {'v': 2, 'roles': [], 'dateOrder': 'dayFirst', 'shape': 'sideways'},
      ]) {
        expect(() => StatementMapping.fromJson(j), throwsA(isA<StatementException>()));
      }
    });

    test('an invalid mapping is refused by the reader', () {
      final g = readCsv(utf8.encode(synthCsv(month)));
      expect(() => readRows(g, 4, const StatementMapping(roles: [ColumnRole.narration], shape: DirectionShape.signed, balance: BalanceConvention.held)),
          throwsA(isA<StatementException>()));
    });
  });

  group('row keys', () {
    const account = 'acct:acme:2222';

    test('same rows from CSV and from an XLS-shaped grid give the same keys', () {
      final csv = read(synthCsv(month));
      // The same statement as an XLS reader gives it: date cells, numbers.
      var bal = 1000000;
      final xlsRows = <List<Cell>>[
        [const TextCell('Date'), const TextCell('Narration'), const TextCell('Chq./Ref.No.'), const TextCell('Value Dt'),
          const TextCell('Withdrawal Amt.'), const TextCell('Deposit Amt.'), const TextCell('Closing Balance')],
        for (final l in month)
          () {
            bal += l.signed;
            return <Cell>[
              DateCell(l.day.year, l.day.month, l.day.day),
              TextCell(l.narration),
              l.ref.isEmpty ? Cell.empty : NumberCell(int.tryParse(l.ref) ?? 0),
              NumberCell(46331 + l.day.day - 5),
              l.signed < 0 ? NumberCell(-l.signed / 100) : Cell.empty,
              l.signed > 0 ? NumberCell(l.signed / 100) : Cell.empty,
              NumberCell(bal / 100),
            ];
          }(),
      ];
      final grid = Grid(StatementFileKind.xls, xlsRows);
      final header = detectHeaderRow(grid)!;
      final m = suggestMapping(grid, header, convention: BalanceConvention.held)!.mapping;
      final xls = readRows(grid, header, m);
      expect(checkContinuity(xls.rows, convention: BalanceConvention.held).passed, isTrue);
      expect(rowKeys(account, xls.rows), rowKeys(account, csv.table.rows));
      // And a different format of the same rows (signed, newest first).
      final other = read(synthCsv(month, shape: 'signed', newestFirst: true, dateStyle: 'dd-mmm-yyyy'));
      expect(rowKeys(account, other.table.rows).toSet(), rowKeys(account, csv.table.rows).toSet());
    });

    test('identical rows get ordinals, so two equal payments stay two', () {
      final r = read(synthCsv(month, balance: false));
      final keys = rowKeys(account, r.table.rows);
      // Rows 1 and 2 are two ₹450 payments on one day.
      expect(keys[1], isNot(keys[2]));
      expect(keys.toSet().length, keys.length);
      // The same pair in another file, newest first, gives the same two keys.
      final again = read(synthCsv(month, balance: false, newestFirst: true));
      expect(rowKeys(account, again.table.rows).toSet(), keys.toSet());
    });

    test('overlapping months share the keys of shared rows', () {
      final both = read(synthCsv(month)).table.rows;
      final firstHalf = read(synthCsv(month.sublist(0, 5))).table.rows;
      expect(rowKeys(account, both).sublist(0, 5), rowKeys(account, firstHalf));
    });

    test('the account and every field are in the key; narration is not', () {
      final r = read(synthCsv(month)).table.rows;
      expect(rowKeys('acct:acme:3333', r), isNot(rowKeys(account, r)));
      final renamed = [for (final row in r) row.withNarration('something else')];
      expect(rowKeys(account, renamed), rowKeys(account, r));
      expect(statementMessageId('ab'), 'stmt:ab');
      expect(statementRowKey('stmt:ab'), 'ab');
      expect(statementRowKey('sms:1'), isNull);
      expect(rowKeys(account, r).first, hasLength(32));
    });
  });

  group('references (D7)', () {
    test('an RRN in the narration, else the reference column without leading zeros', () {
      final refs = rowReferences(read(synthCsv(month)).table.rows);
      expect(refs[0], 'AXN0000012345');
      expect(refs[1], '612345678901');
      expect(refs[2], '612345678902');
      expect(refs[3], isNull); // a column of zeros
      expect(refs[4], 'ACMEMF00012345678');
      expect(refs[5], isNull);
      expect(refs[7], 'CC0000002391');
    });

    test('a value on two rows of one file is no reference', () {
      final twice = [...month, SynthLine(const Day(2026, 11, 29), -150000, 'ACH D- ACME MUTUAL FUND-ACMEMF00012345678', 'ACMEMF00012345678')];
      final refs = rowReferences(read(synthCsv(twice)).table.rows);
      expect(refs[4], isNull);
      expect(refs[8], isNull);
      expect(refs[1], '612345678901');
    });

    test('an IFSC is not a reference', () {
      final rows = [
        StatementRow(line: 1, day: const Day(2026, 11, 1), direction: Direction.debit, amountMinor: 100, referenceCell: 'ABCD0123456'),
      ];
      expect(rowReferences(rows), [null]);
    });
  });

  group('format signature', () {
    test('from the header words, case and spacing aside, and the file kind', () {
      List<Cell> h(List<String> s) => [for (final x in s) TextCell(x)];
      final a = formatSignature(StatementFileKind.csv, h(['Date', 'Narration', 'Balance']));
      expect(formatSignature(StatementFileKind.csv, h(['DATE ', ' narration', 'Balance', ''])), a);
      expect(formatSignature(StatementFileKind.xls, h(['Date', 'Narration', 'Balance'])), isNot(a));
      expect(formatSignature(StatementFileKind.csv, h(['Date', 'Narration'])), isNot(a));
      expect(formatSignature(StatementFileKind.csv, h(['Date', 'Details', 'Balance'])), isNot(a));
      expect(a, hasLength(64));
    });
  });
}
