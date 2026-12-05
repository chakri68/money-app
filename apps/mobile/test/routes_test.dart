import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/shell.dart' show tabOf;

void main() {
  group('links', () {
    test('each route has the documented link', () {
      expect(const AddRoute(direction: AddDirection.spent).toUri().toString(), 'money://add?dir=out');
      expect(const AddRoute().toUri().toString(), 'money://add');
      expect(
        const AddRoute(direction: AddDirection.spent, cash: true).toUri().toString(),
        'money://add?dir=out&cash=1',
      );
      expect(const TxnRoute('t-1').toUri().toString(), 'money://txn/t-1');
      expect(
        const TxnRoute('t-1', section: TxnSection.category).toUri().toString(),
        'money://txn/t-1?section=category',
      );
      expect(const ReviewRoute().toUri().toString(), 'money://review');
      expect(const SplitRoute('t 2').toUri().toString(), 'money://split/t%202');
      expect(const BudgetRoute().toUri().toString(), 'money://budget');
      expect(const AskRoute().toUri().toString(), 'money://ask');
      expect(const SubscriptionsRoute().toUri().toString(), 'money://subscriptions');
      expect(ActivityRoute(day: DateTime(2026, 12, 3, 21)).toUri().toString(), 'money://activity?day=2026-12-03');
      expect(
        ActivityRoute.range(DateTime(2026, 11, 30), DateTime(2026, 12, 6, 21), filter: 'spent').toUri().toString(),
        'money://activity?from=2026-11-30&to=2026-12-06&filter=spent',
      );
      expect(
        ActivityRoute.range(DateTime(2026, 12, 3), DateTime(2026, 12, 3, 9)).toUri().toString(),
        'money://activity?day=2026-12-03',
        reason: 'a range of one day is that day',
      );
      expect(const SettingsRoute(section: 'notifications').toUri().toString(), 'money://settings/notifications');
      expect(const GroupRoute(7).toUri().toString(), 'money://splits/group/7');
    });

    test('parse reads them back', () {
      expect(AppRoute.parseString('money://add?dir=in'), const AddRoute(direction: AddDirection.received));
      expect(AppRoute.parseString('money://txn/abc'), const TxnRoute('abc'));
      expect(
        AppRoute.parseString('money://txn/abc?section=category'),
        const TxnRoute('abc', section: TxnSection.category),
      );
      // A section this build does not know opens the sheet as usual.
      expect(AppRoute.parseString('money://txn/abc?section=receipt'), const TxnRoute('abc'));
      // The widget's and the shortcut's "Cash"; a bare flag reads the same.
      const cash = AddRoute(direction: AddDirection.spent, cash: true);
      expect(AppRoute.parseString('money://add?dir=out&cash=1'), cash);
      expect(AppRoute.parseString('money://add?dir=out&cash'), cash);
      expect(AppRoute.parseString('money://add?cash=1'), const AddRoute(cash: true));
      expect(AppRoute.parseString('money://review/m1'), const ReviewRoute(id: 'm1'));
      // The privacy tile's link (Kotlin QuickLinks.SECURITY), with the app lock on.
      expect(AppRoute.parseString('money://settings/security'), const SettingsRoute(section: SettingsRoute.security));
      expect(const SettingsRoute(section: SettingsRoute.security).toString(), 'money://settings/security');
      expect(AppRoute.parseString('money://splits'), const SplitsRoute());
      expect(AppRoute.parseString('money://splits/group/12'), const GroupRoute(12));
      // The tab is Spaces since UI-1: `spaces` links are aliases; links are
      // still written as `splits` (saved notifications, older builds).
      expect(AppRoute.parseString('money://spaces'), const SplitsRoute());
      expect(AppRoute.parseString('money://spaces/p7'), const SplitsRoute(personId: 'p7'));
      expect(AppRoute.parseString('money://spaces/group/12'), const GroupRoute(12));
      expect(const SplitsRoute(personId: 'p7').toUri().toString(), 'money://splits/p7');
      // Not a group id: refused (a person's link is one segment).
      for (final bad in [
        'money://splits/group/0',
        'money://splits/group/x',
        'money://splits/group',
        'money://splits/group/1/2',
      ]) {
        expect(AppRoute.parseString(bad), isNot(isA<GroupRoute>()), reason: bad);
      }
      expect(
        AppRoute.parseString('money://activity?day=2026-02-28&filter=digest'),
        ActivityRoute(day: DateTime(2026, 2, 28), filter: 'digest'),
      );
      expect(
        AppRoute.parseString('money://activity?from=2026-11-30&to=2026-12-06'),
        ActivityRoute.range(DateTime(2026, 11, 30), DateTime(2026, 12, 6)),
      );
      expect(
        AppRoute.parseString('money://activity?from=2026-12-03&to=2026-12-03&filter=spent'),
        ActivityRoute(day: DateTime(2026, 12, 3), filter: 'spent'),
      );
      expect((AppRoute.parseString('money://activity?day=2026-12-03') as ActivityRoute?)?.day, DateTime(2026, 12, 3));
      // Unknown query parameters are ignored (newer links, older build).
      expect(AppRoute.parseString('money://budget?from=widget'), const BudgetRoute());
    });

    test('unknown or malformed links are ignored', () {
      for (final bad in [
        'https://example.com/txn/1',
        'money://',
        'money://nowhere',
        'money://txn',
        'money://txn/a/b',
        'money://budget/1',
        'money://subscriptions/netflix',
        'money://add?dir=sideways',
        'money://add?dir=out&cash=maybe',
        'money://activity?day=2026-02-31',
        'money://activity?day=yesterday',
        'money://activity?filter=Bad%20Filter',
        'money://activity?from=2026-12-06&to=2026-11-30',
        'money://activity?from=2026-11-30',
        'money://activity?to=2026-11-30',
        'money://activity?day=2026-12-03&from=2026-12-01&to=2026-12-03',
        'money://activity?from=2026-11-31&to=2026-12-03',
        'money://settings/Not_A_Section',
        'money://txn/${'x' * 129}',
        'not a link at all',
        ':::',
        'money://${'a' * 600}',
      ]) {
        expect(AppRoute.parseString(bad), isNull, reason: bad);
      }
    });

    test('round trip: parse(toUri(r)) == r for random routes, and parsing never throws', () {
      final rnd = Random(3);
      const chars = 'abcXYZ019-_.~ /?#&=%:@!é₹';
      String id() =>
          String.fromCharCodes(List.generate(1 + rnd.nextInt(40), (_) => chars.codeUnitAt(rnd.nextInt(chars.length))))
              .replaceAll(RegExp(r'^\s+|\s+$'), 'x')
              .replaceAll(RegExp(r'^\.{1,2}$'), 'dot');
      String? maybe(String Function() f) => rnd.nextBool() ? f() : null;
      DateTime day() => DateTime(1990 + rnd.nextInt(80), 1 + rnd.nextInt(12), 1 + rnd.nextInt(31));
      const filters = ['digest', 'out', 'cat:food', 'a-b_c'];
      const sections = ['notifications', 'budgets', 'lock'];
      AppRoute route() => switch (rnd.nextInt(11)) {
        0 => AddRoute(direction: rnd.nextBool() ? null : AddDirection.values[rnd.nextInt(2)], cash: rnd.nextBool()),
        1 => TxnRoute(id(), section: rnd.nextBool() ? TxnSection.category : null),
        2 => ReviewRoute(id: maybe(id)),
        3 => SplitRoute(id()),
        4 => SplitsRoute(personId: maybe(id)),
        5 => const BudgetRoute(),
        6 => const AskRoute(),
        8 => const SubscriptionsRoute(),
        9 when rnd.nextBool() => GroupRoute(1 + rnd.nextInt(1 << 31)),
        7 when rnd.nextBool() => ActivityRoute(
          day: rnd.nextBool() ? day() : null,
          filter: rnd.nextBool() ? filters[rnd.nextInt(filters.length)] : null,
        ),
        7 => () {
          final from = day();
          return ActivityRoute.range(
            from,
            DateTime(from.year, from.month, from.day + rnd.nextInt(40)),
            filter: rnd.nextBool() ? filters[rnd.nextInt(filters.length)] : null,
          );
        }(),
        _ => SettingsRoute(section: rnd.nextBool() ? sections[rnd.nextInt(sections.length)] : null),
      };
      for (var i = 0; i < 3000; i++) {
        final r = route();
        expect(AppRoute.parse(r.toUri()), r, reason: '$r');
        expect(AppRoute.parseString(r.toUri().toString()), r, reason: '$r');
      }
      // Fuzz: any text either parses to a route or to null.
      for (var i = 0; i < 3000; i++) {
        final s = 'money://${id()}${rnd.nextBool() ? '/${id()}' : ''}${rnd.nextBool() ? '?${id()}' : ''}';
        expect(() => AppRoute.parseString(s), returnsNormally, reason: s);
      }
    });

    test('a range that ends before it starts is refused where it is made', () {
      expect(() => ActivityRoute.range(DateTime(2026, 12, 6), DateTime(2026, 12, 5)), throwsArgumentError);
    });

    test('a route built in code that no link can carry fails in debug', () {
      for (final bad in <AppRoute>[
        const TxnRoute(''),
        const TxnRoute('.'),
        const SplitRoute('..'),
        TxnRoute('x' * 129),
        TxnRoute('₹' * 60),
        const SettingsRoute(section: 'Bad Section'),
        ActivityRoute(filter: 'Has Space'),
      ]) {
        expect(bad.toUri, throwsA(isA<AssertionError>()), reason: bad.runtimeType.toString());
      }
    });

    test('every route opens on a tab, or over the current one', () {
      expect(tabOf(const BudgetRoute()), 0);
      expect(tabOf(const SubscriptionsRoute()), 0);
      expect(tabOf(const TxnRoute('a')), 1);
      expect(tabOf(ActivityRoute()), 1);
      expect(tabOf(const SplitsRoute()), 2);
      expect(tabOf(const GroupRoute(3)), 2);
      expect(tabOf(const ReviewRoute()), 3);
      expect(tabOf(const AddRoute()), isNull);
      expect(tabOf(const SettingsRoute()), isNull);
    });
  });
}
