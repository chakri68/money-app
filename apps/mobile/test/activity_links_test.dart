// All payments in this file are synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/route_focus.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/preview/sample_source.dart';

Txn txn(String id, DateTime at, String title, {bool credit = false}) => Txn(
  id: id,
  at: at,
  title: title,
  amountMinor: 10000,
  credit: credit,
  category: credit ? Category.income : Category.food,
  source: TxnSource.rule,
);

void main() {
  final txns = [
    txn('t7', DateTime(2026, 12, 7, 9), 'Monday Shop'),
    txn('t6', DateTime(2026, 12, 6, 12), 'Sunday Cafe'),
    txn('t3b', DateTime(2026, 12, 3, 18), 'Refund Co', credit: true),
    txn('t3', DateTime(2026, 12, 3, 9), 'Thursday Tea'),
    txn('t29', DateTime(2026, 11, 29, 20), 'Last Week Mart'),
  ];

  Future<RouteFocus<ActivityRoute>> show(WidgetTester t, {RouteFocus<ActivityRoute>? focus}) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final f = focus ?? RouteFocus<ActivityRoute>();
    addTearDown(f.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: TransactionsPage(txns: txns, now: DateTime(2026, 12, 7, 21), focus: f),
        ),
      ),
    );
    await t.pumpAndSettle();
    return f;
  }

  bool shows(String title) => find.text(title).evaluate().isNotEmpty;

  testWidgets('a day link shows that day with a chip; the filter picks Spent; the chip clears the day', (t) async {
    final focus = await show(t);
    expect(shows('Last Week Mart'), isTrue);
    expect(find.byKey(const ValueKey('activity-days')), findsNothing);

    focus.open(ActivityRoute(day: DateTime(2026, 12, 3), filter: ActivityFilter.spent.name));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ActiveFilterChip, '3 Dec'), findsOneWidget);
    expect(shows('Thursday Tea'), isTrue);
    expect(shows('Refund Co'), isFalse, reason: 'received: not under Spent');
    expect(shows('Sunday Cafe') || shows('Last Week Mart') || shows('Monday Shop'), isFalse);
    expect(find.widgetWithText(ActiveFilterChip, 'Spent'), findsOneWidget, reason: 'Spent is on, removable');

    await t.tap(find.byTooltip('Show all days'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-days')), findsNothing);
    expect(shows('Last Week Mart') && shows('Sunday Cafe'), isTrue);
    expect(shows('Refund Co'), isFalse, reason: 'Spent stays picked');
  });

  testWidgets('a week link shows its days; a link without a filter shows All; a new link replaces the view', (t) async {
    final focus = await show(t);
    focus.open(ActivityRoute.range(DateTime(2026, 11, 30), DateTime(2026, 12, 6)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ActiveFilterChip, '30 Nov – 6 Dec'), findsOneWidget);
    expect(shows('Thursday Tea') && shows('Refund Co') && shows('Sunday Cafe'), isTrue);
    expect(shows('Last Week Mart') || shows('Monday Shop'), isFalse);
    expect(find.byKey(const ValueKey('activity-direction')), findsNothing, reason: 'no direction: all');

    // A search typed by hand is cleared by the next link; a plain link shows everything.
    await t.enterText(find.byType(TextField), 'tea');
    await t.pumpAndSettle();
    focus.open(ActivityRoute(filter: ActivityFilter.received.name));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-days')), findsNothing);
    expect(shows('Refund Co'), isTrue);
    expect(shows('Thursday Tea'), isFalse);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('a one-day chip reads like the day headers: Today, Yesterday', (t) async {
    final focus = await show(t);
    focus.open(ActivityRoute(day: DateTime(2026, 12, 7)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ActiveFilterChip, 'Today'), findsOneWidget);
    focus.open(ActivityRoute(day: DateTime(2026, 12, 6)));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ActiveFilterChip, 'Yesterday'), findsOneWidget);
  });

  testWidgets('a day with nothing says so', (t) async {
    final focus = await show(t);
    focus.open(ActivityRoute(day: DateTime(2026, 12, 1)));
    await t.pumpAndSettle();
    expect(find.text('Nothing on 1 Dec.'), findsOneWidget);
    focus.open(ActivityRoute.range(DateTime(2026, 12, 1), DateTime(2026, 12, 2)));
    await t.pumpAndSettle();
    expect(find.text('Nothing on 1–2 Dec.'), findsOneWidget, reason: 'one month: named once');
  });

  testWidgets('a link that came before the page is applied when it is built, once', (t) async {
    final focus = RouteFocus<ActivityRoute>()..open(ActivityRoute(day: DateTime(2026, 12, 6)));
    await show(t, focus: focus);
    expect(shows('Sunday Cafe'), isTrue);
    expect(shows('Thursday Tea'), isFalse);
    expect(focus.take(), isNull, reason: 'taken');
  });

  testWidgets('a link through the shell: Activity tab, and the page gets its day', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    final focus = RouteFocus<ActivityRoute>();
    final links = StaticLinks();
    addTearDown(() {
      links.dispose();
      focus.dispose();
      money.dispose();
      source.dispose();
    });
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      activity: focus,
      openSettings: (_, {section}) {},
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(
          links: links,
          onRoute: opener.call,
          pages: (_) => [
            const Center(child: Text('Overview')),
            TransactionsPage(txns: txns, now: DateTime(2026, 12, 7, 21), focus: focus),
            const SizedBox(),
            const SizedBox(),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    links.open(AppRoute.parseString('money://activity?day=2026-12-03&filter=spent')!);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('activity-filters')).hitTestable(), findsOneWidget, reason: 'on the Activity tab');
    expect(find.widgetWithText(ActiveFilterChip, '3 Dec'), findsOneWidget);
    expect(find.text('Thursday Tea').hitTestable(), findsOneWidget);
    expect(find.text('Sunday Cafe'), findsNothing);
  });
}
