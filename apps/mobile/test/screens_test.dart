import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/transactions_page.dart';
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

    testWidgets('Review is all clear', (t) async {
      await show(t, ReviewPage(items: empty.review));
      expect(find.text('All clear.'), findsOneWidget);
      expect(find.text('Nothing to check'), findsOneWidget);
    });

    testWidgets('Splits shows its empty state', (t) async {
      await show(t, SplitsPage(people: empty.people));
      expect(find.text('No splits yet'), findsOneWidget);
      expect(find.textContaining('email receipts'), findsOneWidget);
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
      expect(find.text('Coverage'), findsNothing);
      expect(find.text('Splits come with email receipts.'), findsOneWidget);
      expect(find.textContaining('% vs'), findsNothing, reason: 'no last month to compare with');
      expect(find.text('Nothing coming up that we know of.'), findsOneWidget);
      expect(find.text('Spent this month'), findsOneWidget);
    });

    testWidgets('Overview shows coverage when there is one', (t) async {
      await show(t, OverviewPage(data: sampleSnapshot()));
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
      expect(find.text('No payments this month yet.'), findsOneWidget);
    });

    testWidgets('Review lists items read-only', (t) async {
      await show(t, ReviewPage(items: sampleSnapshot().review));
      expect(find.text('Payee unclear'), findsOneWidget);
      expect(find.text('Check'), findsNothing);
    });

    testWidgets('Splits lists balances', (t) async {
      await show(t, SplitsPage(people: sampleSnapshot().people));
      expect(find.text('Asha'), findsOneWidget);
      expect(find.text('you owe'), findsOneWidget);
    });

    testWidgets('the preview opens the sample Settings page from the gear', (t) async {
      // Wide: the preview's theme switch sits right of the phone frame, not over the gear.
      t.view.physicalSize = const Size(900 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(const PreviewApp(state: SampleState.data));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(find.text('Track from 1 Nov 2026'), findsOneWidget);
      await t.tap(find.text('Last 3 months'));
      await t.pumpAndSettle();
      expect(find.text('Track from 1 Sep 2026'), findsOneWidget);
    });
  });

  group('MoneyView states', () {
    testWidgets('unavailable: the reason, no retry for the core build, the header stays', (t) async {
      phone(t);
      await t.pumpWidget(const PreviewApp(state: SampleState.unavailable));
      await t.pumpAndSettle();
      expect(find.text('No ledger in this build'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.byTooltip('Settings'), findsOneWidget);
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
