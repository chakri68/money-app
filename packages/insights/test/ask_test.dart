// All payees, people and amounts in this file are synthetic test data.
import 'dart:math';

import 'package:money_insights/money_insights.dart';
import 'package:test/test.dart';

import 'synthetic.dart';

const vocab = AskVocabulary(
  payees: [
    AskName('swiggy', 'Swiggy', aliases: ['swiggy.payu@okbank']),
    AskName('swiggy instamart', 'Swiggy Instamart'),
    AskName('uber india', 'Uber India'),
    AskName('acme foods', 'Acme Foods', aliases: ['PYU*ACMEFOODS BLR']),
    AskName('ravi kumar', 'Ravi Kumar'),
  ],
  categories: [
    AskName('food', 'Food', aliases: ['restaurants', 'eating out']),
    AskName('groceries', 'Groceries', aliases: ['grocery']),
    AskName('transport', 'Transport', aliases: ['cab', 'cabs', 'rides', 'travel']),
    AskName('bills', 'Bills', aliases: ['bill']),
  ],
  people: [AskName('asha', 'Asha'), AskName('ravi', 'Ravi')],
  accounts: [
    AskName('Card ••1287', 'Card ••1287'),
    AskName('HDFC Bank ••1234', 'HDFC Bank ••1234'),
    AskName('Cash', 'Cash'),
  ],
  groups: [
    AskGroupName('Goa trip', {'g1', 'g2'}),
  ],
);

QuerySpec spec(Map<String, Object?> json) => QuerySpec.read(json).spec!;

AskQuery resolved(Map<String, Object?> json, DateTime now) => resolveAsk(spec(json), vocab, now: now) as AskQuery;

