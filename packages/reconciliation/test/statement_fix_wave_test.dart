// F4c fix wave (review f4c-review.md): C1, C2, I1–I5, M1, M6. All
// observations, narrations, accounts and amounts are synthetic test data.
import 'dart:math';

import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:test/test.dart' hide Skip;

import 'statement_test.dart' show bank, rec, recRow, row, sms, txnOf;

Observation hand({required DateTime at, int amount = 50000, String? account = '2222', String? institution = bank}) =>
    manualReading(
      amountMinor: amount,
      direction: Direction.debit,
      at: at,
      accountLast4: account,
      institutionId: institution,
    );

void main() {
  group('C1: a message after a statement-only payment on another account of the bank', () {
    test('the card SMS after the account row: Review, never a second payment', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 5));
      final t = txnOf(l, 'stmt:a');
      expect(rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111')), Review([t], reviewOtherAccount));
      expect(l.posted, hasLength(1));
    });

    test('a hand entry naming the card after the account row: "already recorded?"', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 5));
      final t = txnOf(l, 'stmt:a');
      expect(rec(l, 'manual:1', hand(at: DateTime(2026, 12, 5, 13), account: '1111')), Review([t], reviewLooksRecorded));
      expect(l.posted, hasLength(1));
    });

    test('"Count from <date>": rows first, the older SMS read afterwards, count once each', () {
      final l = MemoryLedger();
      // Statement rows of 1–10 Nov, all on account ••2222.
      final rows = [
        row('n1', day: 2, month: 11, amount: 11100),
        row('n2', day: 4, month: 11, amount: 22200),
        row('n3', day: 6, month: 11, amount: 33300),
        row('n4', day: 9, month: 11, amount: 44400),
      ];
      for (final r in rows) {
        recRow(l, r);
      }
      // Track-from moved back: the SMS of those days are read now. Two name
      // the account, two the debit card ••1111.
      expect(rec(l, 'sms:1', sms(at: DateTime(2026, 11, 2, 10), amount: 11100)), Attach(txnOf(l, 'stmt:n1')));
      expect(rec(l, 'sms:2', sms(at: DateTime(2026, 11, 4, 20), amount: 22200, account: '1111')), isA<Review>());
      expect(rec(l, 'sms:3', sms(at: DateTime(2026, 11, 7, 8), amount: 33300)), Attach(txnOf(l, 'stmt:n3')));
      expect(rec(l, 'sms:4', sms(at: DateTime(2026, 11, 9, 9), amount: 44400, account: '1111')), isA<Review>());
      expect(l.posted, hasLength(4));
      // The owner answers Same as: still four.
      final o = sms(at: DateTime(2026, 11, 4, 20), amount: 22200, account: '1111');
      expect(l.settle('sms:2', SameAs(txnOf(l, 'stmt:n2')), o, reader: o.parser), isA<Attach>());
      expect(l.posted, hasLength(4));
    });
  });

  group('C2: the other account ranks with this account by day', () {
    test('the ₹500 grid (card first or account first, 1–3 days apart, 9:00 or 19:00): never 3 payments', () {
      for (final cardFirst in [true, false]) {
        for (final gap in [1, 2, 3]) {
          for (final hour in [9, 19]) {
            final why = 'cardFirst=$cardFirst gap=$gap hour=$hour';
            final l = MemoryLedger();
            final cardDay = cardFirst ? 2 : 2 + gap;
            final acctDay = cardFirst ? 2 + gap : 2;
            rec(l, 'sms:card', sms(at: DateTime(2026, 12, cardDay, hour), account: '1111'));
            rec(l, 'sms:acct', sms(at: DateTime(2026, 12, acctDay, hour)));
            final card = txnOf(l, 'sms:card');
            final acct = txnOf(l, 'sms:acct');
            // Both rows are on the account (the statement names the account).
            final first = row('r1', day: 2);
            final second = row('r2', day: 2 + gap);
            recRow(l, first);
            recRow(l, second);
            expect(l.posted, hasLength(2), reason: why);
            // A row attaches only to the payment of its own day on its account.
            for (final r in [first, second]) {
              final linked = l.liveEvidenceFor(r.id)?.txnId;
              if (linked == null) {
                expect(l.reviews[r.id], isNotNull, reason: why);
              } else {
                expect(linked, acct, reason: why);
                expect(r.o.occurredAt!.day, acctDay, reason: why);
              }
            }
            // The card purchase's row is never attached to the account payment.
            final cardRow = cardFirst ? first : second;
            expect(l.liveEvidenceFor(cardRow.id), isNull, reason: why);
            expect(l.reviews[cardRow.id]!.candidateTxnIds, contains(card), reason: why);
          }
        }
      }
    });

    test('the reviewer\'s probe: card on day 2, account on day 5, rows oldest first', () {
      final l = MemoryLedger();
      rec(l, 'sms:card', sms(at: DateTime(2026, 12, 2, 9), account: '1111'));
      rec(l, 'sms:acct', sms(at: DateTime(2026, 12, 5, 9)));
      final d2 = recRow(l, row('r1', day: 2));
      expect(d2, Review(([txnOf(l, 'sms:card'), txnOf(l, 'sms:acct')]..sort()), reviewOtherAccount));
      expect(recRow(l, row('r2', day: 5)), Attach(txnOf(l, 'sms:acct')));
      expect(l.posted, hasLength(2));
    });

    test('an own-account candidate nearer than the other account still attaches', () {
      final l = MemoryLedger();
      rec(l, 'sms:card', sms(at: DateTime(2026, 12, 3, 9), account: '1111'));
      rec(l, 'sms:acct', sms(at: DateTime(2026, 12, 5, 9)));
      expect(recRow(l, row('r', day: 5)), Attach(txnOf(l, 'sms:acct')));
    });
  });

  group('I1: rows never widen matching between messages', () {
    test('a hand entry two days from an SMS payment that has a row: its own payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 7, 10)));
      recRow(l, row('a', day: 7));
      expect(rec(l, 'manual:1', hand(at: DateTime(2026, 12, 5, 18))), const NewTxn());
      expect(l.posted, hasLength(2));
      // Within the hand-entry window of the SMS: asked, as before.
      expect(rec(l, 'manual:2', hand(at: DateTime(2026, 12, 7, 15))), isA<Review>());
    });

    test('an email a day from an SMS payment that has a row: its own payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 7, 10)));
      recRow(l, row('a', day: 7));
      expect(rec(l, 'email:1', sms(at: DateTime(2026, 12, 6, 10), source: MessageSource.email)), const NewTxn());
      expect(l.posted, hasLength(2));
    });

    test('a payment only rows back still meets a message within 3 days', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 7));
      expect(rec(l, 'email:1', sms(at: DateTime(2026, 12, 9, 10), source: MessageSource.email)), isA<Attach>());
    });
  });

  group('M1: row pairs are 0–3 calendar days apart, whatever the hour', () {
    test('a row on day 5 meets an SMS late on day 8, not one on day 9', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 8, 23, 30)));
      expect(recRow(l, row('a', day: 5)), Attach(txnOf(l, 'sms:1')));
      final m = MemoryLedger();
      rec(m, 'sms:1', sms(at: DateTime(2026, 12, 9, 0, 30)));
      expect(recRow(m, row('a', day: 5)), const NewTxn());
    });
  });

  group('I2: the same movement from two imports with different keys', () {
    test('a match-only import, then a checked one with a balance: one payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      expect(recRow(l, row('mo', day: 5, checked: false, format: 'csv')), Attach(txnOf(l, 'sms:1')));
      expect(recRow(l, row('ck', day: 5, format: 'csv')), Attach(txnOf(l, 'sms:1')));
      expect(l.posted, hasLength(1));
      expect(l.posted.single.verified, isTrue);
    });

    test('two formats of one account, with and without the institution: asked (R5), then remembered', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 5, format: 'csv'));
      final b = row('b', day: 5, institution: null, format: 'xls');
      final t = txnOf(l, 'stmt:a');
      expect(recRow(l, b), Review([t], reviewOtherAccount), reason: 'maybe another bank with the same last 4');
      expect(l.posted, hasLength(1));
      expect(l.settle(b.id, SameAs(t), b.o, reader: b.o.parser), Attach(t));
      final link = proposedAccountLink(b.id, b.o, l, t)!;
      l.linkAccounts(link);
      expect(recRow(l, row('a2', day: 9, amount: 777, format: 'csv')), const NewTxn());
      expect(recRow(l, row('b2', day: 9, amount: 777, institution: null, format: 'xls')), Attach(txnOf(l, 'stmt:a2')));
    });

    test('a match-only row waiting in Review meets the checked import\'s payment', () {
      final l = MemoryLedger();
      expect(recRow(l, row('mo', day: 5, checked: false)), const Review([], reviewNotOnAnyMessage));
      expect(recRow(l, row('ck', day: 5, format: 'f2')), const NewTxn());
      // The waiting row is decided again at once (F4d review C1).
      expect(txnOf(l, 'stmt:mo'), txnOf(l, 'stmt:ck'));
      expect(l.reviews, isEmpty);
      expect(recRow(l, row('mo', day: 5, checked: false)), const Skip());
      expect(l.posted, hasLength(1));
    });

    test('rows of one import never share a payment; another day is another movement', () {
      final l = MemoryLedger();
      recRow(l, row('a', day: 5));
      expect(recRow(l, row('b', day: 5)), const NewTxn(), reason: 'same import (reader)');
      expect(recRow(l, row('c', day: 6, format: 'f2')), const NewTxn());
      expect(recRow(l, row('d', day: 5, account: '3333', format: 'f2')), const NewTxn());
      expect(l.posted, hasLength(4));
    });

    test('identical same-day pairs from two imports with different keys: two payments', () {
      final l = MemoryLedger();
      for (final id in ['a1', 'a2']) {
        recRow(l, row(id, day: 5, format: 'a'));
      }
      for (final id in ['b1', 'b2']) {
        // Another key (another balance-after), the same institution.
        expect(recRow(l, row(id, day: 5, format: 'b')), isA<Attach>());
      }
      expect(l.posted, hasLength(2));
      for (final t in l.posted) {
        expect(l.liveEvidenceOf(t.id).map((e) => e.reader).toSet(), {'statement:a', 'statement:b'});
      }
    });
  });

  group('re-review R3, R5, R6', () {
    test('R3: a tie goes to the own account: the row\'s same-day SMS wins over a same-day card payment', () {
      final l = MemoryLedger();
      rec(l, 'sms:card', sms(at: DateTime(2026, 12, 5, 9), account: '1111'));
      rec(l, 'sms:acct', sms(at: DateTime(2026, 12, 5, 18)));
      expect(recRow(l, row('a', day: 5)), Attach(txnOf(l, 'sms:acct')));
      // A second row that day: no own-account candidate left, so it asks.
      expect(recRow(l, row('b', day: 5)), Review([txnOf(l, 'sms:card')], reviewOtherAccount));
      expect(l.posted, hasLength(2));
    });

    test('R5: same last 4, the import without an institution: asked, never merged', () {
      // An SMS of bank acme on ••2222; the row of an import with no bank.
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
      expect(recRow(l, row('a', day: 5, institution: null)), Review([txnOf(l, 'sms:1')], reviewOtherAccount));
      expect(l.posted, hasLength(1));
      // The other way: the row first, the SMS of a known bank later.
      final m = MemoryLedger();
      recRow(m, row('a', day: 5, institution: null));
      expect(rec(m, 'sms:1', sms(at: DateTime(2026, 12, 5, 9))), Review([txnOf(m, 'stmt:a')], reviewOtherAccount));
      expect(m.posted, hasLength(1));
      // Both without a bank: the same account, as before.
      final n = MemoryLedger();
      rec(n, 'sms:1', sms(at: DateTime(2026, 12, 5, 9), institution: null));
      expect(recRow(n, row('a', day: 5, institution: null)), Attach(txnOf(n, 'sms:1')));
    });

    test('R5: messages are unchanged (an SMS of an unknown bank still meets a known one by email)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9), institution: null));
      expect(rec(l, 'email:1', sms(at: DateTime(2026, 12, 5, 9, 5), source: MessageSource.email)), isA<Attach>());
    });

    test('R6: after a match-only re-read, the row is still checked when decided again', () {
      final l = MemoryLedger();
      final checked = row('a', day: 5);
      final unchecked = row('a', day: 5, checked: false);
      recRow(l, checked);
      expect(recRow(l, unchecked), const Skip());
      // The owner says Not a payment, then undoes it, with the reading the
      // store would hand over: the row must post again as checked.
      l.settle(checked.id, const NotPayment(), unchecked.o, reader: unchecked.o.parser);
      expect(l.posted, isEmpty);
      expect(l.settle(checked.id, null, unchecked.o, reader: unchecked.o.parser), const NewTxn());
      expect(l.posted.single.verified, isTrue);
      expect(l.liveEvidenceFor(checked.id)!.reader, 'statement:f1');
    });

    test('R6: what a store keeps', () {
      final c = row('a', day: 5).o;
      final u = row('a', day: 5, checked: false).o;
      final w = withdrawnStatementReading(c);
      expect(statementReadingToKeep(stored: c, storedReader: c.parser, o: u, reader: u.parser).reader, 'statement:f1');
      expect(statementReadingToKeep(stored: u, storedReader: u.parser, o: c, reader: c.parser).reader, 'statement:f1');
      expect(statementReadingToKeep(stored: c, storedReader: c.parser, o: w, reader: w.parser).reading, same(w));
      // After an undone import, a match-only re-import is the reading.
      expect(statementReadingToKeep(stored: w, storedReader: w.parser, o: u, reader: u.parser).reading, same(u));
      expect(statementReadingToKeep(o: u, reader: u.parser).reading, same(u));
    });
  });

  test('F4d C1: a late SMS takes the row waiting "add it?" at once; a far or other amount does not', () {
    final l = MemoryLedger();
    final r = row('m', day: 5, checked: false);
    expect(recRow(l, r), const Review([], reviewNotOnAnyMessage));
    rec(l, 'sms:far', sms(at: DateTime(2026, 12, 9, 9)));
    rec(l, 'sms:other', sms(at: DateTime(2026, 12, 5, 9), amount: 49900));
    expect(l.reviews.keys, [r.id]);
    rec(l, 'sms:1', sms(at: DateTime(2026, 12, 6, 9)));
    expect(l.reviews, isEmpty);
    expect(txnOf(l, r.id), txnOf(l, 'sms:1'));
  });

  test('I3: a match-only reading of a checked row changes nothing', () {
    final l = MemoryLedger();
    recRow(l, row('a', day: 5));
    final id = txnOf(l, 'stmt:a');
    expect(recRow(l, row('a', day: 5, checked: false)), const Skip());
    expect(l.posted.single.id, id);
    expect(l.posted.single.verified, isTrue);
    // The other way round is an upgrade.
    final m = MemoryLedger();
    rec(m, 'sms:1', sms(at: DateTime(2026, 12, 5, 9)));
    recRow(m, row('a', day: 5, checked: false));
    expect(recRow(m, row('a', day: 5)), KeepAndRefresh(txnOf(m, 'sms:1')));
  });

  group('I4: a match-only row left alone, in MemoryLedger', () {
    test('the SMS marked Not a payment: the row is unlinked and waits in Review', () {
      final l = MemoryLedger();
      final s = sms(at: DateTime(2026, 12, 5, 9));
      rec(l, 'sms:1', s);
      final r = row('a', day: 5, checked: false);
      recRow(l, r);
      expect(l.settle('sms:1', const NotPayment(), s, reader: s.parser), isA<Detach>());
      expect(l.posted, isEmpty);
      expect(l.liveEvidenceFor(r.id), isNull);
      expect(l.reviews[r.id], const Review([], reviewNotOnAnyMessage));
    });

    test('a checked row left alone stays; a match-only row beside another message stays', () {
      final l = MemoryLedger();
      final s = sms(at: DateTime(2026, 12, 5, 9));
      rec(l, 'sms:1', s);
      recRow(l, row('a', day: 5));
      l.settle('sms:1', const NotPayment(), s, reader: s.parser);
      expect(l.posted, hasLength(1));

      final m = MemoryLedger();
      rec(m, 'sms:1', s);
      rec(m, 'email:1', sms(at: DateTime(2026, 12, 5, 9, 5), source: MessageSource.email));
      recRow(m, row('b', day: 5, checked: false));
      m.settle('sms:1', const NotPayment(), s, reader: s.parser);
      expect(m.posted, hasLength(1));
      expect(m.liveEvidenceFor('stmt:b'), isNotNull);
    });

    test('a row waiting in Review whose candidate is voided is decided again (F4d parity)', () {
      final l = MemoryLedger();
      final s = sms(at: DateTime(2026, 12, 5, 19), account: '1111');
      rec(l, 'sms:1', s);
      final r = row('a', day: 5);
      expect(recRow(l, r), isA<Review>());
      // The card SMS was not a payment: nothing else is the row's payment.
      l.settle('sms:1', const NotPayment(), s, reader: s.parser);
      expect(l.reviews.containsKey(r.id), isFalse);
      expect(l.liveEvidenceFor(r.id), isNotNull);
      expect(l.posted.single.amountMinor, 50000);
      // Off: it waits until recorded again.
      final m = MemoryLedger(redecideRows: false);
      rec(m, 'sms:1', s);
      recRow(m, r);
      m.settle('sms:1', const NotPayment(), s, reader: s.parser);
      expect(m.reviews.containsKey(r.id), isTrue);
    });

    test('a store working set can turn it off (it re-decides rows itself)', () {
      final l = MemoryLedger(redecideRows: false);
      final s = sms(at: DateTime(2026, 12, 5, 9));
      rec(l, 'sms:1', s);
      recRow(l, row('a', day: 5, checked: false));
      l.settle('sms:1', const NotPayment(), s, reader: s.parser);
      expect(l.posted, hasLength(1));
    });
  });

  group('I5: account types and the scope of links', () {
    final acct = accountIdFor(bank, '2222');
    test('a credit card is never "possibly the same bank" as a bank account, whatever the institution', () {
      for (final institution in [bank, null]) {
        final l = MemoryLedger();
        l.load(
          accounts: [
            Account(id: acct, institutionId: bank, mask: '2222', type: AccountType.bank),
            Account(
              id: accountIdFor(institution, '2391'),
              institutionId: institution,
              mask: '2391',
              type: AccountType.card,
            ),
          ],
        );
        rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '2391', institution: institution));
        expect(recRow(l, row('a', day: 5)), const NewTxn(), reason: '$institution');
        expect(proposedAccountLink('stmt:a', row('a', day: 5).o, l, txnOf(l, 'sms:1')), isNull);
      }
    });

    test('unknown types still ask (never merge)', () {
      final l = MemoryLedger();
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '2391', institution: null));
      expect(recRow(l, row('a', day: 5)), isA<Review>());
    });

    test('a link is read only when a row is paired, never between messages', () {
      final l = MemoryLedger();
      l.linkAccounts((alias: accountIdFor(bank, '1111'), account: acct));
      rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111'));
      expect(
        rec(l, 'email:1', sms(at: DateTime(2026, 12, 5, 19, 5), source: MessageSource.email)),
        const NewTxn(),
        reason: 'an email naming the account is not the card SMS',
      );
      expect(rec(l, 'manual:1', hand(at: DateTime(2026, 12, 9, 8), account: '2222', amount: 7000)), const NewTxn());
      // A row on the account and the card SMS: linked.
      final m = MemoryLedger();
      m.linkAccounts((alias: accountIdFor(bank, '1111'), account: acct));
      rec(m, 'sms:1', sms(at: DateTime(2026, 12, 5, 19), account: '1111'));
      expect(recRow(m, row('a', day: 5)), Attach(txnOf(m, 'sms:1')));
    });
  });

  test('M6: same-day identical payments on a card and its linked account pair in order', () {
    final l = MemoryLedger();
    l.linkAccounts((alias: accountIdFor(bank, '1111'), account: accountIdFor(bank, '2222')));
    rec(l, 'sms:1', sms(at: DateTime(2026, 12, 5, 9), account: '1111'));
    rec(l, 'sms:2', sms(at: DateTime(2026, 12, 5, 18)));
    expect(recRow(l, row('a', day: 5)), Attach(txnOf(l, 'sms:1')));
    expect(recRow(l, row('b', day: 5)), Attach(txnOf(l, 'sms:2')));
  });

  test('property: imports with different keys, match-only and a debit card: never counted twice', () {
    final r = Random(11);
    for (var round = 0; round < 400; round++) {
      final c = _corpus(r);
      final msgs = [...c.messages]..shuffle(r);
      final l = MemoryLedger();
      for (final (id, o) in msgs) {
        rec(l, id, o);
      }
      // Reviews re-decided (as the reconcile pass does), twice.
      for (var pass = 0; pass < 2; pass++) {
        for (final (id, o) in msgs) {
          rec(l, id, o);
        }
      }
      final got = [for (final t in l.posted) t.amountMinor]..sort();
      final why = 'round $round';
      // Never more than one payment per real payment.
      expect(got.toSet().length, got.length, reason: why);
      expect(got.every(c.amounts.contains), isTrue, reason: why);
      // Each real payment is posted unless its only messages wait in review.
      for (final a in c.amounts) {
        if (!got.contains(a)) {
          expect(c.mayWait.contains(a), isTrue, reason: '$why amount $a');
        }
      }
    }
  });
}

