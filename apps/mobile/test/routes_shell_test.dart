import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget;
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/app/quick_labels.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart' show AccountChoice, Category, Txn;
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/features/budgets/budgets_page.dart';
import 'package:money_app/features/entry/entry_sheet.dart';
import 'package:money_app/features/splits/split_editor.dart';
import 'package:money_app/preview/sample_source.dart';

void main() {
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  List<Widget> tabs(void Function(int) go) => [for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n))];

  bool showing(String tab) => find.text(tab).hitTestable().evaluate().isNotEmpty;

  testWidgets('the launching link and later ones switch tab and reach the opener; the gate can stop them', (t) async {
    phone(t);
    final links = StaticLinks(const ReviewRoute(id: 'm1'));
    addTearDown(links.dispose);
    final opened = <AppRoute>[];
    var allow = true;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(
          pages: tabs,
          links: links,
          gate: (_) async => allow,
          onRoute: (context, r) async => opened.add(r),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(showing('T3'), isTrue, reason: 'cold start: money://review/m1');
    expect(opened, [const ReviewRoute(id: 'm1')]);

    links.open(const SplitsRoute());
    await t.pumpAndSettle();
    expect(showing('T2'), isTrue);

    // Settings opens over the current tab.
    links.open(const SettingsRoute(section: 'notifications'));
    await t.pumpAndSettle();
    expect(showing('T2'), isTrue);
    expect(opened.last, const SettingsRoute(section: 'notifications'));

    // Locked (T15): nothing happens.
    allow = false;
    links.open(const BudgetRoute());
    await t.pumpAndSettle();
    expect(showing('T2'), isTrue);
    expect(opened, hasLength(3));
  });

  testWidgets('an unknown link opens nothing', (t) async {
    phone(t);
    final links = StaticLinks.parse('money://nowhere/at/all');
    addTearDown(links.dispose);
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        home: AppShell(pages: tabs, links: links, initialTab: 1, onRoute: (_, _) async => opened++),
      ),
    );
    await t.pumpAndSettle();
    expect(showing('T1'), isTrue);
    expect(opened, 0);
  });

  testWidgets('the opener shows the add sheet, a payment and its split editor; a missing payment is ignored', (
    t,
  ) async {
    phone(t);
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    addTearDown(() {
      money.dispose();
      source.dispose();
    });
    final settings = <String?>[];
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      openSettings: (_, {section}) => settings.add(section),
      now: () => DateTime(2026, 11, 24, 21),
    );
    final links = StaticLinks();
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(pages: tabs, links: links, onRoute: opener.call),
      ),
    );
    await t.pumpAndSettle();

    links.open(const AddRoute(direction: AddDirection.received));
    await t.pumpAndSettle();
    expect(find.byType(EntrySheet), findsOneWidget);
    final received = t.widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>));
    expect(received.selected, isTrue);

    // A sheet with input stays: the payment opens over it.
    links.open(const TxnRoute('sample-1'));
    await t.pumpAndSettle();
    expect(find.byType(EntrySheet, skipOffstage: false), findsOneWidget);
    expect(find.text('Swiggy'), findsWidgets);

    // A view-only sheet (the payment) closes for the next link.
    links.open(const SplitRoute('sample-1'));
    await t.pumpAndSettle();
    expect(find.byType(SplitEditor), findsOneWidget);
    expect(find.byType(EntrySheet, skipOffstage: false), findsOneWidget, reason: 'still under it');

    // Back to the tabs: close both by hand, then a missing payment opens nothing.
    final nav = Navigator.of(t.element(find.byType(SplitEditor)));
    nav.popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
    links.open(const TxnRoute('no-such-payment'));
    await t.pumpAndSettle();
    expect(find.byType(SplitEditor), findsNothing);
    expect(showing('T1'), isTrue);

    links.open(const SettingsRoute(section: 'notifications'));
    await t.pumpAndSettle();
    expect(settings, ['notifications']);

    // A question about its category (ask once) opens the picker over the payment.
    links.open(const TxnRoute('sample-1', section: TxnSection.category));
    await t.pumpAndSettle();
    expect(find.text('For every payment to Swiggy. Gifts: this payment only.'), findsOneWidget);
  });

  testWidgets('a quick label\'s "Other…" opens the payment\'s category picker and takes its notification back', (
    t,
  ) async {
    phone(t);
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    addTearDown(() {
      money.dispose();
      source.dispose();
    });
    final kv = MemoryKeyValueStore();
    final notifier = MemoryNudgeNotifier();
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      nudges: NudgeCenter(prefs: Prefs(kv), store: kv, notifier: notifier),
      openSettings: (_, {section}) {},
      now: () => DateTime(2026, 11, 24, 21),
    );
    final links = StaticLinks();
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(pages: tabs, links: links, onRoute: opener.call),
      ),
    );
    await t.pumpAndSettle();
    // The button's own link (T21), as the nudge carries it.
    final other = quickLabelNudge(
      Txn(
        id: 'sample-1',
        at: DateTime(2026, 11, 24, 20),
        title: 'Swiggy',
        amountMinor: 46000,
        category: Category.other,
      ),
      now: DateTime(2026, 11, 24, 21),
    ).actions.last;
    expect(other.label, 'Other…');
    links.open(other.route!);
    await t.pumpAndSettle();
    expect(find.text('For every payment to Swiggy. Gifts: this payment only.'), findsOneWidget, reason: 'the picker, over the payment');
    expect(notifier.cancelled, [NudgeCenter.notificationId(NudgeKind.quickLabel, quickLabelTagOf('sample-1'))]);
  });

  testWidgets('money://add?dir=out&cash opens the add sheet spent, on Cash, at the amount with the keypad up', (t) async {
    phone(t);
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    addTearDown(() {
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
      openSettings: (_, {section}) {},
      now: () => DateTime(2026, 11, 24, 21),
    );
    // As the widget's and the shortcut's "Cash" start the app (cold).
    final links = StaticLinks.parse('money://add?dir=out&cash');
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(pages: tabs, links: links, onRoute: opener.call),
      ),
    );
    await t.pumpAndSettle();

    expect(find.byType(EntrySheet), findsOneWidget);
    expect(t.widget<SegmentedControl<bool>>(find.byType(SegmentedControl<bool>)).selected, isFalse);
    final cash = t.widget<ChoiceChip>(find.byKey(const ValueKey('entry-account-${SampleMoneySource.sampleCash}')));
    expect(cash.selected, isTrue);
    // The amount has focus: the keypad is up and no text field holds focus
    // (which would raise the system keyboard instead).
    expect(find.byKey(const ValueKey('key-1')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));
    await t.tap(find.byKey(const ValueKey('key-4')));
    await t.tap(find.byKey(const ValueKey('key-5')));
    await t.pump();
    expect(find.text('₹45'), findsOneWidget);
  });

  testWidgets('the add sheet picks the account it is asked for, else the first', (t) async {
    phone(t);
    Future<void> open(String? account) async {
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: EntrySheet(
              key: ValueKey(account),
              actions: SampleMoneySource(),
              accounts: const [AccountChoice('acct:card', 'Card'), AccountChoice('acct:cash', 'Cash')],
              account: account,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    bool picked(String id) => t.widget<ChoiceChip>(find.byKey(ValueKey('entry-account-$id'))).selected;
    await open('acct:cash');
    expect(picked('acct:cash'), isTrue);
    await open('acct:gone');
    expect(picked('acct:card'), isTrue);
  });

  testWidgets('money://budget switches to Overview and opens the Budgets page; a budget set there is saved in Prefs', (
    t,
  ) async {
    phone(t);
    final prefs = Prefs(MemoryKeyValueStore());
    final source = SampleMoneySource(SampleState.data, prefs);
    final money = MoneyModel(source);
    addTearDown(() {
      money.dispose();
      source.dispose();
      prefs.dispose();
    });
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      budgets: source,
      openSettings: (_, {section}) {},
    );
    final links = StaticLinks();
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(pages: tabs, links: links, onRoute: opener.call, initialTab: 3),
      ),
    );
    await t.pumpAndSettle();
    expect(AppRoute.parseString('money://budget'), const BudgetRoute());
    links.open(const BudgetRoute());
    await t.pumpAndSettle();
    expect(find.byType(BudgetsPage), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('budget-total-set')));
    await t.pumpAndSettle();
    for (final k in ['2', '5', '0', '0', '0']) {
      await t.tap(find.byKey(ValueKey('key-$k')));
    }
    await t.pump();
    expect(find.text('₹25,000'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('budget-save')));
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.budgets), const [MonthlyBudget(limitMinor: 2500000)]);
    expect(money.snapshot!.budgets, const [MonthlyBudget(limitMinor: 2500000)]);
    expect(find.byKey(const ValueKey('budget-total-set')), findsNothing, reason: 'the page follows the snapshot');

    Navigator.of(t.element(find.byType(BudgetsPage))).pop();
    await t.pumpAndSettle();
    expect(showing('T0'), isTrue, reason: 'the Budgets page sits over Overview');
  });
}