void main() {
  final now = DateTime(2026, 12, 4, 18, 30);

  group('QuerySpec.read', () {
    test('a full spec round-trips through JSON', () {
      final r = QuerySpec.read({
        'v': 1,
        'measure': 'count',
        'period': {'from': '2026-11-01', 'to': '2026-11-15'},
        'payees': ['Swiggy'],
        'categories': 'food',
        'direction': 'in',
        'person': 'Asha',
        'account': '1287',
        'min': 500,
        'max': '1,200.50',
        'group': 'Goa trip',
        'group_by': 'payee',
        'limit': 3,
      });
      expect(r.usable, isTrue);
      final s = r.spec!;
      expect(s.measure, AskMeasure.count);
      expect(s.categories, ['food']);
      expect(s.direction, AskDirection.received);
      expect(s.minMinor, 50000);
      expect(s.maxMinor, 120050);
      expect(s.limit, 3);
      expect(QuerySpec.read(s.toJson()).spec, s);
    });

    test('unknown fields are dropped and listed', () {
      final r = QuerySpec.read({'measure': 'spent', 'answer': 4500, 'total': '₹45'});
      expect(r.usable, isTrue);
      expect(r.ignored, unorderedEquals(['answer', 'total']));
      expect(r.spec!.toJson().containsKey('answer'), isFalse);
    });

    test('defaults: spent this month', () {
      final s = QuerySpec.read({}).spec!;
      expect(s.measure, AskMeasure.spent);
      expect(s.period, const NamedSpec(NamedPeriod.thisMonth));
    });

    test('a bad value in a known field makes it unusable, never a wider query', () {
      for (final bad in <Map<String, Object?>>[
        {'measure': 'sum'},
        {'period': 'next_month'},
        {
          'period': {'month': 13},
        },
        {
          'period': {'from': '2026-02-30', 'to': '2026-03-01'},
        },
        {
          'period': {'from': '2026-03-02', 'to': '2026-03-01'},
        },
        {
          'period': {'last_days': 0},
        },
        {
          'payees': [42],
        },
        {
          'payees': ['a', 'b', 'c', 'd', 'e', 'f'],
        },
        {'categories': ''},
        {'direction': 'sideways'},
        {'person': 7},
        {'min': -5},
        {'min': '12.345'},
        {'min': 900, 'max': 100},
        {'group_by': 'week'},
        {'limit': 0},
        {'limit': 51},
        {'v': 2},
      ]) {
        expect(QuerySpec.read(bad).usable, isFalse, reason: '$bad');
      }
      expect(QuerySpec.read('spent').usable, isFalse);
      expect(QuerySpec.read(null).usable, isFalse);
    });

    test('direction only for count, average and list; limit only for key groups', () {
      expect(spec({'measure': 'spent', 'direction': 'in'}).direction, isNull);
      expect(spec({'measure': 'spent', 'direction': 'in'}).flow, AskDirection.paid);
      expect(spec({'measure': 'list', 'direction': 'in'}).flow, AskDirection.received);
      expect(QuerySpec.read({'group_by': 'month', 'limit': 3}).usable, isFalse, reason: 'a limit only cuts key groups');
      expect(QuerySpec.read({'limit': 3}).usable, isFalse);
    });

    test('strict (the model): a misnamed or unknown field, or no field at all, is unusable', () {
      for (final json in <Map<String, Object?>>[
        {'measure': 'spent', 'period': 'last_month', 'payee': 'Swiggy'},
        {'category': 'food'},
        {},
        {'v': 1},
        {'answer': 0, 'note': 'you spent 0'},
      ]) {
        expect(QuerySpec.read(json, strict: true).usable, isFalse, reason: '$json');
      }
      expect(QuerySpec.read({'measure': 'spent'}, strict: true).usable, isTrue);
      expect(QuerySpec.read({'payee': 'Swiggy', 'period': 'today'}).usable, isTrue, reason: 'lenient: listed');
    });

    test('a period map with two shapes or a stray key is not a period', () {
      for (final p in <Object>[
        {'month': 3, 'from': '2026-03-01', 'to': '2026-03-05'},
        {'last_days': 7, 'month': 3},
        {'month': 3, 'day': 5},
        {'from': '2026-03-01'},
        <String, Object?>{},
      ]) {
        expect(PeriodSpec.read(p), isNull, reason: '$p');
      }
    });

    test('amounts in rupees to paise exactly', () {
      expect(rupeesToMinor(500), 50000);
      expect(rupeesToMinor(499.5), 49950);
      expect(rupeesToMinor(0.1), 10);
      expect(rupeesToMinor('₹1,200'), 120000);
      expect(rupeesToMinor('Rs. 75.05'), 7505);
      expect(rupeesToMinor('1e3'), isNull);
      expect(rupeesToMinor(double.nan), isNull);
      expect(rupeesToMinor(askMaxRupees + 1), isNull);
    });

    test('property: any JSON reads without throwing; what reads answers without throwing', () {
      final rnd = Random(18);
      final payments = synthetic(rnd, 200, from: DateTime(2025, 1), to: DateTime(2027, 1));
      Object? value(int depth) => switch (rnd.nextInt(depth > 2 ? 6 : 9)) {
        0 => null,
        1 => rnd.nextInt(100) - 10,
        2 => rnd.nextDouble() * 1000,
        3 => [
          'spent',
          'count',
          'in',
          'out',
          'payee',
          'month',
          'this_month',
          'november',
          'Swiggy',
          'foo',
          '',
        ][rnd.nextInt(11)],
        4 => rnd.nextBool(),
        5 => '2026-${rnd.nextInt(14)}-${rnd.nextInt(33)}',
        6 => [for (var i = 0; i < rnd.nextInt(7); i++) value(depth + 1)],
        _ => {
          for (var i = 0; i < rnd.nextInt(4); i++)
            ['month', 'year', 'last_days', 'from', 'to', 'name', 'x'][rnd.nextInt(7)]: value(depth + 1),
        },
      };
      const keys = [
        'v',
        'measure',
        'period',
        'payees',
        'categories',
        'direction',
        'person',
        'account',
        'min',
        'max',
        'group',
        'group_by',
        'limit',
        'extra',
      ];
      var usable = 0;
      for (var n = 0; n < 3000; n++) {
        final json = {for (var i = 0; i < rnd.nextInt(6); i++) keys[rnd.nextInt(keys.length)]: value(0)};
        final r = QuerySpec.read(json);
        if (!r.usable) {
          expect(r.problem, isNotNull);
          continue;
        }
        usable++;
        expect(QuerySpec.read(r.spec!.toJson()).spec, r.spec, reason: '$json');
        switch (resolveAsk(r.spec!, vocab, now: now)) {
          case AskQuery q:
            final a = answerAsk(q, payments);
            expect(a.count, a.payments.length);
          case AskUnresolved u:
            expect(u.unknowns, isNotEmpty);
        }
      }
      expect(usable, greaterThan(100));
    });
  });

  group('periods with an injected clock', () {
    Period p(Object json, DateTime at) => PeriodSpec.read(json)!.resolve(at);

    test('month boundaries', () {
      final first = DateTime(2026, 12, 1, 0, 0);
      expect(p('this_month', first), Period.month(DateTime(2026, 12)));
      expect(p('last_month', first), Period.month(DateTime(2026, 11)));
      final last = DateTime(2026, 11, 30, 23, 59);
      expect(p('this_month', last), Period.month(DateTime(2026, 11)));
      expect(p('today', last), Period.day(last));
    });

    test('last month in January is December of last year; yesterday on 1 January', () {
      final jan = DateTime(2027, 1, 1, 9);
      expect(p('last_month', jan), Period.month(DateTime(2026, 12)));
      expect(p('yesterday', jan), Period.day(DateTime(2026, 12, 31)));
      expect(p('last_year', jan), Period.year(DateTime(2026)));
      expect(p('last_week', jan).start, DateTime(2026, 12, 21));
    });

    test('a month without a year is the latest not after this month', () {
      expect(p({'month': 11}, now), Period.month(DateTime(2026, 11)));
      expect(p({'month': 12}, now), Period.month(DateTime(2026, 12)));
      expect(p('january', DateTime(2026, 12, 4)), Period.month(DateTime(2026, 1)));
      expect(p({'month': 'nov'}, DateTime(2027, 3, 1)), Period.month(DateTime(2026, 11)));
      expect(p({'month': 11, 'year': 2025}, now), Period.month(DateTime(2025, 11)));
    });

    test('last N days include today; a range includes its last day', () {
      expect(p({'last_days': 7}, now), Period.custom(DateTime(2026, 11, 28), DateTime(2026, 12, 5)));
      expect(p({'last_days': 3}, DateTime(2027, 1, 1, 8)), Period.custom(DateTime(2026, 12, 30), DateTime(2027, 1, 2)));
      expect(
        p({'from': '2026-11-01', 'to': '2026-11-15'}, now),
        Period.custom(DateTime(2026, 11), DateTime(2026, 11, 16)),
      );
    });

    test('labels', () {
      String l(Object json) => PeriodSpec.read(json)!.label(now);
      expect(l('this_month'), 'Dec 2026');
      expect(l('last_month'), 'Nov 2026');
      expect(l('this_week'), 'This week');
      expect(l({'last_days': 30}), 'Last 30 days');
      expect(l({'from': '2026-11-01', 'to': '2026-11-15'}), '1 Nov – 15 Nov 2026');
      expect(l('last_year'), '2025');
    });
  });

  group('names', () {
    AskResolution r(Map<String, Object?> json) => resolveAsk(spec(json), vocab, now: now);

    test('case, spaces, punctuation and aliases resolve to the ledger name', () {
      for (final name in ['swiggy', ' SWIGGY ', 'swiggy.payu@okbank', 'Swig-gy']) {
        final q = r({
          'payees': [name],
        }) as AskQuery;
        expect(q.spec.payees, ['Swiggy'], reason: name);
        expect(q.query.payees, {'swiggy'});
      }
      expect(
        (r({
          'payees': ['pyu*acmefoods blr'],
        }) as AskQuery).spec.payees,
        ['Acme Foods'],
      );
      expect(
        (r({
          'categories': ['Eating out'],
        }) as AskQuery).spec.categories,
        ['food'],
      );
    });

    test('a unique start or whole words resolve; several are asked back', () {
      expect(
        (r({
          'payees': ['uber'],
        }) as AskQuery).spec.payees,
        ['Uber India'],
      );
      expect(
        (r({
          'payees': ['instamart'],
        }) as AskQuery).spec.payees,
        ['Swiggy Instamart'],
      );
      final u = r({
        'payees': ['swig'],
      }) as AskUnresolved;
      expect(
        u.unknowns.single,
        const AskUnknown(AskTerm.payee, 'swig', suggestions: ['Swiggy', 'Swiggy Instamart'], ambiguous: true),
      );
    });

    test('an unknown name is asked back with the closest spelling, never dropped', () {
      final u = r({
        'payees': ['Swigy'],
        'categories': ['food'],
      }) as AskUnresolved;
      expect(u.unknowns, [
        const AskUnknown(AskTerm.payee, 'Swigy', suggestions: ['Swiggy']),
      ]);
      final none = r({
        'payees': ['Zzyzx Corp'],
      }) as AskUnresolved;
      expect(none.unknowns.single.suggestions, isEmpty);
      expect(
        (r({
          'categories': ['pets'],
        }) as AskUnresolved).unknowns.single.term,
        AskTerm.category,
      );
      expect((r({'person': 'Bob'}) as AskUnresolved).unknowns.single.term, AskTerm.person);
      expect((r({'group': 'Ooty'}) as AskUnresolved).unknowns.single.term, AskTerm.group);
      expect((r({'account': '9999'}) as AskUnresolved).unknowns.single.term, AskTerm.account);
    });

    test('accounts by last digits or name; people and groups', () {
      expect((r({'account': '1287'}) as AskQuery).query.accounts, {'Card ••1287'});
      expect((r({'account': 'XX1234'}) as AskQuery).query.accounts, {'HDFC Bank ••1234'});
      expect((r({'account': 'cash'}) as AskQuery).query.accounts, {'Cash'});
      expect((r({'person': 'asha'}) as AskQuery).query.person, 'asha');
      expect((r({'group': 'goa'}) as AskQuery).query.ids, {'g1', 'g2'});
    });

    test('chips and the summary say the query that ran', () {
      final q = r({
        'payees': ['swiggy'],
        'period': 'last_month',
      }) as AskQuery;
      expect(q.summary, 'Swiggy · Nov 2026 · Spent');
      final top = r({'measure': 'count', 'group_by': 'payee', 'limit': 3, 'min': 500}) as AskQuery;
      expect(top.summary, 'Over ₹500 · Dec 2026 · Times paid · Top 3 payees');
    });

    test('rupees in words', () {
      expect(askRupees(50000), '₹500');
      expect(askRupees(12345678), '₹1,23,456.78');
      expect(askRupees(100000000), '₹10,00,000');
      expect(askRupees(5), '₹0.05');
    });
  });

  group('answers come from the same figures as the screens', () {
    final ps = [
      pay('a', DateTime(2026, 11, 2, 13), 45000, payee: 'swiggy', category: 'food'),
      pay('b', DateTime(2026, 11, 20, 20), 32000, payee: 'swiggy', category: 'food'),
      pay('c', DateTime(2026, 11, 21, 9), 12000, payee: 'uber india', category: 'transport'),
      pay('d', DateTime(2026, 12, 1, 9), 99900, payee: 'acme foods', category: 'food'),
      pay('e', DateTime(2026, 12, 2, 9), 5000000, category: 'transfers', flow: MoneyFlow.transfer),
      pay('f', DateTime(2026, 12, 3, 9), 30000, payee: 'swiggy', category: 'income', flow: MoneyFlow.income),
      pay(
        'g',
        DateTime(2026, 12, 3, 12),
        80000,
        category: 'food',
        shares: [Share(personId: 'asha', amountMinor: 40000)],
      ),
      pay('g1', DateTime(2026, 12, 3, 14), 25000, category: 'food'),
    ];

    test("this month's spent equals the Overview's month to date", () {
      final a = answerAsk(resolved({'period': 'this_month'}, now), ps);
      expect(a.value, monthToDate(ps, now: now).spentMinor);
      expect(a.value, 99900 + 80000 + 25000);
    });

    test('transfers are never spent or received; refunds are received; splits in full', () {
      expect(answerAsk(resolved({'measure': 'received'}, now), ps).value, 30000);
      expect(
        answerAsk(
          resolved({
            'categories': ['food'],
          }, now),
          ps,
        ).value,
        99900 + 80000 + 25000,
      );
      expect(answerAsk(resolved({'person': 'asha'}, now), ps).value, 80000);
    });

    test('count, average, groups and the matching payments', () {
      final nov = {
        'period': {'month': 11},
      };
      expect(
        answerAsk(
          resolved({
            ...nov,
            'payees': ['swiggy'],
            'measure': 'count',
          }, now),
          ps,
        ).value,
        2,
      );
      expect(answerAsk(resolved({...nov, 'measure': 'average'}, now), ps).value, (45000 + 32000 + 12000) ~/ 3);
      final top = answerAsk(resolved({...nov, 'group_by': 'payee', 'limit': 1}, now), ps);
      expect([for (final g in top.groups) (g.key, g.totalMinor)], [('swiggy', 77000)]);
      final list = answerAsk(
        resolved({
          ...nov,
          'measure': 'list',
          'payees': ['swiggy'],
        }, now),
        ps,
      );
      expect([for (final p in list.payments) p.id], ['b', 'a']);
      expect(
        answerAsk(resolved({'measure': 'average', 'period': 'yesterday'}, DateTime(2026, 12, 25)), ps).value,
        isNull,
      );
    });

    test('transfers the filters match are counted apart, and can be asked for', () {
      final a = answerAsk(
        resolved({
          'period': {'last_days': 30},
        }, now),
        ps,
      );
      expect((a.transfers.count, a.transfers.totalMinor), (1, 5000000));
      final t = answerAsk(
        resolved({
          'measure': 'list',
          'direction': 'transfer',
          'period': {'last_days': 30},
        }, now),
        ps,
      );
      expect(t.value, 5000000);
      expect(t.query.chips.first.label, 'Transfers');
      expect(t.transfers.count, 0);
    });

    test('the transfers view adds the Transfers category, which other answers count as spent', () {
      final more = [...ps, pay('t', DateTime(2026, 12, 3, 9), 70000, payee: 'own savings', category: 'transfers')];
      final spent = answerAsk(
        resolved({
          'period': {'last_days': 30},
        }, now),
        more,
      );
      final base = answerAsk(
        resolved({
          'period': {'last_days': 30},
        }, now),
        ps,
      );
      expect(spent.value, base.value! + 70000, reason: 'as Overview counts it');
      expect(spent.transfers.count, 1, reason: 'only what the ledger counts as a transfer is left out');
      final t = answerAsk(
        resolved({
          'measure': 'list',
          'direction': 'transfer',
          'period': {'last_days': 30},
        }, now),
        more,
      );
      expect((t.count, t.value), (2, 5070000));
      expect([for (final p in t.payments) p.id], ['t', 'e']);
    });

    test('a group counts only its payments in the ledger (members\' own entries are not payments)', () {
      expect(answerAsk(resolved({'group': 'Goa trip'}, now), ps).value, 25000);
    });
  });

  group('rules (the fallback)', () {
    QuerySpec? read(String q) => askByRules(q, vocab);

    test('common shapes', () {
      expect(read('Swiggy this month'), const QuerySpec(payees: ['Swiggy']));
      expect(read('spent last week'), const QuerySpec(period: NamedSpec(NamedPeriod.lastWeek)));
      expect(read('food in november'), const QuerySpec(period: MonthSpec(11), categories: ['food']));
      expect(
        read('How much did I spend on Acme Foods last month?'),
        const QuerySpec(period: NamedSpec(NamedPeriod.lastMonth), payees: ['Acme Foods']),
      );
      expect(
        read('how many cab rides this week'),
        const QuerySpec(measure: AskMeasure.count, period: NamedSpec(NamedPeriod.thisWeek), categories: ['transport']),
      );
      expect(
        read('top 3 payees this year'),
        const QuerySpec(period: NamedSpec(NamedPeriod.thisYear), groupBy: AskGroupBy.payee, limit: 3),
      );
      expect(read('received last 30 days'), const QuerySpec(measure: AskMeasure.received, period: LastDaysSpec(30)));
      expect(
        read('food over ₹500 in march 2026'),
        const QuerySpec(period: MonthSpec(3, year: 2026), categories: ['food'], minMinor: 50000),
      );
      expect(
        read('spent by category yesterday'),
        const QuerySpec(period: NamedSpec(NamedPeriod.yesterday), groupBy: AskGroupBy.category),
      );
      expect(read('dinner split with asha this month'), const QuerySpec(payees: ['dinner'], person: 'Asha'));
    });

    test('card bills and transfers ask for transfers', () {
      expect(
        read('card bill payments last month'),
        const QuerySpec(
          measure: AskMeasure.list,
          direction: AskDirection.transfer,
          period: NamedSpec(NamedPeriod.lastMonth),
        ),
      );
      expect(read('how many transfers this year')?.flow, AskDirection.transfer);
    });

    test('an amount after "rs" or "inr" is kept; a month inside a payee name is not the period', () {
      expect(read('over rs 500 on swiggy'), const QuerySpec(payees: ['Swiggy'], minMinor: 50000));
      expect(
        read('under inr 2,000 this week'),
        const QuerySpec(period: NamedSpec(NamedPeriod.thisWeek), maxMinor: 200000),
      );
      const v = AskVocabulary(payees: [AskName('august bakers', 'August Bakers')]);
      expect(
        askByRules('August Bakers last month', v),
        const QuerySpec(period: NamedSpec(NamedPeriod.lastMonth), payees: ['August Bakers']),
      );
      expect(read('since november'), const QuerySpec(period: MonthSpec(11)));
    });

    test('a name it does not know is kept, so it is asked back', () {
      final s = read('swigy this month')!;
      expect(s.payees, ['swigy']);
      expect((resolveAsk(s, vocab, now: now) as AskUnresolved).unknowns.single.suggestions, ['Swiggy']);
    });

    test('nothing understood: null', () {
      expect(read(''), isNull);
      expect(read('how much'), isNull);
      expect(read('???'), isNull);
    });
  });
}
