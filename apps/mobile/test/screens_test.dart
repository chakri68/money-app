import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/budgets.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget;
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/budgets/budget_widgets.dart';
import 'package:money_app/features/overview/overview_page.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/features/splits/splits_page.dart';
import 'package:money_app/main_preview.dart';
import 'package:money_app/preview/sample_snapshot.dart';
import 'package:money_app/preview/sample_source.dart';

final empty = MoneySnapshot.empty(month: DateTime(2026, 12), trackedFrom: DateTime(2026, 12));

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> show(WidgetTester t, Widget page) async {
    phone(t);
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: page)));
    await t.pumpAndSettle();
  }

  group('from an empty snapshot', () {
    testWidgets('Overview says there are no payments yet and keeps the gear', (t) async {
      var opened = 0;
      await show(t, OverviewPage(data: empty, onSettings: () => opened++));
      expect(find.text('No payments yet'), findsOneWidget);
      expect(find.textContaining('since 1 Dec'), findsOneWidget);
      expect(find.text('Spent this month'), findsNothing);
      await t.tap(find.byTooltip('Settings'));
      await t.tap(find.text('Open Settings'));
      expect(opened, 2);
    });

    testWidgets('Activity says there are no payments yet', (t) async {
      await show(t, TransactionsPage(txns: empty.txns));
      expect(find.text('No payments yet'), findsOneWidget);
      expect(find.text('Nothing matches.'), findsNothing);
    });

    testWidgets("Review with an empty queue says you're all caught up, once", (t) async {
      await show(t, ReviewPage(items: empty.review));
      expect(find.text("You're all caught up."), findsOneWidget);
      expect(find.byKey(const ValueKey('review-empty')), findsOneWidget);
      // No count line over it: the card says it.
      expect(find.textContaining('to check'), findsNothing);
      expect(find.textContaining('Nothing needs you'), findsNothing);
    });

    testWidgets('Review is not "caught up" while anything waits, even with nothing to check', (t) async {
      const waiting = ReviewItem(id: 'sms:1', kind: ReviewKind.waiting, title: 'Not read yet', detail: 'Waits.');
      const held = ReviewItem(id: 'sms:2', kind: ReviewKind.held, title: 'Maybe not completed', detail: 'Held.');
      await show(t, const ReviewPage(items: [waiting]));
      expect(find.text("You're all caught up."), findsNothing);
      expect(find.text('Nothing needs you now. 1 waiting for the model.'), findsOneWidget);
      await show(t, const ReviewPage(items: [held]));
      expect(find.text("You're all caught up."), findsNothing);
      expect(find.text('Nothing needs you now.'), findsOneWidget);
    });

    testWidgets('Review with only formats to confirm says so, not "nothing needs you"', (t) async {
      const format = ReviewItem(kind: ReviewKind.format, title: 'New message format', detail: 'Check it.');
      await show(t, ReviewPage(items: const [format, format], onCheck: (_) {}));
      expect(find.text('2 formats to confirm'), findsOneWidget);
      expect(find.textContaining('Nothing needs you'), findsNothing);
      expect(reviewSummary(0, formats: 1), '1 format to confirm');
      expect(reviewSummary(2, formats: 1), '2 to check · about 20 s in all');
    });

    testWidgets('Splits shows its empty state', (t) async {
      await show(t, SplitsPage(people: empty.people));
      expect(find.text('No splits yet'), findsOneWidget);
      expect(find.text(splitsEmptyText), findsOneWidget);
    });
  });

  group('from sample data', () {
    testWidgets('Overview: no coverage card without a statement; splits card empty without people', (t) async {
      final s = sampleSnapshot();
      final noCoverage = MoneySnapshot(
        month: s.month,
        spentMinor: s.spentMinor,
        spentLastMonthMinor: null,
        incomeMinor: s.incomeMinor,
        dailySpendMinor: s.dailySpendMinor,
        upcoming: const [],
        coverage: null,
        people: const [],
        txns: s.txns,
        review: s.review,
      );
      await show(t, OverviewPage(data: noCoverage));
      expect(find.byKey(const ValueKey('overview-compare')), findsNothing, reason: 'no last month to compare with');
      expect(find.text('Spent this month'), findsOneWidget);
      // The list builds lazily: scroll down to the last section.
      await t.scrollUntilVisible(find.text(splitsEmptyText), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Coverage'), findsNothing);
      expect(find.text(splitsEmptyText), findsOneWidget);
      expect(find.text('Nothing coming up that we know of.'), findsOneWidget);
    });

    testWidgets('Overview: income minus spend is "Net this month", signed; never a budget\'s words', (t) async {
      final over = MoneySnapshot(
        month: DateTime(2026, 12),
        spentMinor: 70000,
        spentLastMonthMinor: null,
        incomeMinor: 20000,
        dailySpendMinor: const [70000],
        upcoming: const [],
        coverage: null,
        people: const [],
        txns: [Txn(at: DateTime(2026, 12, 1, 9), title: 'Shop', amountMinor: 70000, category: Category.other)],
        review: const [],
      );
      await show(t, OverviewPage(data: over));
      expect(find.text('Over by'), findsNothing);
      expect(find.text('Net this month'), findsOneWidget);
      final amount = t.widget<Text>(find.text('−₹500'));
      expect(amount.style?.color, AppColors.of(t.element(find.text('−₹500'))).negative);
      expect(find.textContaining('left'), findsNothing);
      expect(find.byKey(const ValueKey('overview-set-budget')), findsNothing, reason: 'no budget affordance without onBudget');

      // Income above spend: a positive net.
      await show(t, OverviewPage(data: sampleSnapshot()));
      await t.scrollUntilVisible(find.text('Net this month'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Net this month'), findsOneWidget);
      expect(find.textContaining('+₹'), findsWidgets);
    });

    group('Overview with budgets', () {
      // Sample November: ₹23,064.50 spent by the 24th (30 days, 7 left).
      MoneySnapshot withBudgets(List<MonthlyBudget> b) {
        final s = sampleSnapshot();
        return MoneySnapshot(
          month: s.month,
          spentMinor: s.spentMinor,
          spentLastMonthMinor: s.spentLastMonthMinor,
          incomeMinor: s.incomeMinor,
          dailySpendMinor: s.dailySpendMinor,
          upcoming: s.upcoming,
          coverage: s.coverage,
          people: s.people,
          txns: s.txns,
          review: s.review,
          asOf: s.asOf,
          budgets: b,
        );
      }

      testWidgets('none set: "Set a budget" opens the budget page; no budget lines', (t) async {
        var opened = 0;
        await show(t, OverviewPage(data: sampleSnapshot(), onBudget: () => opened++));
        expect(find.byKey(const ValueKey('overview-budget')), findsNothing);
        expect(find.byKey(const ValueKey('overview-budget-cat:food')), findsNothing);
        await t.tap(find.byKey(const ValueKey('overview-set-budget')));
        expect(opened, 1);
      });

      testWidgets('on track: left, per day for the days left, the limit; tapping opens the page', (t) async {
        var opened = 0;
        await show(
          t,
          OverviewPage(data: withBudgets(const [MonthlyBudget(limitMinor: 3200000)]), onBudget: () => opened++),
        );
        expect(find.byKey(const ValueKey('overview-set-budget')), findsNothing);
        // ₹32,000 − ₹23,064.50 = ₹8,935.50 left; ÷ 7 days = ₹1,276.50.
        expect(find.text('₹8,936'), findsOneWidget, reason: '₹32,000 − ₹23,064 as shown');
        expect(find.text('₹1,276'), findsOneWidget);
        expect(find.textContaining('/day for 7 days', findRichText: true), findsOneWidget);
        expect(find.text('₹32,000'), findsOneWidget);
        final bar = t.widget<BudgetBar>(find.byType(BudgetBar));
        expect(toneOf(bar.state), BudgetTone.onTrack);
        await t.tap(find.byKey(const ValueKey('overview-budget')));
        expect(opened, 1);
      });

      testWidgets('over: "₹Z over" in the muted red', (t) async {
        await show(t, OverviewPage(data: withBudgets(const [MonthlyBudget(limitMinor: 2200000)])));
        expect(find.text('₹1,064'), findsOneWidget);
        expect(find.textContaining(' over', findRichText: true), findsOneWidget);
        expect(toneOf(t.widget<BudgetBar>(find.byType(BudgetBar)).state), BudgetTone.over);
      });

      testWidgets('no overall budget: no pear card, nothing says "Left to spend"', (t) async {
        await show(
          t,
          OverviewPage(data: withBudgets(const [MonthlyBudget(category: 'food', limitMinor: 200000)]), onBudget: () {}),
        );
        expect(find.byType(BudgetHeroCard), findsNothing);
        expect(find.text('Left to spend'), findsNothing);
        expect(find.text('Over budget'), findsNothing);
        final c = AppColors.of(t.element(find.text('Spent this month')));
        final pear = find.byWidgetPredicate((w) => w is Material && w.color == c.brand);
        expect(pear, findsNothing, reason: 'never a fake budget card');
      });

      testWidgets('the pear card: left to spend of the limit, spent, % used, per day for the days left', (t) async {
        await show(t, OverviewPage(data: withBudgets(const [MonthlyBudget(limitMinor: 3200000)])));
        final card = find.byType(BudgetHeroCard);
        expect(find.descendant(of: card, matching: find.text('Left to spend')), findsOneWidget);
        // ₹23,064 of ₹32,000 as shown: 72% used.
        expect(find.descendant(of: card, matching: find.textContaining('spent · 72% used', findRichText: true)), findsOneWidget);
        final m = t.widget<Material>(find.byKey(const ValueKey('overview-budget')));
        expect(m.color, AppColors.of(t.element(card)).brand);
      });

      testWidgets('over budget says so: "Over budget", "₹Z over", more than 100% used, no per-day allowance', (t) async {
        await show(t, OverviewPage(data: withBudgets(const [MonthlyBudget(limitMinor: 2200000)])));
        final card = find.byType(BudgetHeroCard);
        expect(find.descendant(of: card, matching: find.text('Over budget')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Left to spend')), findsNothing);
        expect(find.descendant(of: card, matching: find.text('₹1,064')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text(' over')), findsOneWidget);
        // ₹23,064 of ₹22,000: 104%, said rather than clipped at 100.
        expect(find.descendant(of: card, matching: find.textContaining('104% used', findRichText: true)), findsOneWidget);
        // No per-day allowance once over; the days still left are said.
        expect(find.descendant(of: card, matching: find.textContaining('/day', findRichText: true)), findsNothing);
        expect(find.descendant(of: card, matching: find.textContaining('7 days left', findRichText: true)), findsOneWidget);
      });

      testWidgets('category budgets show as rows: "₹A of ₹B"', (t) async {
        await show(
          t,
          OverviewPage(
            data: withBudgets(const [
              MonthlyBudget(category: 'groceries', limitMinor: 400000),
              MonthlyBudget(category: 'food', limitMinor: 200000),
            ]),
          ),
        );
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('overview-budget-cat:groceries')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const ValueKey('overview-budget')), findsNothing, reason: 'no total budget');
        expect(find.byKey(const ValueKey('overview-budget-cat:food')), findsOneWidget);
        final groceries = find.byKey(const ValueKey('overview-budget-cat:groceries'));
        expect(find.descendant(of: groceries, matching: find.text('₹3,320')), findsOneWidget);
        expect(find.descendant(of: groceries, matching: find.text('₹4,000')), findsOneWidget);
        final bar = t.widget<BudgetBar>(find.descendant(of: groceries, matching: find.byType(BudgetBar)));
        expect(toneOf(bar.state), BudgetTone.near, reason: '83%: past the 80% threshold');
      });
    });

    testWidgets('rows: a credit is positive with "+"; a card bill payment is muted with "⇄", never spend', (t) async {
      final credit = Txn(at: DateTime(2026, 11, 24, 9), title: 'Refund', amountMinor: 120000, category: Category.income, credit: true);
      final bill = Txn(
        at: DateTime(2026, 11, 24, 8),
        title: 'HDFC Credit Card',
        amountMinor: 1234000,
        category: Category.transfers,
        paysCard: '2391',
        transfer: true,
      );
      final spend = Txn(at: DateTime(2026, 11, 24, 7), title: 'Shop', amountMinor: 46000, category: Category.food);
      await show(t, TransactionsPage(txns: [credit, bill, spend], now: DateTime(2026, 11, 24, 21)));
      final c = AppColors.of(t.element(find.text('Refund')));
      Color? colourOf(String text) => t.widget<Text>(find.text(text)).style?.color;
      expect(colourOf('+₹1,200.00'), c.positive);
      expect(colourOf('₹12,340.00'), c.muted);
      expect(colourOf('⇄ '), c.muted);
      expect(find.textContaining('Card bill'), findsOneWidget, reason: 'its second line says what it is');
      expect(colourOf('₹460.00'), isNot(c.positive));
      expect(colourOf('₹460.00'), isNot(c.muted));
      // Rows sit on the page: no card per day.
      expect(find.ancestor(of: find.text('Refund'), matching: find.byType(Surface)), findsNothing);
    });

    testWidgets('Activity hides the Split chip when nothing is split', (t) async {
      final s = sampleSnapshot();
      await show(t, TransactionsPage(txns: s.txns, now: DateTime(2026, 11, 24, 21)));
      expect(find.widgetWithText(ActionChip, 'Split'), findsOneWidget);
      await show(t, TransactionsPage(txns: [for (final x in s.txns) if (x.splitWith.isEmpty) x]));
      expect(find.widgetWithText(ActionChip, 'Split'), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Spent'), findsOneWidget);
    });

    testWidgets('Activity search matches the raw payee and the suggested name too', (t) async {
      final txns = [
        Txn(
          at: DateTime(2026, 12, 3, 10),
          title: 'Ravi Kumar',
          payee: 'ravi.kumar@ybl',
          amountMinor: 25000,
          category: Category.transfers,
        ),
        Txn(
          at: DateTime(2026, 12, 3, 11),
          title: 'Acme Store',
          payee: 'ACME*RETAIL 0042',
          merchant: 'Mybank Mart',
          amountMinor: 40000,
          category: Category.shopping,
        ),
      ];
      await show(t, TransactionsPage(txns: txns, now: DateTime(2026, 12, 3, 22)));
      Future<void> search(String q) async {
        await t.enterText(find.byType(TextField), q);
        await t.pumpAndSettle();
      }

      await search('ybl');
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Acme Store'), findsNothing);
      await search('mybank');
      expect(find.text('Acme Store'), findsOneWidget);
      expect(find.text('Ravi Kumar'), findsNothing);
      await search('retail');
      expect(find.text('Acme Store'), findsOneWidget);
      await search('nothing like it');
      expect(find.text('Nothing matches.'), findsOneWidget);
    });

    testWidgets('Overview shows coverage when there is one', (t) async {
      await show(t, OverviewPage(data: sampleSnapshot()));
      await t.scrollUntilVisible(find.text('Coverage'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Coverage'), findsOneWidget);
      expect(find.text('94%'), findsOneWidget);
    });

    testWidgets('an upcoming charge without a due date shows when it was seen', (t) async {
      final s = sampleSnapshot();
      final data = MoneySnapshot(
        month: s.month,
        spentMinor: 0,
        spentLastMonthMinor: null,
        incomeMinor: 0,
        dailySpendMinor: const [],
        upcoming: [
          UpcomingCharge(title: 'Streaming', amountMinor: 64900, noticed: DateTime(2026, 11, 22), via: 'Bank'),
        ],
        coverage: null,
        people: const [],
        txns: const [],
        review: const [],
      );
      await show(t, OverviewPage(data: data));
      expect(find.text('Seen 22 Nov'), findsOneWidget);
      expect(find.text('No payments yet.'), findsOneWidget);
    });

    testWidgets('Review lists items read-only', (t) async {
      await show(t, ReviewPage(items: sampleSnapshot().review));
      expect(find.text('Payee unclear'), findsOneWidget);
      expect(find.text('Check'), findsNothing);
    });

    testWidgets('Splits lists one row per person; their payments and orphaned splits are on their sheet', (t) async {
      final people = sampleSnapshot().people;
      await show(t, SplitsPage(people: people));
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^owes you')), findsWidgets);
      expect(find.text('Concert tickets'), findsNothing, reason: 'payments are on the sheet');
      final concert = people.firstWhere((p) => p.loosePayments.any((s) => s.payment.title == 'Concert tickets'));
      await t.tap(find.byKey(ValueKey('person-row-${concert.name}')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('person-splits')), findsOneWidget);
      expect(find.text('Concert tickets'), findsOneWidget);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      final orphan = people.firstWhere((p) => p.loosePayments.any((s) => s.payment.orphaned));
      await t.tap(find.byKey(ValueKey('person-row-${orphan.name}')));
      await t.pumpAndSettle();
      expect(find.textContaining('No longer recorded'), findsOneWidget);
    });

    testWidgets('a wide preview window floats the theme switch outside the phone', (t) async {
      t.view.physicalSize = const Size(900 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const PreviewApp(state: SampleState.data));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
      await t.tap(find.byIcon(Icons.light_mode_outlined));
      await t.pumpAndSettle();
      expect(Theme.of(t.element(find.text('Spent this month'))).brightness, Brightness.light);
    });

    testWidgets('at phone width: no floating switch over the gear; the theme switch is in Settings', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(state: SampleState.data));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.light_mode_outlined), findsNothing);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(Theme.of(t.element(find.text('Dark theme'))).brightness, Brightness.dark);
      await t.tap(find.text('Dark theme'));
      await t.pumpAndSettle();
      expect(Theme.of(t.element(find.text('Dark theme'))).brightness, Brightness.light);
      expect(find.text('Track from 1 Nov 2026'), findsOneWidget);
      await t.tap(find.text('Last 3 months'));
      await t.pumpAndSettle();
      expect(find.text('Track from 1 Sep 2026'), findsOneWidget);
    });
  });

  testWidgets('landscape: the gear, the page and the tab bar stay clear of a side system bar', (t) async {
    // A phone on its side: the system navigation bar takes 48 dp on the right.
    t.view.physicalSize = const Size(915 * 2, 412 * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = const FakeViewPadding(top: 24 * 2, right: 48 * 2);
    t.view.viewPadding = const FakeViewPadding(top: 24 * 2, right: 48 * 2);
    addTearDown(t.view.reset);
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(
          pages: (go) => [
            OverviewPage(data: sampleSnapshot(), onSettings: () => opened++),
            const SizedBox(),
            const SizedBox(),
            const SizedBox(),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    const clear = 915 - 48.0;
    final gear = find.byTooltip('Settings');
    expect(t.getRect(gear).right, lessThanOrEqualTo(clear - Space.page));
    expect(t.getRect(find.text('Spent this month')).left, greaterThanOrEqualTo(Space.page));
    final tabs = t.getRect(find.byType(FrostedNavBar).first);
    final review = find.descendant(of: find.byType(FrostedNavBar), matching: find.byIcon(Icons.inbox_outlined));
    expect(t.getRect(review).right, lessThanOrEqualTo(clear - Space.page));
    expect(tabs.left, 0, reason: 'the bar spans the width; its pill is inset');
    await t.tap(gear);
    expect(opened, 1);
  });

  group('MoneyView states', () {
    testWidgets('unavailable: the reason, no retry for the core build, the header stays', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(state: SampleState.unavailable));
      await t.pumpAndSettle();
      expect(find.text('No ledger in this build'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.byTooltip('Settings'), findsOneWidget);
      // Not good news: the app's mark, muted (UI-3b fix wave): neither the
      // accent nor the brand pear of a good-news or brand moment.
      final mark = find.byType(AppMark);
      expect(t.widget<AppMark>(mark).muted, isTrue);
      final c = AppColors.of(t.element(mark));
      final fill = (t.widget<Container>(find.descendant(of: mark, matching: find.byType(Container))).decoration!
              as BoxDecoration)
          .color;
      expect(fill, c.raised);
      expect(fill, isNot(anyOf(c.accent, c.brand)));
    });

    testWidgets('loading', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(state: SampleState.loading));
      await t.pump();
      expect(find.text('Reading your payments…'), findsOneWidget);
    });

    testWidgets('empty', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(state: SampleState.empty));
      await t.pumpAndSettle();
      expect(find.text('No payments yet'), findsOneWidget);
    });

    testWidgets('a failed load can be retried and reloads when the source changes', (t) async {
      final source = _FlakySource();
      final model = MoneyModel(source);
      addTearDown(model.dispose);
      await show(t, MoneyView(model: model, title: 'Overview', builder: (_, d) => Text('spent ${d.spentMinor}')));
      expect(find.text("Couldn't read your payments"), findsOneWidget);
      expect(t.widget<Icon>(find.byIcon(Icons.error_outline)).color, AppColors.dark.negative);
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('spent 1'), findsOneWidget);
      source.notify();
      await t.pumpAndSettle();
      expect(find.text('spent 2'), findsOneWidget);
    });
  });
}

class _FlakySource extends ChangeNotifier implements MoneySource {
  var calls = 0;
  void notify() => notifyListeners();

  @override
  Future<MoneySnapshot> load() async {
    if (calls++ == 0) throw StateError('busy');
    return MoneySnapshot(
      month: DateTime(2026, 12),
      spentMinor: calls - 1,
      spentLastMonthMinor: null,
      incomeMinor: 0,
      dailySpendMinor: const [],
      upcoming: const [],
      coverage: null,
      people: const [],
      txns: const [],
      review: const [],
    );
  }
}