/// A month of payments on account ••2222 (bank acme), distinct amounts.
/// Each has rows in import A (checked, days 1–20) and/or import B (days
/// 11–30): B's rows have A's key (a re-export), or another key (B without
/// the institution, or B match-only). Some SMS name the debit card ••1111;
/// some payments also have a hand entry naming the account. [mayWait]: the
/// amounts told only by a match-only row (it waits in review).
({List<(String, Observation)> messages, List<int> amounts, Set<int> mayWait}) _corpus(Random r) {
  final messages = <(String, Observation)>[];
  final amounts = <int>[];
  final mayWait = <int>{};
  final used = <int>{};
  final bMode = r.nextInt(3); // 0: same keys, 1: no institution, 2: match-only
  for (var k = 2 + r.nextInt(8); k > 0; k--) {
    int a;
    do {
      a = (1 + r.nextInt(5000)) * 100;
    } while (!used.add(a));
    amounts.add(a);
    final day = 1 + r.nextInt(30);
    final card = r.nextInt(3) == 0;
    final hasSms = r.nextInt(4) != 0;
    if (hasSms) {
      messages.add((
        'sms:$k',
        sms(at: DateTime(2026, 12, day, 8 + r.nextInt(12)), amount: a, account: card ? '1111' : '2222'),
      ));
    }
    final hasHand = !card && r.nextInt(3) == 0;
    if (hasHand) {
      messages.add(('manual:$k', hand(at: DateTime(2026, 12, day, 12 + r.nextInt(6)), amount: a)));
    }
    final inA = day <= 20;
    final inB = day >= 11;
    if (inA) {
      final x = row('a$k', day: day, amount: a, format: 'a');
      messages.add((x.id, x.o));
    }
    if (inB) {
      final x = switch (bMode) {
        0 => row('a$k', day: day, amount: a, format: 'b'),
        1 => row('b$k', day: day, amount: a, format: 'b', institution: null),
        _ => row('b$k', day: day, amount: a, format: 'b', checked: false),
      };
      messages.add((x.id, x.o));
    }
    // A message always posts or joins a posted payment; a checked row too.
    // Only a lone match-only row waits in review.
    final checkedRow = inA || bMode != 2;
    if (!checkedRow && !hasSms && !hasHand) mayWait.add(a);
  }
  return (messages: messages, amounts: amounts, mayWait: mayWait);
}
